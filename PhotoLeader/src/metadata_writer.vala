using GLib;

public class MetadataWriter : Object {
    public static void write_item_metadata (MediaItem m, string[] flat_tags, string[] hier_tags) {
        if (m.jpeg_path != null && FileUtils.test (m.jpeg_path, FileTest.EXISTS)) {
            try {
                var meta = new GExiv2.Metadata ();
                meta.open_path (m.jpeg_path);
                apply_tags_and_fields (meta, m, flat_tags, hier_tags);
                meta.save_file (m.jpeg_path);
            } catch (Error e) {
                warning ("JPEG metadata write error: %s", e.message);
            }
            touch_file_mtime (m.jpeg_path);
        }

        if (m.raw_path != null && FileUtils.test (m.raw_path + ".xmp", FileTest.EXISTS)) {
            try {
                string[] argv_dt = { "exiv2", "-M", "set Xmp.xmp.Rating " + m.rating.to_string (), m.raw_path + ".xmp" };
                Process.spawn_sync (null, argv_dt, null, SpawnFlags.SEARCH_PATH | SpawnFlags.STDOUT_TO_DEV_NULL | SpawnFlags.STDERR_TO_DEV_NULL, null, null, null);
            } catch (Error e) {}
        }
        if (AppConfig.get_default ().write_raw_xmp && m.raw_path != null && FileUtils.test (m.raw_path, FileTest.EXISTS)) {
            string xmp_path = Path.build_filename (m.folder_path, m.base_name + ".xmp");
            write_raw_xmp (xmp_path, m, flat_tags, hier_tags);
            string dt_xmp_path = m.raw_path + ".xmp";
            try {
                File.new_for_path (xmp_path).copy (File.new_for_path (dt_xmp_path), FileCopyFlags.OVERWRITE);
            } catch (Error e) {}
        }
    }

    private static void apply_tags_and_fields (GExiv2.Metadata meta, MediaItem m, string[] flat_tags, string[] hier_tags) {
        meta.try_set_tag_long ("Xmp.xmp.Rating", m.rating);
        meta.try_set_tag_long ("Exif.Image.Rating", m.rating);

        if (m.capture_date != "") {
            meta.try_set_tag_string ("Exif.Photo.DateTimeOriginal", m.capture_date);
            meta.try_set_tag_string ("Exif.Photo.DateTimeDigitized", m.capture_date);
            meta.try_set_tag_string ("Exif.Image.DateTime", m.capture_date);
        }

        if (m.has_gps) {
            double alt = 0.0;
            try {
                double orig_alt = 0.0;
                if (meta.try_get_gps_altitude (out orig_alt) && orig_alt.is_finite ()) alt = orig_alt;
            } catch (Error e) {}
            meta.set_gps_info (m.longitude, m.latitude, alt);
        }

        if (flat_tags.length > 0) {
            meta.try_set_tag_string ("Iptc.Envelope.CharacterSet", "\x1b%G");
            meta.try_set_tag_multiple ("Xmp.dc.subject", flat_tags);
            meta.try_set_tag_multiple ("Xmp.lr.hierarchicalSubject", hier_tags);
            meta.try_set_tag_multiple ("Iptc.Application2.Keywords", flat_tags);
        } else {
            meta.clear_tag ("Xmp.dc.subject");
            meta.clear_tag ("Xmp.lr.hierarchicalSubject");
            meta.clear_tag ("Iptc.Application2.Keywords");
        }
    }

    private static void write_raw_xmp (string xmp_path, MediaItem m, string[] flat_tags, string[] hier_tags) {
        try {
            if (!FileUtils.test (xmp_path, FileTest.EXISTS) && m.raw_path != null && FileUtils.test (m.raw_path, FileTest.EXISTS)) {
                string[] ex_argv = { "exiv2", "-eX", m.raw_path };
                Process.spawn_sync (null, ex_argv, null, SpawnFlags.SEARCH_PATH, null, null, null, null);
            }
            if (!FileUtils.test (xmp_path, FileTest.EXISTS)) {
                FileUtils.set_contents (xmp_path, "");
            }
            string[] cmds = {
                "-M", @"set Xmp.xmp.Rating $(m.rating)",
                "-M", "del Xmp.dc.subject",
                "-M", "del Xmp.lr.hierarchicalSubject"
            };
            foreach (string t in flat_tags) {
                string esc_t = t.replace ("\"", "\\\"");
                cmds += "-M";
                cmds += @"set Xmp.dc.subject XmpBag \"$esc_t\"";
            }
            foreach (string ht in hier_tags) {
                string esc_ht = ht.replace ("\"", "\\\"");
                cmds += "-M";
                cmds += @"set Xmp.lr.hierarchicalSubject XmpBag \"$esc_ht\"";
            }
            string[] full_argv = { "exiv2" };
            foreach (string c in cmds) full_argv += c;
            full_argv += xmp_path;
            Process.spawn_sync (null, full_argv, null, SpawnFlags.SEARCH_PATH, null, null, null, null);
            try {
                var xmeta = new GExiv2.Metadata ();
                xmeta.open_path (xmp_path);
                if (m.capture_date != "") {
                    xmeta.try_set_tag_string ("Xmp.exif.DateTimeOriginal", m.capture_date);
                }
                string[] exif_srcs = {};
                if (m.raw_path != null && FileUtils.test (m.raw_path, FileTest.EXISTS)) exif_srcs += m.raw_path;
                if (m.jpeg_path != null && FileUtils.test (m.jpeg_path, FileTest.EXISTS)) exif_srcs += m.jpeg_path;
                string[] copy_tags = {
                    "Exif.Image.Model", "Exif.Photo.LensModel", "Exif.Photo.FocalLength",
                    "Exif.Photo.ExposureTime", "Exif.Photo.FNumber", "Exif.Photo.ISOSpeedRatings",
                    "Exif.Photo.DateTimeOriginal"
                };
                foreach (string esrc in exif_srcs) {
                    try {
                        var smeta = new GExiv2.Metadata ();
                        smeta.open_path (esrc);
                        foreach (string t in copy_tags) {
                            string? cur = xmeta.try_get_tag_string (t);
                            if (cur == null || cur == "") {
                                string? val = smeta.try_get_tag_string (t);
                                if (val != null && val != "") xmeta.try_set_tag_string (t, val);
                            }
                        }
                    } catch (Error e_src) {}
                }
                if (m.has_gps) {
                    double ex_lon = 0, ex_lat = 0, ex_alt = 0;
                    xmeta.get_gps_info (out ex_lon, out ex_lat, out ex_alt);
                    xmeta.set_gps_info (m.longitude, m.latitude, ex_alt);
                }
                xmeta.save_file (xmp_path);
            } catch (Error e) {}
            touch_file_mtime (xmp_path);
        } catch (Error e) {
            warning ("XMP exiv2 write error: %s", e.message);
        }
    }

    private static void touch_file_mtime (string path) {
        try {
            var now = new DateTime.now_utc ();
            uint64 sec = (uint64) now.to_unix ();
            var f = File.new_for_path (path);
            f.set_attribute_uint64 (FileAttribute.TIME_MODIFIED, sec, FileQueryInfoFlags.NONE);
        } catch (Error e) {}
    }

    public static string shift_exif_datetime (string raw_dt, int delta_minutes) {
        if (raw_dt.length < 19) return raw_dt;
        int y = int.parse (raw_dt.substring (0, 4));
        int mo = int.parse (raw_dt.substring (5, 2));
        int d = int.parse (raw_dt.substring (8, 2));
        int h = int.parse (raw_dt.substring (11, 2));
        int mi = int.parse (raw_dt.substring (14, 2));
        int s = int.parse (raw_dt.substring (17, 2));

        var dt = new DateTime.utc (y, mo, d, h, mi, (double) s);
        if (dt == null) return raw_dt;
        var shifted = dt.add_minutes (delta_minutes);
        return shifted.format ("%Y:%m:%d %H:%M:%S");
    }
}

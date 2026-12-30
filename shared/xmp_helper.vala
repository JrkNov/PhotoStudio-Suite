namespace PhotoStudioMeta {
    public static string clean_lang_prefix (string? raw) {
        if (raw == null) return "";
        string s = raw.strip ();
        if (s.has_prefix ("lang=\"")) {
            int q2 = s.index_of_char ('"', 6);
            if (q2 > 6) s = s.substring (q2 + 1).strip ();
        }
        return s;
    }

    public static void set_author_tags_on_meta (GExiv2.Metadata m, string artist, string copyright, bool only_if_empty) {
        string cur_a = clean_lang_prefix (m.try_get_tag_string ("Exif.Image.Artist") ?? m.try_get_tag_string ("Xmp.dc.creator"));
        string cur_c = clean_lang_prefix (m.try_get_tag_string ("Exif.Image.Copyright") ?? m.try_get_tag_string ("Xmp.dc.rights"));
        if (artist != "" && (!only_if_empty || cur_a == "")) {
            m.try_set_tag_string ("Exif.Image.Artist", artist);
            m.try_set_tag_multiple ("Xmp.dc.creator", new string[] { artist });
            m.try_set_tag_string ("Iptc.Envelope.CharacterSet", "\x1b%G");
            m.try_set_tag_string ("Iptc.Application2.Byline", artist);
        }
        if (copyright != "" && (!only_if_empty || cur_c == "")) {
            m.try_set_tag_string ("Exif.Image.Copyright", copyright);
            m.try_set_tag_string ("Xmp.dc.rights", copyright);
            m.try_set_tag_string ("Iptc.Envelope.CharacterSet", "\x1b%G");
            m.try_set_tag_string ("Iptc.Application2.Copyright", copyright);
        }
    }

    public static void fix_xmp_lang_alt (string file_path, string artist, string copyright) {
        if (file_path == "" || !FileUtils.test (file_path, FileTest.EXISTS)) return;
        string[] cmds = {};
        if (artist != "") {
            string ea = artist.replace ("\"", "\\\"");
            cmds += "-M"; cmds += "del Xmp.dc.creator";
            cmds += "-M"; cmds += @"set Xmp.dc.creator XmpSeq \"$ea\"";
        }
        if (copyright != "") {
            string ec = copyright.replace ("\"", "\\\"");
            cmds += "-M"; cmds += "del Xmp.dc.rights";
            cmds += "-M"; cmds += @"set Xmp.dc.rights LangAlt lang=\"x-default\" \"$ec\"";
        }
        if (cmds.length == 0) return;
        string[] argv = { "exiv2" };
        foreach (string c in cmds) argv += c;
        argv += file_path;
        try { Process.spawn_sync (null, argv, null, SpawnFlags.SEARCH_PATH | SpawnFlags.STDOUT_TO_DEV_NULL | SpawnFlags.STDERR_TO_DEV_NULL, null, null, null, null); } catch (Error e) {}
    }

    public static void populate_xmp_from_sources (string xmp_path, string? raw_path, string? jpg_path, int rating) {
        try { GExiv2.Metadata.register_xmp_namespace ("http://ns." + "adobe.com" + "/lightroom/1.0/", "lr"); } catch (Error e) {}
        string?[] srcs = { jpg_path, raw_path };
        try {
            var xm = new GExiv2.Metadata ();
            xm.open_path (xmp_path);
            string[] tags = {
                "Exif.Photo.DateTimeOriginal", "Exif.Photo.DateTimeDigitized", "Exif.Image.DateTime",
                "Exif.Image.Make", "Exif.Image.Model", "Exif.Photo.LensModel",
                "Exif.Photo.ExposureTime", "Exif.Photo.FNumber", "Exif.Photo.ISOSpeedRatings", "Exif.Photo.FocalLength"
            };
            bool got_gps = false;
            foreach (string? sp in srcs) {
                if (sp == null || sp == "" || !FileUtils.test (sp, FileTest.EXISTS)) continue;
                try {
                    var sm = new GExiv2.Metadata ();
                    sm.open_path (sp);
                    string a_v = clean_lang_prefix (sm.try_get_tag_string ("Exif.Image.Artist") ?? sm.try_get_tag_string ("Xmp.dc.creator") ?? sm.try_get_tag_string ("Iptc.Application2.Byline"));
                    string c_v = clean_lang_prefix (sm.try_get_tag_string ("Exif.Image.Copyright") ?? sm.try_get_tag_string ("Xmp.dc.rights") ?? sm.try_get_tag_string ("Iptc.Application2.Copyright"));
                    set_author_tags_on_meta (xm, a_v, c_v, true);
                    foreach (string t in tags) {
                        string? v = sm.try_get_tag_string (t);
                        if (v != null && v.strip () != "") xm.try_set_tag_string (t, v.strip ());
                    }
                    string[]? kw = sm.try_get_tag_multiple ("Xmp.dc.subject");
                    if (kw != null && kw.length > 0) xm.try_set_tag_multiple ("Xmp.dc.subject", kw);
                    string[]? hkw = sm.try_get_tag_multiple ("Xmp.lr.hierarchicalSubject");
                    if (hkw != null && hkw.length > 0) xm.try_set_tag_multiple ("Xmp.lr.hierarchicalSubject", hkw);
                    string[]? ikw = sm.try_get_tag_multiple ("Iptc.Application2.Keywords");
                    if (ikw != null && ikw.length > 0) {
                        xm.try_set_tag_string ("Iptc.Envelope.CharacterSet", "\x1b%G");
                        xm.try_set_tag_multiple ("Iptc.Application2.Keywords", ikw);
                    }
                    if (!got_gps) {
                        double lon = 0.0, lat = 0.0, alt = 0.0;
                        if (sm.try_get_gps_info (out lon, out lat, out alt) && (Math.fabs (lon) > 1e-6 || Math.fabs (lat) > 1e-6)) {
                            xm.try_set_gps_info (lon, lat, alt);
                            got_gps = true;
                        }
                    }
                } catch (Error e) {}
            }
            xm.try_set_tag_string ("Xmp.xmp.Rating", rating.to_string ());
            if (rating >= 0) xm.try_set_tag_string ("Exif.Image.Rating", rating.to_string ());
            xm.save_file (xmp_path);
            string fa = clean_lang_prefix (xm.try_get_tag_string ("Exif.Image.Artist") ?? xm.try_get_tag_string ("Xmp.dc.creator"));
            string fc = clean_lang_prefix (xm.try_get_tag_string ("Exif.Image.Copyright") ?? xm.try_get_tag_string ("Xmp.dc.rights"));
            fix_xmp_lang_alt (xmp_path, fa, fc);
        } catch (Error e) {}
    }

    public static void copy_authorship_and_iptc (string src_path, string dst_path) {
        if (!FileUtils.test (src_path, FileTest.EXISTS) || !FileUtils.test (dst_path, FileTest.EXISTS)) return;
        try {
            var sm = new GExiv2.Metadata (); sm.open_path (src_path);
            var dm = new GExiv2.Metadata (); dm.open_path (dst_path);
            string a_v = clean_lang_prefix (sm.try_get_tag_string ("Exif.Image.Artist") ?? sm.try_get_tag_string ("Xmp.dc.creator") ?? sm.try_get_tag_string ("Iptc.Application2.Byline"));
            string c_v = clean_lang_prefix (sm.try_get_tag_string ("Exif.Image.Copyright") ?? sm.try_get_tag_string ("Xmp.dc.rights") ?? sm.try_get_tag_string ("Iptc.Application2.Copyright"));
            set_author_tags_on_meta (dm, a_v, c_v, false);
            string[]? ikw = sm.try_get_tag_multiple ("Iptc.Application2.Keywords");
            if (ikw != null && ikw.length > 0) {
                dm.try_set_tag_string ("Iptc.Envelope.CharacterSet", "\x1b%G");
                dm.try_set_tag_multiple ("Iptc.Application2.Keywords", ikw);
            }
            dm.save_file (dst_path);
            fix_xmp_lang_alt (dst_path, a_v, c_v);
        } catch (Error e) {}
    }
}

namespace PhotoStudioAuthor {
    public static void write_to_file (string file_path, string artist, string copyright, bool only_if_empty) {
        if (file_path == "" || !FileUtils.test (file_path, FileTest.EXISTS)) return;
        try {
            var m = new GExiv2.Metadata ();
            m.open_path (file_path);
            PhotoStudioMeta.set_author_tags_on_meta (m, PhotoStudioMeta.clean_lang_prefix (artist), PhotoStudioMeta.clean_lang_prefix (copyright), only_if_empty);
            m.save_file (file_path);
            PhotoStudioMeta.fix_xmp_lang_alt (file_path, PhotoStudioMeta.clean_lang_prefix (artist), PhotoStudioMeta.clean_lang_prefix (copyright));
            try { File.new_for_path (file_path).set_attribute_uint64 (FileAttribute.TIME_MODIFIED, (uint64) new DateTime.now_utc ().to_unix (), FileQueryInfoFlags.NONE); } catch (Error e2) {}
        } catch (Error e) {}
    }
}

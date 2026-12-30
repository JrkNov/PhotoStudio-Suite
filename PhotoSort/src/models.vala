using GLib;

public class PhotoPair : Object {
    public string base_name { get; set; }
    public string? jpeg_path { get; set; default = null; }
    public string? raw_path { get; set; default = null; }
    public int rating { get; set; default = 0; }
    public int width { get; set; default = 0; }
    public int height { get; set; default = 0; }
    public string exif_summary { get; set; default = "-"; }

    public Gtk.DrawingArea? thumb_overlay { get; set; default = null; }
    public Gtk.Label? thumb_label { get; set; default = null; }

    public PhotoPair (string base_name) {
        this.base_name = base_name;
    }

    public string get_display_file () {
        if (jpeg_path != null) {
            return Path.get_basename (jpeg_path);
        }
        if (raw_path != null) {
            return Path.get_basename (raw_path);
        }
        return base_name;
    }

    public string get_raw_ext () {
        if (raw_path == null) return "";
        string b = Path.get_basename (raw_path);
        int dot = b.last_index_of_char ('.');
        return (dot >= 0) ? b.substring (dot + 1).up () : "RAW";
    }

    public string? get_preview_path () {
        return jpeg_path ?? raw_path;
    }

    public string get_primary_xmp_path () {
        string? ref_p = raw_path ?? jpeg_path;
        if (ref_p == null) return "";
        return Path.build_filename (Path.get_dirname (ref_p), base_name + ".xmp");
    }

    public string? find_existing_xmp_path () {
        string p_std = get_primary_xmp_path ();
        if (p_std != "" && FileUtils.test (p_std, FileTest.EXISTS)) return p_std;
        if (raw_path != null && FileUtils.test (raw_path + ".xmp", FileTest.EXISTS)) return raw_path + ".xmp";
        if (jpeg_path != null && FileUtils.test (jpeg_path + ".xmp", FileTest.EXISTS)) return jpeg_path + ".xmp";
        return null;
    }

    private static void append_unique_str (GenericArray<string> dst, string[]? items) {
        if (items == null) return;
        foreach (var raw_s in items) {
            string v = raw_s.strip ();
            if (v == "") continue;
            bool found = false;
            for (int i = 0; i < dst.length; i++) if (dst[i] == v) { found = true; break; }
            if (!found) dst.add (v);
        }
    }

    private static string[] arr_to_strv (GenericArray<string> list) {
        string[] a = new string[list.length];
        for (int i = 0; i < list.length; i++) a[i] = list[i];
        return a;
    }

    public void save_rating_to_metadata () {
        int r = rating.clamp (0, 5);
        int win_percent = (r == 1) ? 1 : (r == 2) ? 25 : (r == 3) ? 50 : (r == 4) ? 75 : (r == 5) ? 99 : 0;

        /* AUDIT NOTE: Hybridni zapis GExiv2 + exiv2 CLI je pouzit zamerne — GExiv2.save_file()
           na existujicich .xmp souborech muze prepisovat cizi jmenne prostory (Darktable/Lightroom),
           zatimco exiv2 CLI nedestruktivne aktualizuje i doplnuje tagy ve stavajicim XML. */
        string? existing_xmp = find_existing_xmp_path ();
        string xmp_target = existing_xmp ?? get_primary_xmp_path ();
        string?[] sources = { existing_xmp, raw_path, jpeg_path };

        string[] single_tags = {
            "Exif.Image.Make", "Exif.Image.Model", "Exif.Photo.BodySerialNumber",
            "Exif.Photo.LensMake", "Exif.Photo.LensModel",
            "Exif.Photo.ExposureTime", "Exif.Photo.FNumber",
            "Exif.Photo.ISOSpeedRatings", "Exif.Photo.PhotographicSensitivity",
            "Exif.Photo.FocalLength", "Exif.Photo.FocalLengthIn35mmFilm",
            "Exif.Photo.ExposureBiasValue", "Exif.Photo.DateTimeOriginal",
            "Xmp.dc.title", "Xmp.dc.description"
        };

        var merged_single = new HashTable<string, string> (str_hash, str_equal);
        var merged_dc = new GenericArray<string> ();
        var merged_lr = new GenericArray<string> ();
        var merged_iptc = new GenericArray<string> ();
        bool has_gps = false;
        double gps_lon = 0.0, gps_lat = 0.0, gps_alt = 0.0;

        foreach (var src in sources) {
            if (src == null || !FileUtils.test (src, FileTest.EXISTS)) continue;
            try {
                var sm = new GExiv2.Metadata ();
                sm.open_path (src);
                foreach (var t in single_tags) {
                    if (!merged_single.contains (t) && sm.has_tag (t)) {
                        string? val = sm.get_tag_string (t);
                        if (val != null && val.strip () != "") merged_single.insert (t, val.strip ());
                    }
                }
                if (sm.has_tag ("Xmp.dc.subject")) append_unique_str (merged_dc, sm.get_tag_multiple ("Xmp.dc.subject"));
                if (sm.has_tag ("Xmp.lr.hierarchicalSubject")) append_unique_str (merged_lr, sm.get_tag_multiple ("Xmp.lr.hierarchicalSubject"));
                if (sm.has_tag ("Iptc.Application2.Keywords")) append_unique_str (merged_iptc, sm.get_tag_multiple ("Iptc.Application2.Keywords"));
                if (!has_gps) {
                    double lo, la, al;
                    if (sm.get_gps_info (out lo, out la, out al) && (lo.abs () > 1e-7 || la.abs () > 1e-7)) {
                        gps_lon = lo; gps_lat = la; gps_alt = al; has_gps = true;
                    }
                }
            } catch (Error e) {}
        }

        if (xmp_target != "") {
            bool xmp_existed = FileUtils.test (xmp_target, FileTest.EXISTS);
            if (!xmp_existed) {
                try {
                    string empty_xmp = "<?xpacket begin=\"ï»¿\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?>\n<x:xmpmeta xmlns:x=\"adobe:ns:meta/\">\n <rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\">\n  <rdf:Description rdf:about=\"\" xmlns:xmp=\"http://ns.adobe.com/xap/1.0/\">\n   <xmp:Rating>" + r.to_string () + "</xmp:Rating>\n  </rdf:Description>\n </rdf:RDF>\n</x:xmpmeta>\n<?xpacket end=\"w\"?>\n";
                    FileUtils.set_contents (xmp_target, empty_xmp);
                    PhotoStudioMeta.populate_xmp_from_sources (xmp_target, raw_path, jpeg_path, r);
                } catch (Error e) {}
            }

            if (FileUtils.test (xmp_target, FileTest.EXISTS)) {
                try {
                    var xm = new GExiv2.Metadata ();
                    xm.open_path (xmp_target);
                    xm.set_tag_string ("Xmp.xmp.Rating", r.to_string ());
                    merged_single.foreach ((k, v) => {
                        if (!xm.has_tag (k)) {
                            try { xm.set_tag_string (k, v); } catch (Error e) {}
                        }
                    });
                    if (merged_dc.length > 0) xm.set_tag_multiple ("Xmp.dc.subject", arr_to_strv (merged_dc));
                    if (merged_lr.length > 0) xm.set_tag_multiple ("Xmp.lr.hierarchicalSubject", arr_to_strv (merged_lr));
                    if (has_gps) {
                        double elo, ela, eal;
                        if (!xm.get_gps_info (out elo, out ela, out eal) || (elo.abs () <= 1e-7 && ela.abs () <= 1e-7)) {
                            xm.set_gps_info (gps_lon, gps_lat, gps_alt);
                        }
                    }
                    if (!xmp_existed) xm.save_file (xmp_target);
                } catch (Error e) {}

                var cmd_args = new GenericArray<string> ();
                cmd_args.add ("exiv2");
                cmd_args.add ("-M");
                cmd_args.add ("set Xmp.xmp.Rating " + r.to_string ());
                merged_single.foreach ((k, v) => {
                    if (k.has_prefix ("Exif.") || k == "Xmp.dc.title" || k == "Xmp.dc.description") {
                        string clean_v = v.replace ("\"", "'").replace ("\n", " ");
                        cmd_args.add ("-M");
                        cmd_args.add (@"set $k $clean_v");
                    }
                });
                for (int i = 0; i < merged_dc.length; i++) {
                    cmd_args.add ("-M");
                    cmd_args.add ("set Xmp.dc.subject " + merged_dc[i].replace ("\"", "'"));
                }
                for (int i = 0; i < merged_lr.length; i++) {
                    cmd_args.add ("-M");
                    cmd_args.add ("set Xmp.lr.hierarchicalSubject " + merged_lr[i].replace ("\"", "'"));
                }
                cmd_args.add (xmp_target);
                try {
                    string[] argv = arr_to_strv (cmd_args);
                    Process.spawn_sync (null, argv, null, SpawnFlags.SEARCH_PATH | SpawnFlags.STDOUT_TO_DEV_NULL | SpawnFlags.STDERR_TO_DEV_NULL, null, null, null);
                } catch (Error e) {}

                if (xmp_existed && has_gps) {
                    try {
                        var xm2 = new GExiv2.Metadata ();
                        xm2.open_path (xmp_target);
                        double elo, ela, eal;
                        if (!xm2.get_gps_info (out elo, out ela, out eal) || (elo.abs () <= 1e-7 && ela.abs () <= 1e-7)) {
                            xm2.set_gps_info (gps_lon, gps_lat, gps_alt);
                            xm2.save_file (xmp_target);
                        }
                    } catch (Error e) {}
                }
            }
        }

        if (jpeg_path != null && FileUtils.test (jpeg_path, FileTest.EXISTS)) {
            try {
                var meta = new GExiv2.Metadata ();
                meta.open_path (jpeg_path);
                meta.set_tag_string ("Xmp.xmp.Rating", r.to_string ());
                meta.set_tag_string ("Exif.Image.Rating", r.to_string ());
                meta.set_tag_string ("Exif.Image.RatingPercent", win_percent.to_string ());
                if (merged_dc.length > 0) meta.set_tag_multiple ("Xmp.dc.subject", arr_to_strv (merged_dc));
                if (merged_lr.length > 0) meta.set_tag_multiple ("Xmp.lr.hierarchicalSubject", arr_to_strv (merged_lr));
                if (merged_iptc.length > 0) meta.set_tag_multiple ("Iptc.Application2.Keywords", arr_to_strv (merged_iptc));
                if (has_gps) {
                    double jlo, jla, jal;
                    if (!meta.get_gps_info (out jlo, out jla, out jal) || (jlo.abs () <= 1e-7 && jla.abs () <= 1e-7)) {
                        meta.set_gps_info (gps_lon, gps_lat, gps_alt);
                    }
                }
                meta.save_file (jpeg_path);
            } catch (Error e) {
                warning ("Failed to write metadata to %s: %s", jpeg_path, e.message);
            }
        }
    }

    public bool delete_all_files () {
        bool ok = true;
        var targets = new GenericArray<string> ();
        if (jpeg_path != null) targets.add (jpeg_path);
        if (raw_path != null) targets.add (raw_path);

        string? ref_p = raw_path ?? jpeg_path;
        if (ref_p != null) {
            string dir = Path.get_dirname (ref_p);
            string[] base_exts = { ".xmp", ".XMP", ".photolab.json", ".json", ".dop", ".pp3" };
            foreach (var ext in base_exts) targets.add (Path.build_filename (dir, base_name + ext));
        }
        if (raw_path != null) {
            string[] raw_exts = { ".xmp", ".XMP", ".photolab.json", ".json", ".dop", ".pp3" };
            foreach (var ext in raw_exts) targets.add (raw_path + ext);
        }
        if (jpeg_path != null) {
            string[] jpg_exts = { ".xmp", ".XMP", ".photolab.json", ".json" };
            foreach (var ext in jpg_exts) targets.add (jpeg_path + ext);
        }

        var seen = new HashTable<string, bool> (str_hash, str_equal);
        for (int i = 0; i < targets.length; i++) {
            string p = targets[i];
            if (seen.contains (p)) continue;
            seen.insert (p, true);
            if (FileUtils.test (p, FileTest.EXISTS)) {
                try {
                    File.new_for_path (p).trash (null);
                } catch (Error e) {
                    warning ("Failed to move %s to trash: %s", p, e.message);
                    ok = false;
                }
            }
        }
        return ok;
    }
}

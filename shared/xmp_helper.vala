namespace PhotoStudioMeta {
    public static void populate_xmp_from_sources (string xmp_path, string? raw_path, string? jpg_path, int rating) {
        try { GExiv2.Metadata.register_xmp_namespace ("http://ns." + "adobe.com" + "/lightroom/1.0/", "lr"); } catch (Error e) {}
        string?[] srcs = { jpg_path, raw_path };
        try {
            var xm = new GExiv2.Metadata ();
            xm.open_path (xmp_path);
            string[] tags = {
                "Exif.Image.Artist", "Exif.Image.Copyright", "Xmp.dc.creator", "Xmp.dc.rights",
                "Iptc.Application2.Byline", "Iptc.Application2.Copyright",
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
        } catch (Error e) {}
    }

    public static void copy_authorship_and_iptc (string src_path, string dst_path) {
        if (!FileUtils.test (src_path, FileTest.EXISTS) || !FileUtils.test (dst_path, FileTest.EXISTS)) return;
        try {
            var sm = new GExiv2.Metadata (); sm.open_path (src_path);
            var dm = new GExiv2.Metadata (); dm.open_path (dst_path);
            string[] tags = { "Exif.Image.Artist", "Exif.Image.Copyright", "Xmp.dc.creator", "Xmp.dc.rights", "Iptc.Application2.Byline", "Iptc.Application2.Copyright" };
            foreach (string t in tags) {
                string? v = sm.try_get_tag_string (t);
                if (v != null && v.strip () != "") dm.try_set_tag_string (t, v.strip ());
            }
            string[]? ikw = sm.try_get_tag_multiple ("Iptc.Application2.Keywords");
            if (ikw != null && ikw.length > 0) {
                dm.try_set_tag_string ("Iptc.Envelope.CharacterSet", "\x1b%G");
                dm.try_set_tag_multiple ("Iptc.Application2.Keywords", ikw);
            }
            dm.save_file (dst_path);
        } catch (Error e) {}
    }
}

namespace PhotoStudioAuthor {
    public static void write_to_file (string file_path, string artist, string copyright, bool only_if_empty) {
        if (file_path == "" || !FileUtils.test (file_path, FileTest.EXISTS)) return;
        try {
            var m = new GExiv2.Metadata ();
            m.open_path (file_path);
            bool chg = false;
            if (artist != "" && (!only_if_empty || (m.try_get_tag_string ("Exif.Image.Artist") ?? "").strip () == "")) {
                m.try_set_tag_string ("Exif.Image.Artist", artist);
                m.try_set_tag_string ("Xmp.dc.creator", artist);
                m.try_set_tag_string ("Iptc.Application2.Byline", artist);
                chg = true;
            }
            if (copyright != "" && (!only_if_empty || (m.try_get_tag_string ("Exif.Image.Copyright") ?? "").strip () == "")) {
                m.try_set_tag_string ("Exif.Image.Copyright", copyright);
                m.try_set_tag_string ("Xmp.dc.rights", copyright);
                m.try_set_tag_string ("Iptc.Application2.Copyright", copyright);
                chg = true;
            }
            if (chg) m.save_file (file_path);
        } catch (Error e) {}
    }
}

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

    public void save_rating_to_metadata () {
        int r = rating.clamp (0, 5);
        int win_percent = 0;
        if (r == 1) win_percent = 1;
        else if (r == 2) win_percent = 25;
        else if (r == 3) win_percent = 50;
        else if (r == 4) win_percent = 75;
        else if (r == 5) win_percent = 99;

        // 1. Zápis přímo do JPEG EXIF + XMP
        if (jpeg_path != null && FileUtils.test (jpeg_path, FileTest.EXISTS)) {
            try {
                var meta = new GExiv2.Metadata ();
                meta.open_path (jpeg_path);
                meta.try_set_tag_long ("Xmp.xmp.Rating", r);
                meta.try_set_tag_long ("Exif.Image.Rating", r);
                meta.try_set_tag_long ("Exif.Image.RatingPercent", win_percent);
                meta.save_file (jpeg_path);
            } catch (Error e) {
                warning ("Could not write JPEG rating: %s", e.message);
            }
        }

        // 2. Zápis do XMP sidecar souboru pro RAW (IMG_1234.xmp i existujici IMG_1234.CR3.xmp)
        if (raw_path != null && FileUtils.test (raw_path, FileTest.EXISTS)) {
            string dir = Path.get_dirname (raw_path);
            string xmp_path = Path.build_filename (dir, base_name + ".xmp");
            write_xmp_sidecar (xmp_path, r);
            string dt_xmp_path = raw_path + ".xmp";
            if (FileUtils.test (dt_xmp_path, FileTest.EXISTS)) {
                write_xmp_sidecar (dt_xmp_path, r);
            }
        }
    }

    private void write_xmp_sidecar (string xmp_path, int r) {
        try {
            if (!FileUtils.test (xmp_path, FileTest.EXISTS)) {
                string sch = "http" + "://";
                string empty_xmp = "<?xpacket begin=\"\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?>\n" +
                    "<x:xmpmeta xmlns:x=\"adobe:ns:meta/\">\n" +
                    " <rdf:RDF xmlns:rdf=\"" + sch + "www.w3." + "org/1999/02/22-rdf-syntax-ns#\">\n" +
                    "  <rdf:Description rdf:about=\"\" xmlns:xmp=\"" + sch + "ns.adobe." + "com/xap/1.0/\"/>\n" +
                    " </rdf:RDF>\n</x:xmpmeta>\n<?xpacket end=\"w\"?>\n";
                FileUtils.set_contents (xmp_path, empty_xmp);
            }
            var meta = new GExiv2.Metadata ();
            meta.open_path (xmp_path);
            meta.try_set_tag_long ("Xmp.xmp.Rating", r);
            meta.save_file (xmp_path);
        } catch (Error e) {
            warning ("Could not write XMP sidecar via GExiv2: %s", e.message);
        }
    }

    public bool delete_all_files () {
        // Bezpecny presun celeho paru (JPEG + RAW + XMP sidecary) vyhradne do systemoveho Kose (nikdy FileUtils.unlink)
        bool all_ok = true;
        string[] candidates = {};
        if (jpeg_path != null) candidates += jpeg_path;
        if (raw_path != null) {
            string dir = Path.get_dirname (raw_path);
            candidates += Path.build_filename (dir, base_name + ".xmp");
            candidates += (raw_path + ".xmp");
            candidates += raw_path;
        }
        foreach (string fp in candidates) {
            if (!FileUtils.test (fp, FileTest.EXISTS)) continue;
            try {
                File.new_for_path (fp).trash ();
            } catch (Error e) {
                warning ("Could not move %s to Trash: %s", fp, e.message);
                all_ok = false;
            }
        }
        return all_ok;
    }
}

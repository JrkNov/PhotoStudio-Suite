using Gtk;

namespace PhotoDenoise {

    public class DenoiseItem : Object {
        public string path { get; set; }
        public string filename { get; set; }
        public string camera_model { get; set; default = "Neznámý fotoaparát"; }
        public int iso { get; set; default = 100; }
        public int rating { get; set; default = 0; }
        public bool selected_for_export { get; set; default = false; }
        public bool has_calibration_profile { get; set; default = false; }
        public bool has_onnx_profile { get; set; default = false; }
        public bool is_exported { get; set; default = false; }
        public double denoise_strength { get; set; default = 0.55; }
        public double detail_preservation { get; set; default = 0.65; } // 1.0 = 100%
        public Gdk.Texture? cached_thumbnail { get; set; default = null; }

        public DenoiseItem (string path) {
            this.path = path;
            this.filename = Path.get_basename (path);
            load_metadata ();
        }

        private void load_metadata () {
            uint8[] cam_buf = new uint8[128];
            int iso_val = 100;
            if (PDEngine.read_raw_info (path, cam_buf, out iso_val) == 0) {
                string cam = ((string) cam_buf).strip ();
                if (cam.length > 0) this.camera_model = cam;
                if (iso_val > 0) this.iso = iso_val;
            }

            int dot = path.last_index_of_char ('.');
            string stem = (dot > 0) ? path.substring (0, dot) : path;
            string[] cands = { stem + ".xmp", stem + ".XMP", path + ".xmp", stem + ".jpg", stem + ".JPG", stem + ".jpeg", stem + ".JPEG", path };
            foreach (string c in cands) {
                if (!FileUtils.test (c, FileTest.EXISTS)) continue;
                try {
                    var meta = new GExiv2.Metadata ();
                    meta.open_path (c);
                    string? rs = meta.has_tag ("Xmp.xmp.Rating") ? meta.get_tag_string ("Xmp.xmp.Rating") : (meta.has_tag ("Exif.Image.Rating") ? meta.get_tag_string ("Exif.Image.Rating") : null);
                    if (rs != null && rs.strip () != "") {
                        this.rating = int.parse (rs.strip ()).clamp (-1, 5);
                        break;
                    }
                } catch (Error e) {}
            }
        }

        public void save_rating_to_metadata (int new_rating) {
            rating = new_rating.clamp (-1, 5);
            int r_xmp = (rating < 0) ? -1 : rating;
            int pct = (rating == 1) ? 1 : (rating == 2) ? 25 : (rating == 3) ? 50 : (rating == 4) ? 75 : (rating == 5) ? 99 : 0;

            /* AUDIT NOTE: Hybridni zapis exiv2 CLI + GExiv2 je pouzit zamerne — exiv2 CLI nedestruktivne
               aktualizuje Xmp.xmp.Rating ve vsech existujicich .xmp sidecarech (standardni i Darktable .CR3.xmp)
               bez prepsani cizich jmennych prostoru. */
            string dir = Path.get_dirname (path);
            int dot = filename.last_index_of_char ('.');
            string base_name = (dot > 0) ? filename.substring (0, dot) : filename;
            string std_xmp = Path.build_filename (dir, base_name + ".xmp");
            var xmp_targets = new GenericArray<string> ();
            string[] cands = { std_xmp, Path.build_filename (dir, base_name + ".XMP"), path + ".xmp" };
            foreach (var xp in cands) if (FileUtils.test (xp, FileTest.EXISTS)) xmp_targets.add (xp);

            string? pair_jpg = null;
            string[] jexts = { ".jpg", ".JPG", ".jpeg", ".JPEG" };
            foreach (var ext in jexts) {
                string jp = Path.build_filename (dir, base_name + ext);
                if (FileUtils.test (jp, FileTest.EXISTS)) {
                    pair_jpg = jp;
                    if (FileUtils.test (jp + ".xmp", FileTest.EXISTS)) xmp_targets.add (jp + ".xmp");
                    break;
                }
            }
            if (xmp_targets.length == 0) {
                try {
                    string empty_xmp = "<?xpacket begin=\"\xef\xbb\xbf\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?>\n<x:xmpmeta xmlns:x=\"adobe:ns:meta/\">\n <rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\">\n  <rdf:Description rdf:about=\"\" xmlns:xmp=\"http://ns.adobe.com/xap/1.0/\">\n   <xmp:Rating>" + r_xmp.to_string () + "</xmp:Rating>\n  </rdf:Description>\n </rdf:RDF>\n</x:xmpmeta>\n<?xpacket end=\"w\"?>\n";
                    FileUtils.set_contents (std_xmp, empty_xmp);
                    PhotoStudioMeta.populate_xmp_from_sources (std_xmp, path, pair_jpg, r_xmp);
                    xmp_targets.add (std_xmp);
                } catch (Error e) {}
            }

            for (int i = 0; i < xmp_targets.length; i++) {
                int ex_st = -1;
                try {
                    string[] argv = { "exiv2", "-M", "set Xmp.xmp.Rating " + r_xmp.to_string (), xmp_targets[i] };
                    Process.spawn_sync (null, argv, null, SpawnFlags.SEARCH_PATH | SpawnFlags.STDOUT_TO_DEV_NULL | SpawnFlags.STDERR_TO_DEV_NULL, null, null, null, out ex_st);
                } catch (Error e) { ex_st = -1; }
                if (ex_st != 0) {
                    try {
                        var xm = new GExiv2.Metadata ();
                        xm.open_path (xmp_targets[i]);
                        xm.set_tag_string ("Xmp.xmp.Rating", r_xmp.to_string ());
                        xm.save_file (xmp_targets[i]);
                    } catch (Error e) {}
                }
            }

            if (pair_jpg != null) {
                try {
                    var jm = new GExiv2.Metadata ();
                    jm.open_path (pair_jpg);
                    jm.set_tag_string ("Xmp.xmp.Rating", r_xmp.to_string ());
                    jm.set_tag_string ("Exif.Image.Rating", (r_xmp < 0 ? 0 : r_xmp).to_string ());
                    jm.set_tag_string ("Exif.Image.RatingPercent", pct.to_string ());
                    jm.save_file (pair_jpg);
                } catch (Error e) {}
            }
        }

        public static string sanitize_camera_name (string model) {
            var sb = new StringBuilder ();
            for (int i = 0; i < model.length; i++) {
                char c = model[i];
                if (c.isalnum () || c == '-' || c == '_') {
                    sb.append_c (c);
                } else if (c == ' ') {
                    sb.append_c ('_');
                }
            }
            return sb.str;
        }
    }

    // Znovupoužitý widget hvězdiček + Rejected (R) ve stylu PhotoLab
    public class RatingWidget : Gtk.Box {
        private Gtk.Button btn_reject;
        private Gtk.Button[] stars = new Gtk.Button[5];
        private int _rating = 0;
        public signal void rating_changed (int new_rating);

        public int rating {
            get { return _rating; }
            set {
                _rating = value.clamp (-1, 5);
                update_stars ();
            }
        }

        public RatingWidget (int initial_rating = 0) {
            Object (orientation: Gtk.Orientation.HORIZONTAL, spacing: 1);
            this._rating = initial_rating.clamp (-1, 5);

            btn_reject = new Gtk.Button ();
            btn_reject.add_css_class ("flat");
            btn_reject.add_css_class ("star-btn");
            btn_reject.set_icon_name ("window-close-symbolic");
            btn_reject.tooltip_text = "Reject (R)";
            btn_reject.set_can_focus (false);
            btn_reject.clicked.connect (() => {
                this.rating = (_rating == -1) ? 0 : -1;
                rating_changed (_rating);
            });
            append (btn_reject);

            for (int i = 0; i < 5; i++) {
                int star_val = i + 1;
                var btn = new Gtk.Button ();
                btn.add_css_class ("flat");
                btn.add_css_class ("star-btn");
                btn.set_can_focus (false);
                btn.clicked.connect (() => {
                    this.rating = (_rating == star_val) ? 0 : star_val;
                    rating_changed (_rating);
                });
                stars[i] = btn;
                append (btn);
            }
            update_stars ();
        }

        private void update_stars () {
            if (_rating == -1) {
                btn_reject.add_css_class ("reject-active");
            } else {
                btn_reject.remove_css_class ("reject-active");
            }

            for (int i = 0; i < 5; i++) {
                stars[i].remove_css_class ("star-active");
                if (i < _rating) {
                    stars[i].set_icon_name ("starred-symbolic");
                    stars[i].add_css_class ("star-active");
                } else {
                    stars[i].set_icon_name ("non-starred-symbolic");
                }
            }
        }
    }
}

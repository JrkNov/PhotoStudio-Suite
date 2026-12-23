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
            string[] cands = { path + ".xmp", stem + ".xmp", stem + ".XMP", path };
            foreach (string c in cands) {
                if (!FileUtils.test (c, FileTest.EXISTS)) continue;
                try {
                    var meta = new GExiv2.Metadata ();
                    meta.open_path (c);
                    if (meta.has_tag ("Xmp.xmp.Rating")) {
                        this.rating = int.parse (meta.get_tag_string ("Xmp.xmp.Rating")).clamp (-1, 5);
                        break;
                    } else if (meta.has_tag ("Exif.Image.Rating")) {
                        this.rating = int.parse (meta.get_tag_string ("Exif.Image.Rating")).clamp (-1, 5);
                        break;
                    }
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

using GLib;

[CCode (cheader_filename = "photolab_engine.h")]
namespace PhotoLabEngine {
    [CCode (cname = "pl_onnx_get_progress", cheader_filename = "pl_onnx.h")]
    public static extern float get_ai_progress ();
    [CCode (cname = "pl_onnx_set_progress", cheader_filename = "pl_onnx.h")]
    public static extern void set_ai_progress (float p);
    [CCode (cname = "pl_engine_backend_info")]
    public extern static unowned string backend_info ();
    [CCode (cname = "pl_engine_set_gpu_enabled")]
    public extern static void set_gpu_enabled (bool enabled);
    [CCode (cname = "pl_set_cache_max_mpix")]
    public extern static void set_cache_max_mpix (int mpix);
    [CCode (cname = "pl_cl_is_available")]
    public extern static bool is_gpu_available ();
    [CCode (cname = "pl_cl_device_name")]
    public extern static unowned string get_gpu_name ();
        [CCode (cname = "PlModuleMask", has_type_id = false)]
    public struct ModuleMask {
        public int type;
        [CCode (cname = "inverted")] public int _inverted;
        public float opacity;
        public float mask_blur;
        [CCode (cname = "show_mask")] public int _show_mask;
        public float grad_x1; public float grad_y1; public float grad_x2; public float grad_y2;
        public float rad_cx; public float rad_cy; public float rad_rx; public float rad_ry; public float rad_feather; public float rad_angle;
        public int brush_count; public float brush_hardness;
        [CCode (array_length = false)] public float brush_x[128];
        [CCode (array_length = false)] public float brush_y[128];
        [CCode (array_length = false)] public float brush_r[128];
        public int path_count; public float path_feather;
        [CCode (array_length = false)] public float path_x[32];
        [CCode (array_length = false)] public float path_y[32];
        [CCode (cname = "param_enabled")] public int _param_enabled;
        public int combine_mode;
        public float luma_min; public float luma_max; public float luma_feather;
        [CCode (cname = "hz_enabled")] public int _hz_enabled;
        public float hz_center; public float hz_width; public float hz_feather;

        public bool inverted { get { return _inverted != 0; } set { _inverted = value ? 1 : 0; } }
        public bool show_mask { get { return _show_mask != 0; } set { _show_mask = value ? 1 : 0; } }
        public bool param_enabled { get { return _param_enabled != 0; } set { _param_enabled = value ? 1 : 0; } }
        public bool hz_enabled { get { return _hz_enabled != 0; } set { _hz_enabled = value ? 1 : 0; } }

        [CCode (cname = "pl_mask_add_brush_pt")] public extern void add_brush_pt (float nx, float ny, float r);
        [CCode (cname = "pl_mask_clear_brush")] public extern void clear_brush ();
        [CCode (cname = "pl_mask_add_path_pt")] public extern void add_path_pt (float nx, float ny);
        [CCode (cname = "pl_mask_clear_path")] public extern void clear_path ();
    }

    [CCode (cname = "PlExtraLayer", cheader_filename = "photolab_engine.h", has_type_id = false)]
    public struct ExtraLayer {
        public bool enabled;
        public int kind;
        public float p1;
        public float p2;
        public float p3;
        public float p4;
        public ModuleMask mask;
    }

    [CCode (cname = "PlParams", cheader_filename = "photolab_engine.h", has_type_id = false)]
    public struct Params {
        public int ai_denoise_mode;
        public float ai_denoise_strength;
        public float ai_denoise_detail;
        public bool wb_enabled;
        public float wb_temp;
        public float wb_tint;

        public bool denoise_enabled;
        public float denoise_luma;
        public float denoise_chroma;
        public float denoise_blotches;
        public float denoise_diffuse;
        public ModuleMask denoise_mask;

        public bool cb_enabled;
        public float cb_vibrance;
        public float cb_saturation;
        public float cb_shadows_warm;
        public float cb_highlights_warm;
        public ModuleMask cb_mask;

        public bool lens_enabled;
        public bool lens_distortion;
        public bool lens_vignetting;
        public bool lens_tca;

        public bool exp_enabled;
        public float exp_ev;
        public float exp_black;
        public float exp_highlights;
        public float exp_shadows;
        public ModuleMask exp_mask;

        public bool agx_enabled;
        public float agx_contrast;
        public float agx_white_ev;
        public float agx_black_ev;
        public float agx_punch;
        public float agx_shoulder;
        float agx_vignette;
        public ModuleMask agx_mask;

        public bool lc_enabled;
        public float lc_amount;
        public float lc_radius;
        public ModuleMask lc_mask;

        public bool sharp_enabled;
        public float sharp_amount;
        public float sharp_radius;
        public float sharp_threshold;
        public ModuleMask sharp_mask;

        public bool geom_enabled;
        public float rotate_deg;
        public float persp_v;
        public float persp_h;

        public int extra_count;
        [CCode (array_length = false)]
        public ExtraLayer extra_layers[8];

        public bool crop_enabled;
        public float crop_x;
        public float crop_y;
        public float crop_w;
        public float crop_h;

        [CCode (cname = "pl_params_init_defaults")]
        public extern static void init_defaults_ref (ref Params p);
        [CCode (cname = "pl_params_add_layer")]
        public extern void add_layer (int kind);
        [CCode (cname = "pl_params_remove_layer")]
        public extern void remove_layer (int idx);
        [CCode (cname = "pl_params_clear_layers")]
        public extern void clear_layers ();
        [CCode (cname = "pl_params_set_layer")]
        public extern void set_layer (int idx, ref ExtraLayer layer);
        [CCode (cname = "pl_compute_auto_agx")]
        public extern static void compute_auto_agx (ImageBuffer img, ref Params p);
        [CCode (cname = "pl_compute_wb_from_point")]
        public extern static void compute_wb_from_point (ImageBuffer img, float nx, float ny, ref Params p);
    }

    [CCode (cname = "pl_release_gpu_cache")]
    public extern static void release_gpu_cache ();
    [CCode (cname = "pl_trim_heap")]
    public extern static void trim_heap ();
    [CCode (cname = "pl_init_memory_tuning")]
    public extern static void init_memory_tuning ();

    [Compact]
    [CCode (cname = "PlImageBuffer", cheader_filename = "photolab_engine.h")]
    public class ImageBuffer {
        [CCode (cname = "pl_adopt_orig_buffer")] public extern void adopt_orig_from (ImageBuffer src);
    [CCode (cname = "pl_free_image")] extern void destroy_native ();
        ~ImageBuffer () { destroy_native (); }
        [CCode (cname = "pl_preview_mask_overlay")] public extern void preview_mask_overlay (ref ModuleMask m, ref Params params, [CCode (array_length = false)] uint8[] bgra, int w, int h);
        [CCode (cname = "pl_load_image")]
        public extern static ImageBuffer? load (string path, int max_long_edge);
        [CCode (cname = "pl_load_image_oriented")]
        public extern static ImageBuffer? load_oriented (string path, int max_long_edge, int exif_orientation);
        [CCode (cname = "pl_load_image_with_params")]
        public extern static ImageBuffer? load_with_params (string path, int max_long_edge, int exif_orientation, ref Params params, bool is_export);
        [CCode (cname = "pl_get_image_ai_profile_info")]
        public extern void get_ai_profile_info (char[] out_buf);
        [CCode (cname = "pl_bake_geometry")]
        public extern ImageBuffer? bake_geometry (ref Params params);
        [CCode (cname = "pl_downsample_buffer")]
        public extern ImageBuffer? downsample (int max_long_edge);
        [CCode (cname = "pl_get_image_lens_info")]
        public extern void get_lens_info (char[] out_buf);

        [CCode (cname = "pl_image_width")]
        public extern int get_width ();

        [CCode (cname = "pl_image_height")]
        public extern int get_height ();

        [CCode (cname = "pl_process_roi_to_bgra")]
        public extern bool process_roi_to_bgra (ref Params params, int rx, int ry, int rw, int rh, [CCode (array_length = false)] uint8[] out_bgra, out int out_w, out int out_h);
        [CCode (cname = "pl_process_to_bgra")]
        public extern bool process_to_bgra (ref Params params, [CCode (array_length = false)] uint8[] out_bgra, out int out_w, out int out_h);
    }

    [CCode (cname = "pl_engine_backend_info")]
    public extern unowned string get_backend_info ();

    [CCode (cname = "pl_export_image_ex")]
    public extern static bool export_image_ex (string src_path, string dst_path, ref Params params, int format, int quality, int max_w, int max_h, bool allow_upscale, bool lanczos, int exif_orientation);
    [CCode (cname = "pl_export_jpeg")]
    public extern bool export_jpeg (string src_path, string dst_jpeg_path, ref Params params, int jpeg_quality);
}

public class LabItem : Object {
    public string file_path { get; set; }
    public string file_name { get; set; }
    public string base_name { get; set; }
    public bool is_raw { get; set; }
    public bool is_edited { get; set; default = false; }
    public bool auto_agx_pending { get; set; default = false; }
    public string exif_tooltip { get; set; default = ""; }
    public int rating { get; set; default = 0; }
    public uint crop_ratio_idx { get; set; default = 0; }
    public bool crop_flipped { get; set; default = false; }
    public int orig_orientation_state = 0; /* 0=neznamo, 1=sirka, 2=vyska */
    public bool detect_is_portrait () {
        if (orig_orientation_state != 0) return (orig_orientation_state == 2);
        try {
            var meta = new GExiv2.Metadata ();
            meta.open_path (this.file_path);
            int pw = meta.get_pixel_width ();
            int ph = meta.get_pixel_height ();
            var ori = meta.get_orientation ();
            bool rot90 = (ori == GExiv2.Orientation.ROT_90 || ori == GExiv2.Orientation.ROT_270 ||
                          ori == GExiv2.Orientation.ROT_90_HFLIP || ori == GExiv2.Orientation.ROT_90_VFLIP);
            if (pw > 0 && ph > 0) {
                bool port = rot90 ? (pw > ph) : (ph > pw);
                orig_orientation_state = port ? 2 : 1;
                return port;
            }
        } catch (Error e) {}
        var b = PhotoLabEngine.ImageBuffer.load_oriented (this.file_path, 160, 0);
        if (b != null) {
            bool port = (b.get_height () > b.get_width ());
            orig_orientation_state = port ? 2 : 1;
            return port;
        }
        return false;
    }

    private static int read_exif_orient_static (string path) {
        if (!FileUtils.test (path, FileTest.EXISTS)) return 0;
        try {
            var m = new GExiv2.Metadata ();
            m.open_path (path);
            int o = (int) m.get_orientation ();
            if (o >= 1 && o <= 8) return o;
            if (m.has_tag ("Exif.Image.Orientation")) {
                int to = (int) m.get_tag_long ("Exif.Image.Orientation");
                if (to >= 1 && to <= 8) return to;
            }
        } catch (Error e) {}
        return 0;
    }

    public int resolve_effective_orientation () {
        string low = this.file_path.down ();
        if (low.has_suffix (".jpg") || low.has_suffix (".jpeg") || low.has_suffix (".png") || low.has_suffix (".webp")) {
            return 1;
        }
        int file_o = read_exif_orient_static (this.file_path);
        int dot = this.file_path.last_index_of_char ('.');
        string base_p = (dot > 0) ? this.file_path.substring (0, dot) : this.file_path;
        string[] xmps = { this.file_path + ".xmp", base_p + ".xmp" };
        foreach (var xp in xmps) {
            int xo = read_exif_orient_static (xp);
            if (xo >= 1 && xo <= 8) return (xo == file_o) ? 1 : xo;
        }
        return 1;
    }

    public Gdk.Texture? thumb_texture = null;
    public Gtk.Picture? card_pic = null;
    public RatingWidget? card_rating = null;
    public PhotoLabEngine.Params params;
    public PhotoLabEngine.ExtraLayer[] extra_layers = {};

    public void sync_layers_to_params () {
        params.clear_layers ();
        for (int i = 0; i < extra_layers.length && i < 8; i++) {
            params.set_layer (i, ref extra_layers[i]);
        }
    }

    public LabItem.from_preset_json (string preset_json_path) {
        this.file_path = preset_json_path;
        this.file_name = Path.get_basename (preset_json_path);
        PhotoLabEngine.Params.init_defaults_ref (ref this.params);
        this.crop_ratio_idx = 0;
        this.crop_flipped = false;
        load_sidecar_from_file (preset_json_path);
    }

    public bool save_preset_json (string preset_json_path, string pname, uint16 mod_mask) {
        sync_layers_to_params ();
        string tmp_sidecar = preset_json_path + ".tmp";
        save_sidecar_to_file (tmp_sidecar);
        try {
            string raw;
            FileUtils.get_contents (tmp_sidecar, out raw);
            FileUtils.unlink (tmp_sidecar);
            string esc_name = pname.replace ("\\", "\\\\").replace ("\"", "\\\"");
            string header = "{\n  \"preset_name\": \"" + esc_name + "\",\n  \"module_mask\": " + mod_mask.to_string () + ",";
            if (raw.has_prefix ("{")) raw = header + raw.substring (1);
            FileUtils.set_contents (preset_json_path, raw);
            return true;
        } catch (Error e) {
            return false;
        }
    }

    public LabItem (string path) {
        this.file_path = path;
        this.file_name = Path.get_basename (path);
        int dot = file_name.last_index_of_char ('.');
        this.base_name = (dot > 0) ? file_name.substring (0, dot) : file_name;
        string ext = (dot >= 0) ? file_name.substring (dot).down () : "";
        this.is_raw = (ext != ".jpg" && ext != ".jpeg" && ext != ".png");
        reset_to_defaults (null);
        load_sidecar ();
        read_rating ();
        build_exif_tooltip ();
    }

    public void build_exif_tooltip () {
        string[] lines = { file_name };
        try {
            var meta = new GExiv2.Metadata ();
            meta.open_path (file_path);
            int ew = meta.has_tag ("Exif.Photo.PixelXDimension") ? (int) meta.get_tag_long ("Exif.Photo.PixelXDimension") : 0;
            int eh = meta.has_tag ("Exif.Photo.PixelYDimension") ? (int) meta.get_tag_long ("Exif.Photo.PixelYDimension") : 0;
            if (ew <= 0 || eh <= 0) {
                ew = meta.has_tag ("Exif.Image.ImageWidth") ? (int) meta.get_tag_long ("Exif.Image.ImageWidth") : meta.get_pixel_width ();
                eh = meta.has_tag ("Exif.Image.ImageLength") ? (int) meta.get_tag_long ("Exif.Image.ImageLength") : meta.get_pixel_height ();
            }
            int eo = resolve_effective_orientation ();
            int fo = read_exif_orient_static (file_path);
            int eff = (eo > 1) ? eo : fo;
            bool rot90 = (eff == 5 || eff == 6 || eff == 7 || eff == 8);
            int rw = rot90 ? eh : ew;
            int rh = rot90 ? ew : eh;

            string[] parts = {};
            if (rw > 0 && rh > 0) parts += @"$rw × $rh px";
            double fl = meta.get_focal_length ();
            if (fl > 0.0) parts += "%.1f mm".printf (fl).replace (",", ".");
            uint nom = 0, den = 0;
            if (meta.get_exposure_time (out nom, out den) && nom > 0 && den > 0) {
                if (nom >= den) {
                    double sec = (double) nom / (double) den;
                    parts += (Math.fabs (sec - Math.round (sec)) < 0.05) ? @"$((int) Math.round (sec)) s" : "%.1f s".printf (sec).replace (",", ".");
                } else {
                    double inv = (double) den / (double) nom;
                    parts += (Math.fabs (inv - Math.round (inv)) < 0.05) ? @"1/$((int) Math.round (inv)) s" : @"$nom/$den s";
                }
            }
            double fn = meta.get_fnumber ();
            if (fn > 0.0) parts += (Math.fabs (fn - Math.round (fn)) < 0.05) ? @"F$((int) Math.round (fn))" : "F%.1f".printf (fn).replace (",", ".");
            int iso = meta.get_iso_speed ();
            if (iso > 0) parts += @"ISO $iso";
            if (parts.length > 0) lines += string.joinv (" · ", parts);

            string? cam = meta.try_get_tag_string ("Exif.Image.Model");
            string? lens = meta.try_get_tag_string ("Exif.Photo.LensModel");
            string[] gear = {};
            if (cam != null && cam.strip () != "") gear += cam.strip ();
            if (lens != null && lens.strip () != "") gear += lens.strip ();
            if (gear.length > 0) lines += string.joinv (" · ", gear);
        } catch (Error e) {}
        exif_tooltip = string.joinv ("
", lines);
    }

    public void reset_to_defaults (PhotoLabEngine.ImageBuffer? buf = null) {
        PhotoLabEngine.Params.init_defaults_ref (ref this.params);
        this.extra_layers = {};
        if (!this.is_raw) {
            this.params.exp_enabled = false;
            this.params.agx_enabled = false;
            this.params.ai_denoise_mode = 0;
            this.params.ai_denoise_strength = 0.55f;
            this.params.ai_denoise_detail = 0.65f;
            this.params.wb_enabled = false;
            this.params.cb_enabled = false;
            this.params.crop_enabled = false;
            this.params.geom_enabled = false;
            this.params.lc_enabled = false;
            this.params.denoise_enabled = false;
            this.params.sharp_enabled = false;
            this.params.lens_enabled = false;
        } else {
            this.params.ai_denoise_mode = 0;
            this.params.ai_denoise_strength = 0.55f;
            this.params.ai_denoise_detail = 0.65f;
            try {
                var m_iso = new GExiv2.Metadata ();
                m_iso.open_path (this.file_path);
                int iso_v = (int) m_iso.get_iso_speed ();
                if (iso_v > 0) {
                    float t_iso = ((float) Math.log2 ((double) int.max (100, iso_v) / 100.0) / 7.0f).clamp (0.0f, 1.0f);
                    this.params.ai_denoise_strength = (0.20f + t_iso * 0.62f).clamp (0.20f, 0.85f);
                }
            } catch (Error e) {}
            this.params.exp_ev = 0.0f;
            this.params.exp_shadows = 0.0f;
            try {
                var meta = new GExiv2.Metadata ();
                meta.open_path (this.file_path);
                int iso = (int) meta.get_iso_speed ();
                if (iso >= 400) {
                    float t = ((float) Math.log2 ((double) iso / 400.0) / 5.0f).clamp (0.0f, 1.0f);
                    this.params.denoise_enabled = true;
                    this.params.denoise_luma = (0.06f + t * 0.28f).clamp (0.06f, 0.35f);
                    this.params.denoise_chroma = (0.15f + t * 0.40f).clamp (0.15f, 0.55f);
                    this.params.denoise_blotches = (0.05f + t * 0.20f).clamp (0.05f, 0.25f);
                }
            } catch (Error e) {}
            this.params.exp_highlights = 0.0f;
            this.params.agx_punch = 0.22f;
            if (buf != null) {
                PhotoLabEngine.Params.compute_auto_agx (buf, ref this.params);
                this.auto_agx_pending = false;
            } else {
                this.auto_agx_pending = true;
            }
        }
    }

    public string get_cached_thumb_path () {
        string dir = Path.build_filename (Environment.get_user_cache_dir (), "photolab", "thumbs");
        DirUtils.create_with_parents (dir, 0755);
        string hash = Checksum.compute_for_string (ChecksumType.MD5, file_path);
        return Path.build_filename (dir, hash + ".jpg");
    }

    public string get_sidecar_path () {
        return file_path + ".photolab.json";
    }

    public string get_xmp_sidecar_path () {
        int dot = file_path.last_index_of_char ('.');
        string stem = (dot > 0) ? file_path.substring (0, dot) : file_path;
        return stem + ".xmp";
    }

    public void read_rating () {
        this.rating = 0;
        string dir = Path.get_dirname (file_path);
        string[] cands = is_raw
            ? new string[] {
                Path.build_filename (dir, base_name + ".xmp"),
                Path.build_filename (dir, base_name + ".XMP"),
                file_path + ".xmp",
                Path.build_filename (dir, base_name + ".jpg"),
                Path.build_filename (dir, base_name + ".JPG"),
                Path.build_filename (dir, base_name + ".jpeg"),
                Path.build_filename (dir, base_name + ".JPEG"),
                file_path
            }
            : new string[] {
                file_path,
                Path.build_filename (dir, base_name + ".xmp"),
                file_path + ".xmp"
            };
        foreach (string c in cands) {
            if (!FileUtils.test (c, FileTest.EXISTS)) continue;
            try {
                var meta = new GExiv2.Metadata ();
                meta.open_path (c);
                if (meta.has_tag ("Xmp.xmp.Rating")) {
                    string? rv = meta.try_get_tag_string ("Xmp.xmp.Rating");
                    if (rv != null && rv.strip () != "") {
                        this.rating = int.parse (rv.strip ()).clamp (-1, 5);
                        return;
                    }
                }
                if (meta.has_tag ("Exif.Image.Rating")) {
                    string? ev = meta.try_get_tag_string ("Exif.Image.Rating");
                    if (ev != null && ev.strip () != "") {
                        this.rating = int.parse (ev.strip ()).clamp (0, 5);
                        return;
                    }
                }
            } catch (Error e) {}
        }
    }

    public void write_rating (int new_rating) {
        rating = new_rating.clamp (-1, 5);
        int exif_r = (rating < 0) ? 0 : rating;
        int pct = (rating == 1) ? 1 : (rating == 2) ? 25 : (rating == 3) ? 50 : (rating == 4) ? 75 : (rating == 5) ? 99 : 0;
        string dir = Path.get_dirname (file_path);
        string[] xmp_cands = { Path.build_filename (dir, base_name + ".xmp"), Path.build_filename (dir, base_name + ".XMP"), file_path + ".xmp" };
        foreach (var xp in xmp_cands) {
            if (FileUtils.test (xp, FileTest.EXISTS)) {
                try {
                    string[] argv = { "exiv2", "-M", "set Xmp.xmp.Rating " + rating.to_string (), xp };
                    Process.spawn_sync (null, argv, null, SpawnFlags.SEARCH_PATH | SpawnFlags.STDOUT_TO_DEV_NULL | SpawnFlags.STDERR_TO_DEV_NULL, null, null, null);
                } catch (Error e) {}
            }
        }
        string[] jpg_exts = { ".jpg", ".JPG", ".jpeg", ".JPEG" };
        foreach (var ext in jpg_exts) {
            string jp = Path.build_filename (dir, base_name + ext);
            if (jp != file_path && FileUtils.test (jp, FileTest.EXISTS)) {
                try {
                    var jm = new GExiv2.Metadata ();
                    jm.open_path (jp);
                    jm.set_tag_string ("Xmp.xmp.Rating", rating.to_string ());
                    jm.set_tag_string ("Exif.Image.Rating", exif_r.to_string ());
                    jm.set_tag_string ("Exif.Image.RatingPercent", pct.to_string ());
                    jm.save_file (jp);
                } catch (Error e) {}
                break;
            }
        }
        write_rating_legacy (new_rating);
    }

    private void write_rating_legacy (int new_rating) {
        this.rating = new_rating.clamp (-1, 5);
        try {
            string xmp_p = get_xmp_sidecar_path ();
            bool has_pair_raw = false;
            if (!is_raw) {
                string[] rexts = { ".cr3", ".CR3", ".cr2", ".CR2", ".nef", ".NEF", ".arw", ".ARW", ".dng", ".DNG", ".orf", ".ORF", ".rw2", ".RW2", ".raf", ".RAF" };
                string dir_m = Path.get_dirname (file_path);
                foreach (var re in rexts) {
                    if (FileUtils.test (Path.build_filename (dir_m, base_name + re), FileTest.EXISTS)) { has_pair_raw = true; break; }
                }
            }
            string target = (is_raw || has_pair_raw) ? xmp_p : file_path;
            if ((is_raw || has_pair_raw) && !FileUtils.test (target, FileTest.EXISTS)) {
                string sch = "http" + "://";
                string empty_xmp = "<?xpacket begin=\"\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?>\n" +
                    "<x:xmpmeta xmlns:x=\"adobe:ns:meta/\">\n" +
                    " <rdf:RDF xmlns:rdf=\"" + sch + "www.w3." + "org/1999/02/22-rdf-syntax-ns#\">\n" +
                    "  <rdf:Description rdf:about=\"\" xmlns:xmp=\"" + sch + "ns.adobe." + "com/xap/1.0/\"/>\n" +
                    " </rdf:RDF>\n</x:xmpmeta>\n<?xpacket end=\"w\"?>\n";
                FileUtils.set_contents (target, empty_xmp);
                // Zkopirovat pripadne stitky, GPS a EXIF ze zdrojoveho RAW/DNG i paroveho JPG do noveho XMP sidecaru
                string[] meta_srcs = { file_path };
                int dot = file_path.last_index_of_char ('.');
                if (dot > 0) {
                    string stem = file_path.substring (0, dot);
                    foreach (string ext in new string[] { ".jpg", ".JPG", ".jpeg", ".JPEG" }) {
                        if (FileUtils.test (stem + ext, FileTest.EXISTS)) meta_srcs += (stem + ext);
                    }
                }
                try {
                    var xm = new GExiv2.Metadata ();
                    xm.open_path (target);
                    bool got_gps = false;
                    foreach (string msrc in meta_srcs) {
                        try {
                            var sm = new GExiv2.Metadata ();
                            sm.open_path (msrc);
                            string[] subs = sm.try_get_tag_multiple ("Xmp.dc.subject");
                            if (subs != null && subs.length > 0) xm.try_set_tag_multiple ("Xmp.dc.subject", subs);
                            string[] hsubs = sm.try_get_tag_multiple ("Xmp.lr.hierarchicalSubject");
                            if (hsubs != null && hsubs.length > 0) xm.try_set_tag_multiple ("Xmp.lr.hierarchicalSubject", hsubs);
                            if (!got_gps) {
                                double lon = 0, lat = 0, alt = 0;
                                if (sm.get_gps_info (out lon, out lat, out alt) && (Math.fabs (lon) > 1e-6 || Math.fabs (lat) > 1e-6)) {
                                    xm.set_gps_info (lon, lat, alt);
                                    got_gps = true;
                                }
                            }
                            string? dto = sm.try_get_tag_string ("Exif.Photo.DateTimeOriginal");
                            if (dto != null && dto != "") xm.try_set_tag_string ("Exif.Photo.DateTimeOriginal", dto);
                            string? mod = sm.try_get_tag_string ("Exif.Image.Model");
                            if (mod != null && mod != "") xm.try_set_tag_string ("Exif.Image.Model", mod);
                            string? lns = sm.try_get_tag_string ("Exif.Photo.LensModel");
                            if (lns != null && lns != "") xm.try_set_tag_string ("Exif.Photo.LensModel", lns);
                        } catch (Error e2) {}
                    }
                    xm.save_file (target);
                } catch (Error e1) {}
            }
            string[] cmd = { "exiv2", "-M", @"set Xmp.xmp.Rating $(this.rating)", target };
            Process.spawn_sync (null, cmd, null, SpawnFlags.SEARCH_PATH, null, null, null, null);
            if (!is_raw) {
                int exif_r = (this.rating > 0) ? this.rating : 0;
                string[] cmd1 = { "exiv2", "-M", @"set Xmp.xmp.Rating $(this.rating)", file_path };
                Process.spawn_sync (null, cmd1, null, SpawnFlags.SEARCH_PATH, null, null, null, null);
                string[] cmd2 = { "exiv2", "-M", @"set Exif.Image.Rating $exif_r", file_path };
                Process.spawn_sync (null, cmd2, null, SpawnFlags.SEARCH_PATH, null, null, null, null);
            }
        } catch (Error e) {}
    }

    public void apply_rating_shortcut (int key_num) {
        if (key_num == 0) {
            write_rating (this.rating == 0 ? 1 : 0);
        } else if (key_num >= 1 && key_num <= 5) {
            write_rating (this.rating == key_num ? 0 : key_num);
        }
    }

    public void toggle_rejected () {
        write_rating (this.rating == -1 ? 0 : -1);
    }


    private void read_mask_json (Json.Object obj, string prefix, ref PhotoLabEngine.ModuleMask m) {
        if (obj.has_member (prefix + "_type")) m.type = (int) obj.get_int_member (prefix + "_type");
        if (obj.has_member (prefix + "_inv")) m.inverted = obj.get_boolean_member (prefix + "_inv");
        if (obj.has_member (prefix + "_op")) m.opacity = (float) obj.get_double_member (prefix + "_op");
        if (obj.has_member (prefix + "_blur")) m.mask_blur = (float) obj.get_double_member (prefix + "_blur");
        if (obj.has_member (prefix + "_gx1")) m.grad_x1 = (float) obj.get_double_member (prefix + "_gx1");
        if (obj.has_member (prefix + "_gy1")) m.grad_y1 = (float) obj.get_double_member (prefix + "_gy1");
        if (obj.has_member (prefix + "_gx2")) m.grad_x2 = (float) obj.get_double_member (prefix + "_gx2");
        if (obj.has_member (prefix + "_gy2")) m.grad_y2 = (float) obj.get_double_member (prefix + "_gy2");
        if (obj.has_member (prefix + "_rcx")) m.rad_cx = (float) obj.get_double_member (prefix + "_rcx");
        if (obj.has_member (prefix + "_rcy")) m.rad_cy = (float) obj.get_double_member (prefix + "_rcy");
        if (obj.has_member (prefix + "_rrx")) m.rad_rx = (float) obj.get_double_member (prefix + "_rrx");
        if (obj.has_member (prefix + "_rry")) m.rad_ry = (float) obj.get_double_member (prefix + "_rry");
        if (obj.has_member (prefix + "_rf")) m.rad_feather = (float) obj.get_double_member (prefix + "_rf");
        if (obj.has_member (prefix + "_rang")) m.rad_angle = (float) obj.get_double_member (prefix + "_rang");
        if (obj.has_member (prefix + "_bhard")) m.brush_hardness = (float) obj.get_double_member (prefix + "_bhard");
        if (obj.has_member (prefix + "_bpts")) {
            m.clear_brush ();
            var arr = obj.get_array_member (prefix + "_bpts");
            for (uint i = 0; i + 2 < arr.get_length (); i += 3) {
                m.add_brush_pt ((float) arr.get_double_element (i), (float) arr.get_double_element (i + 1), (float) arr.get_double_element (i + 2));
            }
        }
        if (obj.has_member (prefix + "_pf")) m.path_feather = (float) obj.get_double_member (prefix + "_pf");
        if (obj.has_member (prefix + "_ppts")) {
            m.clear_path ();
            var arr = obj.get_array_member (prefix + "_ppts");
            for (uint i = 0; i + 1 < arr.get_length (); i += 2) {
                m.add_path_pt ((float) arr.get_double_element (i), (float) arr.get_double_element (i + 1));
            }
        }
        if (obj.has_member (prefix + "_pen")) m.param_enabled = obj.get_boolean_member (prefix + "_pen");
        if (obj.has_member (prefix + "_comb")) m.combine_mode = (int) obj.get_int_member (prefix + "_comb");
        if (obj.has_member (prefix + "_lmin")) m.luma_min = (float) obj.get_double_member (prefix + "_lmin");
        if (obj.has_member (prefix + "_lmax")) m.luma_max = (float) obj.get_double_member (prefix + "_lmax");
        if (obj.has_member (prefix + "_lf")) m.luma_feather = (float) obj.get_double_member (prefix + "_lf");
        if (obj.has_member (prefix + "_hzen")) m.hz_enabled = obj.get_boolean_member (prefix + "_hzen");
        if (obj.has_member (prefix + "_hzc")) m.hz_center = (float) obj.get_double_member (prefix + "_hzc");
        if (obj.has_member (prefix + "_hzw")) m.hz_width = (float) obj.get_double_member (prefix + "_hzw");
        if (obj.has_member (prefix + "_hzf")) m.hz_feather = (float) obj.get_double_member (prefix + "_hzf");
    }

    private void write_mask_json (Json.Builder b, string prefix, PhotoLabEngine.ModuleMask m) {
        if (m.type == 0 && !m.param_enabled) return;
        b.set_member_name (prefix + "_type"); b.add_int_value (m.type);
        b.set_member_name (prefix + "_inv"); b.add_boolean_value (m.inverted);
        b.set_member_name (prefix + "_op"); b.add_double_value (m.opacity);
        b.set_member_name (prefix + "_blur"); b.add_double_value (m.mask_blur);
        b.set_member_name (prefix + "_gx1"); b.add_double_value (m.grad_x1);
        b.set_member_name (prefix + "_gy1"); b.add_double_value (m.grad_y1);
        b.set_member_name (prefix + "_gx2"); b.add_double_value (m.grad_x2);
        b.set_member_name (prefix + "_gy2"); b.add_double_value (m.grad_y2);
        b.set_member_name (prefix + "_rcx"); b.add_double_value (m.rad_cx);
        b.set_member_name (prefix + "_rcy"); b.add_double_value (m.rad_cy);
        b.set_member_name (prefix + "_rrx"); b.add_double_value (m.rad_rx);
        b.set_member_name (prefix + "_rry"); b.add_double_value (m.rad_ry);
        b.set_member_name (prefix + "_rf"); b.add_double_value (m.rad_feather);
        b.set_member_name (prefix + "_rang"); b.add_double_value (m.rad_angle);
        b.set_member_name (prefix + "_bhard"); b.add_double_value (m.brush_hardness);
        if (m.brush_count > 0) {
            unowned float[] bx = (float[]) (&m.brush_x);
            unowned float[] by = (float[]) (&m.brush_y);
            unowned float[] br = (float[]) (&m.brush_r);
            b.set_member_name (prefix + "_bpts");
            b.begin_array ();
            for (int i = 0; i < m.brush_count && i < 128; i++) { b.add_double_value (bx[i]); b.add_double_value (by[i]); b.add_double_value (br[i]); }
            b.end_array ();
        }
        b.set_member_name (prefix + "_pf"); b.add_double_value (m.path_feather);
        if (m.path_count > 0) {
            unowned float[] px = (float[]) (&m.path_x);
            unowned float[] py = (float[]) (&m.path_y);
            b.set_member_name (prefix + "_ppts");
            b.begin_array ();
            for (int i = 0; i < m.path_count && i < 32; i++) { b.add_double_value (px[i]); b.add_double_value (py[i]); }
            b.end_array ();
        }
        b.set_member_name (prefix + "_pen"); b.add_boolean_value (m.param_enabled);
        b.set_member_name (prefix + "_comb"); b.add_int_value (m.combine_mode);
        b.set_member_name (prefix + "_lmin"); b.add_double_value (m.luma_min);
        b.set_member_name (prefix + "_lmax"); b.add_double_value (m.luma_max);
        b.set_member_name (prefix + "_lf"); b.add_double_value (m.luma_feather);
        b.set_member_name (prefix + "_hzen"); b.add_boolean_value (m.hz_enabled);
        b.set_member_name (prefix + "_hzc"); b.add_double_value (m.hz_center);
        b.set_member_name (prefix + "_hzw"); b.add_double_value (m.hz_width);
        b.set_member_name (prefix + "_hzf"); b.add_double_value (m.hz_feather);
    }

    public void load_sidecar () { load_sidecar_from_file (get_sidecar_path ()); }
    public void load_sidecar_from_file (string sp) {
        if (!FileUtils.test (sp, FileTest.EXISTS)) {
            is_edited = false;
            return;
        }
        try {
            var parser = new Json.Parser ();
            parser.load_from_file (sp);
            var obj = parser.get_root ().get_object ();
            if (obj == null) return;

            if (obj.has_member ("ai_denoise_mode")) params.ai_denoise_mode = (int) obj.get_int_member ("ai_denoise_mode");
            if (obj.has_member ("ai_denoise_strength")) params.ai_denoise_strength = (float) obj.get_double_member ("ai_denoise_strength");
            if (obj.has_member ("ai_denoise_detail")) params.ai_denoise_detail = (float) obj.get_double_member ("ai_denoise_detail");
            if (obj.has_member ("wb_enabled")) params.wb_enabled = obj.get_boolean_member ("wb_enabled");
            if (obj.has_member ("wb_temp")) params.wb_temp = (float) obj.get_double_member ("wb_temp");
            if (obj.has_member ("wb_tint")) params.wb_tint = (float) obj.get_double_member ("wb_tint");

            if (obj.has_member ("denoise_enabled")) params.denoise_enabled = obj.get_boolean_member ("denoise_enabled");
            if (obj.has_member ("denoise_luma")) params.denoise_luma = (float) obj.get_double_member ("denoise_luma");
            if (obj.has_member ("denoise_chroma")) params.denoise_chroma = (float) obj.get_double_member ("denoise_chroma");
            if (obj.has_member ("denoise_blotches")) params.denoise_blotches = (float) obj.get_double_member ("denoise_blotches");
            if (obj.has_member ("denoise_diffuse")) params.denoise_diffuse = (float) obj.get_double_member ("denoise_diffuse");

            if (obj.has_member ("cb_enabled")) params.cb_enabled = obj.get_boolean_member ("cb_enabled");
            if (obj.has_member ("cb_vibrance")) params.cb_vibrance = (float) obj.get_double_member ("cb_vibrance");
            if (obj.has_member ("cb_saturation")) params.cb_saturation = (float) obj.get_double_member ("cb_saturation");
            if (obj.has_member ("cb_shadows_warm")) params.cb_shadows_warm = (float) obj.get_double_member ("cb_shadows_warm");
            if (obj.has_member ("cb_highlights_warm")) params.cb_highlights_warm = (float) obj.get_double_member ("cb_highlights_warm");
            read_mask_json (obj, "cb_m", ref params.cb_mask);
            if (obj.has_member ("lens_enabled")) params.lens_enabled = obj.get_boolean_member ("lens_enabled");
            if (obj.has_member ("lens_distortion")) params.lens_distortion = obj.get_boolean_member ("lens_distortion");
            if (obj.has_member ("lens_vignetting")) params.lens_vignetting = obj.get_boolean_member ("lens_vignetting");
            if (obj.has_member ("lens_tca")) params.lens_tca = obj.get_boolean_member ("lens_tca");

            if (obj.has_member ("exp_enabled")) params.exp_enabled = obj.get_boolean_member ("exp_enabled");
            if (obj.has_member ("exp_ev")) params.exp_ev = (float) obj.get_double_member ("exp_ev");
            if (obj.has_member ("exp_black")) params.exp_black = (float) obj.get_double_member ("exp_black");
            if (obj.has_member ("exp_highlights")) params.exp_highlights = (float) obj.get_double_member ("exp_highlights");
            if (obj.has_member ("exp_shadows")) params.exp_shadows = (float) obj.get_double_member ("exp_shadows");

            if (obj.has_member ("agx_enabled")) params.agx_enabled = obj.get_boolean_member ("agx_enabled");
            if (obj.has_member ("agx_contrast")) params.agx_contrast = (float) obj.get_double_member ("agx_contrast");
            if (obj.has_member ("agx_white_ev")) params.agx_white_ev = (float) obj.get_double_member ("agx_white_ev");
            if (obj.has_member ("agx_black_ev")) params.agx_black_ev = (float) obj.get_double_member ("agx_black_ev");
            if (obj.has_member ("agx_punch")) params.agx_punch = (float) obj.get_double_member ("agx_punch");
            if (obj.has_member ("agx_vignette")) params.agx_vignette = (float) obj.get_double_member ("agx_vignette");
            if (obj.has_member ("agx_shoulder")) params.agx_shoulder = (float) obj.get_double_member ("agx_shoulder");

            if (obj.has_member ("lc_enabled")) params.lc_enabled = obj.get_boolean_member ("lc_enabled");
            if (obj.has_member ("lc_amount")) params.lc_amount = (float) obj.get_double_member ("lc_amount");
            if (obj.has_member ("lc_radius")) params.lc_radius = (float) obj.get_double_member ("lc_radius");

            if (obj.has_member ("sharp_enabled")) params.sharp_enabled = obj.get_boolean_member ("sharp_enabled");
            if (obj.has_member ("sharp_amount")) params.sharp_amount = (float) obj.get_double_member ("sharp_amount");
            if (obj.has_member ("sharp_radius")) params.sharp_radius = (float) obj.get_double_member ("sharp_radius");
            if (obj.has_member ("sharp_threshold")) params.sharp_threshold = (float) obj.get_double_member ("sharp_threshold");

            if (obj.has_member ("geom_enabled")) params.geom_enabled = obj.get_boolean_member ("geom_enabled");
            if (obj.has_member ("rotate_deg")) params.rotate_deg = (float) obj.get_double_member ("rotate_deg");
            if (obj.has_member ("persp_v")) params.persp_v = (float) obj.get_double_member ("persp_v");
            if (obj.has_member ("persp_h")) params.persp_h = (float) obj.get_double_member ("persp_h");

            if (obj.has_member ("crop_enabled")) params.crop_enabled = obj.get_boolean_member ("crop_enabled");
            if (obj.has_member ("crop_x")) params.crop_x = (float) obj.get_double_member ("crop_x");
            if (obj.has_member ("crop_y")) params.crop_y = (float) obj.get_double_member ("crop_y");
            if (obj.has_member ("crop_w")) params.crop_w = (float) obj.get_double_member ("crop_w");
            if (obj.has_member ("crop_h")) params.crop_h = (float) obj.get_double_member ("crop_h");
            if (obj.has_member ("crop_ratio_idx")) crop_ratio_idx = (uint) obj.get_int_member ("crop_ratio_idx");
            if (obj.has_member ("crop_flipped")) crop_flipped = obj.get_boolean_member ("crop_flipped");

            read_mask_json (obj, "dn_m", ref params.denoise_mask);
            read_mask_json (obj, "exp_m", ref params.exp_mask);
            read_mask_json (obj, "agx_m", ref params.agx_mask);
            read_mask_json (obj, "lc_m", ref params.lc_mask);
            read_mask_json (obj, "sh_m", ref params.sharp_mask);

            if (obj.has_member ("extra_count")) {
                int cnt = (int) obj.get_int_member ("extra_count");
                if (cnt > 8) cnt = 8;
                extra_layers = new PhotoLabEngine.ExtraLayer[cnt];
                for (int i = 0; i < cnt; i++) {
                    string px = @"ex$i";
                    if (obj.has_member (px + "_en")) extra_layers[i].enabled = obj.get_boolean_member (px + "_en");
                    if (obj.has_member (px + "_k")) extra_layers[i].kind = (int) obj.get_int_member (px + "_k");
                    if (obj.has_member (px + "_p1")) extra_layers[i].p1 = (float) obj.get_double_member (px + "_p1");
                    if (obj.has_member (px + "_p2")) extra_layers[i].p2 = (float) obj.get_double_member (px + "_p2");
                    if (obj.has_member (px + "_p3")) extra_layers[i].p3 = (float) obj.get_double_member (px + "_p3");
                    if (obj.has_member (px + "_p4")) extra_layers[i].p4 = (float) obj.get_double_member (px + "_p4");
                    read_mask_json (obj, px + "_m", ref extra_layers[i].mask);
                }
            }

            is_edited = true;
            auto_agx_pending = false;
        } catch (Error e) {}
    }

    public void save_sidecar () { save_sidecar_to_file (get_sidecar_path ()); }
    public void save_sidecar_to_file (string sp) {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("ai_denoise_mode"); b.add_int_value (params.ai_denoise_mode);
        b.set_member_name ("ai_denoise_strength"); b.add_double_value (params.ai_denoise_strength);
        b.set_member_name ("ai_denoise_detail"); b.add_double_value (params.ai_denoise_detail);
        b.set_member_name ("wb_enabled"); b.add_boolean_value (params.wb_enabled);
        b.set_member_name ("wb_temp"); b.add_double_value (params.wb_temp);
        b.set_member_name ("wb_tint"); b.add_double_value (params.wb_tint);

        b.set_member_name ("denoise_enabled"); b.add_boolean_value (params.denoise_enabled);
        b.set_member_name ("denoise_luma"); b.add_double_value (params.denoise_luma);
        b.set_member_name ("denoise_chroma"); b.add_double_value (params.denoise_chroma);
        b.set_member_name ("denoise_blotches"); b.add_double_value (params.denoise_blotches);
        b.set_member_name ("denoise_diffuse"); b.add_double_value (params.denoise_diffuse);

        b.set_member_name ("cb_enabled"); b.add_boolean_value (params.cb_enabled);
        b.set_member_name ("cb_vibrance"); b.add_double_value (params.cb_vibrance);
        b.set_member_name ("cb_saturation"); b.add_double_value (params.cb_saturation);
        b.set_member_name ("cb_shadows_warm"); b.add_double_value (params.cb_shadows_warm);
        b.set_member_name ("cb_highlights_warm"); b.add_double_value (params.cb_highlights_warm);
        write_mask_json (b, "cb_m", params.cb_mask);
        b.set_member_name ("lens_enabled"); b.add_boolean_value (params.lens_enabled);
        b.set_member_name ("lens_distortion"); b.add_boolean_value (params.lens_distortion);
        b.set_member_name ("lens_vignetting"); b.add_boolean_value (params.lens_vignetting);
        b.set_member_name ("lens_tca"); b.add_boolean_value (params.lens_tca);

        b.set_member_name ("exp_enabled"); b.add_boolean_value (params.exp_enabled);
        b.set_member_name ("exp_ev"); b.add_double_value (params.exp_ev);
        b.set_member_name ("exp_black"); b.add_double_value (params.exp_black);
        b.set_member_name ("exp_highlights"); b.add_double_value (params.exp_highlights);
        b.set_member_name ("exp_shadows"); b.add_double_value (params.exp_shadows);

        b.set_member_name ("agx_enabled"); b.add_boolean_value (params.agx_enabled);
        b.set_member_name ("agx_contrast"); b.add_double_value (params.agx_contrast);
        b.set_member_name ("agx_white_ev"); b.add_double_value (params.agx_white_ev);
        b.set_member_name ("agx_black_ev"); b.add_double_value (params.agx_black_ev);
        b.set_member_name ("agx_punch"); b.add_double_value (params.agx_punch);
        b.set_member_name ("agx_shoulder"); b.add_double_value (params.agx_shoulder);
        b.set_member_name ("agx_vignette"); b.add_double_value (params.agx_vignette);

        b.set_member_name ("lc_enabled"); b.add_boolean_value (params.lc_enabled);
        b.set_member_name ("lc_amount"); b.add_double_value (params.lc_amount);
        b.set_member_name ("lc_radius"); b.add_double_value (params.lc_radius);

        b.set_member_name ("sharp_enabled"); b.add_boolean_value (params.sharp_enabled);
        b.set_member_name ("sharp_amount"); b.add_double_value (params.sharp_amount);
        b.set_member_name ("sharp_radius"); b.add_double_value (params.sharp_radius);
        b.set_member_name ("sharp_threshold"); b.add_double_value (params.sharp_threshold);

        b.set_member_name ("geom_enabled"); b.add_boolean_value (params.geom_enabled);
        b.set_member_name ("rotate_deg"); b.add_double_value (params.rotate_deg);
        b.set_member_name ("persp_v"); b.add_double_value (params.persp_v);
        b.set_member_name ("persp_h"); b.add_double_value (params.persp_h);

        b.set_member_name ("crop_enabled"); b.add_boolean_value (params.crop_enabled);
        b.set_member_name ("crop_x"); b.add_double_value (params.crop_x);
        b.set_member_name ("crop_y"); b.add_double_value (params.crop_y);
        b.set_member_name ("crop_w"); b.add_double_value (params.crop_w);
        b.set_member_name ("crop_h"); b.add_double_value (params.crop_h);
        b.set_member_name ("crop_ratio_idx"); b.add_int_value ((int64) crop_ratio_idx);
        b.set_member_name ("crop_flipped"); b.add_boolean_value (crop_flipped);
        write_mask_json (b, "dn_m", params.denoise_mask);
        write_mask_json (b, "exp_m", params.exp_mask);
        write_mask_json (b, "agx_m", params.agx_mask);
        write_mask_json (b, "lc_m", params.lc_mask);
        write_mask_json (b, "sh_m", params.sharp_mask);
        b.set_member_name ("extra_count"); b.add_int_value (extra_layers.length);
        for (int i = 0; i < extra_layers.length && i < 8; i++) {
            string px = @"ex$i";
            b.set_member_name (px + "_en"); b.add_boolean_value (extra_layers[i].enabled);
            b.set_member_name (px + "_k"); b.add_int_value (extra_layers[i].kind);
            b.set_member_name (px + "_p1"); b.add_double_value (extra_layers[i].p1);
            b.set_member_name (px + "_p2"); b.add_double_value (extra_layers[i].p2);
            b.set_member_name (px + "_p3"); b.add_double_value (extra_layers[i].p3);
            b.set_member_name (px + "_p4"); b.add_double_value (extra_layers[i].p4);
            write_mask_json (b, px + "_m", extra_layers[i].mask);
        }
        b.end_object ();

        var gen = new Json.Generator ();
        gen.pretty = true;
        gen.set_root (b.get_root ());
        try {
            gen.to_file (sp);
            is_edited = true;
        } catch (Error e) {}
    }

    public bool export_with_metadata (string dst_jpeg_path, int quality) {
        sync_layers_to_params ();
        bool ok = PhotoLabEngine.export_jpeg (file_path, dst_jpeg_path, ref params, quality);
        if (!ok) return false;
        try {
            var src_meta = new GExiv2.Metadata ();
            src_meta.open_path (file_path);
            var dst_meta = new GExiv2.Metadata ();
            dst_meta.open_path (dst_jpeg_path);
            foreach (string tag in src_meta.get_exif_tags ()) {
                if (!tag.has_prefix ("Exif.Thumbnail") && !tag.contains ("Orientation")) {
                    string? v = src_meta.try_get_tag_string (tag);
                    if (v != null) dst_meta.try_set_tag_string (tag, v);
                }
            }
            dst_meta.save_file (dst_jpeg_path);
        } catch (Error e) {}
        return true;
    }
}


public class RatingWidget : Gtk.DrawingArea {
    public int rating { get; set; default = 0; }
    public signal void rating_chosen (int new_rating);

    public RatingWidget (int initial_rating = 0, int w = 132, int h = 22) {
        this.rating = initial_rating;
        this.set_size_request (w, h);
        this.focusable = false;
        this.cursor = new Gdk.Cursor.from_name ("pointer", null);
        this.set_draw_func (on_draw);

        var click = new Gtk.GestureClick ();
        click.pressed.connect ((n_press, x, y) => {
            double slot_w = (double) get_width () / 6.0;
            int idx = (int) (x / slot_w);
            if (idx <= 0) {
                rating_chosen (this.rating == -1 ? 0 : -1);
            } else if (idx >= 1 && idx <= 5) {
                rating_chosen (this.rating == idx ? 0 : idx);
            }
        });
        this.add_controller (click);
    }

    private void draw_star_path (Cairo.Context cr, double cx, double cy, double r_out, double r_in) {
        cr.new_path ();
        for (int i = 0; i < 10; i++) {
            double ang = -Math.PI / 2.0 + i * Math.PI / 5.0;
            double r = (i % 2 == 0) ? r_out : r_in;
            double px = cx + Math.cos (ang) * r;
            double py = cy + Math.sin (ang) * r;
            if (i == 0) cr.move_to (px, py); else cr.line_to (px, py);
        }
        cr.close_path ();
    }

    private void on_draw (Gtk.DrawingArea area, Cairo.Context cr, int w, int h) {
        double slot_w = (double) w / 6.0;
        double cy = h * 0.5;
        double r_out = double.min (slot_w * 0.40, h * 0.42);
        double r_in = r_out * 0.44;

        /* 0: Cerveny krizek s cernym obrysem pro zamitnuti (-1) */
        double rx = slot_w * 0.5;
        double kr = r_out * 0.72;
        bool is_rej = (rating == -1);
        cr.set_line_cap (Cairo.LineCap.ROUND);
        cr.set_line_width (4.4);
        cr.set_source_rgba (0.0, 0.0, 0.0, is_rej ? 0.95 : 0.65);
        cr.move_to (rx - kr, cy - kr); cr.line_to (rx + kr, cy + kr);
        cr.move_to (rx + kr, cy - kr); cr.line_to (rx - kr, cy + kr);
        cr.stroke ();

        cr.set_line_width (2.2);
        if (is_rej) cr.set_source_rgb (0.95, 0.16, 0.16);
        else cr.set_source_rgba (0.75, 0.25, 0.25, 0.42);
        cr.move_to (rx - kr, cy - kr); cr.line_to (rx + kr, cy + kr);
        cr.move_to (rx + kr, cy - kr); cr.line_to (rx - kr, cy + kr);
        cr.stroke ();

        /* 1..5: Zlute hvezdy s cernym obrysem */
        for (int s = 1; s <= 5; s++) {
            double cx = slot_w * (s + 0.5);
            bool active = (rating >= s);
            draw_star_path (cr, cx, cy, r_out, r_in);
            if (active) cr.set_source_rgb (1.0, 0.84, 0.08);
            else cr.set_source_rgba (0.55, 0.55, 0.58, 0.25);
            cr.fill_preserve ();
            cr.set_line_width (1.3);
            cr.set_source_rgba (0.0, 0.0, 0.0, active ? 0.95 : 0.65);
            cr.stroke ();
        }
    }
}

using Gtk;
using Adw;

public class StyleClipboard : Object {
    public static LabItem? source_item = null;
    public static bool[]? copied_mods = null;
    public static bool copied_masks = false;

    public static void apply_to_item (LabItem src, LabItem dst, bool[] mods, bool include_masks) {
        src.sync_layers_to_params ();
        dst.sync_layers_to_params ();

        if (mods.length > 0 && mods[0]) {
            dst.params.ai_denoise_mode = src.params.ai_denoise_mode;
            dst.params.ai_denoise_strength = src.params.ai_denoise_strength;
            dst.params.ai_denoise_detail = src.params.ai_denoise_detail;
        }
        if (mods.length > 1 && mods[1]) {
            var old_m = dst.params.exp_mask;
            dst.params.exp_enabled = src.params.exp_enabled;
            dst.params.exp_ev = src.params.exp_ev;
            dst.params.exp_highlights = src.params.exp_highlights;
            dst.params.exp_shadows = src.params.exp_shadows;
            dst.params.exp_black = src.params.exp_black;
            dst.params.exp_mask = include_masks ? src.params.exp_mask : old_m;
        }
        if (mods.length > 2 && mods[2]) {
            var old_m = dst.params.agx_mask;
            dst.params.agx_enabled = src.params.agx_enabled;
            dst.params.agx_contrast = src.params.agx_contrast;
            dst.params.agx_shoulder = src.params.agx_shoulder;
            dst.params.agx_white_ev = src.params.agx_white_ev;
            dst.params.agx_black_ev = src.params.agx_black_ev;
            dst.params.agx_punch = src.params.agx_punch;
            dst.params.agx_vignette = src.params.agx_vignette;
            dst.params.agx_mask = include_masks ? src.params.agx_mask : old_m;
        }
        if (mods.length > 3 && mods[3]) {
            dst.params.wb_enabled = src.params.wb_enabled;
            dst.params.wb_temp = src.params.wb_temp;
            dst.params.wb_tint = src.params.wb_tint;
        }
        if (mods.length > 4 && mods[4]) {
            var old_m = dst.params.cb_mask;
            dst.params.cb_enabled = src.params.cb_enabled;
            dst.params.cb_vibrance = src.params.cb_vibrance;
            dst.params.cb_saturation = src.params.cb_saturation;
            dst.params.cb_shadows_warm = src.params.cb_shadows_warm;
            dst.params.cb_highlights_warm = src.params.cb_highlights_warm;
            dst.params.cb_mask = include_masks ? src.params.cb_mask : old_m;
        }
        if (mods.length > 5 && mods[5]) {
            dst.params.crop_enabled = src.params.crop_enabled;
            dst.params.crop_x = src.params.crop_x;
            dst.params.crop_y = src.params.crop_y;
            dst.params.crop_w = src.params.crop_w;
            dst.params.crop_h = src.params.crop_h;
            dst.crop_ratio_idx = src.crop_ratio_idx;
            dst.crop_flipped = src.crop_flipped;
        }
        if (mods.length > 6 && mods[6]) {
            dst.params.geom_enabled = src.params.geom_enabled;
            dst.params.rotate_deg = src.params.rotate_deg;
            dst.params.persp_v = src.params.persp_v;
            dst.params.persp_h = src.params.persp_h;
        }
        if (mods.length > 7 && mods[7]) {
            var old_m = dst.params.lc_mask;
            dst.params.lc_enabled = src.params.lc_enabled;
            dst.params.lc_amount = src.params.lc_amount;
            dst.params.lc_radius = src.params.lc_radius;
            dst.params.lc_mask = include_masks ? src.params.lc_mask : old_m;
        }
        if (mods.length > 8 && mods[8]) {
            var old_m = dst.params.denoise_mask;
            dst.params.denoise_enabled = src.params.denoise_enabled;
            dst.params.denoise_luma = src.params.denoise_luma;
            dst.params.denoise_chroma = src.params.denoise_chroma;
            dst.params.denoise_blotches = src.params.denoise_blotches;
            dst.params.denoise_diffuse = src.params.denoise_diffuse;
            dst.params.denoise_mask = include_masks ? src.params.denoise_mask : old_m;
        }
        if (mods.length > 9 && mods[9]) {
            var old_m = dst.params.sharp_mask;
            dst.params.sharp_enabled = src.params.sharp_enabled;
            dst.params.sharp_amount = src.params.sharp_amount;
            dst.params.sharp_radius = src.params.sharp_radius;
            dst.params.sharp_threshold = src.params.sharp_threshold;
            dst.params.sharp_mask = include_masks ? src.params.sharp_mask : old_m;
        }
        if (mods.length > 10 && mods[10]) {
            dst.params.lens_enabled = src.params.lens_enabled;
            dst.params.lens_distortion = src.params.lens_distortion;
            dst.params.lens_tca = src.params.lens_tca;
            dst.params.lens_vignetting = src.params.lens_vignetting;
        }

        PhotoLabEngine.ExtraLayer[] next_layers = {};
        for (int i = 0; i < dst.extra_layers.length; i++) {
            int k = dst.extra_layers[i].kind;
            int m_idx = (k == 1) ? 1 : (k == 2) ? 2 : (k == 3) ? 7 : (k == 4) ? 8 : (k == 6) ? 4 : 9;
            if (m_idx < mods.length && !mods[m_idx]) next_layers += dst.extra_layers[i];
        }
        for (int i = 0; i < src.extra_layers.length; i++) {
            if (next_layers.length >= 8) break;
            int k = src.extra_layers[i].kind;
            int m_idx = (k == 1) ? 1 : (k == 2) ? 2 : (k == 3) ? 7 : (k == 4) ? 8 : (k == 6) ? 4 : 9;
            if (m_idx < mods.length && mods[m_idx]) {
                var L = src.extra_layers[i];
                if (!include_masks) L.mask = PhotoLabEngine.ModuleMask ();
                next_layers += L;
            }
        }
        dst.extra_layers = next_layers;
        dst.sync_layers_to_params ();
        dst.is_edited = true;
        dst.save_sidecar ();
    }
}

public class CopyModulesDialog : Adw.Window {
    public signal void applied (bool[] mods, bool include_masks);

    public CopyModulesDialog (Gtk.Window parent, string title, string action_label, bool is_paste = false) {
        this.transient_for = parent;
        this.modal = true;
        this.default_width = 720;
        this.default_height = 610;

        var toolbar = new Adw.ToolbarView ();
        var hb = new Adw.HeaderBar ();
        hb.title_widget = new Adw.WindowTitle (title, "");
        toolbar.add_top_bar (hb);

        var body = new Box (Orientation.VERTICAL, 12);
        body.margin_top = 12; body.margin_bottom = 14;
        body.margin_start = 16; body.margin_end = 16;

        var cols = new Box (Orientation.HORIZONTAL, 16);
        cols.homogeneous = true;
        var grp_l = new Adw.PreferencesGroup ();
        grp_l.title = "Select Modules (0–5)";
        var grp_r = new Adw.PreferencesGroup ();
        grp_r.title = "Select Modules (6–10)";

        int[] mod_order = { 0, 10, 5, 6, 3, 1, 2, 4, 7, 8, 9 };
        string[] names = {
            "0. AI Sensor Denoise (Sensor Profile)",
            "1. Lens Correction (Lensfun)",
            "2. Crop",
            "3. Rotate &amp; Perspective",
            "4. White Balance (Temp &amp; Tint)",
            "5. Exposure &amp; Highlights",
            "6. AgX Filmic Tone Mapping",
            "7. Color Balance RGB",
            "8. Local Contrast",
            "9. Denoise (Luma &amp; Chroma)",
            "10. Sharpen"
        };

        var src = StyleClipboard.source_item;
        if (src != null) src.sync_layers_to_params ();
        bool[] src_used = {
            src != null && src.params.ai_denoise_mode > 0,
            src != null && src.params.exp_enabled,
            src != null && src.params.agx_enabled,
            src != null && src.params.wb_enabled,
            src != null && src.params.cb_enabled,
            src != null && src.params.crop_enabled,
            src != null && src.params.geom_enabled,
            src != null && src.params.lc_enabled,
            src != null && src.params.denoise_enabled,
            src != null && src.params.sharp_enabled,
            src != null && src.params.lens_enabled
        };
        if (src != null) {
            foreach (var L in src.extra_layers) {
                if (!L.enabled) continue;
                int mi = (L.kind == 1) ? 1 : (L.kind == 2) ? 2 : (L.kind == 3) ? 7 : (L.kind == 4) ? 8 : (L.kind == 6) ? 4 : 9;
                src_used[mi] = true;
            }
        }
        bool[] defaults = (is_paste && StyleClipboard.copied_mods != null && StyleClipboard.copied_mods.length == 11) ? StyleClipboard.copied_mods : src_used;
        bool has_any_mask = false;
        if (src != null) {
            PhotoLabEngine.ModuleMask[] ms = { src.params.exp_mask, src.params.agx_mask, src.params.cb_mask, src.params.lc_mask, src.params.denoise_mask, src.params.sharp_mask };
            foreach (var mm in ms) if (mm.type != 0 || mm.param_enabled || mm.inverted) has_any_mask = true;
            foreach (var L in src.extra_layers) if (L.enabled && (L.mask.type != 0 || L.mask.param_enabled || L.mask.inverted)) has_any_mask = true;
        }

        CheckButton[] checks = new CheckButton[11];
        for (int pos = 0; pos < 11; pos++) {
            int orig_idx = mod_order[pos];
            var row = new Adw.ActionRow ();
            row.title = names[pos];
            var chk = new CheckButton ();
            chk.active = defaults[orig_idx];
            chk.valign = Align.CENTER;
            row.add_suffix (chk);
            row.activatable_widget = chk;
            checks[orig_idx] = chk;
            if (pos < 6) grp_l.add (row); else grp_r.add (row);
        }
        cols.append (grp_l);
        cols.append (grp_r);
        body.append (cols);

        var mask_group = new Adw.PreferencesGroup ();
        var mask_row = new Adw.ActionRow ();
        mask_row.title = "Include Local Masks";
        var chk_masks = new CheckButton ();
        chk_masks.active = is_paste ? StyleClipboard.copied_masks : has_any_mask;
        chk_masks.valign = Align.CENTER;
        mask_row.add_suffix (chk_masks);
        mask_row.activatable_widget = chk_masks;
        mask_group.add (mask_row);
        body.append (mask_group);

        var btn_box = new Box (Orientation.HORIZONTAL, 8);
        btn_box.halign = Align.END;
        var btn_all = new Button.with_label ("All");
        btn_all.clicked.connect (() => { foreach (var c in checks) c.active = true; });
        var btn_none = new Button.with_label ("None");
        btn_none.clicked.connect (() => { foreach (var c in checks) c.active = false; });
        var btn_ok = new Button.with_label (action_label);
        btn_ok.add_css_class ("suggested-action");
        btn_ok.clicked.connect (() => {
            bool[] sel = new bool[checks.length];
            for (int i = 0; i < checks.length; i++) sel[i] = checks[i].active;
            applied (sel, chk_masks.active);
            this.close ();
        });
        btn_box.append (btn_all);
        btn_box.append (btn_none);
        btn_box.append (btn_ok);
        body.append (btn_box);

        var scroll = new ScrolledWindow ();
        scroll.set_child (body);
        scroll.vexpand = true;
        toolbar.set_content (scroll);
        this.content = toolbar;
    }
}

using Gtk;
using Adw;

public int darkroom_preview_mode = 0;

public class DarkroomView : Box {
    private Box top_bar;
    private Label lbl_title;
    private RatingWidget? dr_rating_widget = null;
    private Button btn_zoom;
    private Label lbl_gpu;
    private ToggleButton btn_clip;
    private ToggleButton btn_before;
    private ToggleButton btn_filmstrip;
    private ToggleButton btn_left_panel;
    private ToggleButton btn_panel;
    private Box left_col;
    private DrawingArea nav_area;
    private Label lbl_info_gear;
    private Label lbl_info_exif;
    private Label lbl_info_dims;
    private Box history_list_box;
    private int active_thumb_saves = 0;
    private DrawingArea canvas;
    private ProgressBar busy_bar;
    private Gtk.Spinner busy_spinner;
    private Revealer filmstrip_revealer;
    private ScrolledWindow filmstrip_scroll;
    private Box filmstrip_box;
    private Button[] strip_buttons = {};
    private int strip_generation = 0;
    private string strip_folder_sig = "";
    private DrawingArea histogram_area;
    private ScrolledWindow side_scroll;
    private Box side_box;
    private Label? ai_prof_lbl = null;
    private Label? crop_px_lbl = null;
    private int real_sensor_w = 0;
    private int real_sensor_h = 0;
    private DropDown preset_drop;
    private Button btn_del_preset;
    private UserPresetEntry[] user_presets = {};
    private uint render_timer_id = 0;
    private uint sharp_timer_id = 0;
    private uint bake_timer_id = 0;
    private uint save_timer_id = 0;
    private int[] hist_r = new int[256];
    private int[] hist_g = new int[256];
    private int[] hist_b = new int[256];

    private LabItem[] items = {};
    private int current_index = -1;
    private PhotoLabEngine.ImageBuffer? full_buf = null;
    private PhotoLabEngine.ImageBuffer? baked_full_buf = null;
    private uint baked_gen = 0;
    private PhotoLabEngine.ImageBuffer? hq_buf = null;
    private uint load_gen = 0;
    private PhotoLabEngine.ImageBuffer[] retired_bufs = {};
    private PhotoLabEngine.ImageBuffer? screen_buf = null;
    private PhotoLabEngine.ImageBuffer? unbaked_screen_buf = null;
    private unowned PhotoLabEngine.ImageBuffer? proxy_buf = null;
    private bool using_full_res = false;
    private bool using_native_full = false;
    private int bg_render_gen = 0;
    private uint full_timer_id = 0;
    private bool full_worker_busy = false;
    private bool full_worker_dirty = false;
    private bool roi_active = false;
    private bool force_fast_proxy = false;
    private bool is_dragging_slider = false;
    private unowned PhotoLabEngine.ImageBuffer? active_render_buf = null;
    private int roi_x = 0;
    private int roi_y = 0;
    private uint pan_roi_timer_id = 0;
    private Cairo.ImageSurface? rendered_surface = null;
    private Cairo.ImageSurface? roi_surface = null;
    private Cairo.ImageSurface? before_surface = null;
    private bool updating_ui = false;
    private double last_panel_scroll = 0.0;
    private double last_bottom_offset = -1.0;
    private bool restoring_scroll = false;
    private string active_module_title = "5. Exposure";
    private double anchor_screen_y = -1.0;
    private CheckButton? current_module_chk = null;
    private GenericArray<Revealer> all_module_revealers = new GenericArray<Revealer> ();
    private GenericArray<Image> all_module_arrows = new GenericArray<Image> ();
    private struct UndoSnap { public string label; public PhotoLabEngine.Params p; public PhotoLabEngine.ExtraLayer[] l; }
    private GenericArray<UndoSnap?> undo_stack = new GenericArray<UndoSnap?> ();
    private int undo_idx = -1;
    private bool in_undo = false;
    private string last_undo_key = "";
    private int64 last_undo_us = 0;
    private string current_slider_key = "";
    private GenericArray<Widget> all_module_cards = new GenericArray<Widget> ();
    private GenericArray<string> all_module_titles = new GenericArray<string> ();
    private GenericArray<ToggleButton> all_mask_eyes = new GenericArray<ToggleButton> ();
    private GenericArray<int> all_mask_eye_ids = new GenericArray<int> ();

    private double zoom_level = 1.0;
    private int zoom_step = 0; /* 0=Fit, 1=100%, 2=200% */
    private double pan_x = 0.0;
    private double pan_y = 0.0;
    private double drag_last_x = 0.0;
    private double drag_last_y = 0.0;
    private double mouse_x = 0.0;
    private double mouse_y = 0.0;
    private bool crop_overlay_active = false;
    private bool geom_grid_active = false;
    private int crop_drag_handle = 0; /* 0=none, 1=TL, 2=TR, 3=BR, 4=BL, 5=MOVE */
    private double crop_start_x = 0.0;
    private double crop_start_y = 0.0;
    private double crop_start_w = 1.0;
    private double crop_start_h = 1.0;
    private double crop_aspect = 0.0; /* 0 = Free */
    private uint crop_ratio_idx = 0;
    private bool crop_flipped = false;
    private int active_mask_module = 0;
    private bool wb_dragging = false;
    private double wb_drag_x0 = 0.0;
    private double wb_drag_y0 = 0.0;
    private double wb_drag_x1 = 0.0;
    private double wb_drag_y1 = 0.0;
    private bool wb_pick_active = false; /* 0=none, 1=exp, 2=agx, 3=denoise, 4=lc, 5=sharp */
    private int mask_drag_handle = 0;
    private float brush_cursor_r = 0.045f;
    private bool is_painting_brush = false;
    private bool suppress_rerender = false;   /* 1=p1/center, 2=p2/radius */

    public signal void back_to_lighttable ();
    public signal void item_modified (LabItem item);

    public DarkroomView () {
        Object (orientation: Orientation.VERTICAL, spacing: 0);

        top_bar = new Box (Orientation.HORIZONTAL, 4);
        top_bar.margin_top = 6;
        top_bar.margin_bottom = 6;
        top_bar.margin_start = 10;
        top_bar.margin_end = 10;

        var btn_back = new Button.from_icon_name ("go-previous-symbolic");
        btn_back.focusable = false;
        btn_back.tooltip_text = "Back to Lighttable (Esc)";
        btn_back.clicked.connect (() => back_to_lighttable ());

        lbl_title = new Label ("<b>Darkroom</b>");
        lbl_title.use_markup = true;
        lbl_title.halign = Align.START;
        lbl_title.hexpand = true;
        lbl_title.ellipsize = Pango.EllipsizeMode.END;

        btn_zoom = new Button.with_label ("Fit (Z)");
        btn_zoom.focusable = false;
        btn_zoom.clicked.connect (() => { cycle_zoom_at (canvas.get_width () * 0.5, canvas.get_height () * 0.5); });

        btn_clip = new ToggleButton.with_label ("Clipping (O)");
        btn_clip.focusable = false;
        btn_clip.toggled.connect (() => {
            ++bg_render_gen;
            if (zoom_level > 1.05 && full_buf != null && !crop_overlay_active) trigger_full_res_worker ();
            else rerender_preview ();
        });

        btn_before = new ToggleButton.with_label ("Before (\\)");
        btn_before.focusable = false;
        btn_before.toggled.connect (() => { if (btn_before.active && before_surface == null) build_before_surface (); canvas.queue_draw (); });

        var btn_fit = new Button.with_label ("Fit (X)");
        btn_fit.focusable = false;
        btn_fit.clicked.connect (() => reset_view ());

        bool wide_disp = true;
        var d0 = Gdk.Display.get_default ();
        if (d0 != null && d0.get_monitors ().get_n_items () > 0) {
            var m0 = d0.get_monitors ().get_item (0) as Gdk.Monitor;
            if (m0 != null && m0.get_geometry ().width <= 1380) wide_disp = false;
        }
        btn_left_panel = new ToggleButton.with_label ("Navigator (L)");
        btn_left_panel.focusable = false;
        btn_left_panel.active = wide_disp;
        btn_left_panel.tooltip_text = "Show / hide left Navigator & Info panel (L)";
        btn_left_panel.toggled.connect (() => { if (left_col != null) left_col.visible = btn_left_panel.active; });
        top_bar.append (btn_left_panel);

        btn_filmstrip = new ToggleButton.with_label ("Filmstrip (F)");
        btn_filmstrip.focusable = false;
        btn_filmstrip.active = false;
        btn_filmstrip.toggled.connect (() => {
            filmstrip_revealer.reveal_child = btn_filmstrip.active;
            if (btn_filmstrip.active) rebuild_filmstrip ();
        });
        top_bar.append (btn_filmstrip);

        btn_panel = new ToggleButton.with_label ("Modules (D)");
        btn_panel.focusable = false;
        btn_panel.active = true;
        btn_panel.toggled.connect (() => { side_scroll.get_parent ().visible = btn_panel.active; });

        lbl_gpu = new Label ("GPU: ...");
        lbl_gpu.add_css_class ("dim-label");
        lbl_gpu.add_css_class ("numeric");
        lbl_gpu.width_chars = 10;
        lbl_gpu.xalign = 0.0f;
        lbl_gpu.margin_start = 4;
        start_gpu_monitor ();

        top_bar.append (btn_back);
        top_bar.append (lbl_gpu);
        top_bar.append (lbl_title);
        busy_spinner = new Gtk.Spinner ();
        busy_spinner.visible = false;
        busy_spinner.margin_end = 6;
        top_bar.append (busy_spinner);
        dr_rating_widget = new RatingWidget (0, 120, 22);
        dr_rating_widget.margin_end = 8;
        dr_rating_widget.rating_chosen.connect ((nr) => {
            if (current_index < 0 || current_index >= items.length) return;
            var it = items[current_index];
            it.write_rating (nr);
            sync_paired_rating_in_darkroom (it);
            dr_rating_widget.rating = it.rating;
            dr_rating_widget.queue_draw ();
        });
        top_bar.append (dr_rating_widget);
        top_bar.append (btn_zoom);
        var btn_export = new Button.with_label ("Export");
        btn_export.tooltip_text = "Export image (Ctrl+E)";
        btn_export.clicked.connect (open_export_dialog);
        top_bar.append (btn_export);
        top_bar.append (btn_clip);
        top_bar.append (btn_before);
        top_bar.append (btn_fit);
        top_bar.append (btn_panel);

        var main_hbox = new Box (Orientation.HORIZONTAL, 0);
        main_hbox.vexpand = true;

        canvas = new DrawingArea ();
        canvas.hexpand = true;
        canvas.vexpand = true;
        canvas.focusable = true;
        canvas.set_draw_func (on_draw);

        var right_col = new Box (Orientation.VERTICAL, 0);
        right_col.width_request = 304;
        right_col.hexpand = false;
        right_col.halign = Align.END;

        histogram_area = new DrawingArea ();
        histogram_area.width_request = 304;
        histogram_area.height_request = 82;
        histogram_area.hexpand = false;
        histogram_area.set_draw_func (on_draw_histogram);

        side_scroll = new ScrolledWindow ();
        side_scroll.width_request = 304;
        side_scroll.hexpand = false;
        side_scroll.vexpand = true;
        side_scroll.set_policy (PolicyType.NEVER, PolicyType.AUTOMATIC);
        side_scroll.set_can_focus (false);
        double sw_mx = 0.0, sw_my = 0.0;
        var side_motion = new EventControllerMotion ();
        side_motion.set_propagation_phase (PropagationPhase.CAPTURE);
        side_motion.motion.connect ((x, y) => { sw_mx = x; sw_my = y; });
        side_scroll.add_controller (side_motion);

        var side_wheel = new EventControllerScroll (EventControllerScrollFlags.VERTICAL);
        side_wheel.set_propagation_phase (PropagationPhase.CAPTURE);
        side_wheel.scroll.connect ((dx, dy) => {
            Widget? hit = side_scroll.pick (sw_mx, sw_my, PickFlags.DEFAULT);
            while (hit != null && hit != side_scroll) {
                if (hit is Scale || hit.name == "hue-wheel") return false;
                hit = hit.get_parent ();
            }
            var vadj = side_scroll.get_vadjustment ();
            if (vadj != null) {
                double max_v = double.max (0.0, vadj.upper - vadj.page_size);
                vadj.value = (vadj.value + dy * 54.0).clamp (vadj.lower, max_v);
                return true;
            }
            return false;
        });
        side_scroll.add_controller (side_wheel);
        side_scroll.vadjustment.value_changed.connect (() => {
            if (!updating_ui && !restoring_scroll) {
                var va = side_scroll.vadjustment;
                last_panel_scroll = va.value;
                last_bottom_offset = double.max (0.0, va.upper - va.page_size - va.value);
            }
        });
        side_scroll.vadjustment.notify["upper"].connect (() => {
            var va = side_scroll.vadjustment;
            double max_v = double.max (0.0, va.upper - va.page_size);
            if (restoring_scroll) {
                va.set_value (last_panel_scroll.clamp (0.0, max_v));
            } else if (va.value > max_v) {
                va.set_value (max_v);
                last_panel_scroll = max_v;
            }
        });

        side_box = new Box (Orientation.VERTICAL, 8);
        side_box.width_request = 282;
        side_box.hexpand = false;
        side_box.margin_top = 8;
        side_box.margin_bottom = 260;
        side_box.margin_start = 10;
        side_box.margin_end = 12;
        side_scroll.set_child (side_box);

        var preset_bar = new Box (Orientation.HORIZONTAL, 6);
        preset_bar.margin_top = 6;
        preset_bar.margin_bottom = 6;
        preset_bar.margin_start = 10;
        preset_bar.margin_end = 10;

        preset_drop = new DropDown.from_strings ({ "Preset: Custom / Current" });
        preset_drop.width_request = 122;
        preset_drop.hexpand = false;
        var df = new SignalListItemFactory ();
        df.setup.connect ((o) => { var l = new Label (""); l.xalign = 0.0f; l.ellipsize = Pango.EllipsizeMode.END; l.width_chars = 16; l.max_width_chars = 16; ((ListItem) o).set_child (l); });
        df.bind.connect ((o) => { var li = (ListItem) o; var l = li.get_child () as Label; var s = li.get_item () as StringObject; if (l != null && s != null) l.label = s.string; });
        preset_drop.factory = df;
        preset_drop.notify["selected"].connect (() => {
            if (updating_ui) return;
            int sel = (int) preset_drop.selected;
            if (btn_del_preset != null) btn_del_preset.sensitive = (sel >= 7);
            if (current_index < 0 || current_index >= items.length) return;
            apply_preset (sel);
        });

        var btn_add_preset = new Button.with_label ("+");
        btn_add_preset.tooltip_text = "Save current edits as a custom user preset";
        btn_add_preset.clicked.connect (() => {
            if (current_index < 0 || current_index >= items.length) return;
            var win = this.get_root () as Gtk.Window;
            var dlg = new SavePresetDialog (win, items[current_index]);
            dlg.saved.connect ((preset_name) => {
                reload_presets_dropdown (preset_name);
            });
            dlg.present ();
        });

        btn_del_preset = new Button.with_label ("−");
        btn_del_preset.tooltip_text = "Delete selected custom user preset";
        btn_del_preset.sensitive = false;
        btn_del_preset.clicked.connect (() => {
            int sel = (int) preset_drop.selected;
            int uidx = sel - 7;
            if (uidx < 0 || uidx >= user_presets.length) return;
            FileUtils.unlink (user_presets[uidx].file_path);
            reload_presets_dropdown (null);
        });

        var btn_reset_all = new Button.with_label ("Reset All");
        btn_reset_all.tooltip_text = "Reset all edits on this photo";
        btn_reset_all.clicked.connect (() => {
            if (current_index < 0 || current_index >= items.length) return;
            var it = items[current_index];
            it.reset_to_defaults (unbaked_screen_buf ?? proxy_buf);
            it.sync_layers_to_params ();
            invalidate_baked_geometry (true);
            undo_stack.remove_range (0, undo_stack.length);
            last_undo_key = "";
            last_undo_us = 0;
            refresh_history_ui ();
            roi_surface = null;
            zoom_level = 1.0; pan_x = 0.0; pan_y = 0.0;
            active_mask_module = 0;
            active_module_title = "";
            crop_overlay_active = false;
            wb_pick_active = false;
            set_eyedropper_cursor (false);
            FileUtils.unlink (it.get_sidecar_path ());
            it.is_edited = false;
            updating_ui = true;
            preset_drop.selected = it.is_raw ? 1 : 0;
            btn_del_preset.sensitive = false;
            updating_ui = false;
            scroll_to_active_module ();
            suppress_rerender = true;
            rebuild_module_panels ();
            suppress_rerender = false;
            rebuild_screen_buf_for_crop_async ();
        });

        reload_presets_dropdown (null);

        var btn_mgr_preset = new Button.from_icon_name ("emblem-system-symbolic");
        btn_mgr_preset.tooltip_text = "Manage user presets (Update, Rename, Delete)";
        btn_mgr_preset.clicked.connect (() => {
            var win = this.get_root () as Gtk.Window;
            LabItem? cur = (current_index >= 0 && current_index < items.length) ? items[current_index] : null;
            var mdlg = new ManagePresetsDialog (win, cur);
            mdlg.presets_changed.connect ((sel_name) => {
                reload_presets_dropdown (sel_name);
            });
            mdlg.present ();
        });

        preset_bar.append (preset_drop);
        preset_bar.append (btn_add_preset);
        preset_bar.append (btn_del_preset);
        var btn_undo = new Button.from_icon_name ("edit-undo-symbolic");
        btn_undo.tooltip_text = "Undo last edit step (Ctrl+Z)";
        btn_undo.clicked.connect (() => do_undo ());
        preset_bar.append (btn_mgr_preset);
        preset_bar.append (btn_undo);
        preset_bar.append (btn_reset_all);

        right_col.append (histogram_area);
        right_col.append (new Separator (Orientation.HORIZONTAL));
        right_col.append (preset_bar);
        right_col.append (new Separator (Orientation.HORIZONTAL));
        right_col.append (side_scroll);

        var center_vbox = new Box (Orientation.VERTICAL, 0);
        center_vbox.hexpand = true;
        center_vbox.vexpand = true;
        center_vbox.append (canvas);

        filmstrip_revealer = new Revealer ();
        filmstrip_revealer.transition_type = RevealerTransitionType.SLIDE_UP;
        filmstrip_revealer.transition_duration = 140;
        filmstrip_revealer.reveal_child = false;

        filmstrip_scroll = new ScrolledWindow ();
        filmstrip_scroll.height_request = 92;
        filmstrip_scroll.min_content_height = 92;
        filmstrip_scroll.vexpand = false;
        filmstrip_scroll.set_policy (PolicyType.AUTOMATIC, PolicyType.NEVER);
        filmstrip_box = new Box (Orientation.HORIZONTAL, 6);
        filmstrip_box.margin_top = 6;
        filmstrip_box.margin_bottom = 6;
        filmstrip_box.margin_start = 8;
        filmstrip_box.margin_end = 8;
        filmstrip_scroll.set_child (filmstrip_box);

        var strip_scroll_ctrl = new EventControllerScroll (EventControllerScrollFlags.VERTICAL | EventControllerScrollFlags.HORIZONTAL);
        strip_scroll_ctrl.scroll.connect ((dx, dy) => {
            var hadj = filmstrip_scroll.get_hadjustment ();
            double delta = (dy.abs () > dx.abs ()) ? dy : dx;
            hadj.set_value ((hadj.get_value () + delta * 110.0).clamp (0.0, double.max (0.0, hadj.upper - hadj.page_size)));
            return true;
        });
        filmstrip_scroll.add_controller (strip_scroll_ctrl);
        filmstrip_revealer.set_child (filmstrip_scroll);
        center_vbox.append (filmstrip_revealer);

        left_col = new Box (Orientation.VERTICAL, 8);
        left_col.width_request = 272;
        left_col.hexpand = false;
        left_col.margin_top = 8;
        left_col.margin_bottom = 8;
        left_col.margin_start = 8;
        left_col.margin_end = 8;

        nav_area = new DrawingArea ();
        nav_area.width_request = 256;
        nav_area.height_request = 190;
        nav_area.hexpand = false;
        nav_area.set_draw_func ((area, cr, w, h) => {
            cr.set_source_rgb (0.10, 0.10, 0.11);
            cr.paint ();
            var surf = btn_before.active ? before_surface : rendered_surface;
            if (surf == null) return;
            double sw = (double) surf.get_width ();
            double sh = (double) surf.get_height ();
            if (sw <= 0.0 || sh <= 0.0) return;
            double sc = double.min ((double) w / sw, (double) h / sh);
            double dw = sw * sc, dh = sh * sc;
            double dx = ((double) w - dw) * 0.5, dy = ((double) h - dh) * 0.5;
            cr.save ();
            cr.translate (dx, dy);
            cr.scale (sc, sc);
            cr.set_source_surface (surf, 0.0, 0.0);
            cr.get_source ().set_filter (Cairo.Filter.BILINEAR);
            cr.paint ();
            cr.restore ();

            if (zoom_level > 1.02) {
                double cw = (double) canvas.get_width ();
                double ch = (double) canvas.get_height ();
                double fit = double.min (cw / sw, ch / sh);
                double disp_w = sw * fit * zoom_level;
                double disp_h = sh * fit * zoom_level;
                double img_l = cw * 0.5 + pan_x - disp_w * 0.5;
                double img_t = ch * 0.5 + pan_y - disp_h * 0.5;
                double vx0 = ((-img_l) / disp_w).clamp (0.0, 1.0);
                double vy0 = ((-img_t) / disp_h).clamp (0.0, 1.0);
                double vx1 = ((cw - img_l) / disp_w).clamp (0.0, 1.0);
                double vy1 = ((ch - img_t) / disp_h).clamp (0.0, 1.0);
                double rx = dx + vx0 * dw, ry = dy + vy0 * dh;
                double rw = double.max (4.0, (vx1 - vx0) * dw), rh = double.max (4.0, (vy1 - vy0) * dh);

                cr.save ();
                cr.set_source_rgba (0.0, 0.0, 0.0, 0.52);
                cr.rectangle (dx, dy, dw, dh);
                cr.rectangle (rx, ry, rw, rh);
                cr.set_fill_rule (Cairo.FillRule.EVEN_ODD);
                cr.fill ();
                cr.set_source_rgba (0.0, 0.0, 0.0, 0.85);
                cr.set_line_width (2.4);
                cr.rectangle (rx, ry, rw, rh);
                cr.stroke ();
                cr.set_source_rgba (0.96, 0.96, 0.98, 0.95);
                cr.set_line_width (1.2);
                cr.rectangle (rx, ry, rw, rh);
                cr.stroke ();
                cr.restore ();
            }
        });

        void steer_nav (double mx, double my) {
            var surf = btn_before.active ? before_surface : rendered_surface;
            if (surf == null || zoom_level <= 1.02) return;
            double sw = (double) surf.get_width (), sh = (double) surf.get_height ();
            double w = (double) nav_area.get_width (), h = (double) nav_area.get_height ();
            double sc = double.min (w / sw, h / sh);
            double dw = sw * sc, dh = sh * sc;
            double dx = (w - dw) * 0.5, dy = (h - dh) * 0.5;
            pan_to_normalized_center ((mx - dx) / dw, (my - dy) / dh);
        }
        var nav_clk = new GestureClick ();
        nav_clk.button = 1;
        nav_clk.pressed.connect ((n, x, y) => steer_nav (x, y));
        nav_area.add_controller (nav_clk);
        var nav_drg = new GestureDrag ();
        nav_drg.button = 1;
        double nsx = 0.0, nsy = 0.0;
        nav_drg.drag_begin.connect ((x, y) => { nsx = x; nsy = y; steer_nav (x, y); });
        nav_drg.drag_update.connect ((ox, oy) => steer_nav (nsx + ox, nsy + oy));
        nav_area.add_controller (nav_drg);
        var nav_scr = new EventControllerScroll (EventControllerScrollFlags.VERTICAL);
        nav_scr.scroll.connect ((dx, dy) => {
            if (rendered_surface == null) return false;
            step_zoom_at (canvas.get_width () * 0.5, canvas.get_height () * 0.5, dy < 0);
            return true;
        });
        nav_area.add_controller (nav_scr);

        var info_card = new Box (Orientation.VERTICAL, 5);
        info_card.add_css_class ("card");
        var info_pad = new Box (Orientation.VERTICAL, 4);
        info_pad.margin_top = 8; info_pad.margin_bottom = 8;
        info_pad.margin_start = 10; info_pad.margin_end = 10;
        var lbl_ih = new Label ("<b>Image &amp; Crop Info</b>");
        lbl_ih.use_markup = true; lbl_ih.xalign = 0.0f;
        lbl_info_gear = new Label ("—");
        lbl_info_gear.xalign = 0.0f; lbl_info_gear.wrap = true; lbl_info_gear.add_css_class ("caption");
        lbl_info_exif = new Label ("—");
        lbl_info_exif.xalign = 0.0f; lbl_info_exif.wrap = true; lbl_info_exif.add_css_class ("caption"); lbl_info_exif.add_css_class ("dim-label");
        lbl_info_dims = new Label ("—");
        lbl_info_dims.xalign = 0.0f; lbl_info_dims.wrap = true; lbl_info_dims.add_css_class ("caption"); lbl_info_dims.add_css_class ("numeric");
        info_pad.append (lbl_ih); info_pad.append (lbl_info_gear); info_pad.append (lbl_info_exif); info_pad.append (lbl_info_dims);
        info_card.append (info_pad);

        var qa_card = new Box (Orientation.VERTICAL, 5);
        qa_card.add_css_class ("card");
        var qa_pad = new Box (Orientation.VERTICAL, 6);
        qa_pad.margin_top = 8; qa_pad.margin_bottom = 8;
        qa_pad.margin_start = 10; qa_pad.margin_end = 10;
        var lbl_qh = new Label ("<b>Quick Style Transfer</b>");
        lbl_qh.use_markup = true; lbl_qh.xalign = 0.0f;
        var btn_sc = new Button.with_label ("Selective Copy…");
        btn_sc.tooltip_text = "Copy selected modules (Ctrl+Shift+C)";
        btn_sc.clicked.connect (() => selective_copy_modules ());
        var btn_sp = new Button.with_label ("Selective Paste…");
        btn_sp.tooltip_text = "Paste selected modules (Ctrl+Shift+V)";
        btn_sp.clicked.connect (() => selective_paste_modules ());
        qa_pad.append (lbl_qh); qa_pad.append (btn_sc); qa_pad.append (btn_sp);
        qa_card.append (qa_pad);

        var hist_card = new Box (Orientation.VERTICAL, 5);
        hist_card.add_css_class ("card");
        hist_card.vexpand = true;
        var hist_pad = new Box (Orientation.VERTICAL, 6);
        hist_pad.margin_top = 8; hist_pad.margin_bottom = 8;
        hist_pad.margin_start = 10; hist_pad.margin_end = 10;
        var lbl_hh = new Label ("<b>Edit History</b>");
        lbl_hh.use_markup = true; lbl_hh.xalign = 0.0f;
        var hist_scroll = new ScrolledWindow ();
        hist_scroll.vexpand = true;
        hist_scroll.set_policy (PolicyType.NEVER, PolicyType.AUTOMATIC);
        history_list_box = new Box (Orientation.VERTICAL, 3);
        hist_scroll.set_child (history_list_box);
        hist_pad.append (lbl_hh);
        hist_pad.append (hist_scroll);
        hist_card.append (hist_pad);

        left_col.append (nav_area);
        left_col.append (info_card);
        left_col.append (qa_card);
        left_col.append (hist_card);
        left_col.visible = btn_left_panel.active;

        main_hbox.append (left_col);
        main_hbox.append (new Separator (Orientation.VERTICAL));
        main_hbox.append (center_vbox);
        main_hbox.append (new Separator (Orientation.VERTICAL));
        main_hbox.append (right_col);

        busy_bar = new ProgressBar ();
        busy_bar.visible = false;
        busy_bar.add_css_class ("osd");

        this.append (top_bar);
        this.append (busy_bar);
        this.append (new Separator (Orientation.HORIZONTAL));
        this.append (main_hbox);

        setup_canvas_controllers ();
    }

    public void refresh_preview_resolution () {
        if (screen_buf != null && full_buf == null) {
            var sc_only = screen_buf.downsample (get_effective_preview_edge ());
            if (sc_only != null) { screen_buf = (owned) sc_only; proxy_buf = screen_buf; rerender_preview (); }
        }
        if (full_buf != null && current_index >= 0 && current_index < items.length) {
            int base_e = get_effective_preview_edge ();
            var ub = full_buf.downsample (base_e);
            if (ub != null) {
                if (full_worker_busy || preview_worker_busy) retired_bufs += (owned) unbaked_screen_buf;
                unbaked_screen_buf = (owned) ub;
            }
            var it = items[current_index];
            bool has_g = (it.params.geom_enabled && (Math.fabs (it.params.rotate_deg) > 0.01f || Math.fabs (it.params.persp_v) > 0.001f || Math.fabs (it.params.persp_h) > 0.001f));
            if (it.params.crop_enabled || has_g) {
                rebuild_screen_buf_for_crop_async ();
            } else {
                var hq_sc = full_buf.downsample (base_e);
                if (hq_sc != null) {
                    if (full_worker_busy || preview_worker_busy) retired_bufs += (owned) screen_buf;
                    screen_buf = (owned) hq_sc;
                    proxy_buf = screen_buf;
                    rerender_preview ();
                }
            }
        }
    }

    public string? get_current_file_path () {
        return (current_index >= 0 && current_index < items.length) ? items[current_index].file_path : null;
    }

    private void flush_pending_sidecar () {
        if (save_timer_id != 0) {
            Source.remove (save_timer_id);
            save_timer_id = 0;
            if (current_index >= 0 && current_index < items.length) {
                items[current_index].is_edited = true;
                items[current_index].save_sidecar ();
            }
        }
    }

    public void release_heavy_buffers () {
        flush_pending_sidecar ();
        ++load_gen;
        if (fast_load_tid != 0) { Source.remove (fast_load_tid); fast_load_tid = 0; }
        if (full_load_tid != 0) { Source.remove (full_load_tid); full_load_tid = 0; }
        if (ai_reload_tid != 0) { Source.remove (ai_reload_tid); ai_reload_tid = 0; }
        ++ai_reload_gen;
        if (full_timer_id != 0) { Source.remove (full_timer_id); full_timer_id = 0; }
        bool any_w = (preview_worker_busy || full_worker_busy || ai_worker_running || AtomicInt.get (ref active_fast_loads) > 0 || AtomicInt.get (ref active_full_loads) > 0);
        if (full_buf != null) { if (any_w) retired_bufs += (owned) full_buf; else full_buf = null; }
        if (baked_full_buf != null) { if (any_w) retired_bufs += (owned) baked_full_buf; else baked_full_buf = null; }
        if (hq_buf != null) { if (any_w) retired_bufs += (owned) hq_buf; else hq_buf = null; }
        if (screen_buf != null) { if (any_w) retired_bufs += (owned) screen_buf; else screen_buf = null; }
        if (unbaked_screen_buf != null) { if (any_w) retired_bufs += (owned) unbaked_screen_buf; else unbaked_screen_buf = null; }
        proxy_buf = null;
        active_render_buf = null;
        if (render_timer_id != 0) { Source.remove (render_timer_id); render_timer_id = 0; }
        if (sharp_timer_id != 0) { Source.remove (sharp_timer_id); sharp_timer_id = 0; }
        if (save_timer_id != 0) { Source.remove (save_timer_id); save_timer_id = 0; }
        rendered_surface = null;
        roi_surface = null;
        before_surface = null;
        PhotoLabEngine.release_gpu_cache ();
    }

    public void clear_session () {
        ++bg_render_gen;
        if (render_timer_id != 0) { Source.remove (render_timer_id); render_timer_id = 0; }
        if (full_timer_id != 0) { Source.remove (full_timer_id); full_timer_id = 0; }
        items = {};
        current_index = -1;
        bool any_w2 = (preview_worker_busy || full_worker_busy || ai_worker_running || AtomicInt.get (ref active_fast_loads) > 0 || AtomicInt.get (ref active_full_loads) > 0);
        if (full_buf != null) { if (any_w2) retired_bufs += (owned) full_buf; else full_buf = null; }
        if (baked_full_buf != null) { if (any_w2) retired_bufs += (owned) baked_full_buf; else baked_full_buf = null; }
        if (hq_buf != null) { if (any_w2) retired_bufs += (owned) hq_buf; else hq_buf = null; }
        if (screen_buf != null) { if (any_w2) retired_bufs += (owned) screen_buf; else screen_buf = null; }
        if (unbaked_screen_buf != null) { if (any_w2) retired_bufs += (owned) unbaked_screen_buf; else unbaked_screen_buf = null; }
        proxy_buf = null;
        active_render_buf = null;
        rendered_surface = null;
        before_surface = null;
        roi_surface = null;
        roi_active = false;
        using_full_res = false;
        using_native_full = false;
        strip_folder_sig = "";
        strip_buttons = {};
        lbl_title.set_markup ("<b>Darkroom</b>");
        Widget? ch = side_box.get_first_child ();
        while (ch != null) { var nx = ch.get_next_sibling (); side_box.remove (ch); ch = nx; }
        Widget? fch = filmstrip_box.get_first_child ();
        while (fch != null) { var nx = fch.get_next_sibling (); filmstrip_box.remove (fch); fch = nx; }
        canvas.queue_draw ();
    }

    public void open_items (LabItem[] all_items, int index) {
        this.items = all_items;
        zoom_level = 1.0;
        zoom_step = 0;
        pan_x = 0.0;
        pan_y = 0.0;
        drag_last_x = 0.0;
        drag_last_y = 0.0;
        btn_zoom.label = get_fit_zoom_label ();
        using_full_res = false;
        using_native_full = false;
        roi_active = false;
        roi_surface = null;
        load_index (index);
    }

    private string format_exif_summary (string path) {
        if (!FileUtils.test (path, FileTest.EXISTS)) return "";
        try {
            var meta = new GExiv2.Metadata ();
            meta.open_path (path);
            string[] parts = {};
            int ew = meta.has_tag ("Exif.Photo.PixelXDimension") ? (int) meta.get_tag_long ("Exif.Photo.PixelXDimension") : 0;
            int eh = meta.has_tag ("Exif.Photo.PixelYDimension") ? (int) meta.get_tag_long ("Exif.Photo.PixelYDimension") : 0;
            if (ew <= 0 || eh <= 0) {
                ew = meta.has_tag ("Exif.Image.ImageWidth") ? (int) meta.get_tag_long ("Exif.Image.ImageWidth") : meta.get_pixel_width ();
                eh = meta.has_tag ("Exif.Image.ImageLength") ? (int) meta.get_tag_long ("Exif.Image.ImageLength") : meta.get_pixel_height ();
            }
            int fo = read_exif_orient_tag (path);
            bool rot90 = (fo == 5 || fo == 6 || fo == 7 || fo == 8);
            int rw = rot90 ? eh : ew;
            int rh = rot90 ? ew : eh;
            if (rw > 0 && rh > 0) parts += @"$rw × $rh px";

            double fl = meta.get_focal_length ();
            if (fl > 0.0) {
                parts += "%.1f mm".printf (fl).replace (",", ".");
            }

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
            if (fn > 0.0) {
                parts += (Math.fabs (fn - Math.round (fn)) < 0.05) ? @"F$((int) Math.round (fn))" : "F%.1f".printf (fn).replace (",", ".");
            }

            int iso = meta.get_iso_speed ();
            if (iso > 0) {
                parts += @"ISO $iso";
            }

            if (parts.length == 0) return "";
            return "  <span alpha='72%'>·  " + Markup.escape_text (string.joinv (" · ", parts)) + "</span>";
        } catch (Error e) {}
        return "";
    }

    private uint ai_reload_tid = 0;
    private uint ai_reload_gen = 0;
    private uint busy_anim_tid = 0;
    private bool ai_reload_busy = false;
    private bool ai_worker_running = false;
    private bool ai_worker_pending = false;
    private bool ai_pending_reuse = false;
    private uint fast_load_tid = 0;
    private int active_fast_loads = 0;
    private uint full_load_tid = 0;
    private int active_full_loads = 0;
    private int active_bake_jobs = 0;

    private static void eval_hz_rgb (double deg, out double r, out double g, out double b) {
        double d = ((deg % 360.0) + 360.0) % 360.0;
        double[] stops = { 0.0, 50.4, 90.0, 144.0, 205.2, 266.4, 324.0, 360.0 };
        double[] cr_v  = { 0.95, 0.98, 0.95, 0.18, 0.12, 0.20, 0.88, 0.95 };
        double[] cg_v  = { 0.15, 0.45, 0.90, 0.85, 0.85, 0.35, 0.20, 0.15 };
        double[] cb_v  = { 0.25, 0.10, 0.12, 0.25, 0.90, 0.98, 0.85, 0.25 };
        r = 0.95; g = 0.15; b = 0.25;
        for (int i = 0; i < 7; i++) {
            if (d >= stops[i] && d <= stops[i + 1]) {
                double t = (d - stops[i]) / (stops[i + 1] - stops[i]);
                r = cr_v[i] + (cr_v[i + 1] - cr_v[i]) * t;
                g = cg_v[i] + (cg_v[i + 1] - cg_v[i]) * t;
                b = cb_v[i] + (cb_v[i + 1] - cb_v[i]) * t;
                break;
            }
        }
    }

    private static void draw_hue_ring (Cairo.Context cr, int w, int h, PhotoLabEngine.ModuleMask m) {
        double cx = w * 0.5, cy = h * 0.5, r_out = double.min (w, h) * 0.45, rw = 18.0;
        double r_mid = r_out - rw * 0.5, r_in = r_out - rw, step_rad = (2.0 * Math.PI) / 180.0;
        cr.set_line_width (rw);
        for (int i = 0; i < 180; i++) {
            double rr, gg, bb;
            eval_hz_rgb ((360.0 * i) / 180.0, out rr, out gg, out bb);
            double a0 = -Math.PI * 0.5 + i * step_rad - 0.008;
            cr.set_source_rgb (rr, gg, bb); cr.arc (cx, cy, r_mid, a0, a0 + step_rad + 0.016); cr.stroke ();
        }
        double c_rad = -Math.PI * 0.5 + (m.hz_center / 180.0) * Math.PI;
        double w_rad = (m.hz_width / 180.0) * Math.PI, f_rad = ((m.hz_feather * 60.0) / 180.0) * Math.PI;
        if (w_rad + f_rad < Math.PI - 0.01) {
            cr.set_source_rgba (0.08, 0.08, 0.09, 0.58); cr.set_line_width (rw + 1.0);
            cr.arc (cx, cy, r_mid, c_rad + w_rad + f_rad, c_rad + 2.0 * Math.PI - w_rad - f_rad); cr.stroke ();
        }
        cr.set_source_rgba (1.0, 1.0, 1.0, 0.32); cr.set_line_width (rw + 4.0);
        if (w_rad + f_rad >= Math.PI - 0.01) cr.arc (cx, cy, r_mid, 0, 2.0 * Math.PI);
        else cr.arc (cx, cy, r_mid, c_rad - w_rad - f_rad, c_rad + w_rad + f_rad);
        cr.stroke ();
        cr.set_source_rgba (1.0, 1.0, 1.0, 0.95); cr.set_line_width (2.2);
        cr.arc (cx, cy, r_out + 1.5, c_rad - w_rad, c_rad + w_rad); cr.stroke ();
        cr.arc (cx, cy, r_in - 1.5, c_rad - w_rad, c_rad + w_rad); cr.stroke ();
        double hx = cx + Math.cos (c_rad) * r_mid, hy = cy + Math.sin (c_rad) * r_mid, sr, sg, sb;
        eval_hz_rgb (m.hz_center, out sr, out sg, out sb);
        cr.set_source_rgb (sr, sg, sb); cr.arc (hx, hy, 7.5, 0, 2.0 * Math.PI); cr.fill ();
        cr.set_source_rgba (1.0, 1.0, 1.0, 1.0); cr.set_line_width (2.4); cr.arc (hx, hy, 7.5, 0, 2.0 * Math.PI); cr.stroke ();
        cr.set_source_rgba (sr, sg, sb, 0.25); cr.arc (cx, cy, r_in - 8.0, 0, 2.0 * Math.PI); cr.fill ();
        cr.set_source_rgba (sr, sg, sb, 0.85); cr.set_line_width (1.8); cr.arc (cx, cy, r_in - 8.0, 0, 2.0 * Math.PI); cr.stroke ();
        cr.select_font_face ("Sans", Cairo.FontSlant.NORMAL, Cairo.FontWeight.BOLD); cr.set_font_size (12.0);
        string lbl = @"$((int) Math.round (m.hz_center))° ± $((int) Math.round (m.hz_width))°";
        Cairo.TextExtents ext; cr.text_extents (lbl, out ext);
        cr.set_source_rgba (0.96, 0.96, 0.98, 0.96);
        cr.move_to (cx - ext.width * 0.5 - ext.x_bearing, cy + ext.height * 0.5); cr.show_text (lbl);
    }

    private void start_smooth_busy_bar (double start_frac = 0.03, double speed = 0.015) {
        if (busy_anim_tid != 0) { Source.remove (busy_anim_tid); busy_anim_tid = 0; }
        busy_spinner.visible = true;
        busy_spinner.spinning = true;
    }

    private void finish_smooth_busy_bar () {
        if (busy_anim_tid != 0) { Source.remove (busy_anim_tid); busy_anim_tid = 0; }
        if (ai_reload_busy || AtomicInt.get (ref active_full_loads) > 0 || AtomicInt.get (ref active_bake_jobs) > 0) return;
        busy_spinner.spinning = false;
        busy_spinner.visible = false;
    }

    private void schedule_ai_reload (bool reuse_orig = false) {
        uint my_ai_gen = ++ai_reload_gen;
        if (ai_reload_tid != 0) { Source.remove (ai_reload_tid); ai_reload_tid = 0; }
        ai_reload_busy = true;
        start_smooth_busy_bar ();
        ai_reload_tid = Timeout.add (reuse_orig ? 120 : 260, () => {
            ai_reload_tid = 0;
            if (current_index < 0 || current_index >= items.length) { ai_reload_busy = false; finish_smooth_busy_bar (); return false; }
            if (ai_worker_running) {
                ai_worker_pending = true;
                ai_pending_reuse = reuse_orig;
                return false;
            }
            ai_worker_running = true;
            var cur = items[current_index];
            cur.sync_layers_to_params ();
            PhotoLabEngine.Params lp = cur.params;
            if (reuse_orig && full_buf != null) lp.ai_denoise_strength = 2.0f;
            int eo = cur.resolve_effective_orientation ();
            string pth = cur.file_path;
            uint gn = load_gen;
            new Thread<void*> ("pl-ai-reload", () => {
                var fb = PhotoLabEngine.ImageBuffer.load_with_params (pth, 0, eo, ref lp, false);
                if (fb != null && reuse_orig && full_buf != null) fb.adopt_orig_from (full_buf);
                PhotoLabEngine.ImageBuffer? hqb = null;
                PhotoLabEngine.ImageBuffer? scb = null;
                if (fb != null && my_ai_gen == ai_reload_gen && gn == load_gen) {
                    hqb = fb.downsample (2560);
                    scb = fb.downsample (get_effective_preview_edge ());
                }
                Idle.add (() => {
                    ai_worker_running = false;

                    if (gn != load_gen || fb == null) {
                        if (ai_worker_pending) {
                            ai_worker_pending = false;
                            schedule_ai_reload (ai_pending_reuse);
                        } else {
                            ai_reload_busy = false;
                            finish_smooth_busy_bar ();
                        }
                        return false;
                    }
                    invalidate_baked_geometry (false);
                    bool busy_ai = (preview_worker_busy || full_worker_busy || ai_worker_running || AtomicInt.get (ref active_fast_loads) > 0 || AtomicInt.get (ref active_full_loads) > 0);
                    if (full_buf != null) { if (busy_ai) retired_bufs += (owned) full_buf; else full_buf = null; }
                    if (hq_buf != null) { if (busy_ai) retired_bufs += (owned) hq_buf; else hq_buf = null; }
                    if (screen_buf != null) { if (busy_ai) retired_bufs += (owned) screen_buf; else screen_buf = null; }
                    if (unbaked_screen_buf != null) { if (busy_ai) retired_bufs += (owned) unbaked_screen_buf; else unbaked_screen_buf = null; }
                    full_buf = (owned) fb;
                    if (!any_workers_active () && retired_bufs.length > 0) { retired_bufs = {}; PhotoLabEngine.trim_heap (); }
                    hq_buf = (owned) hqb;
                    screen_buf = (owned) scb;
                    if (screen_buf != null) unbaked_screen_buf = screen_buf.downsample (get_effective_preview_edge ());
                    proxy_buf = full_buf;
                    if (render_timer_id != 0) { Source.remove (render_timer_id); render_timer_id = 0; }
                    if (full_timer_id != 0) { Source.remove (full_timer_id); full_timer_id = 0; }
                    bool has_g = (current_index >= 0 && current_index < items.length) &&
                                 ((items[current_index].params.crop_enabled && (items[current_index].params.crop_w < 0.999f || items[current_index].params.crop_h < 0.999f || items[current_index].params.crop_x > 0.001f || items[current_index].params.crop_y > 0.001f)) ||
                                  (items[current_index].params.geom_enabled && (Math.fabs (items[current_index].params.rotate_deg) > 0.01 || Math.fabs (items[current_index].params.persp_v) > 0.01 || Math.fabs (items[current_index].params.persp_h) > 0.01)));
                    if (has_g) {
                        rebuild_screen_buf_for_crop_async ();
                    } else if (zoom_level > 1.05 && !crop_overlay_active) {
                        full_worker_dirty = true;
                        trigger_full_res_worker ();
                    } else {
                        rerender_preview ();
                    }
                    if (ai_worker_pending) {
                        ai_worker_pending = false;
                        schedule_ai_reload (ai_pending_reuse);
                    } else {
                        ai_reload_busy = false;
                        finish_smooth_busy_bar ();
                    }
                    return false;
                });
                return null;
            });
            return false;
        });
    }

    private void get_real_image_dims (out double out_w, out double out_h) {
        if (full_buf != null) {
            int fw_b = full_buf.get_width ();
            int fh_b = full_buf.get_height ();
            if ((fw_b & 1) == 1) fw_b++;
            if ((fh_b & 1) == 1) fh_b++;
            real_sensor_w = fw_b;
            real_sensor_h = fh_b;
        }
        if (real_sensor_w > 0 && real_sensor_h > 0) {
            out_w = (double) real_sensor_w;
            out_h = (double) real_sensor_h;
            return;
        }
        out_w = (rendered_surface != null) ? (double) rendered_surface.get_width () : 1600.0;
        out_h = (rendered_surface != null) ? (double) rendered_surface.get_height () : 1066.0;
    }

    private void update_crop_panel_label (LabItem it) {
        if (crop_px_lbl == null) return;
        double fw, fh;
        get_real_image_dims (out fw, out fh);
        int cw = int.max (1, (int) Math.round (it.params.crop_w * fw));
        int ch = int.max (1, (int) Math.round (it.params.crop_h * fh));
        double mpx = (cw * (double) ch) / 1000000.0;
        crop_px_lbl.label = @"Output crop: $cw × $ch px (%.1f Mpx)".printf (mpx);
        if (lbl_info_dims != null) lbl_info_dims.label = @"Sensor: $((int) Math.round (fw)) × $((int) Math.round (fh)) px\nOutput: $cw × $ch px (%.1f Mpx)".printf (mpx);
    }

    private double get_crop_base_aspect (uint idx) {
        if (idx == 1) return 1.5;              /* 3:2 (10x15) */
        if (idx == 2) return 4.0 / 3.0;        /* 4:3 */
        if (idx == 3) return 1.25;             /* 5:4 (8x10) */
        if (idx == 4) return 1.4;              /* 7:5 (13x18) */
        if (idx == 5) return Math.sqrt (2.0);  /* ISO A4 / A5 */
        if (idx == 6) return 16.0 / 9.0;       /* 16:9 */
        if (idx == 7) return 1.0;              /* 1:1 */
        return 0.0;
    }

    public static int get_effective_preview_edge () {
        if (darkroom_preview_mode == 1) return 3200;
        if (darkroom_preview_mode == 2) return 1600;
        if (darkroom_preview_mode == 3) return 1200;
        if (darkroom_preview_mode == 4) return 800;
        var disp = Gdk.Display.get_default ();
        if (disp != null) {
            var mons = disp.get_monitors ();
            int max_phys = 0;
            for (uint i = 0; i < mons.get_n_items (); i++) {
                var m = mons.get_item (i) as Gdk.Monitor;
                if (m != null) {
                    int pw = m.get_geometry ().width * m.get_scale_factor ();
                    int ph = m.get_geometry ().height * m.get_scale_factor ();
                    max_phys = int.max (max_phys, int.max (pw, ph));
                }
            }
            if (max_phys >= 2800) return 3200;
            if (max_phys >= 1800) return 1600;
            if (max_phys > 0) return 1200;
        }
        return 1600;
    }

    private bool any_workers_active () {
        return preview_worker_busy || full_worker_busy || ai_worker_running ||
               AtomicInt.get (ref active_fast_loads) > 0 ||
               AtomicInt.get (ref active_full_loads) > 0 ||
               AtomicInt.get (ref active_bake_jobs) > 0;
    }

    private void retire_all_heavy_buffers () {
        bool busy = any_workers_active ();
        if (full_buf != null) { if (busy) retired_bufs += (owned) full_buf; else full_buf = null; }
        if (baked_full_buf != null) { if (busy) retired_bufs += (owned) baked_full_buf; else baked_full_buf = null; }
        if (hq_buf != null) { if (busy) retired_bufs += (owned) hq_buf; else hq_buf = null; }
        if (screen_buf != null) { if (busy) retired_bufs += (owned) screen_buf; else screen_buf = null; }
        if (unbaked_screen_buf != null) { if (busy) retired_bufs += (owned) unbaked_screen_buf; else unbaked_screen_buf = null; }
        if (!busy && retired_bufs.length > 0) { retired_bufs = {}; PhotoLabEngine.trim_heap (); }
    }

    private void sync_cropped_filmstrip_thumb (int item_idx) {
        if (rendered_surface == null || item_idx < 0 || item_idx >= items.length) return;
        var it = items[item_idx];
        int sw = rendered_surface.get_width ();
        int sh = rendered_surface.get_height ();
        if (sw <= 0 || sh <= 0) return;
        double cx = (crop_overlay_active && it.params.crop_enabled) ? ((double) it.params.crop_x).clamp (0.0, 0.95) : 0.0;
        double cy = (crop_overlay_active && it.params.crop_enabled) ? ((double) it.params.crop_y).clamp (0.0, 0.95) : 0.0;
        double cw = (crop_overlay_active && it.params.crop_enabled) ? ((double) it.params.crop_w).clamp (0.05, 1.0 - cx) : 1.0;
        double ch = (crop_overlay_active && it.params.crop_enabled) ? ((double) it.params.crop_h).clamp (0.05, 1.0 - cy) : 1.0;
        double crop_w_px = sw * cw;
        double crop_h_px = sh * ch;
        double scale = double.min (240.0 / crop_w_px, 180.0 / crop_h_px);
        int tw = int.max (1, (int) Math.round (crop_w_px * scale));
        int th = int.max (1, (int) Math.round (crop_h_px * scale));
        var small = new Cairo.ImageSurface (Cairo.Format.ARGB32, tw, th);
        var cr = new Cairo.Context (small);
        cr.scale ((double) tw / crop_w_px, (double) th / crop_h_px);
        cr.set_source_surface (rendered_surface, -cx * sw, -cy * sh);
        cr.paint ();
        small.flush ();
        int stride = small.get_stride ();
        unowned uint8[] raw = small.get_data ();
        uint8[] copy = new uint8[stride * th];
        Memory.copy (copy, raw, stride * th);
        var tex = new Gdk.MemoryTexture (tw, th, Gdk.MemoryFormat.B8G8R8A8_PREMULTIPLIED, new Bytes.take ((owned) copy), stride);
        it.thumb_texture = tex;
        if (item_idx < strip_buttons.length) {
            var pic = strip_buttons[item_idx].get_child () as Picture;
            if (pic != null) { pic.set_paintable (tex); pic.queue_draw (); }
            strip_buttons[item_idx].queue_draw ();
            if (filmstrip_box != null) filmstrip_box.queue_draw ();
        }
    }

    private void load_index (int idx) {
        if (idx < 0 || idx >= items.length) return;
        if (current_index >= 0 && current_index < items.length && current_index != idx && crop_overlay_active && items[current_index].params.crop_enabled) {
            sync_cropped_filmstrip_thumb (current_index);
        }
        flush_pending_sidecar ();
        rendered_surface = null;
        roi_surface = null;
        roi_active = false;
        using_full_res = false;
        using_native_full = false;
        current_index = idx;
        last_undo_key = "";
        last_undo_us = 0;
        zoom_level = 1.0; zoom_step = 0; pan_x = 0.0; pan_y = 0.0;
        if (btn_zoom != null) btn_zoom.label = "Fit (Z)";
        var it = items[current_index];
        crop_ratio_idx = it.crop_ratio_idx;
        crop_flipped = it.crop_flipped;
        double base_ar0 = get_crop_base_aspect (crop_ratio_idx);
        crop_aspect = (base_ar0 > 0.01) ? (crop_flipped ? (1.0 / base_ar0) : base_ar0) : 0.0;
        if (preset_drop != null) {
            updating_ui = true;
            preset_drop.selected = (!it.is_edited && it.is_raw) ? 1 : 0;
            if (btn_del_preset != null) btn_del_preset.sensitive = false;
            updating_ui = false;
        }
        string exif_str = format_exif_summary (it.file_path);
        lbl_title.set_markup (@"<b>[$(current_index + 1) / $(items.length)]  $(Markup.escape_text (it.file_name))</b>$exif_str");
        if (lbl_info_gear != null && lbl_info_exif != null) {
            string[] lines = it.exif_tooltip.split ("\n");
            lbl_info_gear.label = (lines.length >= 3) ? lines[2] : it.file_name;
            lbl_info_exif.label = (lines.length >= 2) ? lines[1] : "";
        }
        if (dr_rating_widget != null) { dr_rating_widget.rating = it.rating; dr_rating_widget.queue_draw (); }

        int eff_orient = it.resolve_effective_orientation ();
        real_sensor_w = 0; real_sensor_h = 0;
        try {
            var m_dim = new GExiv2.Metadata ();
            m_dim.open_path (it.file_path);
            int ew = m_dim.has_tag ("Exif.Photo.PixelXDimension") ? (int) m_dim.get_tag_long ("Exif.Photo.PixelXDimension") : 0;
            int eh = m_dim.has_tag ("Exif.Photo.PixelYDimension") ? (int) m_dim.get_tag_long ("Exif.Photo.PixelYDimension") : 0;
            if (ew <= 0 || eh <= 0) {
                ew = m_dim.has_tag ("Exif.Image.ImageWidth") ? (int) m_dim.get_tag_long ("Exif.Image.ImageWidth") : m_dim.get_pixel_width ();
                eh = m_dim.has_tag ("Exif.Image.ImageLength") ? (int) m_dim.get_tag_long ("Exif.Image.ImageLength") : m_dim.get_pixel_height ();
            }
            if (ew > 0 && eh > 0) {
                bool rot90 = (eff_orient == 5 || eff_orient == 6 || eff_orient == 7 || eff_orient == 8);
                real_sensor_w = rot90 ? eh : ew;
                real_sensor_h = rot90 ? ew : eh;
            }
        } catch (Error e) {}
        uint my_gen = ++load_gen;
        if (full_load_tid != 0) { Source.remove (full_load_tid); full_load_tid = 0; }
        if (full_timer_id != 0) { Source.remove (full_timer_id); full_timer_id = 0; }
        rendered_surface = null;
        roi_surface = null;
        before_surface = null;
        retire_all_heavy_buffers ();
        proxy_buf = null;
        canvas.queue_draw ();
        it.sync_layers_to_params ();
        if (it.params.ai_denoise_mode == 2) {
            PhotoLabEngine.set_ai_progress (0.02f);
            start_smooth_busy_bar ();
        } else {
            start_smooth_busy_bar (0.05, 0.045);
        }
        string bg_path = it.file_path;
        it.sync_layers_to_params ();
        PhotoLabEngine.Params load_p = it.params;
        if (fast_load_tid != 0) { Source.remove (fast_load_tid); fast_load_tid = 0; }
        fast_load_tid = Timeout.add (55, () => {
            if (my_gen != load_gen) { fast_load_tid = 0; return false; }
            if (AtomicInt.get (ref active_fast_loads) >= 1) {
                return true;
            }
            fast_load_tid = 0;
            AtomicInt.inc (ref active_fast_loads);
            new Thread<void*> ("pl-fast-load", () => {
                PhotoLabEngine.Params fast_p = load_p;
                if (fast_p.ai_denoise_mode == 2) fast_p.ai_denoise_mode = 0;
                var sb = PhotoLabEngine.ImageBuffer.load_with_params (bg_path, get_effective_preview_edge (), eff_orient, ref fast_p, false);
                AtomicInt.dec_and_test (ref active_fast_loads);
                Idle.add (() => {
                if (my_gen != load_gen) { if (any_workers_active ()) retired_bufs += (owned) sb; else sb = null; return false; }
                if (screen_buf != null) { if (any_workers_active ()) retired_bufs += (owned) screen_buf; else screen_buf = null; }
                screen_buf = (owned) sb;
                proxy_buf = screen_buf;
                if (it.is_raw && it.auto_agx_pending && screen_buf != null) {
                    PhotoLabEngine.Params.compute_auto_agx (screen_buf, ref it.params);
                    it.auto_agx_pending = false;
                }
                if (ai_prof_lbl != null && screen_buf != null) {
                    if (!it.is_raw) {
                        ai_prof_lbl.label = "JPEG opened — select the .CR3/.RAW file for AI Sensor Denoise";
                    } else {
                        char[] pb = new char[256];
                        screen_buf.get_ai_profile_info (pb);
                        ai_prof_lbl.label = (string) pb;
                    }
                }
                if (load_p.ai_denoise_mode != 2) finish_smooth_busy_bar ();
                clamp_pan ();
                if (btn_before.active) build_before_surface ();
                rerender_preview ();
                if (zoom_level <= 1.02 && btn_zoom != null) btn_zoom.label = get_fit_zoom_label ();
                if (should_defer_full_in_fit () && zoom_level <= 1.05) return false;
                if (full_load_tid != 0) { Source.remove (full_load_tid); full_load_tid = 0; }
                full_load_tid = Timeout.add (180, () => {
                    if (my_gen != load_gen) { full_load_tid = 0; return false; }
                    if (AtomicInt.get (ref active_full_loads) >= 1) {
                        return true;
                    }
                    full_load_tid = 0;
                    AtomicInt.inc (ref active_full_loads);
                    start_smooth_busy_bar ();
                    new Thread<void*> ("pl-full-load", () => {
                        var fb = PhotoLabEngine.ImageBuffer.load_with_params (bg_path, 0, eff_orient, ref load_p, false);
                        PhotoLabEngine.ImageBuffer? sc_bg = null;
                        if (fb != null && my_gen == load_gen) {
                            if (load_p.ai_denoise_mode == 2) PhotoLabEngine.set_ai_progress (0.96f);
                            int fw_cur = fb.get_width (), fh_cur = fb.get_height (), long_cur = int.max (fw_cur, fh_cur);
                            double min_c = load_p.crop_enabled ? double.max (0.08, double.min ((double) load_p.crop_w, (double) load_p.crop_h)) : 1.0;
                            int base_e = get_effective_preview_edge (), req_sc = (int) Math.round ((double) base_e / min_c);
                            int max_disp = int.min (3200, base_e * 2); int cap_sc = int.min (long_cur - 1, int.max (base_e, int.min (max_disp, req_sc)));
                            if (cap_sc > 0 && long_cur > cap_sc) sc_bg = fb.downsample (cap_sc);
                        }
                        AtomicInt.dec_and_test (ref active_full_loads);
                        uint ai_g_snap = ai_reload_gen;
                        Idle.add (() => {
                            if (!any_workers_active () && retired_bufs.length > 0) { retired_bufs = {}; PhotoLabEngine.trim_heap (); }
                            if (my_gen != load_gen || ai_g_snap != ai_reload_gen) { fb = null; sc_bg = null; return false; }
                            bool busy_fl = (preview_worker_busy || full_worker_busy || ai_worker_running || AtomicInt.get (ref active_fast_loads) > 0 || AtomicInt.get (ref active_full_loads) > 0);
                            if (full_buf != null) { if (busy_fl) retired_bufs += (owned) full_buf; else full_buf = null; }
                            if (hq_buf != null) { if (busy_fl) retired_bufs += (owned) hq_buf; else hq_buf = null; }
                            full_buf = (owned) fb; hq_buf = null;
                            if (sc_bg != null) {
                                if (busy_fl && screen_buf != null) retired_bufs += (owned) screen_buf;
                                screen_buf = (owned) sc_bg;
                                var ub_init = screen_buf.downsample (get_effective_preview_edge ());
                                if (ub_init != null) {
                                    if (busy_fl && unbaked_screen_buf != null) retired_bufs += (owned) unbaked_screen_buf;
                                    unbaked_screen_buf = (owned) ub_init;
                                }
                            }
                            if (hq_buf != null) proxy_buf = hq_buf;
                            if (current_index >= 0 && current_index < items.length) update_crop_panel_label (items[current_index]);
                            if (crop_overlay_active) canvas.queue_draw ();
                            if (full_buf != null && current_index >= 0 && current_index < items.length) {
                                var cur_p0 = items[current_index].params;
                                bool hg_init = (cur_p0.geom_enabled && (Math.fabs (cur_p0.rotate_deg) > 0.01f || Math.fabs (cur_p0.persp_v) > 0.001f || Math.fabs (cur_p0.persp_h) > 0.001f));
                                if (cur_p0.crop_enabled || hg_init) rebuild_screen_buf_for_crop_async ();
                                else {
                                    proxy_buf = (zoom_level > 1.05 || screen_buf == null) ? full_buf : screen_buf;
                                    rerender_preview ();
                                    if (zoom_level <= 1.02 && btn_zoom != null) btn_zoom.label = get_fit_zoom_label ();
                                }
                            }
                            finish_smooth_busy_bar ();
                            return false;
                        });
                        return null;
                    });
                    return false;
                });
                return false;
            });
                return null;
            });
            return false;
        });
        rebuild_module_panels ();
        refresh_history_ui ();
        if (filmstrip_revealer.reveal_child) { rebuild_filmstrip (); scroll_filmstrip_to_current (); }
        canvas.grab_focus ();
        if (last_panel_scroll > 0.0 && side_scroll != null) side_scroll.vadjustment.value = last_panel_scroll;
    }

    private int read_exif_orient_tag (string path) {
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

    private Gdk.Pixbuf rotate_pixbuf_by_exif (Gdk.Pixbuf pb, string path) {
        int o = read_exif_orient_tag (path);
        int dot = path.last_index_of_char ('.');
        string base_p = (dot > 0) ? path.substring (0, dot) : path;
        string[] sidecars = { path + ".xmp", base_p + ".xmp", base_p + ".jpg", base_p + ".JPG" };
        foreach (var sp in sidecars) {
            if (sp == path) continue;
            int so = read_exif_orient_tag (sp);
            if (so >= 1 && so <= 8) { o = so; break; }
        }
        if (o == 3) return pb.rotate_simple (Gdk.PixbufRotation.UPSIDEDOWN) ?? pb;
        if (o == 6) return pb.rotate_simple (Gdk.PixbufRotation.CLOCKWISE) ?? pb;
        if (o == 8) return pb.rotate_simple (Gdk.PixbufRotation.COUNTERCLOCKWISE) ?? pb;
        return pb;
    }




    private void pan_to_normalized_center (double cx, double cy) {
        if (rendered_surface == null || zoom_level <= 1.02) return;
        double iw, ih;
        get_cropped_target_dims (out iw, out ih);
        double cw = (double) canvas.get_width ();
        double ch = (double) canvas.get_height ();
        if (iw <= 0.0 || ih <= 0.0 || cw <= 0.0 || ch <= 0.0) return;
        double fit = double.min (cw / iw, ch / ih);
        double scale = fit * zoom_level;
        pan_x = (0.5 - cx.clamp (0.0, 1.0)) * (iw * scale);
        pan_y = (0.5 - cy.clamp (0.0, 1.0)) * (ih * scale);
        drag_last_x = pan_x;
        drag_last_y = pan_y;
        clamp_pan ();
        canvas.queue_draw ();
        if (nav_area != null) nav_area.queue_draw ();
    }

    private void clamp_pan () {
        if (rendered_surface == null) return;
        double iw, ih;
        get_cropped_target_dims (out iw, out ih);
        if (iw <= 0.0 || ih <= 0.0) { iw = (double) rendered_surface.get_width (); ih = (double) rendered_surface.get_height (); }
        double cw = canvas.get_width ();
        double ch = canvas.get_height ();
        if (iw <= 0 || ih <= 0 || cw <= 0 || ch <= 0) return;

        double fit = double.min (cw / iw, ch / ih);
        double scale = fit * zoom_level;
        double sw = iw * scale;
        double sh = ih * scale;
        double edge_margin = 40.0;

        if (sw <= cw) {
            pan_x = 0.0;
        } else {
            double max_x = (sw - cw) * 0.5 + edge_margin;
            pan_x = pan_x.clamp (-max_x, max_x);
        }

        if (sh <= ch) {
            pan_y = 0.0;
        } else {
            double max_y = (sh - ch) * 0.5 + edge_margin;
            pan_y = pan_y.clamp (-max_y, max_y);
        }
    }

    private void step_zoom_at (double focus_x, double focus_y, bool zoom_in) {
        if (rendered_surface == null) return;
        double iw, ih;
        get_cropped_target_dims (out iw, out ih);
        double cw = canvas.get_width ();
        double ch = canvas.get_height ();
        if (iw <= 0 || ih <= 0 || cw <= 0 || ch <= 0) return;

        double fit = double.min (cw / iw, ch / ih);
        double hidpi = get_effective_hidpi ();
        double cur_pct = fit * zoom_level * hidpi * 100.0;
        double fit_pct = fit * hidpi * 100.0;

        double[] stops = { 25.0, 33.0, 50.0, 67.0, 100.0, 150.0, 200.0, 300.0, 400.0, 600.0, 800.0 };
        double target_pct = cur_pct;

        if (zoom_in) {
            if (cur_pct >= 795.0) return;
            target_pct = 800.0;
            foreach (double stp in stops) {
                if (stp > cur_pct + 2.0 && stp > fit_pct + 2.0) {
                    target_pct = stp;
                    break;
                }
            }
        } else {
            target_pct = fit_pct;
            for (int i = stops.length - 1; i >= 0; i--) {
                if (stops[i] < cur_pct - 2.0 && stops[i] > fit_pct + 2.0) {
                    target_pct = stops[i];
                    break;
                }
            }
        }

        if (target_pct <= fit_pct + 1.5) {
            reset_view ();
            return;
        }

        double old_z = zoom_level;
        zoom_level = (target_pct / 100.0) / (fit * hidpi);
        zoom_step = (Math.fabs (target_pct - 100.0) < 2.0) ? 1 : ((Math.fabs (target_pct - 200.0) < 2.0) ? 2 : ((Math.fabs (target_pct - 400.0) < 2.0) ? 3 : 0));

        double cx = cw / 2.0;
        double cy = ch / 2.0;
        pan_x -= (focus_x - cx - pan_x) * (zoom_level / old_z - 1.0);
        pan_y -= (focus_y - cy - pan_y) * (zoom_level / old_z - 1.0);

        ++bg_render_gen;
        clamp_pan ();
        btn_zoom.label = @"$((int) Math.round (target_pct))% (Z)";
        canvas.queue_draw ();
        if (zoom_level > 1.05) {
            if (full_timer_id != 0) Source.remove (full_timer_id);
            full_timer_id = Timeout.add (60, () => { full_timer_id = 0; ensure_ondemand_full_res (); return false; });
        }
    }

    private uint ondemand_full_gen = 0;
    private uint preview_render_gen = 0;
    private bool preview_worker_busy = false;
    private bool preview_worker_dirty = false;

    private bool should_defer_full_in_fit () {
        return false;
    }

    private void ensure_ondemand_full_res () {
        if (full_buf != null) {
            if (!using_native_full || !roi_active) { ++bg_render_gen; trigger_full_res_worker (); }
            return;
        }
        if (should_defer_full_in_fit () && zoom_level > 1.05 && current_index >= 0 && current_index < items.length) {
            if (AtomicInt.get (ref active_full_loads) > 0 && ondemand_full_gen == load_gen) return;
            ondemand_full_gen = load_gen;
            var itz = items[current_index]; itz.sync_layers_to_params (); PhotoLabEngine.Params lpz = itz.params;
            int eoz = itz.resolve_effective_orientation (); string pthz = itz.file_path; uint gnz = load_gen;
            start_smooth_busy_bar ();
            AtomicInt.inc (ref active_full_loads);
            new Thread<void*> ("pl-ondemand-full", () => {
                var fb = PhotoLabEngine.ImageBuffer.load_with_params (pthz, 0, eoz, ref lpz, false);
                AtomicInt.dec_and_test (ref active_full_loads);
                Idle.add (() => {
                    if (!any_workers_active () && retired_bufs.length > 0) { retired_bufs = {}; PhotoLabEngine.trim_heap (); }
                    if (gnz == load_gen && fb != null) {
                        bool busy_od = (preview_worker_busy || full_worker_busy || ai_worker_running || AtomicInt.get (ref active_fast_loads) > 0 || AtomicInt.get (ref active_full_loads) > 0);
                        if (full_buf != null) { if (busy_od) retired_bufs += (owned) full_buf; else full_buf = null; }
                        full_buf = (owned) fb;
                        proxy_buf = full_buf;
                        ++bg_render_gen;
                        trigger_full_res_worker ();
                    }
                    finish_smooth_busy_bar ();
                    return false;
                });
                return null;
            });
        }
    }

    private void cycle_zoom_at (double px, double py) {
        if (rendered_surface == null) return;
        double iw, ih;
        get_cropped_target_dims (out iw, out ih);
        if (iw <= 0.0 || ih <= 0.0) { iw = (double) rendered_surface.get_width (); ih = (double) rendered_surface.get_height (); }
        double cw = canvas.get_width ();
        double ch = canvas.get_height ();
        if (iw <= 0 || ih <= 0 || cw <= 0 || ch <= 0) return;

        if (zoom_level <= 1.02) zoom_step = 0;

        double full_w, full_h;
        get_cropped_target_dims (out full_w, out full_h);
        if (full_w <= 0.0 || full_h <= 0.0) { full_w = iw; full_h = ih; }
        double full_fit = double.min (cw / full_w, ch / full_h);
        double hidpi = get_effective_hidpi ();
        double zoom_100 = (1.0 / hidpi) / full_fit;

        for (int tries = 0; tries < 4; tries++) {
            zoom_step = (zoom_step + 1) % 4;
            if (zoom_step == 0) {
                reset_view ();
                return;
            }
            double cand = (zoom_step == 1) ? zoom_100 : ((zoom_step == 2) ? (zoom_100 * 2.0) : (zoom_100 * 4.0));
            if (cand > 1.08) break;
        }
        if (zoom_step == 0) { reset_view (); return; }
        double new_zoom = (zoom_step == 1) ? zoom_100 : ((zoom_step == 2) ? (zoom_100 * 2.0) : (zoom_100 * 4.0));

        double old_sc = full_fit * zoom_level;
        double new_sc = full_fit * new_zoom;
        double old_dx = (cw - full_w * old_sc) * 0.5 + pan_x;
        double old_dy = (ch - full_h * old_sc) * 0.5 + pan_y;
        double img_x = (px - old_dx) / old_sc;
        double img_y = (py - old_dy) / old_sc;

        zoom_level = new_zoom;
        pan_x = px - img_x * new_sc - (cw - full_w * new_sc) * 0.5;
        pan_y = py - img_y * new_sc - (ch - full_h * new_sc) * 0.5;
        ++bg_render_gen;
        clamp_pan ();
        btn_zoom.label = (zoom_step == 1) ? "100% (Z)" : ((zoom_step == 2) ? "200% (Z)" : "400% (Z)");
        canvas.queue_draw ();
        ensure_ondemand_full_res ();
    }

    private void sync_paired_rating_in_darkroom (LabItem src) {
        string sdir = Path.get_dirname (src.file_path);
        for (int j = 0; j < items.length; j++) {
            if (items[j] != src && items[j].base_name == src.base_name && Path.get_dirname (items[j].file_path) == sdir) {
                items[j].rating = src.rating;
            }
        }
        item_modified (src);
    }

    private void start_gpu_monitor () {
        Timeout.add (1200, () => {
            if (!this.get_mapped ()) return true;
            bool avail = PhotoLabEngine.is_gpu_available ();
            string dev = PhotoLabEngine.get_gpu_name ();
            if (!avail) {
                lbl_gpu.label = "GPU: Off";
                lbl_gpu.tooltip_text = "GPU acceleration disabled or unavailable (" + dev + ")";
                return true;
            }
            new Thread<void*> ("pl-gpu-mon", () => {
                string txt = "GPU: OpenCL";
                try {
                    string out_s = "";
                    int st = 0;
                    if (Process.spawn_command_line_sync ("nvidia-smi --query-gpu=utilization.gpu --format=csv,noheader,nounits", out out_s, null, out st) && st == 0) {
                        string v = out_s.strip ().split ("\n")[0].strip ();
                        if (v.length > 0) txt = @"GPU: $v %";
                    } else {
                        for (int c = 0; c < 4; c++) {
                            string sys_p = @"/sys/class/drm/card$c/device/gpu_busy_percent";
                            if (FileUtils.test (sys_p, FileTest.EXISTS)) {
                                string bv;
                                FileUtils.get_contents (sys_p, out bv);
                                txt = @"GPU: $(bv.strip ()) %";
                                break;
                            }
                        }
                    }
                } catch (Error e) {}
                Idle.add (() => {
                    lbl_gpu.label = txt;
                    lbl_gpu.tooltip_text = "OpenCL GPU: " + dev;
                    return false;
                });
                return null;
            });
            return true;
        });
    }

    private double get_effective_hidpi () {
        var nat = this.get_native ();
        if (nat != null) {
            var surf = nat.get_surface ();
            if (surf != null) {
                double sc = surf.get_scale ();
                if (sc > 0.5) return sc;
            }
        }
        return (double) int.max (1, this.get_scale_factor ());
    }

    private void get_cropped_target_dims (out double out_w, out double out_h) {
        if (baked_full_buf != null && !crop_overlay_active) {
            out_w = (double) baked_full_buf.get_width ();
            out_h = (double) baked_full_buf.get_height ();
            return;
        }
        if (full_buf != null) {
            out_w = (double) full_buf.get_width ();
            out_h = (double) full_buf.get_height ();
        } else if (rendered_surface != null) {
            out_w = (double) rendered_surface.get_width ();
            out_h = (double) rendered_surface.get_height ();
        } else {
            out_w = 0.0; out_h = 0.0;
        }
        if (out_w > 0.0 && out_h > 0.0 && current_index >= 0 && current_index < items.length) {
            var it = items[current_index];
            if (it.params.crop_enabled && !crop_overlay_active) {
                out_w = double.max (1.0, Math.round (out_w * it.params.crop_w));
                out_h = double.max (1.0, Math.round (out_h * it.params.crop_h));
            }
        }
    }

    private bool get_canvas_image_rect (out double dx, out double dy, out double disp_w, out double disp_h) {
        dx = 0.0; dy = 0.0; disp_w = 0.0; disp_h = 0.0;
        if (rendered_surface == null || canvas == null) return false;
        double cw = (double) canvas.get_width ();
        double ch = (double) canvas.get_height ();
        double tgt_w, tgt_h;
        get_cropped_target_dims (out tgt_w, out tgt_h);
        if (tgt_w <= 0.0 || tgt_h <= 0.0) {
            tgt_w = (double) rendered_surface.get_width ();
            tgt_h = (double) rendered_surface.get_height ();
        }
        if (cw <= 0.0 || ch <= 0.0 || tgt_w <= 0.0 || tgt_h <= 0.0) return false;
        double fit = double.min (cw / tgt_w, ch / tgt_h);
        disp_w = tgt_w * fit * zoom_level;
        disp_h = tgt_h * fit * zoom_level;
        dx = cw * 0.5 + pan_x - disp_w * 0.5;
        dy = ch * 0.5 + pan_y - disp_h * 0.5;
        return true;
    }

    private string get_fit_zoom_label () {
        if (rendered_surface == null || canvas == null) return "Fit (Z)";
        double iw, ih;
        get_cropped_target_dims (out iw, out ih);
        double cw = (double) canvas.get_width ();
        double ch = (double) canvas.get_height ();
        if (iw <= 0.0 || ih <= 0.0 || cw <= 10.0 || ch <= 10.0) return "Fit (Z)";
        double hidpi = get_effective_hidpi ();
        int pct = (int) Math.round (double.min (cw / iw, ch / ih) * hidpi * 100.0);
        return (pct > 0) ? @"Fit $pct% (Z)" : "Fit (Z)";
    }

    private void reset_view () {
        zoom_level = 1.0;
        zoom_step = 0;
        pan_x = 0.0;
        pan_y = 0.0;
        drag_last_x = 0.0;
        drag_last_y = 0.0;
        btn_zoom.label = get_fit_zoom_label ();
        bool was_full = using_full_res;
        using_full_res = false;
        using_native_full = false;
        roi_active = false;
        roi_surface = null;
        if (screen_buf != null) proxy_buf = screen_buf;
        if (rendered_surface == null || was_full) rerender_preview (); else canvas.queue_draw ();
    }

    private void build_before_surface () {
        unowned PhotoLabEngine.ImageBuffer? bsrc = full_buf ?? hq_buf ?? proxy_buf;
        if (bsrc == null) { before_surface = null; return; }
        int w = bsrc.get_width ();
        int h = bsrc.get_height ();
        PhotoLabEngine.Params raw_p = PhotoLabEngine.Params ();
        PhotoLabEngine.Params.init_defaults_ref (ref raw_p);
        raw_p.agx_enabled = false;
        if (current_index >= 0 && current_index < items.length) {
            var cur = items[current_index].params;
            bool bsrc_is_baked = (baked_full_buf != null && (bsrc == baked_full_buf || bsrc == screen_buf));
            raw_p.crop_enabled = bsrc_is_baked ? false : cur.crop_enabled;
            raw_p.crop_x = cur.crop_x; raw_p.crop_y = cur.crop_y;
            raw_p.crop_w = cur.crop_w; raw_p.crop_h = cur.crop_h;
            raw_p.geom_enabled = bsrc_is_baked ? false : cur.geom_enabled;
            raw_p.rotate_deg = cur.rotate_deg;
            raw_p.persp_v = cur.persp_v; raw_p.persp_h = cur.persp_h;
            raw_p.lens_enabled = bsrc_is_baked ? false : cur.lens_enabled;
            raw_p.lens_tca = cur.lens_tca; raw_p.lens_vignetting = cur.lens_vignetting; raw_p.lens_distortion = cur.lens_distortion;
        } else {
            raw_p.lens_enabled = false;
        }
        uint8[] bgra = new uint8[w * h * 4];
        int ow = 0, oh = 0;
        if (bsrc.process_to_bgra (ref raw_p, bgra, out ow, out oh)) {
            var surf = new Cairo.ImageSurface (Cairo.Format.ARGB32, ow, oh);
            Memory.copy (surf.get_data (), bgra, ow * oh * 4);
            surf.mark_dirty ();
            before_surface = surf;
        }
    }

    private void refresh_history_ui () {
        if (history_list_box == null) return;
        Widget? ch = history_list_box.get_first_child ();
        while (ch != null) { var nx = ch.get_next_sibling (); history_list_box.remove (ch); ch = nx; }
        if (undo_idx != current_index || undo_stack.length == 0) {
            var empty = new Label ("No steps recorded yet");
            empty.xalign = 0.0f; empty.add_css_class ("caption"); empty.add_css_class ("dim-label");
            history_list_box.append (empty);
            return;
        }
        for (int i = undo_stack.length - 1; i >= 0; i--) {
            int step_i = i;
            var sn = undo_stack[i];
            if (sn == null) continue;
            string title = (sn.label != "") ? sn.label : @"Step $(i + 1)";
            var b = new Button.with_label (@"$(i + 1). $title");
            b.add_css_class ("flat");
            ((Label) b.get_child ()).xalign = 0.0f;
            b.clicked.connect (() => {
                if (current_index < 0 || undo_idx != current_index || step_i >= undo_stack.length) return;
                var target = undo_stack[step_i];
                if (target == null) return;
                undo_stack.remove_range (step_i, undo_stack.length - step_i);
                in_undo = true;
                var it = items[current_index];
                it.params = target.p; it.extra_layers = target.l;
                it.sync_layers_to_params (); it.is_edited = true; it.save_sidecar ();
                invalidate_baked_geometry (true);
                rebuild_module_panels (); rebuild_screen_buf_for_crop_async ();
                in_undo = false;
                refresh_history_ui ();
            });
            history_list_box.append (b);
        }
    }

    private void push_undo (LabItem it) {
        if (in_undo) return;
        if (undo_idx != current_index) { undo_stack.remove_range (0, undo_stack.length); undo_idx = current_index; }
        it.sync_layers_to_params ();
        PhotoLabEngine.ExtraLayer[] lc = new PhotoLabEngine.ExtraLayer[it.extra_layers.length];
        for (int i = 0; i < it.extra_layers.length; i++) lc[i] = it.extra_layers[i];
        if (undo_stack.length >= 25) undo_stack.remove_index (0);
        string lbl = (current_slider_key != "") ? current_slider_key : "Adjustment";
        undo_stack.add (UndoSnap () { label = lbl, p = it.params, l = (owned) lc });
        refresh_history_ui ();
    }
    private void do_undo () {
        if (current_index < 0 || undo_idx != current_index || undo_stack.length == 0) return;
        var sn = undo_stack[undo_stack.length - 1]; undo_stack.remove_index (undo_stack.length - 1);
        if (sn == null) return;
        in_undo = true; var it = items[current_index]; it.params = sn.p; it.extra_layers = sn.l;
        it.sync_layers_to_params (); it.is_edited = true; it.save_sidecar ();
        last_undo_key = ""; last_undo_us = 0;
        invalidate_baked_geometry (true);
        rebuild_module_panels (); in_undo = false; refresh_history_ui ();
        rebuild_screen_buf_for_crop_async ();
    }
    private void record_undo_before_change (LabItem it, string ctrl_key) {
        if (in_undo) return;
        string eff_key = (ctrl_key != "") ? ctrl_key : ((current_slider_key != "") ? current_slider_key : ((active_module_title != "") ? active_module_title : "Adjustment"));
        int64 now_us = get_monotonic_time ();
        bool same_ctrl = (eff_key == last_undo_key && (now_us - last_undo_us) < 4000000);
        current_slider_key = eff_key;
        if (!same_ctrl) push_undo (it);
        last_undo_key = eff_key;
        last_undo_us = now_us;
    }

    private void schedule_live_update (LabItem it) {
        it.is_edited = true;
        if (!updating_ui && preset_drop != null && preset_drop.selected != 0) {
            updating_ui = true;
            preset_drop.selected = 0;
            if (btn_del_preset != null) btn_del_preset.sensitive = false;
            updating_ui = false;
        }
        bool live_unb_g = (baked_full_buf == null && it.params.geom_enabled && (Math.fabs (it.params.rotate_deg) > 0.01f || Math.fabs (it.params.persp_v) > 0.001f || Math.fabs (it.params.persp_h) > 0.001f));
        bool zoomed = (zoom_level > 1.05 && full_buf != null && !live_unb_g);
        is_dragging_slider = !zoomed;
        force_fast_proxy = false;
        if (zoomed) proxy_buf = full_buf;
        else if (screen_buf != null) proxy_buf = screen_buf;
        else if (hq_buf != null) proxy_buf = hq_buf;
        if (render_timer_id != 0) Source.remove (render_timer_id);
        render_timer_id = Timeout.add ((!PhotoLabEngine.is_gpu_available () || darkroom_preview_mode == 4) ? 55 : (zoomed ? 12 : 16), () => {
            render_timer_id = 0;
            if (zoomed && !crop_overlay_active) { ++bg_render_gen; trigger_full_res_worker (); }
            else rerender_preview ();
            return false;
        });
        if (sharp_timer_id != 0) { Source.remove (sharp_timer_id); sharp_timer_id = 0; }
        if (!zoomed) {
            sharp_timer_id = Timeout.add (220, () => {
                sharp_timer_id = 0;
                is_dragging_slider = false;
                force_fast_proxy = false;
                if (zoomed && !crop_overlay_active) { ++bg_render_gen; trigger_full_res_worker (); }
                else rerender_preview ();
                return false;
            });
        }
        if (save_timer_id != 0) Source.remove (save_timer_id);
        save_timer_id = Timeout.add (1500, () => {
            save_timer_id = 0;
            it.is_edited = true; it.save_sidecar ();
            return false;
        });
    }

    private void sync_item_live_thumb (LabItem it, Cairo.ImageSurface surf) {
        int sw = surf.get_width ();
        int sh = surf.get_height ();
        if (sw <= 0 || sh <= 0) return;
        double scale = double.min (240.0 / sw, 180.0 / sh);
        int tw = int.max (1, (int) Math.round (sw * scale));
        int th = int.max (1, (int) Math.round (sh * scale));
        var small = new Cairo.ImageSurface (Cairo.Format.ARGB32, tw, th);
        var cr = new Cairo.Context (small);
        cr.scale ((double) tw / sw, (double) th / sh);
        cr.set_source_surface (surf, 0, 0);
        cr.paint ();
        small.flush ();
        int stride = small.get_stride ();
        unowned uint8[] raw = small.get_data ();
        uint8[] copy = new uint8[stride * th];
        Memory.copy (copy, raw, stride * th);
        var tex = new Gdk.MemoryTexture (tw, th, Gdk.MemoryFormat.B8G8R8A8_PREMULTIPLIED, new Bytes.take ((owned) copy), stride);
        it.thumb_texture = tex;
        for (int si = 0; si < items.length && si < strip_buttons.length; si++) {
            if (si == current_index || items[si] == it || items[si].file_path == it.file_path) {
                var pic = strip_buttons[si].get_child () as Picture;
                if (pic != null) {
                    pic.set_paintable (tex);
                    pic.queue_draw ();
                }
                strip_buttons[si].queue_draw ();
                if (filmstrip_box != null) filmstrip_box.queue_draw ();
                break;
            }
        }

    }

    private void selective_copy_modules () {
        if (current_index < 0 || current_index >= items.length) return;
        var src = items[current_index];
        StyleClipboard.source_item = src;
        var dlg = new CopyModulesDialog (this.get_root () as Gtk.Window, "Selective Copy Modules (Ctrl+Shift+C)", "Copy Selected", false);
        dlg.applied.connect ((mods, masks) => {
            StyleClipboard.source_item = src;
            StyleClipboard.copied_mods = mods;
            StyleClipboard.copied_masks = masks;
        });
        dlg.present ();
    }

    private void selective_paste_modules () {
        if (current_index < 0 || current_index >= items.length) return;
        var src = StyleClipboard.source_item;
        if (src == null) return;
        var dst = items[current_index];
        var dlg = new CopyModulesDialog (this.get_root () as Gtk.Window, "Selective Paste Modules (Ctrl+Shift+V)", "Paste Selected", true);
        dlg.applied.connect ((mods, masks) => {
            StyleClipboard.apply_to_item (src, dst, mods, masks);
            sync_crop_state_from_item (dst);
            rebuild_module_panels ();
            rebuild_screen_buf_for_crop_async ();
        });
        dlg.present ();
    }

    private void open_export_dialog () {
        if (current_index < 0 || current_index >= items.length) return;
        LabItem[] single = { items[current_index] };
        var dlg = new ExportDialog (this.get_root () as Gtk.Window, single);
        dlg.present ();
    }

    private void schedule_geometry_bake () {
        if (bake_timer_id != 0) Source.remove (bake_timer_id);
        bake_timer_id = Timeout.add (320, () => {
            bake_timer_id = 0;
            if (!crop_overlay_active && current_index >= 0 && current_index < items.length) {
                rebuild_screen_buf_for_crop_async ();
            }
            return false;
        });
    }

    private void invalidate_baked_geometry (bool restore_unbaked_screen = false) {
        ++baked_gen;
        bool busy = (preview_worker_busy || full_worker_busy || ai_worker_running || AtomicInt.get (ref active_fast_loads) > 0 || AtomicInt.get (ref active_full_loads) > 0);
        if (baked_full_buf != null) {
            if (busy) retired_bufs += (owned) baked_full_buf;
            else baked_full_buf = null;
        }
        if (restore_unbaked_screen && full_buf != null) {
            int base_e = get_effective_preview_edge ();
            PhotoLabEngine.ImageBuffer? sc_unb = null;
            if (unbaked_screen_buf != null) sc_unb = unbaked_screen_buf.downsample (base_e);
            if (sc_unb == null) sc_unb = full_buf.downsample (base_e);
            if (sc_unb != null) {
                if (busy && screen_buf != null) retired_bufs += (owned) screen_buf;
                screen_buf = (owned) sc_unb;
                if (zoom_level <= 1.05) proxy_buf = screen_buf;
            }
        }
    }

    private void rebuild_screen_buf_for_crop_async () {
        is_dragging_slider = false;
        if (full_buf == null || current_index < 0 || current_index >= items.length) { rerender_preview (); return; }
        var p_snap = items[current_index].params;
        bool has_g = (p_snap.geom_enabled && (Math.fabs (p_snap.rotate_deg) > 0.01f || Math.fabs (p_snap.persp_v) > 0.001f || Math.fabs (p_snap.persp_h) > 0.001f));
        bool needs_bake = (!crop_overlay_active && (p_snap.crop_enabled || has_g));
        uint g_snap = load_gen, b_snap = ++baked_gen;
        unowned PhotoLabEngine.ImageBuffer fref = full_buf;
        int base_e = get_effective_preview_edge ();
        AtomicInt.inc (ref active_bake_jobs);
        start_smooth_busy_bar ();
        new Thread<void*> ("pl-bake-geom", () => {
            PhotoLabEngine.ImageBuffer? bk = null;
            if (needs_bake) bk = fref.bake_geometry (ref p_snap);
            unowned PhotoLabEngine.ImageBuffer src_d = (bk != null) ? bk : fref;
            int fw_cur = src_d.get_width (), fh_cur = src_d.get_height (), long_cur = int.max (fw_cur, fh_cur);
            int target_sc = int.min (base_e, int.max (2, long_cur - 1));
            PhotoLabEngine.ImageBuffer? sc_new = src_d.downsample (target_sc);
            AtomicInt.dec_and_test (ref active_bake_jobs);
            Idle.add (() => {
                bool busy = (preview_worker_busy || full_worker_busy || ai_worker_running || AtomicInt.get (ref active_fast_loads) > 0 || AtomicInt.get (ref active_full_loads) > 0 || AtomicInt.get (ref active_bake_jobs) > 0);
                if (g_snap != load_gen || b_snap != baked_gen) {
                    if (busy) { if (bk != null) retired_bufs += (owned) bk; if (sc_new != null) retired_bufs += (owned) sc_new; }
                    if (!busy && retired_bufs.length > 0) { retired_bufs = {}; PhotoLabEngine.trim_heap (); }
                    finish_smooth_busy_bar ();
                    return false;
                }
                if (baked_full_buf != null) { if (busy) retired_bufs += (owned) baked_full_buf; else baked_full_buf = null; }
                baked_full_buf = (owned) bk;
                if (sc_new != null) {
                    if (busy && screen_buf != null) retired_bufs += (owned) screen_buf;
                    screen_buf = (owned) sc_new;
                } else {
                    if (busy && screen_buf != null) retired_bufs += (owned) screen_buf;
                    screen_buf = null;
                }
                if (zoom_level <= 1.05) proxy_buf = (screen_buf != null) ? screen_buf : ((baked_full_buf != null) ? baked_full_buf : full_buf);
                if (!busy && retired_bufs.length > 0) { retired_bufs = {}; PhotoLabEngine.trim_heap (); }
                finish_smooth_busy_bar ();
                if (zoom_level > 1.05 && !crop_overlay_active) { ++bg_render_gen; trigger_full_res_worker (); }
                else rerender_preview ();
                return false;
            });
            return null;
        });
    }

    private void rerender_preview () {
        if (suppress_rerender || proxy_buf == null || current_index < 0 || current_index >= items.length) return;
        bool live_unbaked_geom = (baked_full_buf == null && items[current_index].params.geom_enabled && (Math.fabs (items[current_index].params.rotate_deg) > 0.01f || Math.fabs (items[current_index].params.persp_v) > 0.001f || Math.fabs (items[current_index].params.persp_h) > 0.001f));
        if (zoom_level > 1.05 && full_buf != null && !crop_overlay_active && !live_unbaked_geom) {
            ++bg_render_gen;
            trigger_full_res_worker ();
            return;
        }
        var it = items[current_index];
        double cw = double.max (100.0, (double) canvas.get_width ());
        double ch = double.max (100.0, (double) canvas.get_height ());

        unowned PhotoLabEngine.ImageBuffer src_buf = (zoom_level > 1.05 && full_buf != null && !live_unbaked_geom)
            ? ((baked_full_buf != null && !crop_overlay_active) ? baked_full_buf : full_buf)
            : ((screen_buf != null) ? screen_buf : ((baked_full_buf != null && !crop_overlay_active) ? baked_full_buf : (full_buf ?? (hq_buf ?? proxy_buf))));
        using_full_res = (src_buf == hq_buf || src_buf == full_buf);
        using_native_full = (src_buf == full_buf);
        active_render_buf = src_buf;

        int w = src_buf.get_width ();
        int h = src_buf.get_height ();
        it.sync_layers_to_params ();
        PhotoLabEngine.Params render_p = it.params;
        if (crop_overlay_active) render_p.crop_enabled = false;
        else if (baked_full_buf != null) { render_p.crop_enabled = false; render_p.geom_enabled = false; }
        if ((!PhotoLabEngine.is_gpu_available () || darkroom_preview_mode == 4) && zoom_level <= 1.05 && is_dragging_slider) render_p.ai_denoise_strength = -3.0f;

        int rw = w, rh = h;
        uint pgen = ++preview_render_gen;
            if (preview_worker_busy) {
                preview_worker_dirty = true;
                return;
            }
            preview_worker_busy = true;
            preview_worker_dirty = false;
            unowned PhotoLabEngine.ImageBuffer sref = src_buf;
            PhotoLabEngine.Params rp_copy = render_p;
            PhotoLabEngine.ModuleMask vis_m = it.params.exp_mask;
            bool has_vis_mask = get_visible_overlay_mask (it, out vis_m);
            bool do_clip = btn_clip.active;
            int max_b = rw * rh * 4;
            new Thread<void*> ("pl-prev-worker", () => {
                uint8[] w_bgra = new uint8[max_b];
                int ow = 0, oh = 0;
                bool ok = sref.process_to_bgra (ref rp_copy, w_bgra, out ow, out oh);
                uint8[] clean_h = null;
                if (ok && ow > 0 && oh > 0) {
                    if (has_vis_mask || do_clip) {
                        clean_h = new uint8[ow * oh * 4];
                        Memory.copy (clean_h, w_bgra, ow * oh * 4);
                    }
                    if (has_vis_mask) sref.preview_mask_overlay (ref vis_m, ref rp_copy, w_bgra, ow, oh);
                    if (do_clip) {
                        for (int i = 0; i < ow * oh; i++) {
                            uint8 b = w_bgra[i * 4 + 0], g = w_bgra[i * 4 + 1], r = w_bgra[i * 4 + 2];
                            if (r >= 253 && g >= 253 && b >= 253) { w_bgra[i * 4 + 0] = 30; w_bgra[i * 4 + 1] = 30; w_bgra[i * 4 + 2] = 245; }
                            else if (r <= 2 && g <= 2 && b <= 2) { w_bgra[i * 4 + 0] = 245; w_bgra[i * 4 + 1] = 90; w_bgra[i * 4 + 2] = 30; }
                        }
                    }
                }
                Idle.add (() => {
                    preview_worker_busy = false;
                    if (!any_workers_active () && retired_bufs.length > 0) { retired_bufs = {}; PhotoLabEngine.trim_heap (); }
                    if (ok && ow > 0 && oh > 0 && pgen == preview_render_gen) {
                        roi_active = false; roi_x = 0; roi_y = 0; roi_surface = null;
                        update_histogram_from_bgra (clean_h ?? w_bgra, ow * oh);
                        var surf = new Cairo.ImageSurface (Cairo.Format.ARGB32, ow, oh);
                        Memory.copy (surf.get_data (), w_bgra, ow * oh * 4);
                        surf.mark_dirty ();
                        rendered_surface = surf;
                        if (!btn_before.active && !crop_overlay_active && !is_dragging_slider) {
                            if (clean_h != null) { var cs = new Cairo.ImageSurface (Cairo.Format.ARGB32, ow, oh); Memory.copy (cs.get_data (), clean_h, ow * oh * 4); cs.mark_dirty (); sync_item_live_thumb (items[current_index], cs); }
                            else sync_item_live_thumb (items[current_index], surf);
                        }
                        canvas.queue_draw ();
                        bool allow_bg_full = (zoom_level > 1.05);
                        if (full_buf != null && !crop_overlay_active && !is_dragging_slider && allow_bg_full && (zoom_level > 1.05 || !using_full_res)) {
                            ++bg_render_gen;
                            if (full_timer_id != 0) Source.remove (full_timer_id);
                            full_timer_id = Timeout.add (zoom_level > 1.05 ? 25 : 120, () => { full_timer_id = 0; trigger_full_res_worker (); return false; });
                        }
                    }
                    if (preview_worker_dirty) { preview_worker_dirty = false; rerender_preview (); }
                    return false;
                });
                return null;
            });
            return;
    }

    private void trigger_full_res_worker () {
        if (full_buf == null || current_index < 0 || current_index >= items.length) return;
        if (AtomicInt.get (ref active_bake_jobs) > 0) return;
        if (full_worker_busy) { full_worker_dirty = true; return; }
        full_worker_busy = true;
        full_worker_dirty = false;
        int gen = bg_render_gen;
        var it = items[current_index];
        it.sync_layers_to_params ();
        PhotoLabEngine.Params p_copy = it.params;
        if (crop_overlay_active) p_copy.crop_enabled = false;
        bool do_clip = btn_clip.active;
        PhotoLabEngine.ModuleMask am_copy = it.params.exp_mask;
        bool do_mask_ov = get_visible_overlay_mask (it, out am_copy);
        bool zoomed_in = (zoom_level > 1.05);
        bool fast_mask_drag = false;
        bool is_native = (!is_dragging_slider || zoomed_in || hq_buf == null);
        bool use_baked = (baked_full_buf != null && !crop_overlay_active);
        unowned PhotoLabEngine.ImageBuffer fbuf = use_baked ? baked_full_buf : (fast_mask_drag ? screen_buf : (is_native ? full_buf : hq_buf));
        if (fbuf == null) { full_worker_busy = false; return; }
        if (use_baked) { p_copy.crop_enabled = false; p_copy.geom_enabled = false; }
        double cw = double.max (100.0, (double) canvas.get_width ());
        double ch = double.max (100.0, (double) canvas.get_height ());
        int fw = fbuf.get_width (), fh = fbuf.get_height ();
        // ARCHITECTURAL NOTE: Sub-frame ROI rendering is intentionally disabled (full-frame 32-bit cache + GPU tone pipeline is used instead) so WB/Lensfun/Wavelet remain cached in RAM, spatial box-blur filters stay seamless during panning, and the full-image histogram updates live.
        bool has_geom_r = (p_copy.geom_enabled && (Math.fabs (p_copy.rotate_deg) > 0.01f || Math.fabs (p_copy.persp_v) > 0.001f || Math.fabs (p_copy.persp_h) > 0.001f));
        bool can_roi = (zoomed_in && !has_geom_r && !do_mask_ov && rendered_surface != null && cw > 10.0 && ch > 10.0);
        int rx = 0, ry = 0, rw = fw, rh = fh;
        if (can_roi && rendered_surface != null) {
            int cx0 = p_copy.crop_enabled ? ((int) Math.floor (p_copy.crop_x * fw)).clamp (0, fw - 2) : 0;
            int cy0 = p_copy.crop_enabled ? ((int) Math.floor (p_copy.crop_y * fh)).clamp (0, fh - 2) : 0;
            int cfw = p_copy.crop_enabled ? ((int) Math.round (p_copy.crop_w * fw)).clamp (2, fw - cx0) : fw;
            int cfh = p_copy.crop_enabled ? ((int) Math.round (p_copy.crop_h * fh)).clamp (2, fh - cy0) : fh;
            double sw, sh;
            get_cropped_target_dims (out sw, out sh);
            if (sw <= 0.0 || sh <= 0.0) { sw = (double) rendered_surface.get_width (); sh = (double) rendered_surface.get_height (); }
            double fit = double.min (cw / sw, ch / sh), sc = fit * zoom_level;
            double dx = (cw - sw * sc) * 0.5 + pan_x, dy = (ch - sh * sc) * 0.5 + pan_y;
            double sx_f = (double) cfw / sw, sy_f = (double) cfh / sh;
            int pad = 64;
            rx = (cx0 + (int) Math.floor ((-dx / sc) * sx_f) - pad).clamp (cx0, cx0 + cfw - 1);
            ry = (cy0 + (int) Math.floor ((-dy / sc) * sy_f) - pad).clamp (cy0, cy0 + cfh - 1);
            int rx2 = (cx0 + (int) Math.ceil (((cw - dx) / sc) * sx_f) + pad).clamp (rx + 1, cx0 + cfw);
            int ry2 = (cy0 + (int) Math.ceil (((ch - dy) / sc) * sy_f) + pad).clamp (ry + 1, cy0 + cfh);
            if (rx2 - rx < 16 && cfw >= 16) rx = (rx2 - 16).clamp (cx0, cx0 + cfw - 16);
            if (ry2 - ry < 16 && cfh >= 16) ry = (ry2 - 16).clamp (cy0, cy0 + cfh - 16);
            rw = int.max (2, rx2 - rx); rh = int.max (2, ry2 - ry);
            p_copy.crop_enabled = false;
        } else {
            can_roi = false;
            rx = 0; ry = 0; rw = fw; rh = fh;
        }
        AtomicInt.inc (ref active_full_loads);
        new Thread<void> ("pl-full-worker", () => {
            uint8[] fbgra = new uint8[rw * rh * 4];
            int fow = 0, foh = 0;
            bool ok_f = can_roi
                ? fbuf.process_roi_to_bgra (ref p_copy, rx, ry, rw, rh, fbgra, out fow, out foh)
                : fbuf.process_to_bgra (ref p_copy, fbgra, out fow, out foh);
            uint8[]? clean_thumb_bgra = null;
            if (ok_f && !can_roi && (do_mask_ov || do_clip)) {
                clean_thumb_bgra = new uint8[fow * foh * 4];
                Memory.copy (clean_thumb_bgra, fbgra, fow * foh * 4);
            }
            if (ok_f && !can_roi && do_mask_ov) fbuf.preview_mask_overlay (ref am_copy, ref p_copy, fbgra, fow, foh);
            if (ok_f && do_clip) {
                for (int i = 0; i < fow * foh; i++) {
                    uint8 b = fbgra[i * 4 + 0], g = fbgra[i * 4 + 1], r = fbgra[i * 4 + 2];
                    if (r >= 253 && g >= 253 && b >= 253) { fbgra[i * 4 + 0] = 30; fbgra[i * 4 + 1] = 30; fbgra[i * 4 + 2] = 245; }
                    else if (r <= 2 && g <= 2 && b <= 2) { fbgra[i * 4 + 0] = 245; fbgra[i * 4 + 1] = 90; fbgra[i * 4 + 2] = 30; }
                }
            }
            AtomicInt.dec_and_test (ref active_full_loads);
            Idle.add (() => {
                full_worker_busy = false;
                if (!any_workers_active () && retired_bufs.length > 0) { retired_bufs = {}; PhotoLabEngine.trim_heap (); }
                if (ok_f && gen == bg_render_gen && current_index >= 0 && current_index < items.length) {
                    var fsurf = new Cairo.ImageSurface (Cairo.Format.ARGB32, fow, foh);
                    Memory.copy (fsurf.get_data (), fbgra, fow * foh * 4);
                    fsurf.mark_dirty ();
                    if (can_roi && zoom_level > 1.05) {
                        roi_x = rx; roi_y = ry; roi_surface = fsurf; roi_active = true;
                    } else {
                        update_histogram_from_bgra (fbgra, fow * foh);
                        roi_active = false; roi_surface = null; rendered_surface = fsurf; using_full_res = true; using_native_full = is_native;
                        if (clean_thumb_bgra != null) {
                            var csurf = new Cairo.ImageSurface (Cairo.Format.ARGB32, fow, foh);
                            Memory.copy (csurf.get_data (), clean_thumb_bgra, fow * foh * 4);
                            csurf.mark_dirty ();
                            sync_item_live_thumb (items[current_index], csurf);
                        } else if (!btn_before.active) {
                            sync_item_live_thumb (items[current_index], fsurf);
                        }
                    }
                    if (zoom_level <= 1.02) btn_zoom.label = get_fit_zoom_label ();
                    canvas.queue_draw ();
                }
                finish_smooth_busy_bar ();
                if (full_worker_dirty) trigger_full_res_worker ();
                return false;
            });
        });
    }

    private void on_draw (DrawingArea area, Cairo.Context cr, int width, int height) {
        cr.set_source_rgb (0.11, 0.11, 0.12);
        cr.paint ();
        if (nav_area != null) nav_area.queue_draw ();
        var surf = btn_before.active ? before_surface : rendered_surface;
        if (surf == null) return;

        double iw = (double) surf.get_width ();
        double ih = (double) surf.get_height ();
        double tgt_w, tgt_h;
        get_cropped_target_dims (out tgt_w, out tgt_h);
        if (tgt_w <= 0.0 || tgt_h <= 0.0) { tgt_w = iw; tgt_h = ih; }
        double fit_tgt = double.min ((double) width / tgt_w, (double) height / tgt_h);
        double disp_w = tgt_w * fit_tgt * zoom_level;
        double disp_h = tgt_h * fit_tgt * zoom_level;
        double sx_c = disp_w / iw;
        double sy_c = disp_h / ih;
        double scale = double.min (sx_c, sy_c);

        cr.save ();
        cr.rectangle (0, 0, width, height);
        cr.clip ();
        cr.translate (width / 2.0 + pan_x, height / 2.0 + pan_y);
        cr.scale (sx_c, sy_c);
        cr.set_source_surface (surf, -iw / 2.0, -ih / 2.0);
        cr.get_source ().set_filter (zoom_level > 3.5 ? Cairo.Filter.NEAREST : ((scale < 0.65 && darkroom_preview_mode != 4) ? Cairo.Filter.GOOD : Cairo.Filter.BILINEAR));
        cr.paint ();
        if (!btn_before.active && zoom_level > 1.05 && roi_active && roi_surface != null && (baked_full_buf != null || full_buf != null) && current_index >= 0 && current_index < items.length) {
            var cur_p = items[current_index].params;
            bool bk_on = (baked_full_buf != null && !crop_overlay_active);
            double fw_d = bk_on ? (double) baked_full_buf.get_width () : (double) full_buf.get_width ();
            double fh_d = bk_on ? (double) baked_full_buf.get_height () : (double) full_buf.get_height ();
            double cx0_d = (!bk_on && cur_p.crop_enabled && !crop_overlay_active) ? (cur_p.crop_x * fw_d) : 0.0;
            double cy0_d = (!bk_on && cur_p.crop_enabled && !crop_overlay_active) ? (cur_p.crop_y * fh_d) : 0.0;
            double cfw_d = (!bk_on && cur_p.crop_enabled && !crop_overlay_active) ? double.max (1.0, cur_p.crop_w * fw_d) : fw_d;
            double cfh_d = (!bk_on && cur_p.crop_enabled && !crop_overlay_active) ? double.max (1.0, cur_p.crop_h * fh_d) : fh_d;
            double sx_r = iw / cfw_d;
            double sy_r = ih / cfh_d;
            double rx_s = ((double) roi_x - cx0_d) * sx_r;
            double ry_s = ((double) roi_y - cy0_d) * sy_r;
            cr.save ();
            cr.translate (-iw / 2.0 + rx_s, -ih / 2.0 + ry_s);
            cr.scale (sx_r, sy_r);
            cr.set_source_surface (roi_surface, 0, 0);
            cr.get_source ().set_filter (zoom_level > 1.05 ? Cairo.Filter.NEAREST : Cairo.Filter.BILINEAR);
            cr.paint ();
            cr.restore ();
        }
        if (active_mask_module > 0 && !crop_overlay_active && !btn_before.active && current_index >= 0 && current_index < items.length) {
            var it = items[current_index];
            var m = get_active_mask (it);
            double inv_s = 1.0 / scale;
            bool cr_act = it.params.crop_enabled;
            double cx0 = cr_act ? (double) it.params.crop_x : 0.0;
            double cy0 = cr_act ? (double) it.params.crop_y : 0.0;
            double cw0 = cr_act ? double.max (0.01, (double) it.params.crop_w) : 1.0;
            double ch0 = cr_act ? double.max (0.01, (double) it.params.crop_h) : 1.0;
            if (m.type == 1) {
                double gx1s, gy1s, gx2s, gy2s; sensor_norm_to_screen_norm (m.grad_x1, m.grad_y1, out gx1s, out gy1s); sensor_norm_to_screen_norm (m.grad_x2, m.grad_y2, out gx2s, out gy2s);
                double x1 = -iw / 2.0 + ((gx1s - cx0) / cw0) * iw, y1 = -ih / 2.0 + ((gy1s - cy0) / ch0) * ih;
                double x2 = -iw / 2.0 + ((gx2s - cx0) / cw0) * iw, y2 = -ih / 2.0 + ((gy2s - cy0) / ch0) * ih;
                cr.set_source_rgba (0.25, 0.78, 1.0, 0.85);
                cr.set_line_width (1.6 * inv_s);
                cr.move_to (x1, y1);
                cr.line_to (x2, y2);
                cr.stroke ();
                cr.arc (x1, y1, 6.0 * inv_s, 0, 2 * Math.PI); cr.fill ();
                cr.set_source_rgba (1.0, 0.85, 0.25, 0.95);
                cr.arc (x2, y2, 6.0 * inv_s, 0, 2 * Math.PI); cr.fill ();
            } else if (m.type == 2) {
                double rcx_s, rcy_s; sensor_norm_to_screen_norm (m.rad_cx, m.rad_cy, out rcx_s, out rcy_s); double cx = -iw / 2.0 + ((rcx_s - cx0) / cw0) * iw, cy = -ih / 2.0 + ((rcy_s - cy0) / ch0) * ih;
                double g_rot = it.params.geom_enabled ? (double) it.params.rotate_deg : 0.0;
                double az = get_geom_auto_zoom (it.params);
                double min_d = double.min (iw / cw0, ih / ch0) * az; double rx = m.rad_rx * min_d, ry = m.rad_ry * min_d, ang = (m.rad_angle - g_rot) * (Math.PI / 180.0);
                cr.save (); cr.translate (cx, cy); cr.rotate (ang); cr.scale (rx, ry);
                cr.arc (0, 0, 1.0, 0, 2 * Math.PI); cr.restore ();
                cr.set_source_rgba (0.25, 0.78, 1.0, 0.85);
                cr.set_line_width (1.6 * inv_s);
                cr.stroke ();
                cr.set_source_rgba (0.25, 0.78, 1.0, 0.95); cr.arc (cx, cy, 5.0 * inv_s, 0, 2 * Math.PI); cr.fill ();
                cr.set_source_rgba (1.0, 0.85, 0.25, 0.95); cr.arc (cx + Math.cos (ang) * rx, cy + Math.sin (ang) * rx, 6.5 * inv_s, 0, 2 * Math.PI); cr.fill ();
                cr.set_source_rgba (0.35, 0.95, 0.65, 0.95); cr.arc (cx - Math.sin (ang) * ry, cy + Math.cos (ang) * ry, 6.5 * inv_s, 0, 2 * Math.PI); cr.fill ();
            } else if (m.type == 3) {
                double min_dim = double.min (iw / cw0, ih / ch0);
                if (m.brush_count > 0 && is_painting_brush) {
                    unowned float[] bx = (float[]) (&m.brush_x); unowned float[] by = (float[]) (&m.brush_y); unowned float[] br = (float[]) (&m.brush_r);
                    cr.set_source_rgba (1.0, 0.84, 0.12, 0.38);
                    cr.set_line_cap (Cairo.LineCap.ROUND); cr.set_line_join (Cairo.LineJoin.ROUND);
                    for (int i = 0; i < m.brush_count; i++) {
                        if (br[i] <= 0.0f) continue;
                        double r_draw = br[i] * min_dim * double.max (0.35, (double) m.brush_hardness);
                        cr.set_line_width (r_draw * 2.0);
                        double bxs, bys; sensor_norm_to_screen_norm (bx[i], by[i], out bxs, out bys); double u1 = (bxs - cx0) / cw0, v1 = (bys - cy0) / ch0;
                        double x1 = -iw / 2.0 + u1 * iw, y1 = -ih / 2.0 + v1 * ih;
                        if (i > 0 && br[i - 1] > 0.0f) {
                            double bx0s, by0s; sensor_norm_to_screen_norm (bx[i - 1], by[i - 1], out bx0s, out by0s);
                            double u0 = (bx0s - cx0) / cw0, v0 = (by0s - cy0) / ch0;
                            cr.move_to (-iw / 2.0 + u0 * iw, -ih / 2.0 + v0 * ih); cr.line_to (x1, y1); cr.stroke ();
                        } else { cr.arc (x1, y1, r_draw, 0, 2 * Math.PI); cr.fill (); }
                    }
                }
            } else if (m.type == 5 && m.path_count > 0) {
                unowned float[] px = (float[]) (&m.path_x); unowned float[] py = (float[]) (&m.path_y);
                int cnt = m.path_count;
                if (cnt < 3) {
                    cr.set_source_rgba (0.25, 0.88, 0.65, 0.90); cr.set_line_width (1.6 * inv_s);
                    for (int i = 0; i < cnt; i++) { double pxs, pys; sensor_norm_to_screen_norm (px[i], py[i], out pxs, out pys); double vx = -iw / 2.0 + ((pxs - cx0) / cw0) * iw, vy = -ih / 2.0 + ((pys - cy0) / ch0) * ih; if (i == 0) cr.move_to (vx, vy); else cr.line_to (vx, vy); }
                    cr.stroke ();
                } else {
                    int sub = 16;
                    double[] sx = new double[cnt * sub]; double[] sy = new double[cnt * sub];
                    int sc = 0;
                    for (int i = 0; i < cnt; i++) {
                        int i0 = (i - 1 + cnt) % cnt, i1 = i, i2 = (i + 1) % cnt, i3 = (i + 2) % cnt;
                        double p0x, p0y, p1x, p1y, p2x, p2y, p3x, p3y;
                        sensor_norm_to_screen_norm (px[i0], py[i0], out p0x, out p0y);
                        sensor_norm_to_screen_norm (px[i1], py[i1], out p1x, out p1y);
                        sensor_norm_to_screen_norm (px[i2], py[i2], out p2x, out p2y);
                        sensor_norm_to_screen_norm (px[i3], py[i3], out p3x, out p3y);
                        double x0 = -iw / 2.0 + ((p0x - cx0) / cw0) * iw, y0 = -ih / 2.0 + ((p0y - cy0) / ch0) * ih;
                        double x1 = -iw / 2.0 + ((p1x - cx0) / cw0) * iw, y1 = -ih / 2.0 + ((p1y - cy0) / ch0) * ih;
                        double x2 = -iw / 2.0 + ((p2x - cx0) / cw0) * iw, y2 = -ih / 2.0 + ((p2y - cy0) / ch0) * ih;
                        double x3 = -iw / 2.0 + ((p3x - cx0) / cw0) * iw, y3 = -ih / 2.0 + ((p3y - cy0) / ch0) * ih;
                        double dt0 = Math.pow (Math.hypot (x1 - x0, y1 - y0) + 1e-4, 0.5);
                        double dt1 = Math.pow (Math.hypot (x2 - x1, y2 - y1) + 1e-4, 0.5);
                        double dt2 = Math.pow (Math.hypot (x3 - x2, y3 - y2) + 1e-4, 0.5);
                        double t1x = ((x1 - x0) / dt0 - (x2 - x0) / (dt0 + dt1) + (x2 - x1) / dt1) * dt1;
                        double t1y = ((y1 - y0) / dt0 - (y2 - y0) / (dt0 + dt1) + (y2 - y1) / dt1) * dt1;
                        double t2x = ((x2 - x1) / dt1 - (x3 - x1) / (dt1 + dt2) + (x3 - x2) / dt2) * dt1;
                        double t2y = ((y2 - y1) / dt1 - (y3 - y1) / (dt1 + dt2) + (y3 - y2) / dt2) * dt1;
                        for (int s = 0; s < sub; s++) {
                            double u = (double) s / (double) sub, u2 = u * u, u3 = u2 * u;
                            double h00 = 2 * u3 - 3 * u2 + 1, h10 = u3 - 2 * u2 + u, h01 = -2 * u3 + 3 * u2, h11 = u3 - u2;
                            sx[sc] = h00 * x1 + h10 * t1x + h01 * x2 + h11 * t2x;
                            sy[sc] = h00 * y1 + h10 * t1y + h01 * y2 + h11 * t2y;
                            sc++;
                        }
                    }
                    double poly_area = 0.0;
                    for (int i = 0; i < sc; i++) { int j = (i + 1) % sc; poly_area += sx[i] * sy[j] - sx[j] * sy[i]; }
                    double sgn = (poly_area >= 0.0) ? 1.0 : -1.0;
                    double f_px = m.path_feather * double.min (iw / cw0, ih / ch0);
                    cr.save ();
                    cr.set_line_join (Cairo.LineJoin.ROUND); cr.set_line_cap (Cairo.LineCap.ROUND);
                    cr.set_source_rgba (0.25, 0.88, 0.65, 0.50); cr.set_line_width (1.2 * inv_s); cr.set_dash ({ 5.0 * inv_s, 5.0 * inv_s }, 0);
                    double last_ox = 0.0, last_oy = 0.0, last_ang = 0.0; bool has_o = false;
                    for (int ii = 0; ii <= sc; ii++) {
                        int i = ii % sc;
                        int ip = (i - 1 + sc) % sc, inx = (i + 1) % sc;
                        double tx = sx[inx] - sx[ip], ty = sy[inx] - sy[ip], tl = Math.hypot (tx, ty) + 1e-6;
                        double nx_o = sgn * (ty / tl), ny_o = -sgn * (tx / tl);
                        double ang = Math.atan2 (ny_o, nx_o);
                        double ox = sx[i] + nx_o * f_px, oy = sy[i] + ny_o * f_px;
                        if (!has_o) { cr.move_to (ox, oy); last_ox = ox; last_oy = oy; last_ang = ang; has_o = true; }
                        else {
                            double da = ang - last_ang;
                            while (da > Math.PI) da -= 2 * Math.PI;
                            while (da < -Math.PI) da += 2 * Math.PI;
                            if (da.abs () > 0.22) {
                                int steps = (int) (da.abs () / 0.14) + 1;
                                for (int k = 1; k <= steps; k++) {
                                    double a = last_ang + da * ((double) k / steps);
                                    double ax = sx[i] + Math.cos (a) * f_px, ay = sy[i] + Math.sin (a) * f_px;
                                    cr.line_to (ax, ay); last_ox = ax; last_oy = ay;
                                }
                            } else if (Math.hypot (ox - last_ox, oy - last_oy) > 2.0 * inv_s) {
                                cr.line_to (ox, oy); last_ox = ox; last_oy = oy;
                            }
                            last_ang = ang;
                        }
                    }
                    cr.close_path (); cr.stroke (); cr.restore ();
                    cr.set_line_join (Cairo.LineJoin.ROUND);
                    cr.set_source_rgba (0.25, 0.88, 0.65, 0.92); cr.set_line_width (1.6 * inv_s);
                    for (int i = 0; i < sc; i++) { if (i == 0) cr.move_to (sx[i], sy[i]); else cr.line_to (sx[i], sy[i]); }
                    cr.close_path (); cr.stroke ();
                }
                for (int i = 0; i < cnt; i++) { double pxs, pys; sensor_norm_to_screen_norm (px[i], py[i], out pxs, out pys); cr.arc (-iw / 2.0 + ((pxs - cx0) / cw0) * iw, -ih / 2.0 + ((pys - cy0) / ch0) * ih, 5.0 * inv_s, 0, 2 * Math.PI); cr.fill (); }
            }
        }
        if (crop_overlay_active && !btn_before.active && current_index >= 0 && current_index < items.length) {
            var it = items[current_index];
            double rx = -iw / 2.0 + it.params.crop_x * iw;
            double ry = -ih / 2.0 + it.params.crop_y * ih;
            double rw = it.params.crop_w * iw;
            double rh = it.params.crop_h * ih;

            /* Ztmaveni mimo vyrez */
            cr.set_source_rgba (0.0, 0.0, 0.0, 0.52);
            cr.rectangle (-iw / 2.0, -ih / 2.0, iw, ry + ih / 2.0);
            cr.rectangle (-iw / 2.0, ry + rh, iw, ih / 2.0 - (ry + rh));
            cr.rectangle (-iw / 2.0, ry, rx + iw / 2.0, rh);
            cr.rectangle (rx + rw, ry, iw / 2.0 - (rx + rw), rh);
            cr.fill ();

            /* Bily ramecek + mrizka pravidla tretin */
            double inv_s = 1.0 / scale;
            cr.set_source_rgba (1.0, 1.0, 1.0, 0.92);
            cr.set_line_width (1.6 * inv_s);
            cr.rectangle (rx, ry, rw, rh);
            cr.stroke ();

            cr.set_source_rgba (1.0, 1.0, 1.0, 0.38);
            cr.set_line_width (1.0 * inv_s);
            for (int g = 1; g <= 2; g++) {
                cr.move_to (rx + rw * g / 3.0, ry);
                cr.line_to (rx + rw * g / 3.0, ry + rh);
                cr.move_to (rx, ry + rh * g / 3.0);
                cr.line_to (rx + rw, ry + rh * g / 3.0);
            }
            cr.stroke ();

            /* Popisek presneho rozmeru orezu v pixelech primo nad rameckem */
            double full_w, full_h;
            get_real_image_dims (out full_w, out full_h);
            int cw_px = int.max (1, (int) Math.round (it.params.crop_w * full_w));
            int ch_px = int.max (1, (int) Math.round (it.params.crop_h * full_h));
            string dim_txt = @"$cw_px × $ch_px px";
            cr.save ();
            cr.set_font_size (12.0 * inv_s);
            Cairo.TextExtents ext;
            cr.text_extents (dim_txt, out ext);
            double bx = rx + 6.0 * inv_s;
            double by = (ry - 22.0 * inv_s > -ih / 2.0 + 4.0 * inv_s) ? (ry - 22.0 * inv_s) : (ry + 6.0 * inv_s);
            cr.set_source_rgba (0.08, 0.08, 0.10, 0.78);
            cr.rectangle (bx - 4.0 * inv_s, by - 2.0 * inv_s, ext.width + 10.0 * inv_s, 18.0 * inv_s);
            cr.fill ();
            cr.set_source_rgba (1.0, 1.0, 1.0, 0.95);
            cr.move_to (bx + 1.0 * inv_s, by + 12.0 * inv_s);
            cr.show_text (dim_txt);
            cr.restore ();

            /* Rohove i stredove uchyty na stranach (jako v Darktable) */
            double hs = 5.5 * inv_s;
            double bw = 12.0 * inv_s, bh = 4.0 * inv_s;
            cr.set_source_rgba (0.05, 0.05, 0.07, 0.75);
            cr.rectangle (rx - hs - 1*inv_s, ry - hs - 1*inv_s, hs * 2 + 2*inv_s, hs * 2 + 2*inv_s);
            cr.rectangle (rx + rw - hs - 1*inv_s, ry - hs - 1*inv_s, hs * 2 + 2*inv_s, hs * 2 + 2*inv_s);
            cr.rectangle (rx + rw - hs - 1*inv_s, ry + rh - hs - 1*inv_s, hs * 2 + 2*inv_s, hs * 2 + 2*inv_s);
            cr.rectangle (rx - hs - 1*inv_s, ry + rh - hs - 1*inv_s, hs * 2 + 2*inv_s, hs * 2 + 2*inv_s);
            cr.rectangle (rx + rw * 0.5 - bw - 1*inv_s, ry - bh - 1*inv_s, bw * 2 + 2*inv_s, bh * 2 + 2*inv_s);
            cr.rectangle (rx + rw * 0.5 - bw - 1*inv_s, ry + rh - bh - 1*inv_s, bw * 2 + 2*inv_s, bh * 2 + 2*inv_s);
            cr.rectangle (rx - bh - 1*inv_s, ry + rh * 0.5 - bw - 1*inv_s, bh * 2 + 2*inv_s, bw * 2 + 2*inv_s);
            cr.rectangle (rx + rw - bh - 1*inv_s, ry + rh * 0.5 - bw - 1*inv_s, bh * 2 + 2*inv_s, bw * 2 + 2*inv_s);
            cr.fill ();
            cr.set_source_rgb (1.0, 1.0, 1.0);
            cr.rectangle (rx - hs, ry - hs, hs * 2, hs * 2);
            cr.rectangle (rx + rw - hs, ry - hs, hs * 2, hs * 2);
            cr.rectangle (rx + rw - hs, ry + rh - hs, hs * 2, hs * 2);
            cr.rectangle (rx - hs, ry + rh - hs, hs * 2, hs * 2);
            cr.rectangle (rx + rw * 0.5 - bw, ry - bh, bw * 2, bh * 2);
            cr.rectangle (rx + rw * 0.5 - bw, ry + rh - bh, bw * 2, bh * 2);
            cr.rectangle (rx - bh, ry + rh * 0.5 - bw, bh * 2, bw * 2);
            cr.rectangle (rx + rw - bh, ry + rh * 0.5 - bw, bh * 2, bw * 2);
            cr.fill ();
        }
        cr.restore ();
        if (geom_grid_active && rendered_surface != null) {
            double giw = rendered_surface.get_width ();
            double gih = rendered_surface.get_height ();
            double gfit = double.min (width / giw, height / gih);
            double gsc = gfit * zoom_level;
            double gdx = (width - giw * gsc) / 2.0 + pan_x;
            double gdy = (height - gih * gsc) / 2.0 + pan_y;
            cr.set_source_rgba (1.0, 1.0, 1.0, 0.35);
            cr.set_line_width (1.0);
            for (int i = 1; i <= 5; i++) {
                double gx = gdx + (giw * gsc) * (i / 6.0);
                double gy = gdy + (gih * gsc) * (i / 6.0);
                cr.move_to (gx, gdy); cr.line_to (gx, gdy + gih * gsc);
                cr.move_to (gdx, gy); cr.line_to (gdx + giw * gsc, gy);
            }
            cr.stroke ();
        }
        if (wb_pick_active && wb_dragging) {
            double rx = double.min (wb_drag_x0, wb_drag_x1), ry = double.min (wb_drag_y0, wb_drag_y1);
            double rw = (wb_drag_x1 - wb_drag_x0).abs (), rh = (wb_drag_y1 - wb_drag_y0).abs ();
            cr.set_source_rgba (1.0, 0.92, 0.35, 0.14); cr.rectangle (rx, ry, rw, rh); cr.fill ();
            cr.set_source_rgba (0.0, 0.0, 0.0, 0.70); cr.set_line_width (2.5); cr.rectangle (rx, ry, rw, rh); cr.stroke ();
            cr.set_source_rgba (1.0, 0.92, 0.35, 0.95); cr.set_line_width (1.5); cr.set_dash ({ 5.0, 4.0 }, 0);
            cr.rectangle (rx, ry, rw, rh); cr.stroke (); cr.set_dash (null, 0);
        }
        if (active_mask_module > 0 && !crop_overlay_active && !btn_before.active && current_index >= 0 && current_index < items.length) {
            var m_cur = get_active_mask (items[current_index]);
            if (m_cur.type == 3 && mouse_x > 0 && mouse_y > 0) {
                double r_outer = brush_cursor_r * double.min (iw, ih) * scale;
                double r_in = r_outer * double.max (0.20, (double) m_cur.brush_hardness);
                cr.set_source_rgba (1.0, 0.92, 0.35, 0.45); cr.set_line_width (1.2); cr.set_dash ({ 4.0, 4.0 }, 0);
                cr.arc (mouse_x, mouse_y, r_outer, 0, 2 * Math.PI); cr.stroke ();
                cr.set_dash (null, 0); cr.set_source_rgba (1.0, 0.92, 0.35, 0.92); cr.set_line_width (1.5);
                cr.arc (mouse_x, mouse_y, r_in, 0, 2 * Math.PI); cr.stroke ();
            }
        }
    }

    private void setup_canvas_controllers () {
        var motion = new EventControllerMotion ();
        motion.motion.connect ((x, y) => {
            if (wb_pick_active) return;
            mouse_x = x; mouse_y = y;
            if (active_mask_module > 0) canvas.queue_draw ();
            if (crop_overlay_active && crop_drag_handle == 0 && rendered_surface != null && current_index >= 0 && current_index < items.length) {
                var it = items[current_index];
                double nx, ny;
                widget_to_norm (x, y, out nx, out ny);
                double tol = 0.035;
                double x0 = it.params.crop_x, y0 = it.params.crop_y;
                double x1 = x0 + it.params.crop_w, y1 = y0 + it.params.crop_h;
                if (((nx - x0).abs () < tol && (ny - y0).abs () < tol) || ((nx - x1).abs () < tol && (ny - y1).abs () < tol))
                    canvas.set_cursor_from_name ("nwse-resize");
                else if (((nx - x1).abs () < tol && (ny - y0).abs () < tol) || ((nx - x0).abs () < tol && (ny - y1).abs () < tol))
                    canvas.set_cursor_from_name ("nesw-resize");
                else if (((ny - y0).abs () < tol || (ny - y1).abs () < tol) && nx > x0 && nx < x1)
                    canvas.set_cursor_from_name ("ns-resize");
                else if (((nx - x0).abs () < tol || (nx - x1).abs () < tol) && ny > y0 && ny < y1)
                    canvas.set_cursor_from_name ("ew-resize");
                else if (nx > x0 && nx < x1 && ny > y0 && ny < y1)
                    canvas.set_cursor_from_name ("move");
                else
                    canvas.set_cursor_from_name ("default");
            } else if (!crop_overlay_active) {
                canvas.set_cursor_from_name ("default");
            }
        });
        canvas.add_controller (motion);

        var scroll = new EventControllerScroll (EventControllerScrollFlags.VERTICAL);
        scroll.scroll.connect ((dx, dy) => {
            var st = scroll.get_current_event_state ();
            if (active_mask_module > 0 && current_index >= 0) {
                var it = items[current_index]; var m = get_active_mask (it);
                if (m.type == 3 && (st & Gdk.ModifierType.SHIFT_MASK) != 0) { brush_cursor_r = (float) (brush_cursor_r * (dy < 0 ? 1.15 : 0.87)).clamp (0.005, 0.25); canvas.queue_draw (); return true; }
                if (m.type == 3 && (st & Gdk.ModifierType.CONTROL_MASK) != 0) { m.brush_hardness = (float) (m.brush_hardness + (dy < 0 ? 0.08 : -0.08)).clamp (0.05, 1.0); set_mask_for_module (it, active_mask_module, m); canvas.queue_draw (); rerender_preview (); return true; }
            }
            step_zoom_at (mouse_x, mouse_y, dy < 0);
            return true;
        });
        canvas.add_controller (scroll);

        var mid_click = new GestureClick ();
        mid_click.set_button (2);
        mid_click.set_propagation_phase (PropagationPhase.CAPTURE);
        mid_click.pressed.connect ((n_press, x, y) => {
            canvas.grab_focus ();
            mid_click.set_state (EventSequenceState.CLAIMED);
            cycle_zoom_at (x, y);
        });
        canvas.add_controller (mid_click);

        var dbl_click = new GestureClick ();
        dbl_click.set_button (1);
        dbl_click.pressed.connect ((n_press, x, y) => {
            if (n_press == 2 && !crop_overlay_active && active_mask_module == 0) {
                dbl_click.set_state (EventSequenceState.CLAIMED);
                back_to_lighttable ();
            }
        });
        canvas.add_controller (dbl_click);

        var drag = new GestureDrag ();
        drag.set_button (1);
        drag.drag_begin.connect ((x, y) => {
            if (wb_pick_active && proxy_buf != null && rendered_surface != null && current_index >= 0) {
                wb_dragging = true;
                wb_drag_x0 = x; wb_drag_y0 = y;
                wb_drag_x1 = x; wb_drag_y1 = y;
                canvas.queue_draw ();
                return;
            }
            drag_last_x = pan_x;
            drag_last_y = pan_y;
            crop_drag_handle = 0;
            mask_drag_handle = 0;
            bool shift_pan = (zoom_level > 1.05 && (drag.get_current_event_state () & Gdk.ModifierType.SHIFT_MASK) != 0);
            if (!shift_pan && !crop_overlay_active && active_mask_module > 0 && rendered_surface != null && current_index >= 0 && current_index < items.length) {
                var it = items[current_index];
                var m = get_active_mask (it);
                double nx, ny;
                widget_to_norm (x, y, out nx, out ny);
                double iw_s = (double) rendered_surface.get_width (), ih_s = (double) rendered_surface.get_height ();
                double fit_s = double.min ((double) canvas.get_width () / iw_s, (double) canvas.get_height () / ih_s);
                double disp_px = double.min (iw_s, ih_s) * fit_s * zoom_level;
                double cw_s = it.params.crop_enabled ? double.max (0.05, (double) it.params.crop_w) : 1.0;
                double ch_s = it.params.crop_enabled ? double.max (0.05, (double) it.params.crop_h) : 1.0;
                double crop_scale = double.min (cw_s, ch_s);
                double tol = (14.0 / double.max (80.0, disp_px)) * crop_scale;
                if (m.type == 1) {
                    if (Math.hypot (nx - m.grad_x1, ny - m.grad_y1) < tol) mask_drag_handle = 1;
                    else if (Math.hypot (nx - m.grad_x2, ny - m.grad_y2) < tol) mask_drag_handle = 2;
                } else if (m.type == 2) {
                    double iw = iw_s / cw_s, ih = ih_s / ch_s;
                    double g_rot_b = it.params.geom_enabled ? (double) it.params.rotate_deg : 0.0;
                    double az_b = get_geom_auto_zoom (it.params);
                    double ang = (m.rad_angle - g_rot_b) * (Math.PI / 180.0);
                    double min_d = double.min (iw, ih) * az_b; double rx_px = m.rad_rx * min_d, ry_px = m.rad_ry * min_d;
                    double rcx_sc, rcy_sc; sensor_norm_to_screen_norm (m.rad_cx, m.rad_cy, out rcx_sc, out rcy_sc);
                    double hx_sc = rcx_sc + (Math.cos (ang) * rx_px) / iw, hy_sc = rcy_sc + (Math.sin (ang) * rx_px) / ih;
                    double vx_sc = rcx_sc - (Math.sin (ang) * ry_px) / iw, vy_sc = rcy_sc + (Math.cos (ang) * ry_px) / ih;
                    double hx, hy, vx, vy;
                    screen_norm_to_sensor_norm (hx_sc, hy_sc, out hx, out hy);
                    screen_norm_to_sensor_norm (vx_sc, vy_sc, out vx, out vy);
                    double tol_r = tol * 1.85;
                    if (Math.hypot (nx - m.rad_cx, ny - m.rad_cy) < tol_r) mask_drag_handle = 1;
                    else if (Math.hypot (nx - hx, ny - hy) < tol_r) mask_drag_handle = 2;
                    else if (Math.hypot (nx - vx, ny - vy) < tol_r) mask_drag_handle = 3;
                } else if (m.type == 3 && nx >= -0.5 && nx <= 1.5 && ny >= -0.5 && ny <= 1.5) {
                    if (m._show_mask == 0) { toggle_exclusive_mask_eye (active_mask_module, true); m = get_active_mask (it); }
                    is_painting_brush = true;
                    if (m.brush_count > 0) m.add_brush_pt (-1.0f, -1.0f, -1.0f);
                    double c_sc = (it.params.crop_enabled && !crop_overlay_active) ? double.min (cw_s, ch_s) : 1.0;
                    m.add_brush_pt ((float) nx, (float) ny, (float) (brush_cursor_r * c_sc));
                    set_mask_for_module (it, active_mask_module, m); canvas.queue_draw ();
                } else if (m.type == 5 && nx >= -0.5 && nx <= 1.5 && ny >= -0.5 && ny <= 1.5) {
                    if (m._show_mask == 0) { toggle_exclusive_mask_eye (active_mask_module, true); m = get_active_mask (it); }
                    unowned float[] px = (float[]) (&m.path_x); unowned float[] py = (float[]) (&m.path_y);
                    double pt_tol = (11.0 / double.max (80.0, disp_px)) * crop_scale;
                    double edge_tol = (8.0 / double.max (80.0, disp_px)) * crop_scale;
                    int hit = -1;
                    for (int i = 0; i < m.path_count; i++) if (Math.hypot (nx - px[i], ny - py[i]) < pt_tol) { hit = i; break; }
                    if (hit >= 0) {
                        mask_drag_handle = 10 + hit;
                    } else {
                        int ins_edge = -1;
                        if (m.path_count >= 3 && m.path_count < 32) {
                            for (int i = 0; i < m.path_count; i++) {
                                int j = (i + 1) % m.path_count;
                                double vx = px[j] - px[i], vy = py[j] - py[i], l2 = vx * vx + vy * vy;
                                if (l2 > 1e-8) {
                                    double u = ((nx - px[i]) * vx + (ny - py[i]) * vy) / l2;
                                    if (u > 0.12 && u < 0.88 && Math.hypot (nx - (px[i] + u * vx), ny - (py[i] + u * vy)) < edge_tol) { ins_edge = j; break; }
                                }
                            }
                        }
                        if (ins_edge >= 0) {
                            for (int k = m.path_count; k > ins_edge; k--) { px[k] = px[k - 1]; py[k] = py[k - 1]; }
                            px[ins_edge] = (float) nx; py[ins_edge] = (float) ny; m.path_count++;
                            mask_drag_handle = 10 + ins_edge;
                        } else {
                            m.add_path_pt ((float) nx, (float) ny);
                            mask_drag_handle = 10 + (m.path_count - 1);
                        }
                        set_mask_for_module (it, active_mask_module, m); canvas.queue_draw ();
                    }
                }
            }
            if (crop_overlay_active && rendered_surface != null && current_index >= 0 && current_index < items.length) {
                var it = items[current_index];
                double nx, ny;
                widget_to_norm (x, y, out nx, out ny);
                double tol = 0.04;
                double x0 = it.params.crop_x, y0 = it.params.crop_y;
                double x1 = x0 + it.params.crop_w, y1 = y0 + it.params.crop_h;
                record_undo_before_change (it, "2. Crop");
                if ((nx - x0).abs () < tol && (ny - y0).abs () < tol) crop_drag_handle = 1;
                else if ((nx - x1).abs () < tol && (ny - y0).abs () < tol) crop_drag_handle = 2;
                else if ((nx - x1).abs () < tol && (ny - y1).abs () < tol) crop_drag_handle = 3;
                else if ((nx - x0).abs () < tol && (ny - y1).abs () < tol) crop_drag_handle = 4;
                else if ((ny - y0).abs () < tol && nx > x0 && nx < x1) crop_drag_handle = 6;
                else if ((nx - x1).abs () < tol && ny > y0 && ny < y1) crop_drag_handle = 7;
                else if ((ny - y1).abs () < tol && nx > x0 && nx < x1) crop_drag_handle = 8;
                else if ((nx - x0).abs () < tol && ny > y0 && ny < y1) crop_drag_handle = 9;
                else if (nx > x0 && nx < x1 && ny > y0 && ny < y1) crop_drag_handle = 5;

                if (crop_drag_handle > 0) {
                    crop_start_x = x0; crop_start_y = y0;
                    crop_start_w = it.params.crop_w; crop_start_h = it.params.crop_h;
                }
            }
        });
        drag.drag_update.connect ((ox, oy) => {
            if (wb_pick_active && wb_dragging) {
                wb_drag_x1 = wb_drag_x0 + ox;
                wb_drag_y1 = wb_drag_y0 + oy;
                canvas.queue_draw ();
                return;
            }
            if (is_painting_brush && rendered_surface != null && current_index >= 0) {
                var it = items[current_index]; var m = get_active_mask (it); double nx, ny; widget_to_norm (mouse_x, mouse_y, out nx, out ny);
                if (nx >= -0.5 && nx <= 1.5 && ny >= -0.5 && ny <= 1.5) {
                    unowned float[] bx = (float[]) (&m.brush_x); unowned float[] by = (float[]) (&m.brush_y);
                    float step = float.max (0.006f, brush_cursor_r * 0.45f);
                    bool add = (m.brush_count == 0);
                    if (!add && m.brush_count > 0) {
                        int last = m.brush_count - 1;
                        if (Math.hypot (nx - bx[last], ny - by[last]) >= step) add = true;
                    }
                    if (add) { double c_sc = (it.params.crop_enabled && !crop_overlay_active) ? double.min (double.max (0.01, it.params.crop_w), double.max (0.01, it.params.crop_h)) : 1.0; m.add_brush_pt ((float) nx, (float) ny, (float) (brush_cursor_r * c_sc)); set_mask_for_module (it, active_mask_module, m); }
                    canvas.queue_draw ();
                }
                return;
            }
            if (mask_drag_handle > 0 && rendered_surface != null && current_index >= 0) {
                var it = items[current_index]; double nx, ny; widget_to_norm (mouse_x, mouse_y, out nx, out ny);
                if (mask_drag_handle >= 10) {
                    var m = get_active_mask (it); int vi = mask_drag_handle - 10;
                    unowned float[] px = (float[]) (&m.path_x); unowned float[] py = (float[]) (&m.path_y);
                    if (vi >= 0 && vi < m.path_count) { px[vi] = (float) nx.clamp (-0.5, 1.5); py[vi] = (float) ny.clamp (-0.5, 1.5); }
                    set_mask_for_module (it, active_mask_module, m);
                } else update_active_mask_handle (it, mask_drag_handle, (float) nx.clamp (-0.5, 1.5), (float) ny.clamp (-0.5, 1.5));
                canvas.queue_draw (); return;
            }
            if (crop_drag_handle > 0 && rendered_surface != null && current_index >= 0) {
                var it = items[current_index];
                double iw = rendered_surface.get_width ();
                double ih = rendered_surface.get_height ();
                double fit = double.min (canvas.get_width () / iw, canvas.get_height () / ih);
                double scale = fit * zoom_level;
                double dnx = ox / (iw * scale);
                double dny = oy / (ih * scale);

                double nx = crop_start_x, ny = crop_start_y, nw = crop_start_w, nh = crop_start_h;
                double img_ratio = iw / ih;
                if (crop_drag_handle == 5) {
                    nx = (crop_start_x + dnx).clamp (0.0, 1.0 - nw);
                    ny = (crop_start_y + dny).clamp (0.0, 1.0 - nh);
                } else if (crop_drag_handle == 3) {
                    nw = (crop_start_w + dnx).clamp (0.08, 1.0 - nx);
                    nh = (crop_aspect > 0.01) ? (nw * img_ratio / crop_aspect) : (crop_start_h + dny).clamp (0.08, 1.0 - ny);
                    if (ny + nh > 1.0) { nh = 1.0 - ny; if (crop_aspect > 0.01) nw = nh * crop_aspect / img_ratio; }
                } else if (crop_drag_handle == 1) {
                    double right = crop_start_x + crop_start_w;
                    double bottom = crop_start_y + crop_start_h;
                    nw = (crop_start_w - dnx).clamp (0.08, right);
                    nh = (crop_aspect > 0.01) ? (nw * img_ratio / crop_aspect) : (crop_start_h - dny).clamp (0.08, bottom);
                    if (nh > bottom) { nh = bottom; if (crop_aspect > 0.01) nw = nh * crop_aspect / img_ratio; }
                    nx = right - nw;
                    ny = bottom - nh;
                } else if (crop_drag_handle == 2) {
                    double bottom = crop_start_y + crop_start_h;
                    nw = (crop_start_w + dnx).clamp (0.08, 1.0 - nx);
                    nh = (crop_aspect > 0.01) ? (nw * img_ratio / crop_aspect) : (crop_start_h - dny).clamp (0.08, bottom);
                    if (nh > bottom) { nh = bottom; if (crop_aspect > 0.01) nw = nh * crop_aspect / img_ratio; }
                    ny = bottom - nh;
                } else if (crop_drag_handle == 4) {
                    double right = crop_start_x + crop_start_w;
                    nw = (crop_start_w - dnx).clamp (0.08, right);
                    nh = (crop_aspect > 0.01) ? (nw * img_ratio / crop_aspect) : (crop_start_h + dny).clamp (0.08, 1.0 - ny);
                    if (ny + nh > 1.0) { nh = 1.0 - ny; if (crop_aspect > 0.01) nw = nh * crop_aspect / img_ratio; }
                    nx = right - nw;
                } else if (crop_drag_handle == 6) {
                    double bottom = crop_start_y + crop_start_h;
                    nh = (crop_start_h - dny).clamp (0.08, bottom);
                    if (crop_aspect > 0.01) { nw = (nh * crop_aspect / img_ratio).clamp (0.08, 1.0); nh = nw * img_ratio / crop_aspect; nx = (crop_start_x + (crop_start_w - nw) * 0.5).clamp (0.0, 1.0 - nw); }
                    ny = bottom - nh;
                } else if (crop_drag_handle == 8) {
                    nh = (crop_start_h + dny).clamp (0.08, 1.0 - ny);
                    if (crop_aspect > 0.01) { nw = (nh * crop_aspect / img_ratio).clamp (0.08, 1.0); nh = nw * img_ratio / crop_aspect; nx = (crop_start_x + (crop_start_w - nw) * 0.5).clamp (0.0, 1.0 - nw); }
                } else if (crop_drag_handle == 7) {
                    nw = (crop_start_w + dnx).clamp (0.08, 1.0 - nx);
                    if (crop_aspect > 0.01) { nh = (nw * img_ratio / crop_aspect).clamp (0.08, 1.0); nw = nh * crop_aspect / img_ratio; ny = (crop_start_y + (crop_start_h - nh) * 0.5).clamp (0.0, 1.0 - nh); }
                } else if (crop_drag_handle == 9) {
                    double right = crop_start_x + crop_start_w;
                    nw = (crop_start_w - dnx).clamp (0.08, right);
                    if (crop_aspect > 0.01) { nh = (nw * img_ratio / crop_aspect).clamp (0.08, 1.0); nw = nh * crop_aspect / img_ratio; ny = (crop_start_y + (crop_start_h - nh) * 0.5).clamp (0.0, 1.0 - nh); }
                    nx = right - nw;
                }

                it.params.crop_enabled = true;
                it.params.crop_x = (float) nx;
                it.params.crop_y = (float) ny;
                it.params.crop_w = (float) nw;
                it.params.crop_h = (float) nh;
                canvas.queue_draw ();
                return;
            }
            if (zoom_level > 1.01) {
                pan_x = drag_last_x + ox;
                pan_y = drag_last_y + oy;
                clamp_pan ();
                canvas.queue_draw ();
                if (full_buf != null && !crop_overlay_active && (!using_full_res || roi_active)) {
                    if (pan_roi_timer_id != 0) Source.remove (pan_roi_timer_id);
                    pan_roi_timer_id = Timeout.add (45, () => { pan_roi_timer_id = 0; ++bg_render_gen; trigger_full_res_worker (); return false; });
                }
            }
        });
        drag.drag_end.connect ((ox, oy) => {
            if (wb_pick_active && wb_dragging) {
                wb_dragging = false;
                wb_drag_x1 = wb_drag_x0 + ox; wb_drag_y1 = wb_drag_y0 + oy;
                if (proxy_buf != null && rendered_surface != null && current_index >= 0) {
                    double nx0, ny0, nx1, ny1;
                    widget_to_norm (wb_drag_x0, wb_drag_y0, out nx0, out ny0);
                    widget_to_norm (wb_drag_x1, wb_drag_y1, out nx1, out ny1);
                    double min_x = double.min (nx0, nx1).clamp (0.0, 1.0), max_x = double.max (nx0, nx1).clamp (0.0, 1.0);
                    double min_y = double.min (ny0, ny1).clamp (0.0, 1.0), max_y = double.max (ny0, ny1).clamp (0.0, 1.0);
                    var it = items[current_index];
                    if (Math.hypot (ox, oy) < 4.0) {
                        if (nx0 >= 0.0 && nx0 <= 1.0 && ny0 >= 0.0 && ny0 <= 1.0)
                            PhotoLabEngine.Params.compute_wb_from_point (proxy_buf, (float) nx0, (float) ny0, ref it.params);
                    } else if (max_x > min_x && max_y > min_y) {
                        double sum_temp = 0.0, sum_tint = 0.0; int samples = 0, grid = 7;
                        PhotoLabEngine.Params tmp_p = it.params;
                        for (int gy = 0; gy < grid; gy++) {
                            double sy = min_y + (max_y - min_y) * ((gy + 0.5) / (double) grid);
                            for (int gx = 0; gx < grid; gx++) {
                                double sx = min_x + (max_x - min_x) * ((gx + 0.5) / (double) grid);
                                PhotoLabEngine.Params.compute_wb_from_point (proxy_buf, (float) sx, (float) sy, ref tmp_p);
                                sum_temp += tmp_p.wb_temp; sum_tint += tmp_p.wb_tint; samples++;
                            }
                        }
                        if (samples > 0) { it.params.wb_enabled = true; it.params.wb_temp = (float) (sum_temp / samples); it.params.wb_tint = (float) (sum_tint / samples); }
                    }
                    wb_pick_active = false; set_eyedropper_cursor (false);
                    it.is_edited = true; it.save_sidecar (); rebuild_module_panels (); rerender_preview ();
                }
                return;
            }
            if (is_painting_brush || mask_drag_handle > 0) {
                is_painting_brush = false;
                mask_drag_handle = 0;
                if (current_index >= 0 && current_index < items.length) {
                    items[current_index].is_edited = true;
                    items[current_index].save_sidecar ();
                    if (zoom_level > 1.05 && full_buf != null && !crop_overlay_active) { ++bg_render_gen; trigger_full_res_worker (); } else { rerender_preview (); }
                }
            }
            if (crop_drag_handle > 0) {
                crop_drag_handle = 0;
                if (current_index >= 0 && current_index < items.length) { items[current_index].is_edited = true; items[current_index].save_sidecar (); sync_cropped_filmstrip_thumb (current_index); rebuild_module_panels (); rebuild_screen_buf_for_crop_async (); }
            }
        });
        canvas.add_controller (drag);

        var click = new GestureClick ();
        click.set_button (3);
        click.set_propagation_phase (PropagationPhase.CAPTURE);
        click.pressed.connect ((n_press, x, y) => {
            canvas.grab_focus ();
            click.set_state (EventSequenceState.CLAIMED);
            if (n_press == 2) {
                reset_view ();
            } else if (n_press == 1) {
                btn_clip.active = !btn_clip.active;
            }
        });
        canvas.add_controller (click);
    }

    public bool handle_key_event (uint keyval, Gdk.ModifierType state = 0) {
        bool ctrl = (state & Gdk.ModifierType.CONTROL_MASK) != 0;
        bool shift = (state & Gdk.ModifierType.SHIFT_MASK) != 0;
        if (ctrl && shift && (keyval == Gdk.Key.c || keyval == Gdk.Key.C)) {
            selective_copy_modules ();
            return true;
        }
        if (ctrl && shift && (keyval == Gdk.Key.v || keyval == Gdk.Key.V)) {
            selective_paste_modules ();
            return true;
        }
        if (ctrl && (keyval == Gdk.Key.z || keyval == Gdk.Key.Z)) { do_undo (); return true; }
        if (ctrl && (keyval == Gdk.Key.s || keyval == Gdk.Key.S) && current_index >= 0 && current_index < items.length) {
            var it = items[current_index];
            it.is_edited = true;
            it.save_sidecar ();
            string exif_str = format_exif_summary (it.file_path);
            lbl_title.set_markup (@"<b>[$(current_index + 1) / $(items.length)]  $(Markup.escape_text (it.file_name))</b>$exif_str  <span foreground='#57e389'>✓ Saved</span>");
            return true;
        }
        if (ctrl) return false;
        if (current_index >= 0 && current_index < items.length) {
            var cur_it = items[current_index];
            int rnum = -1;
            if (keyval == Gdk.Key.@0 || keyval == Gdk.Key.KP_0) rnum = 0;
            else if (keyval == Gdk.Key.@1 || keyval == Gdk.Key.KP_1) rnum = 1;
            else if (keyval == Gdk.Key.@2 || keyval == Gdk.Key.KP_2) rnum = 2;
            else if (keyval == Gdk.Key.@3 || keyval == Gdk.Key.KP_3) rnum = 3;
            else if (keyval == Gdk.Key.@4 || keyval == Gdk.Key.KP_4) rnum = 4;
            else if (keyval == Gdk.Key.@5 || keyval == Gdk.Key.KP_5) rnum = 5;
            if (rnum != -1) {
                cur_it.apply_rating_shortcut (rnum);
                sync_paired_rating_in_darkroom (cur_it);
                if (dr_rating_widget != null) { dr_rating_widget.rating = cur_it.rating; dr_rating_widget.queue_draw (); }
                return true;
            }
            if (keyval == Gdk.Key.r || keyval == Gdk.Key.R) {
                cur_it.toggle_rejected ();
                sync_paired_rating_in_darkroom (cur_it);
                if (dr_rating_widget != null) { dr_rating_widget.rating = cur_it.rating; dr_rating_widget.queue_draw (); }
                return true;
            }
        }
        if ((keyval == Gdk.Key.Return || keyval == Gdk.Key.KP_Enter) && crop_overlay_active) { crop_overlay_active = false; rebuild_module_panels (); rebuild_screen_buf_for_crop_async (); return true; }
        if (keyval == Gdk.Key.Escape) { if (wb_pick_active) { wb_pick_active = false; wb_dragging = false; set_eyedropper_cursor (false); rebuild_module_panels (); canvas.queue_draw (); return true; } back_to_lighttable (); return true; }
        if (keyval == Gdk.Key.z || keyval == Gdk.Key.Z) { cycle_zoom_at (canvas.get_width () * 0.5, canvas.get_height () * 0.5); return true; }
        if (keyval == Gdk.Key.plus || keyval == Gdk.Key.equal || keyval == Gdk.Key.KP_Add) { step_zoom_at (canvas.get_width () * 0.5, canvas.get_height () * 0.5, true); return true; }
        if (keyval == Gdk.Key.minus || keyval == Gdk.Key.underscore || keyval == Gdk.Key.KP_Subtract) { step_zoom_at (canvas.get_width () * 0.5, canvas.get_height () * 0.5, false); return true; }
        if (keyval == Gdk.Key.o || keyval == Gdk.Key.O) { btn_clip.active = !btn_clip.active; return true; }
        if (keyval == Gdk.Key.x || keyval == Gdk.Key.X) { reset_view (); return true; }
        if (keyval == Gdk.Key.d || keyval == Gdk.Key.D) { btn_panel.active = !btn_panel.active; return true; }
        if (keyval == Gdk.Key.l || keyval == Gdk.Key.L) { btn_left_panel.active = !btn_left_panel.active; return true; }
        if (keyval == Gdk.Key.f || keyval == Gdk.Key.F) { btn_filmstrip.active = !btn_filmstrip.active; return true; }
        if ((keyval == Gdk.Key.backslash || keyval == Gdk.Key.dead_diaeresis || keyval == Gdk.Key.apostrophe || keyval == Gdk.Key.b || keyval == Gdk.Key.B)) { btn_before.active = !btn_before.active; return true; }
        if (keyval == Gdk.Key.space || keyval == Gdk.Key.Page_Down) {
            if (current_index + 1 < items.length) load_index (current_index + 1);
            return true;
        }
        if (keyval == Gdk.Key.BackSpace || keyval == Gdk.Key.Page_Up) {
            if (current_index > 0) load_index (current_index - 1);
            return true;
        }
        if (zoom_level > 1.001) {
            double step_pan = 48.0;
            if (keyval == Gdk.Key.Left)  { pan_x += step_pan; clamp_pan (); canvas.queue_draw (); return true; }
            if (keyval == Gdk.Key.Right) { pan_x -= step_pan; clamp_pan (); canvas.queue_draw (); return true; }
            if (keyval == Gdk.Key.Up)    { pan_y += step_pan; clamp_pan (); canvas.queue_draw (); return true; }
            if (keyval == Gdk.Key.Down)  { pan_y -= step_pan; clamp_pan (); canvas.queue_draw (); return true; }
        } else {
            var fw = (get_root () != null) ? get_root ().get_focus () : null;
            if (!(fw is Scale) && !(fw is Entry)) {
                if (keyval == Gdk.Key.Left) { if (current_index > 0) load_index (current_index - 1); return true; }
                if (keyval == Gdk.Key.Right) { if (current_index + 1 < items.length) load_index (current_index + 1); return true; }
            }
        }
        return false;
    }

    private delegate void ParamUpdater (double val);

    private double get_default_for_slider (string label, double min, double max) {
        if (label.has_prefix ("Temperature")) return 5500.0;
        if (label == "Strength (%)") return 55.0;
        if (label == "Detail & Edges (%)") return 60.0;
        if (label == "Contrast") return 1.06;
        if (label == "White Relative EV") return 4.0;
        if (label == "Black Relative EV") return -8.0;
        if (label == "Saturation Punch") return 0.22;
        if (label == "Highlights Roll-off") return 0.50;
        if (label == "Width" || label == "Height" || label == "Mask Opacity") return 1.0;
        if (label == "Radius (px)") return (max > 10.0) ? 25.0 : 1.2;
        if (label == "Noise Threshold") return 0.015;
        if (label == "Luma Denoise") return 0.12;
        if (label == "Chroma Denoise") return 0.18;
        if (label == "Shadow Blotches") return 0.15;
        if (label == "Surface Diffuse") return 0.0;
        if (label == "Amount") return 0.45;
        if (label == "Feather") return 0.25;
        if (label == "Max Luma") return 1.0;
        if (min <= 0.0 && max >= 0.0) return 0.0;
        return min;
    }

    private Scale? active_rad_rx_scale = null;
    private Scale? active_rad_ry_scale = null;
    private Label? active_rad_rx_lbl = null;
    private Label? active_rad_ry_lbl = null;

    private string current_build_module = "";

    private Box make_slider_row (string label, double min, double max, double step, double val, ParamUpdater cb) {
        var mod_chk = current_module_chk;
        string owner_mod = current_build_module;
        var box = new Box (Orientation.VERTICAL, 2);
        var top = new Box (Orientation.HORIZONTAL, 4);
        var lbl = new Label (label);
        lbl.halign = Align.START;
        lbl.hexpand = true;
        lbl.add_css_class ("caption");

        string fmt = (step < 0.01) ? "%.3f" : ((step >= 1.0) ? "%.0f" : "%.2f");
        var val_lbl = new Label (fmt.printf (val));
        val_lbl.add_css_class ("caption");
        val_lbl.add_css_class ("numeric");

        top.append (lbl);
        top.append (val_lbl);

        var scale = new Scale.with_range (Orientation.HORIZONTAL, min, max, step);
        scale.set_value (val);
        scale.hexpand = true;

        var wheel = new EventControllerScroll (EventControllerScrollFlags.VERTICAL | EventControllerScrollFlags.HORIZONTAL);
        wheel.set_propagation_phase (PropagationPhase.CAPTURE);
        wheel.scroll.connect ((dx, dy) => {
            double d = (dy.abs () > dx.abs ()) ? -dy : dx;
            double wheel_step = step;
            if (label == "Rotation (deg)") {
                wheel_step = 0.5;
            } else if (label != "Hue Center" && label != "Hue Width" && label != "Exposure (EV)" && label != "Highlights" && label != "Shadows" && label != "Black Point") {
                double target_step = (max - min) / 40.0;
                double mult = double.max (1.0, Math.round (target_step / step));
                wheel_step = mult * step;
            }
            scale.set_value ((scale.get_value () + d * wheel_step).clamp (min, max));
            return true;
        });
        scale.add_controller (wheel);

        double def_v = get_default_for_slider (label, min, max);
        var dbl = new GestureClick ();
        dbl.set_button (1);
        dbl.set_propagation_phase (PropagationPhase.CAPTURE);
        dbl.pressed.connect ((n_press, x, y) => {
            if (n_press == 2) {
                dbl.set_state (EventSequenceState.CLAIMED);
                scale.set_value (def_v);
            }
        });
        box.add_controller (dbl);

        scale.value_changed.connect (() => {
            if (updating_ui) return;
            current_slider_key = (owner_mod != "") ? owner_mod : label;
            if (!updating_ui && mod_chk != null && !mod_chk.active) {
                mod_chk.active = true;
            }
            double v = (step >= 5.0) ? (Math.round (scale.get_value () / step) * step) : scale.get_value (); if (Math.fabs (scale.get_value () - v) > 0.01) { scale.set_value (v); return; }
            val_lbl.label = fmt.printf (v);
            if (!updating_ui && current_index >= 0) {
                record_undo_before_change (items[current_index], current_slider_key);
                cb (v);
                schedule_live_update (items[current_index]);
            }
        });

        box.append (top);
        box.append (scale);
        return box;
    }

    private delegate void ResetCallback ();

    private void scroll_to_active_module () {
        if (side_scroll == null || side_box == null) return;
        Widget? target_card = null;
        for (int i = 0; i < all_module_titles.length; i++) {
            if (all_module_titles[i] == active_module_title) {
                target_card = all_module_cards[i];
                break;
            }
        }
        if (target_card == null) return;
        Idle.add (() => {
            if (side_scroll == null || target_card == null) return false;
            Graphene.Rect bounds = Graphene.Rect.zero ();
            if (target_card.compute_bounds (side_box, out bounds)) {
                var va = side_scroll.vadjustment;
                double view_top = va.value;
                double view_h = va.page_size;
                double view_bot = view_top + view_h;
                double card_top = (double) bounds.origin.y;
                double card_bot = card_top + (double) bounds.size.height;
                double max_v = double.max (0.0, va.upper - view_h);

                double target_v = view_top;
                if (anchor_screen_y >= 0.0) {
                    target_v = (card_top - anchor_screen_y).clamp (0.0, max_v);
                    anchor_screen_y = -1.0;
                }
                double new_bot = target_v + view_h;
                if (card_top < target_v) {
                    target_v = (card_top - 4.0).clamp (0.0, max_v);
                } else if (card_bot > new_bot) {
                    double shift = (card_bot - view_h + 8.0);
                    if (shift > card_top - 4.0) shift = card_top - 4.0;
                    target_v = shift.clamp (0.0, max_v);
                }
                va.set_value (target_v);
            }
            return false;
        });
    }

    private Box make_module_box (string title, bool enabled, out CheckButton chk, out Revealer rev, ResetCallback? on_reset = null, ResetCallback? on_add_instance = null, int mask_mod_id = 0) {
        current_build_module = title.strip ();
        var outer = new Box (Orientation.VERTICAL, 0);
        outer.add_css_class ("card");
        outer.valign = Align.START;
        outer.vexpand = false;
        outer.margin_bottom = 3;
        outer.margin_top = 1;
        if (title.has_prefix ("  ↳")) {
            outer.margin_start = 14;
        }
        var pad_top = new Box (Orientation.VERTICAL, 4);
        pad_top.margin_top = 6;
        pad_top.margin_bottom = 6;
        pad_top.margin_start = 8;
        pad_top.margin_end = 8;

        var hbox = new Box (Orientation.HORIZONTAL, 4);
        hbox.width_request = 274;

        chk = new CheckButton ();
        chk.active = enabled;
        current_module_chk = chk;
        chk.can_focus = false;
        chk.focus_on_click = false;

        bool init_open = (title == active_module_title);
        rev = new Revealer ();
        rev.vexpand = false;
        rev.reveal_child = init_open;
        rev.visible = init_open;
        rev.transition_type = RevealerTransitionType.NONE;

        var rev_ref = rev;
        var btn_toggle = new Button ();
        btn_toggle.can_focus = false;
        btn_toggle.focus_on_click = false;
        btn_toggle.add_css_class ("flat");
        btn_toggle.hexpand = true;
        var t_box = new Box (Orientation.HORIZONTAL, 6);
        var arrow = new Image.from_icon_name (init_open ? "pan-down-symbolic" : "pan-end-symbolic");
        var lbl = new Label (@"<b>$(Markup.escape_text (title))</b>");
        lbl.use_markup = true;
        lbl.halign = Align.START;
        lbl.hexpand = true;
        t_box.append (arrow);
        t_box.append (lbl);
        btn_toggle.set_child (t_box);

        all_module_revealers.add (rev_ref);
        all_module_arrows.add (arrow);
        all_module_cards.add (outer);
        all_module_titles.add (title);

        btn_toggle.clicked.connect (() => {
            bool next = !rev_ref.reveal_child;
            for (int i = 0; i < all_module_revealers.length; i++) {
                all_module_revealers[i].visible = false;
                all_module_revealers[i].reveal_child = false;
                all_module_arrows[i].icon_name = "pan-end-symbolic";
            }
            if (next) {
                Graphene.Rect pre_b = Graphene.Rect.zero ();
                if (side_scroll != null && side_box != null && outer.compute_bounds (side_box, out pre_b)) {
                    anchor_screen_y = (double) pre_b.origin.y - side_scroll.vadjustment.value;
                } else {
                    anchor_screen_y = -1.0;
                }
                active_module_title = title;
                if (active_mask_module != 0 && mask_mod_id != active_mask_module) {
                    toggle_exclusive_mask_eye (0, false);
                }
                if (title != "2. Crop" && title != "3. Rotate & Perspective" && current_index >= 0 && current_index < items.length) {
                    var cur_it_a = items[current_index];
                    bool hg_a = (cur_it_a.params.geom_enabled && (Math.fabs (cur_it_a.params.rotate_deg) > 0.01f || Math.fabs (cur_it_a.params.persp_v) > 0.001f || Math.fabs (cur_it_a.params.persp_h) > 0.001f));
                    if (baked_full_buf == null && (cur_it_a.params.crop_enabled || hg_a)) {
                        if (bake_timer_id != 0) { Source.remove (bake_timer_id); bake_timer_id = 0; }
                        crop_overlay_active = false;
                        rebuild_screen_buf_for_crop_async ();
                    }
                }
                rev_ref.visible = true;
                rev_ref.reveal_child = true;
                arrow.icon_name = "pan-down-symbolic";
                scroll_to_active_module ();
            } else {
                active_module_title = "";
            }
        });

        hbox.append (chk);
        hbox.append (btn_toggle);
        if (mask_mod_id > 0 && current_index >= 0 && current_index < items.length) {
            var it_cur = items[current_index];
            var cur_m = get_mask_by_id (it_cur, mask_mod_id);
            bool has_m = (cur_m.type != 0 || cur_m.param_enabled);
            var btn_hdr_eye = new ToggleButton ();
            btn_hdr_eye.icon_name = "view-reveal-symbolic";
            btn_hdr_eye.add_css_class ("flat");
            btn_hdr_eye.can_focus = false;
            btn_hdr_eye.focus_on_click = false;
            btn_hdr_eye.tooltip_text = "Show / hide mask overlay (exclusive)";
            btn_hdr_eye.visible = has_m;
            btn_hdr_eye.active = has_m && (cur_m._show_mask != 0);
            int cap_mid = mask_mod_id;
            btn_hdr_eye.toggled.connect (() => {
                if (updating_ui) return;
                toggle_exclusive_mask_eye (cap_mid, btn_hdr_eye.active);
            });
            all_mask_eyes.add (btn_hdr_eye);
            all_mask_eye_ids.add (cap_mid);
            hbox.append (btn_hdr_eye);
        }
        if (on_add_instance != null) {
            var btn_add = new Button.from_icon_name ("list-add-symbolic");
            btn_add.add_css_class ("flat");
            btn_add.tooltip_text = "Add module instance (layer)";
            btn_add.clicked.connect (() => { on_add_instance (); });
            hbox.append (btn_add);
        }
        if (on_reset != null) {
            var btn_rst = new Button.from_icon_name ("edit-undo-symbolic");
            btn_rst.add_css_class ("flat");
            btn_rst.tooltip_text = "Reset module";
            btn_rst.clicked.connect (() => { on_reset (); });
            hbox.append (btn_rst);
        }

        pad_top.append (hbox);
        pad_top.append (rev);
        outer.append (pad_top);
        return outer;
    }

    private int auto_expand_layer_idx = -1;

    private void add_extra_instance (LabItem it, int kind) {
        if (it.extra_layers.length >= 8) return;
        var L = PhotoLabEngine.ExtraLayer ();
        L.enabled = true;
        L.kind = kind;
        L.mask = PhotoLabEngine.ModuleMask ();
        L.mask.type = 0;
        L.mask.opacity = 1.0f;
        L.mask.rad_cx = 0.5f; L.mask.rad_cy = 0.5f; L.mask.rad_rx = 0.3f; L.mask.rad_ry = 0.3f; L.mask.rad_feather = 0.35f;
        L.mask.grad_x1 = 0.5f; L.mask.grad_y1 = 0.25f; L.mask.grad_x2 = 0.5f; L.mask.grad_y2 = 0.75f;
        L.mask.brush_hardness = 0.5f; L.mask.path_feather = 0.08f; L.mask.luma_max = 1.0f; L.mask.luma_feather = 0.15f;
        L.mask.hz_center = 210.0f; L.mask.hz_width = 35.0f; L.mask.hz_feather = 0.25f;
        if (kind == 1) { L.p1 = 0.0f; L.p2 = 0.0f; L.p3 = 0.0f; L.p4 = 0.0f; }
        else if (kind == 2) { L.p1 = 1.0f; L.p2 = 4.0f; L.p3 = -8.0f; L.p4 = 0.0f; }
        else if (kind == 3) { L.p1 = 0.0f; L.p2 = 25.0f; }
        else if (kind == 4) { L.p1 = 0.0f; L.p2 = 0.0f; }
        else if (kind == 5) { L.p1 = 0.0f; L.p2 = 1.2f; L.p3 = 0.015f; }
        else if (kind == 6) { L.p1 = 0.0f; L.p2 = 0.0f; L.p3 = 0.0f; L.p4 = 0.0f; }
        var arr = it.extra_layers; arr += L; it.extra_layers = arr;
        int same_cnt = 1;
        for (int j = 0; j < it.extra_layers.length; j++) if (it.extra_layers[j].kind == kind) same_cnt++;
        string kname = (kind == 1) ? "Exposure" : (kind == 2) ? "AgX Tone" : (kind == 3) ? "Local Contrast" : (kind == 4) ? "Denoise" : (kind == 6) ? "Color Balance" : "Sharpen";
        active_module_title = @"  ↳ + $kname #$(same_cnt)";
        auto_expand_layer_idx = it.extra_layers.length - 1;
        active_mask_module = 100 + auto_expand_layer_idx;
        it.is_edited = true; it.save_sidecar ();
        rebuild_module_panels ();
        if (zoom_level > 1.05 && full_buf != null && !crop_overlay_active) { ++bg_render_gen; trigger_full_res_worker (); } else { rerender_preview (); }
    }

    private void remove_extra_instance (LabItem it, int idx) {
        if (idx < 0 || idx >= it.extra_layers.length) return;
        PhotoLabEngine.ExtraLayer[] next = {};
        for (int i = 0; i < it.extra_layers.length; i++) {
            if (i != idx) next += it.extra_layers[i];
        }
        it.extra_layers = next;
        active_mask_module = 0;
        it.is_edited = true; it.save_sidecar ();
        rebuild_module_panels ();
        rerender_preview ();
    }

    private bool get_visible_overlay_mask (LabItem it, out PhotoLabEngine.ModuleMask out_m) {
        if (it.params.exp_mask._show_mask != 0) { out_m = it.params.exp_mask; return true; }
        if (it.params.agx_mask._show_mask != 0) { out_m = it.params.agx_mask; return true; }
        if (it.params.denoise_mask._show_mask != 0) { out_m = it.params.denoise_mask; return true; }
        if (it.params.lc_mask._show_mask != 0) { out_m = it.params.lc_mask; return true; }
        if (it.params.sharp_mask._show_mask != 0) { out_m = it.params.sharp_mask; return true; }
        if (it.params.cb_mask._show_mask != 0) { out_m = it.params.cb_mask; return true; }
        for (int i = 0; i < it.extra_layers.length; i++) {
            if (it.extra_layers[i].mask._show_mask != 0) { out_m = it.extra_layers[i].mask; return true; }
        }
        out_m = it.params.exp_mask;
        return false;
    }

    private PhotoLabEngine.ModuleMask get_active_mask (LabItem it) {
        if (active_mask_module >= 100 && active_mask_module - 100 < it.extra_layers.length) return it.extra_layers[active_mask_module - 100].mask;
        if (active_mask_module == 1) return it.params.exp_mask;
        if (active_mask_module == 2) return it.params.agx_mask;
        if (active_mask_module == 3) return it.params.denoise_mask;
        if (active_mask_module == 4) return it.params.lc_mask;
        if (active_mask_module == 5) return it.params.sharp_mask;
        if (active_mask_module == 6) return it.params.cb_mask;
        return it.params.exp_mask;
    }

    private void update_active_mask_handle (LabItem it, int handle, float nx, float ny) {
        if (active_mask_module >= 100 && active_mask_module - 100 < it.extra_layers.length) apply_handle_to_mask (ref it.extra_layers[active_mask_module - 100].mask, handle, nx, ny);
        else if (active_mask_module == 1) apply_handle_to_mask (ref it.params.exp_mask, handle, nx, ny);
        else if (active_mask_module == 2) apply_handle_to_mask (ref it.params.agx_mask, handle, nx, ny);
        else if (active_mask_module == 3) apply_handle_to_mask (ref it.params.denoise_mask, handle, nx, ny);
        else if (active_mask_module == 4) apply_handle_to_mask (ref it.params.lc_mask, handle, nx, ny);
        else if (active_mask_module == 5) apply_handle_to_mask (ref it.params.sharp_mask, handle, nx, ny);
        else if (active_mask_module == 6) apply_handle_to_mask (ref it.params.cb_mask, handle, nx, ny);
    }

    private void apply_handle_to_mask (ref PhotoLabEngine.ModuleMask m, int handle, float nx, float ny) {
        if (m.type == 1) {
            if (handle == 1) { m.grad_x1 = nx; m.grad_y1 = ny; }
            else { m.grad_x2 = nx; m.grad_y2 = ny; }
        } else if (m.type == 2) {
            if (handle == 1) { m.rad_cx = nx; m.rad_cy = ny; }
            else {
                double iw_s = (rendered_surface != null) ? (double) rendered_surface.get_width () : 1.0;
                double ih_s = (rendered_surface != null) ? (double) rendered_surface.get_height () : 1.0;
                var cp_h = (current_index >= 0 && current_index < items.length) ? items[current_index].params : PhotoLabEngine.Params ();
                double cw_h = (cp_h.crop_enabled && !crop_overlay_active) ? double.max (0.01, cp_h.crop_w) : 1.0;
                double ch_h = (cp_h.crop_enabled && !crop_overlay_active) ? double.max (0.01, cp_h.crop_h) : 1.0;
                double iw = iw_s / cw_h, ih = ih_s / ch_h;
                double g_rot_h = cp_h.geom_enabled ? (double) cp_h.rotate_deg : 0.0;
                double az_h = get_geom_auto_zoom (cp_h);
                double ang = (m.rad_angle - g_rot_h) * (Math.PI / 180.0);
                double rcx_sh, rcy_sh, nx_sh, ny_sh;
                sensor_norm_to_screen_norm (m.rad_cx, m.rad_cy, out rcx_sh, out rcy_sh);
                sensor_norm_to_screen_norm (nx, ny, out nx_sh, out ny_sh);
                double dx = (nx_sh - rcx_sh) * iw, dy = (ny_sh - rcy_sh) * ih;
                double min_d = double.min (iw, ih) * az_h;
                if (handle == 2) {
                    m.rad_rx = (float) ((dx * Math.cos (ang) + dy * Math.sin (ang)).abs () / min_d).clamp (0.03, 1.5);
                    if (active_rad_rx_scale != null && !updating_ui) { updating_ui = true; active_rad_rx_scale.set_value (m.rad_rx); if (active_rad_rx_lbl != null) active_rad_rx_lbl.label = "%.2f".printf (m.rad_rx); updating_ui = false; }
                } else if (handle == 3) {
                    m.rad_ry = (float) ((-dx * Math.sin (ang) + dy * Math.cos (ang)).abs () / min_d).clamp (0.03, 1.5);
                    if (active_rad_ry_scale != null && !updating_ui) { updating_ui = true; active_rad_ry_scale.set_value (m.rad_ry); if (active_rad_ry_lbl != null) active_rad_ry_lbl.label = "%.2f".printf (m.rad_ry); updating_ui = false; }
                }
            }
        }
    }

    private delegate void MaskChangedCb (PhotoLabEngine.ModuleMask m);

    private void set_mask_for_module (LabItem it, int mod_id, PhotoLabEngine.ModuleMask m) {
        if (mod_id >= 100 && mod_id - 100 < it.extra_layers.length) it.extra_layers[mod_id - 100].mask = m;
        else if (mod_id == 1) it.params.exp_mask = m;
        else if (mod_id == 2) it.params.agx_mask = m;
        else if (mod_id == 3) it.params.denoise_mask = m;
        else if (mod_id == 4) it.params.lc_mask = m;
        else if (mod_id == 5) it.params.sharp_mask = m;
        else if (mod_id == 6) it.params.cb_mask = m;
    }

    private Box make_mask_controls (int mod_id, PhotoLabEngine.ModuleMask init_m, MaskChangedCb on_change) {
        var box = new Box (Orientation.VERTICAL, 4); box.margin_top = 4;
        var m = init_m;
        MaskChangedCb sync_m = (updated) => {
            var cur = (current_index >= 0 && current_index < items.length) ? get_mask_by_id (items[current_index], mod_id) : updated;
            var merged = updated;
            merged._show_mask = cur._show_mask;
            if (active_mask_module == mod_id) {
                if (merged.type == 1) { merged.grad_x1 = cur.grad_x1; merged.grad_y1 = cur.grad_y1; merged.grad_x2 = cur.grad_x2; merged.grad_y2 = cur.grad_y2; }
                if (merged.type == 2) { merged.rad_cx = cur.rad_cx; merged.rad_cy = cur.rad_cy; }
                if (merged.type == 3) {
                    merged.brush_count = cur.brush_count;
                    Memory.copy (&merged.brush_x, &cur.brush_x, 128 * sizeof (float));
                    Memory.copy (&merged.brush_y, &cur.brush_y, 128 * sizeof (float));
                    Memory.copy (&merged.brush_r, &cur.brush_r, 128 * sizeof (float));
                }
                if (merged.type == 5) {
                    merged.path_count = cur.path_count;
                    Memory.copy (&merged.path_x, &cur.path_x, 32 * sizeof (float));
                    Memory.copy (&merged.path_y, &cur.path_y, 32 * sizeof (float));
                }
            }
            m = merged;
            if (!updating_ui && current_index >= 0 && current_index < items.length) set_mask_for_module (items[current_index], mod_id, merged);
            on_change (merged);
        };
        var top = new Box (Orientation.HORIZONTAL, 4);
        var drop = new DropDown.from_strings ({ "Mask: None", "Gradient", "Circle / Ellipse", "Brush (Paint)", "Closed Path", "Parametric Only (Jz / hz)" });
        drop.hexpand = true;
        int idx_map = (m.type == 5) ? 4 : ((m.type == 4) ? 5 : m.type);
        drop.selected = (uint) idx_map.clamp (0, 5);
        var chk_inv = new CheckButton.with_label ("Inv"); chk_inv.active = m.inverted;
        top.append (drop); var btn_rm = new Button.from_icon_name ("edit-undo-symbolic"); btn_rm.add_css_class ("flat"); btn_rm.tooltip_text = "Reset Mask"; top.append (chk_inv); top.append (btn_rm); box.append (top);

        var sub = new Box (Orientation.VERTICAL, 4);
        sub.visible = (m.type != 0 || m.param_enabled);

        var box_rad = new Box (Orientation.VERTICAL, 4); box_rad.visible = (m.type == 2);
        var row_ew = make_slider_row ("Ellipse Width", 0.03, 1.50, 0.01, m.rad_rx, (v) => { if (!updating_ui) { active_mask_module = mod_id; m = get_mask_by_id (items[current_index], mod_id); m.rad_rx = (float) v; set_mask_for_module (items[current_index], mod_id, m); sync_m (m); canvas.queue_draw (); } });
        var row_eh = make_slider_row ("Ellipse Height", 0.03, 1.50, 0.01, m.rad_ry, (v) => { if (!updating_ui) { active_mask_module = mod_id; m = get_mask_by_id (items[current_index], mod_id); m.rad_ry = (float) v; set_mask_for_module (items[current_index], mod_id, m); sync_m (m); canvas.queue_draw (); } });
        if (mod_id == active_mask_module) {
            active_rad_rx_scale = row_ew.get_last_child () as Scale;
            active_rad_rx_lbl = (row_ew.get_first_child () as Box).get_last_child () as Label;
            active_rad_ry_scale = row_eh.get_last_child () as Scale;
            active_rad_ry_lbl = (row_eh.get_first_child () as Box).get_last_child () as Label;
        }
        box_rad.append (row_ew);
        box_rad.append (row_eh);
        var row_er = make_slider_row ("Ellipse Rotation", -180.0, 180.0, 1.0, m.rad_angle, (v) => { if (!updating_ui) { active_mask_module = mod_id; m = get_mask_by_id (items[current_index], mod_id); m.rad_angle = (float) v; set_mask_for_module (items[current_index], mod_id, m); sync_m (m); canvas.queue_draw (); } });
        box_rad.append (row_er);
        box_rad.append (make_slider_row ("Ellipse Feather", 0.02, 1.0, 0.02, m.rad_feather, (v) => { if (!updating_ui) { active_mask_module = mod_id; m = get_mask_by_id (items[current_index], mod_id); m.rad_feather = (float) v; set_mask_for_module (items[current_index], mod_id, m); sync_m (m); canvas.queue_draw (); } }));
        sub.append (box_rad);

        var box_brush = new Box (Orientation.VERTICAL, 4); box_brush.visible = (m.type == 3);
        box_brush.append (make_slider_row ("Brush Size", 0.005, 0.20, 0.005, brush_cursor_r, (v) => { brush_cursor_r = (float) v; canvas.queue_draw (); }));
        box_brush.append (make_slider_row ("Brush Hardness", 0.05, 1.0, 0.05, m.brush_hardness, (v) => { m.brush_hardness = (float) v; sync_m (m); schedule_live_update (items[current_index]); }));
        var row_ba = new Box (Orientation.HORIZONTAL, 4);
        var btn_ub = new Button.with_label ("Undo Stroke"); btn_ub.hexpand = true;
        btn_ub.clicked.connect (() => {
            var cur = get_mask_by_id (items[current_index], mod_id);
            unowned float[] br = (float[]) (&cur.brush_r);
            int k = cur.brush_count - 1;
            while (k >= 0 && br[k] > 0.0f) k--;
            cur.brush_count = (k > 0) ? k : 0;
            m = cur; set_mask_for_module (items[current_index], mod_id, cur); items[current_index].is_edited = true; items[current_index].save_sidecar (); rerender_preview ();
        });
        var btn_cb = new Button.with_label ("Clear Brush"); btn_cb.hexpand = true;
        btn_cb.clicked.connect (() => { m.clear_brush (); set_mask_for_module (items[current_index], mod_id, m); sync_m (m); items[current_index].is_edited = true; items[current_index].save_sidecar (); rerender_preview (); });
        row_ba.append (btn_ub); row_ba.append (btn_cb);
        box_brush.append (row_ba); sub.append (box_brush);

        var box_path = new Box (Orientation.VERTICAL, 4); box_path.visible = (m.type == 5);
        box_path.append (make_slider_row ("Path Feather", 0.005, 0.30, 0.005, m.path_feather, (v) => { if (!updating_ui && current_index >= 0) { active_mask_module = mod_id; m = get_mask_by_id (items[current_index], mod_id); m.path_feather = (float) v; sync_m (m); schedule_live_update (items[current_index]); } }));
        var row_pa = new Box (Orientation.HORIZONTAL, 4);
        var btn_up = new Button.with_label ("Undo Point"); btn_up.hexpand = true;
        btn_up.clicked.connect (() => {
            var cur = get_mask_by_id (items[current_index], mod_id);
            if (cur.path_count > 0) { cur.path_count--; m = cur; set_mask_for_module (items[current_index], mod_id, cur); items[current_index].is_edited = true; items[current_index].save_sidecar (); rerender_preview (); }
        });
        var btn_cp = new Button.with_label ("Clear Path"); btn_cp.hexpand = true;
        btn_cp.clicked.connect (() => { m.clear_path (); set_mask_for_module (items[current_index], mod_id, m); sync_m (m); items[current_index].is_edited = true; items[current_index].save_sidecar (); rerender_preview (); });
        row_pa.append (btn_up); row_pa.append (btn_cp);
        box_path.append (row_pa); sub.append (box_path);

        var row_p = new Box (Orientation.HORIZONTAL, 4);
        row_p.visible = (m.type != 4);
        var chk_p = new CheckButton.with_label ("Parametric Jz/hz"); chk_p.active = m.param_enabled || (m.type == 4);
        var drop_c = new DropDown.from_strings ({ "Intersect", "Union", "Subtract" }); drop_c.selected = (uint) m.combine_mode.clamp (0, 2); drop_c.hexpand = true;
        row_p.append (chk_p); row_p.append (drop_c); sub.append (row_p);

        var box_p = new Box (Orientation.VERTICAL, 4); box_p.visible = chk_p.active;
        var jz_bar = new DrawingArea ();
        jz_bar.name = "hue-wheel";
        jz_bar.height_request = 22; jz_bar.hexpand = true;
        jz_bar.set_draw_func ((area, cr, w, h) => {
            var g = new Cairo.Pattern.linear (0, 0, w, 0);
            g.add_color_stop_rgb (0.0, 0.04, 0.04, 0.05);
            g.add_color_stop_rgb (0.5, 0.50, 0.50, 0.52);
            g.add_color_stop_rgb (1.0, 0.98, 0.98, 0.98);
            cr.set_source (g); cr.rectangle (0, 2, w, h - 4); cr.fill ();
            double x0 = m.luma_min * w, x1 = m.luma_max * w, xf = m.luma_feather * w;
            cr.set_source_rgba (1.0, 1.0, 1.0, 0.28);
            cr.rectangle (double.max (0, x0 - xf), 1, double.min (w, x1 + xf) - double.max (0, x0 - xf), h - 2); cr.fill ();
            cr.set_source_rgba (1.0, 1.0, 1.0, 0.95); cr.set_line_width (2.0);
            cr.rectangle (x0, 1, double.max (2.0, x1 - x0), h - 2); cr.stroke (); double mid = (x0 + x1) * 0.5; cr.move_to (mid, 0); cr.line_to (mid, h); cr.stroke ();
        });
        box_p.append (jz_bar);
        box_p.append (make_slider_row ("Jz Min", 0.0, 1.0, 0.02, m.luma_min, (v) => { if (!updating_ui && current_index >= 0) { m = get_mask_by_id (items[current_index], mod_id); m.luma_min = (float) v; jz_bar.queue_draw (); sync_m (m); schedule_live_update (items[current_index]); } }));
        box_p.append (make_slider_row ("Jz Max", 0.0, 1.0, 0.02, m.luma_max, (v) => { if (!updating_ui && current_index >= 0) { m = get_mask_by_id (items[current_index], mod_id); m.luma_max = (float) v; jz_bar.queue_draw (); sync_m (m); schedule_live_update (items[current_index]); } }));
        box_p.append (make_slider_row ("Jz Feather", 0.01, 0.50, 0.01, m.luma_feather, (v) => { if (!updating_ui && current_index >= 0) { m = get_mask_by_id (items[current_index], mod_id); m.luma_feather = (float) v; jz_bar.queue_draw (); sync_m (m); schedule_live_update (items[current_index]); } }));
        var chk_hz = new CheckButton.with_label ("Hue (hz) Filter"); chk_hz.active = m.hz_enabled; box_p.append (chk_hz);
        var box_hz = new Box (Orientation.VERTICAL, 4); box_hz.visible = m.hz_enabled;
        var hz_ring = new DrawingArea ();
        hz_ring.name = "hue-wheel";
        hz_ring.height_request = 148; hz_ring.hexpand = true;
        hz_ring.tooltip_text = "Drag around the wheel for continuous 360° Hue Center. Scroll wheel for Hue Width.";
        hz_ring.set_draw_func ((area, cr, w, h) => { draw_hue_ring (cr, w, h, m); });
        var row_c = make_slider_row ("Hue Center", 0.0, 360.0, 1.0, m.hz_center, (v) => { if (!updating_ui && current_index >= 0) { m = get_mask_by_id (items[current_index], mod_id); m.hz_center = (float) v; hz_ring.queue_draw (); sync_m (m); schedule_live_update (items[current_index]); } });
        var row_w = make_slider_row ("Hue Width", 2.0, 180.0, 1.0, m.hz_width, (v) => { if (!updating_ui && current_index >= 0) { m = get_mask_by_id (items[current_index], mod_id); m.hz_width = (float) v; hz_ring.queue_draw (); sync_m (m); schedule_live_update (items[current_index]); } });
        var row_f = make_slider_row ("Hue Feather", 0.01, 1.0, 0.02, m.hz_feather, (v) => { if (!updating_ui && current_index >= 0) { m = get_mask_by_id (items[current_index], mod_id); m.hz_feather = (float) v; hz_ring.queue_draw (); sync_m (m); schedule_live_update (items[current_index]); } });
        Scale? sc_c = null; Scale? sc_w = null;
        for (Widget? c = row_c.get_first_child (); c != null; c = c.get_next_sibling ()) { if (c is Scale) sc_c = (Scale) c; }
        for (Widget? c = row_w.get_first_child (); c != null; c = c.get_next_sibling ()) { if (c is Scale) sc_w = (Scale) c; }
        void set_xy (double x, double y) {
            if (current_index < 0 || current_index >= items.length) return;
            m = get_mask_by_id (items[current_index], mod_id);
            double ang = Math.atan2 (y - hz_ring.get_height () * 0.5, x - hz_ring.get_width () * 0.5) + Math.PI * 0.5;
            m.hz_center = (float) Math.round (((ang * 180.0 / Math.PI) % 360.0 + 360.0) % 360.0);
            updating_ui = true;
            if (sc_c != null) sc_c.set_value (m.hz_center);
            var row_c_lbl = (row_c.get_first_child () as Box).get_last_child () as Label;
            if (row_c_lbl != null) row_c_lbl.label = "%.0f".printf (m.hz_center);
            updating_ui = false;
            hz_ring.queue_draw (); sync_m (m);
            schedule_live_update (items[current_index]);
        }
        var clk = new GestureClick (); clk.pressed.connect ((n, x, y) => { set_xy (x, y); }); hz_ring.add_controller (clk);
        double dx0 = 0.0, dy0 = 0.0;
        var drg = new GestureDrag ();
        drg.drag_begin.connect ((x, y) => { dx0 = x; dy0 = y; set_xy (x, y); });
        drg.drag_update.connect ((dx, dy) => { set_xy (dx0 + dx, dy0 + dy); });
        hz_ring.add_controller (drg);
        var scr = new EventControllerScroll (EventControllerScrollFlags.VERTICAL);
        scr.scroll.connect ((dx, dy) => {
            if (current_index >= 0) m = get_mask_by_id (items[current_index], mod_id);
            m.hz_width = (float) Math.round ((m.hz_width - dy * 4.0).clamp (2.0, 180.0));
            if (sc_w != null) sc_w.set_value (m.hz_width);
            hz_ring.queue_draw (); sync_m (m);
            if (current_index >= 0 && current_index < items.length) schedule_live_update (items[current_index]);
            return true;
        });
        hz_ring.add_controller (scr);
        box_hz.append (hz_ring); box_hz.append (row_c); box_hz.append (row_w); box_hz.append (row_f);
        box_p.append (box_hz); sub.append (box_p);

        sub.append (make_slider_row ("Mask Blur", 0.0, 40.0, 0.5, m.mask_blur, (v) => { if (!updating_ui && current_index >= 0) { m = get_mask_by_id (items[current_index], mod_id); m.mask_blur = (float) v; sync_m (m); } }));
        sub.append (make_slider_row ("Mask Opacity", 0.0, 1.0, 0.02, m.opacity, (v) => { if (!updating_ui && current_index >= 0) { m = get_mask_by_id (items[current_index], mod_id); m.opacity = (float) v; sync_m (m); } }));
        box.append (sub);

        drop.notify["selected"].connect (() => { if (!updating_ui) active_mask_module = mod_id;
            if (updating_ui) return;
            uint s = drop.selected;
            m.type = (s == 4) ? 5 : ((s == 5) ? 4 : (int) s);
            if (m.type == 0) {
                m.param_enabled = false;
                updating_ui = true; chk_p.active = false; updating_ui = false;
            } else if (m.type == 4) {
                m.param_enabled = true;
                updating_ui = true; chk_p.active = true; updating_ui = false;
            }
            row_p.visible = (m.type != 4);
            sub.visible = (m.type != 0 || m.param_enabled);
            box_rad.visible = (m.type == 2); box_brush.visible = (m.type == 3); box_path.visible = (m.type == 5); box_p.visible = chk_p.active;
            active_mask_module = (m.type != 0 || m.param_enabled) ? mod_id : 0;
            if (m.type == 1) {
                var it_c = items[current_index];
                double cx0 = it_c.params.crop_enabled ? (double) it_c.params.crop_x : 0.0;
                double cy0 = it_c.params.crop_enabled ? (double) it_c.params.crop_y : 0.0;
                double cw0 = it_c.params.crop_enabled ? double.max (0.05, (double) it_c.params.crop_w) : 1.0;
                double ch0 = it_c.params.crop_enabled ? double.max (0.05, (double) it_c.params.crop_h) : 1.0;
                bool out_g = (m.grad_x1 < cx0 || m.grad_x1 > cx0 + cw0 || m.grad_y1 < cy0 || m.grad_y1 > cy0 + ch0 ||
                              m.grad_x2 < cx0 || m.grad_x2 > cx0 + cw0 || m.grad_y2 < cy0 || m.grad_y2 > cy0 + ch0 ||
                              Math.hypot (m.grad_x2 - m.grad_x1, m.grad_y2 - m.grad_y1) < 0.02);
                double g1xs, g1ys, g2xs, g2ys;
                sensor_norm_to_screen_norm (m.grad_x1, m.grad_y1, out g1xs, out g1ys);
                sensor_norm_to_screen_norm (m.grad_x2, m.grad_y2, out g2xs, out g2ys);
                out_g = (g1xs < cx0 || g1xs > cx0 + cw0 || g1ys < cy0 || g1ys > cy0 + ch0 ||
                         g2xs < cx0 || g2xs > cx0 + cw0 || g2ys < cy0 || g2ys > cy0 + ch0 ||
                         Math.hypot (g2xs - g1xs, g2ys - g1ys) < 0.02);
                if (out_g) {
                    double gx1_r, gy1_r, gx2_r, gy2_r;
                    screen_norm_to_sensor_norm (cx0 + cw0 * 0.5, cy0 + ch0 * 0.25, out gx1_r, out gy1_r);
                    screen_norm_to_sensor_norm (cx0 + cw0 * 0.5, cy0 + ch0 * 0.75, out gx2_r, out gy2_r);
                    m.grad_x1 = (float) gx1_r; m.grad_y1 = (float) gy1_r;
                    m.grad_x2 = (float) gx2_r; m.grad_y2 = (float) gy2_r;
                }
            } else if (m.type == 2) {
                var it_c = items[current_index];
                double cx0 = it_c.params.crop_enabled ? (double) it_c.params.crop_x : 0.0;
                double cy0 = it_c.params.crop_enabled ? (double) it_c.params.crop_y : 0.0;
                double cw0 = it_c.params.crop_enabled ? double.max (0.05, (double) it_c.params.crop_w) : 1.0;
                double ch0 = it_c.params.crop_enabled ? double.max (0.05, (double) it_c.params.crop_h) : 1.0;
                double rcxs, rcys;
                sensor_norm_to_screen_norm (m.rad_cx, m.rad_cy, out rcxs, out rcys);
                bool def_rad = (Math.fabs (m.rad_cx - 0.5f) < 0.005f && Math.fabs (m.rad_cy - 0.5f) < 0.005f && Math.fabs (m.rad_rx - 0.30f) < 0.005f);
                if (def_rad || rcxs < cx0 || rcxs > cx0 + cw0 || rcys < cy0 || rcys > cy0 + ch0 || m.rad_rx <= 0.01f) {
                    double rcx_r, rcy_r;
                    screen_norm_to_sensor_norm (cx0 + cw0 * 0.5, cy0 + ch0 * 0.5, out rcx_r, out rcy_r);
                    double az_init = get_geom_auto_zoom (it_c.params);
                    m.rad_cx = (float) rcx_r;
                    m.rad_cy = (float) rcy_r;
                    m.rad_rx = (float) ((double.min (cw0, ch0) * 0.30) / az_init);
                    m.rad_ry = m.rad_rx;
                    m.rad_angle = it_c.params.geom_enabled ? it_c.params.rotate_deg : 0.0f;
                    updating_ui = true;
                    var sc_er = row_er.get_last_child () as Scale;
                    var lb_er = (row_er.get_first_child () as Box).get_last_child () as Label;
                    if (sc_er != null) sc_er.set_value ((double) m.rad_angle);
                    if (lb_er != null) lb_er.label = "%.0f".printf ((double) m.rad_angle);
                    updating_ui = false;
                }
            }
            set_mask_for_module (items[current_index], mod_id, m); sync_m (m);
            if (m.type == 1 || m.type == 2 || m.type == 3 || m.type == 5) toggle_exclusive_mask_eye (mod_id, true);
            refresh_mask_eye_visibility (mod_id); items[current_index].is_edited = true; items[current_index].save_sidecar ();
            if (zoom_level > 1.05 && full_buf != null && !crop_overlay_active) { ++bg_render_gen; trigger_full_res_worker (); } else { rerender_preview (); }
        });
        chk_p.toggled.connect (() => { if (!updating_ui) { m = get_mask_by_id (items[current_index], mod_id); m.param_enabled = chk_p.active; if (!m.param_enabled && m.type == 4) m.type = 0; box_p.visible = m.param_enabled; sub.visible = (m.type != 0 || m.param_enabled); active_mask_module = sub.visible ? mod_id : 0; set_mask_for_module (items[current_index], mod_id, m); sync_m (m); refresh_mask_eye_visibility (mod_id); items[current_index].is_edited = true; items[current_index].save_sidecar (); rerender_preview (); } });
        drop_c.notify["selected"].connect (() => { if (!updating_ui) { m.combine_mode = (int) drop_c.selected; set_mask_for_module (items[current_index], mod_id, m); sync_m (m); items[current_index].is_edited = true; items[current_index].save_sidecar (); rerender_preview (); } });
        chk_hz.toggled.connect (() => { if (!updating_ui) {
            double keep_s = (side_scroll != null) ? side_scroll.vadjustment.value : last_panel_scroll;
            last_panel_scroll = keep_s;
            restoring_scroll = true;
            m = get_mask_by_id (items[current_index], mod_id);
            m.hz_enabled = chk_hz.active;
            box_hz.visible = m.hz_enabled;
            set_mask_for_module (items[current_index], mod_id, m);
            sync_m (m);
            items[current_index].is_edited = true;
            items[current_index].save_sidecar ();
            rerender_preview ();
            Idle.add (() => {
                if (side_scroll != null) side_scroll.vadjustment.value = keep_s;
                last_panel_scroll = keep_s;
                restoring_scroll = false;
                return false;
            });
        } });
        btn_rm.clicked.connect (() => { var f = PhotoLabEngine.ModuleMask (); f.opacity = 1.0f; f.rad_cx = 0.5f; f.rad_cy = 0.5f; f.rad_rx = 0.3f; f.rad_ry = 0.3f; f.rad_feather = 0.35f; f.grad_x1 = 0.5f; f.grad_y1 = 0.25f; f.grad_x2 = 0.5f; f.grad_y2 = 0.75f; f.brush_hardness = 0.5f; f.path_feather = 0.08f; f.luma_max = 1.0f; f.luma_feather = 0.15f; f.hz_center = 210.0f; f.hz_width = 35.0f; f.hz_feather = 0.25f; set_mask_for_module (items[current_index], mod_id, f); items[current_index].is_edited = true; items[current_index].save_sidecar (); rebuild_module_panels (); rerender_preview (); });
        chk_inv.toggled.connect (() => { if (!updating_ui) { active_mask_module = mod_id; m = get_mask_by_id (items[current_index], mod_id); m.inverted = chk_inv.active; set_mask_for_module (items[current_index], mod_id, m); sync_m (m); items[current_index].is_edited = true; items[current_index].save_sidecar (); rerender_preview (); } });
        box.map.connect (() => {
            if (current_index < 0 || current_index >= items.length) return;
            var cur = get_mask_by_id (items[current_index], mod_id);
            if (cur.type == 1 || cur.type == 2 || cur.type == 3 || cur.type == 5 || cur.param_enabled) {
                active_mask_module = mod_id;
                active_rad_rx_scale = row_ew.get_last_child () as Scale;
                active_rad_rx_lbl = (row_ew.get_first_child () as Box).get_last_child () as Label;
                active_rad_ry_scale = row_eh.get_last_child () as Scale;
                active_rad_ry_lbl = (row_eh.get_first_child () as Box).get_last_child () as Label;
                toggle_exclusive_mask_eye (mod_id, true);
            }
        });
        box.unmap.connect (() => {
            if (current_index >= 0 && current_index < items.length) {
                var cur = get_mask_by_id (items[current_index], mod_id);
                if (active_mask_module == mod_id && cur._show_mask == 0) active_mask_module = 0;
            } else if (active_mask_module == mod_id) {
                active_mask_module = 0;
            }
            canvas.queue_draw ();
        });
        return box;
    }

    private PhotoLabEngine.ModuleMask get_mask_by_id (LabItem it, int mod_id) {
        int saved = active_mask_module;
        active_mask_module = mod_id;
        var res = get_active_mask (it);
        active_mask_module = saved;
        return res;
    }

    private bool module_has_mask (LabItem it, int mod_id) {
        var m = get_mask_by_id (it, mod_id);
        return (m.type != 0 || m.param_enabled);
    }

    private void refresh_mask_eye_visibility (int mod_id) {
        if (current_index < 0 || current_index >= items.length) return;
        var it = items[current_index];
        bool has_m = module_has_mask (it, mod_id);
        var m = get_mask_by_id (it, mod_id);
        for (int i = 0; i < all_mask_eye_ids.length; i++) {
            if (all_mask_eye_ids[i] == mod_id) {
                all_mask_eyes[i].visible = has_m;
                updating_ui = true;
                all_mask_eyes[i].active = has_m && (m._show_mask != 0);
                updating_ui = false;
            }
        }
    }

    private void toggle_exclusive_mask_eye (int mod_id, bool show) {
        if (current_index < 0 || current_index >= items.length) return;
        var it = items[current_index];
        bool changed = false;
        int[] base_ids = { 1, 2, 3, 4, 5, 6 };
        foreach (int bid in base_ids) {
            var bm = get_mask_by_id (it, bid);
            int nv = (show && bid == mod_id) ? 1 : 0;
            if (bm._show_mask != nv) { bm._show_mask = nv; changed = true; }
            set_mask_for_module (it, bid, bm);
        }
        for (int ei = 0; ei < it.extra_layers.length; ei++) {
            int eid = 100 + ei;
            int nv = (show && eid == mod_id) ? 1 : 0;
            if (it.extra_layers[ei].mask._show_mask != nv) { it.extra_layers[ei].mask._show_mask = nv; changed = true; }
        }
        updating_ui = true;
        for (int i = 0; i < all_mask_eye_ids.length; i++) {
            all_mask_eyes[i].active = (show && all_mask_eye_ids[i] == mod_id);
        }
        updating_ui = false;
        active_mask_module = show ? mod_id : 0;
        if (!changed) {
            canvas.queue_draw ();
            return;
        }
        if (zoom_level > 1.05 && full_buf != null && !crop_overlay_active) {
            ++bg_render_gen;
            trigger_full_res_worker ();
        } else {
            rerender_preview ();
        }
    }


    private void append_extra_instances_for_kind (LabItem it, int target_kind) {
        int inst_num = 1;
        for (int ei = 0; ei < it.extra_layers.length; ei++) {
            int idx = ei;
            if (it.extra_layers[idx].kind != target_kind) continue;
            inst_num++;
            int k = it.extra_layers[idx].kind;
            string kname = (k == 1) ? "Exposure" : (k == 2) ? "AgX Tone" : (k == 3) ? "Local Contrast" : (k == 4) ? "Denoise" : (k == 6) ? "Color Balance" : "Sharpen";
            CheckButton chk_ex;
            Revealer rev_ex;
            var m_ex = make_module_box (@"  ↳ + $kname #$(inst_num)", it.extra_layers[idx].enabled, out chk_ex, out rev_ex, () => remove_extra_instance (it, idx), null, 100 + idx);
            chk_ex.toggled.connect (() => { it.extra_layers[idx].enabled = chk_ex.active; it.is_edited = true; it.save_sidecar (); rerender_preview (); });
            var b_ex = new Box (Orientation.VERTICAL, 6);
            if (k == 1) {
                b_ex.append (make_slider_row ("Exposure (EV)", -4.0, 4.0, 0.05, it.extra_layers[idx].p1, (v) => { it.extra_layers[idx].p1 = (float) v; }));
                b_ex.append (make_slider_row ("Highlights", -2.5, 2.5, 0.05, it.extra_layers[idx].p2, (v) => { it.extra_layers[idx].p2 = (float) v; }));
                b_ex.append (make_slider_row ("Shadows", -2.5, 2.5, 0.05, it.extra_layers[idx].p3, (v) => { it.extra_layers[idx].p3 = (float) v; }));
            } else if (k == 2) {
                b_ex.append (make_slider_row ("Contrast", 0.5, 2.0, 0.02, it.extra_layers[idx].p1, (v) => { it.extra_layers[idx].p1 = (float) v; }));
                b_ex.append (make_slider_row ("Saturation Punch", 0.0, 1.0, 0.02, it.extra_layers[idx].p4, (v) => { it.extra_layers[idx].p4 = (float) v; }));
            } else if (k == 3) {
                b_ex.append (make_slider_row ("Clarity / Amount", -2.5, 2.5, 0.05, it.extra_layers[idx].p1, (v) => { it.extra_layers[idx].p1 = (float) v; }));
                b_ex.append (make_slider_row ("Radius (px)", 5.0, 80.0, 1.0, it.extra_layers[idx].p2, (v) => { it.extra_layers[idx].p2 = (float) v; }));
            } else if (k == 6) {
                b_ex.append (make_slider_row ("Vibrance", -1.0, 1.0, 0.05, it.extra_layers[idx].p1, (v) => { it.extra_layers[idx].p1 = (float) v; }));
                b_ex.append (make_slider_row ("Saturation", -1.0, 1.0, 0.05, it.extra_layers[idx].p2, (v) => { it.extra_layers[idx].p2 = (float) v; }));
                b_ex.append (make_slider_row ("Shadows Warmth", -2.5, 2.5, 0.02, it.extra_layers[idx].p3, (v) => { it.extra_layers[idx].p3 = (float) v; }));
                b_ex.append (make_slider_row ("Highlights Warmth", -2.5, 2.5, 0.02, it.extra_layers[idx].p4, (v) => { it.extra_layers[idx].p4 = (float) v; }));
            } else if (k == 4) {
                b_ex.append (make_slider_row ("Luma Denoise", 0.0, 1.0, 0.02, it.extra_layers[idx].p1, (v) => { it.extra_layers[idx].p1 = (float) v; }));
                b_ex.append (make_slider_row ("Chroma Denoise", 0.0, 1.0, 0.02, it.extra_layers[idx].p2, (v) => { it.extra_layers[idx].p2 = (float) v; }));
            } else if (k == 5) {
                b_ex.append (make_slider_row ("Amount", 0.0, 2.0, 0.05, it.extra_layers[idx].p1, (v) => { it.extra_layers[idx].p1 = (float) v; }));
                b_ex.append (make_slider_row ("Radius (px)", 0.5, 4.0, 0.1, it.extra_layers[idx].p2, (v) => { it.extra_layers[idx].p2 = (float) v; }));
            }
            b_ex.append (make_mask_controls (100 + idx, it.extra_layers[idx].mask, (m) => { it.extra_layers[idx].mask = m; }));
            rev_ex.set_child (b_ex);
            if (idx == auto_expand_layer_idx) { rev_ex.visible = true; rev_ex.reveal_child = true; auto_expand_layer_idx = -1; }
            side_box.append (m_ex);
        }
    }

    private void apply_crop_aspect_centered (LabItem it) {
        if (rendered_surface == null) return;
        double iw = (proxy_buf != null) ? (double) proxy_buf.get_width () : (double) rendered_surface.get_width ();
        double ih = (proxy_buf != null) ? (double) proxy_buf.get_height () : (double) rendered_surface.get_height ();
        double base_ar = get_crop_base_aspect (crop_ratio_idx);

        if (base_ar <= 0.01) {
            crop_aspect = 0.0;
            return;
        }
        double ar = crop_flipped ? (1.0 / base_ar) : base_ar;
        crop_aspect = ar;

        double cx = it.params.crop_x + it.params.crop_w * 0.5;
        double cy = it.params.crop_y + it.params.crop_h * 0.5;
        double area_px = (it.params.crop_w * iw) * (it.params.crop_h * ih);
        double target_w_px = Math.sqrt (area_px * ar);
        double target_h_px = target_w_px / ar;
        if (target_w_px > iw) { target_w_px = iw; target_h_px = iw / ar; }
        if (target_h_px > ih) { target_h_px = ih; target_w_px = ih * ar; }

        double nw = (target_w_px / iw).clamp (0.08, 1.0);
        double nh = (target_h_px / ih).clamp (0.08, 1.0);
        it.params.crop_w = (float) nw;
        it.params.crop_h = (float) nh;
        it.params.crop_x = (float) (cx - nw * 0.5).clamp (0.0, 1.0 - nw);
        it.params.crop_y = (float) (cy - nh * 0.5).clamp (0.0, 1.0 - nh);
        it.params.crop_enabled = true;
    }

    private void set_eyedropper_cursor (bool active) {
        if (!active) {
            canvas.set_cursor (null);
            return;
        }
        canvas.set_cursor (new Gdk.Cursor.from_name ("crosshair", null));
    }

    private void rebuild_module_panels () {
        all_module_revealers.remove_range (0, all_module_revealers.length);
        all_module_arrows.remove_range (0, all_module_arrows.length);
        all_module_cards.remove_range (0, all_module_cards.length);
        all_module_titles.remove_range (0, all_module_titles.length);
        all_mask_eyes.remove_range (0, all_mask_eyes.length);
        all_mask_eye_ids.remove_range (0, all_mask_eye_ids.length);
        double saved_vscroll = last_panel_scroll;
        restoring_scroll = true;
        if (canvas != null) canvas.grab_focus ();
        Widget? ch = side_box.get_first_child ();
        while (ch != null) {
            var next = ch.get_next_sibling ();
            side_box.remove (ch);
            ch = next;
        }
        if (current_index < 0 || current_index >= items.length) return;
        updating_ui = true;
        var it = items[current_index];

        /* 0. AI Sensor Denoise (RAW Profile) */
        CheckButton chk_ai; Revealer rev_ai;
        var m_ai = make_module_box ("0. AI Sensor Denoise", (it.params.ai_denoise_mode > 0), out chk_ai, out rev_ai, () => {
            bool wp = (it.params.ai_denoise_mode == 2);
            it.params.ai_denoise_mode = 0; it.params.ai_denoise_strength = 0.55f; it.params.ai_denoise_detail = 0.65f;
            it.is_edited = true; it.save_sidecar (); rebuild_module_panels ();
            if (wp) schedule_ai_reload (); else rerender_preview ();
        });
        var b_ai = new Box (Orientation.VERTICAL, 6);
        var mode_dd = new DropDown.from_strings ({ "Off", "Export Only (Recommended)", "Active in Preview" });
        mode_dd.selected = (uint) it.params.ai_denoise_mode.clamp (0, 2);
        b_ai.append (mode_dd);
        chk_ai.toggled.connect (() => {
            if (updating_ui) return;
            int om = it.params.ai_denoise_mode, nm = chk_ai.active ? (om > 0 ? om : 1) : 0;
            it.params.ai_denoise_mode = nm; updating_ui = true; mode_dd.selected = (uint) nm; updating_ui = false;
            it.is_edited = true; it.save_sidecar ();
            if (nm == 2) schedule_ai_reload ();
            else if (om == 2) rerender_preview ();
        });
        mode_dd.notify["selected"].connect (() => {
            if (updating_ui) return;
            int om = it.params.ai_denoise_mode, nm = (int) mode_dd.selected;
            it.params.ai_denoise_mode = nm; updating_ui = true; chk_ai.active = (nm > 0); updating_ui = false;
            it.is_edited = true; it.save_sidecar ();
            if (nm == 2) schedule_ai_reload ();
            else if (om == 2) rerender_preview ();
        });
        b_ai.append (make_slider_row ("Strength (%)", 0.0, 100.0, 5.0, it.params.ai_denoise_strength * 100.0, (v) => {
            it.params.ai_denoise_strength = (float) (v / 100.0);
        }));
        b_ai.append (make_slider_row ("Detail & Edges (%)", 0.0, 100.0, 5.0, it.params.ai_denoise_detail * 100.0, (v) => {
            it.params.ai_denoise_detail = (float) (v / 100.0);
            if (it.params.ai_denoise_mode == 2) schedule_ai_reload (true);
        }));
        ai_prof_lbl = new Label ("Checking sensor profile…");
        ai_prof_lbl.xalign = 0.0f; ai_prof_lbl.wrap = true; ai_prof_lbl.add_css_class ("dim-label");
        if (screen_buf != null) {
            if (!it.is_raw) {
                ai_prof_lbl.label = "JPEG opened — select the .CR3/.RAW file for AI Sensor Denoise";
            } else {
                char[] pb = new char[256];
                screen_buf.get_ai_profile_info (pb);
                ai_prof_lbl.label = (string) pb;
            }
        }
        b_ai.append (ai_prof_lbl);
        rev_ai.set_child (b_ai);
        side_box.append (m_ai);

        /* 10. Lens Correction (Lensfun - implicitne zapnuto) */
        CheckButton chk_lens; Revealer rev_lens;
        var m_lens = make_module_box ("1. Lens Correction (Lensfun)", it.params.lens_enabled, out chk_lens, out rev_lens, () => {
            it.params.lens_enabled = true;
            it.params.lens_distortion = true;
            it.params.lens_tca = true;
            it.params.lens_vignetting = true;
            it.is_edited = true; it.save_sidecar ();
            rebuild_module_panels ();
            rebuild_screen_buf_for_crop_async ();
        });
        chk_lens.toggled.connect (() => { it.params.lens_enabled = chk_lens.active; it.is_edited = true; it.save_sidecar (); rebuild_screen_buf_for_crop_async (); });
        var b_lens = new Box (Orientation.VERTICAL, 6);
        unowned PhotoLabEngine.ImageBuffer? meta_buf = proxy_buf ?? full_buf;
        if (meta_buf != null) {
            char[] lbuf = new char[256];
            meta_buf.get_lens_info (lbuf);
            string linfo = (string) lbuf;
            if (linfo.length > 0) {
                var lbl_lens = new Label (linfo);
                lbl_lens.halign = Align.START;
                lbl_lens.wrap = true;
                lbl_lens.add_css_class ("caption");
                lbl_lens.add_css_class ("dim-label");
                b_lens.append (lbl_lens);
            }
        }
        var chk_dist = new CheckButton.with_label ("Distortion Correction");
        chk_dist.active = it.params.lens_distortion;
        chk_dist.toggled.connect (() => { it.params.lens_distortion = chk_dist.active; it.is_edited = true; it.save_sidecar (); rebuild_screen_buf_for_crop_async (); });
        b_lens.append (chk_dist);

        var chk_tca = new CheckButton.with_label ("Chromatic Aberration (TCA)");
        chk_tca.active = it.params.lens_tca;
        chk_tca.toggled.connect (() => { it.params.lens_tca = chk_tca.active; it.is_edited = true; it.save_sidecar (); rebuild_screen_buf_for_crop_async (); });
        b_lens.append (chk_tca);

        var chk_vig = new CheckButton.with_label ("Vignetting Correction");
        chk_vig.active = it.params.lens_vignetting;
        chk_vig.toggled.connect (() => { it.params.lens_vignetting = chk_vig.active; it.is_edited = true; it.save_sidecar (); rebuild_screen_buf_for_crop_async (); });
        b_lens.append (chk_vig);

        rev_lens.set_child (b_lens);
        side_box.append (m_lens);

        /* 5. Crop */
        CheckButton chk_cr; Revealer rev_cr;
        var m_cr = make_module_box ("2. Crop", crop_overlay_active || it.params.crop_enabled, out chk_cr, out rev_cr, () => {
            it.params.crop_enabled = false;
            it.params.crop_x = 0.0f; it.params.crop_y = 0.0f;
            it.params.crop_w = 1.0f; it.params.crop_h = 1.0f;
            crop_ratio_idx = 0; crop_flipped = false; crop_aspect = 0.0;
            it.crop_ratio_idx = 0; it.crop_flipped = false;
            crop_overlay_active = false;
            it.is_edited = true; it.save_sidecar ();
            rebuild_module_panels ();
            rebuild_screen_buf_for_crop_async ();
        });
        chk_cr.toggled.connect (() => {
            if (updating_ui) return;
            it.params.crop_enabled = chk_cr.active;
            it.is_edited = true; it.save_sidecar ();
            rebuild_screen_buf_for_crop_async ();
        });
        crop_overlay_active = rev_cr.reveal_child;
        rev_cr.notify["reveal-child"].connect (() => {
            crop_overlay_active = rev_cr.reveal_child;
            if (!crop_overlay_active) {
                rebuild_screen_buf_for_crop_async ();
            } else {
                invalidate_baked_geometry (true);
                rerender_preview ();
            }
        });
        var b_cr = new Box (Orientation.VERTICAL, 6);
        string[] ratios = { "Free Aspect", "3 : 2 (Photo / 10×15)", "4 : 3 (Micro 4/3)", "5 : 4 (8×10 / Frame)", "7 : 5 (Photo 13×18)", "√2 : 1 (ISO A4 / A5)", "16 : 9 (Widescreen)", "1 : 1 (Square)" };
        var ratio_drop = new DropDown.from_strings (ratios);
        ratio_drop.selected = crop_ratio_idx;
        ratio_drop.hexpand = true;
        ratio_drop.notify["selected"].connect (() => {
            if (updating_ui) return;
            crop_ratio_idx = ratio_drop.selected;
            it.crop_ratio_idx = crop_ratio_idx;
            if (crop_ratio_idx == 0) {
                crop_aspect = 0.0;
                it.is_edited = true; it.save_sidecar ();
            } else {
                apply_crop_aspect_centered (it);
                it.is_edited = true; it.save_sidecar ();
                rebuild_module_panels ();
                canvas.queue_draw ();
            }
        });

        var btn_flip = new Button.with_label ("Flip");
        btn_flip.tooltip_text = "Flip crop orientation (Landscape / Portrait)";
        btn_flip.clicked.connect (() => {
            if (rendered_surface == null) return;
            if (crop_ratio_idx == 0) {
                double iw = rendered_surface.get_width ();
                double ih = rendered_surface.get_height ();
                double cur_ar = (it.params.crop_w * iw) / double.max (1.0, it.params.crop_h * ih);
                double inv_ar = 1.0 / cur_ar;
                double cx = it.params.crop_x + it.params.crop_w * 0.5;
                double cy = it.params.crop_y + it.params.crop_h * 0.5;
                double area_px = (it.params.crop_w * iw) * (it.params.crop_h * ih);
                double tw = Math.sqrt (area_px * inv_ar);
                double th = tw / inv_ar;
                if (tw > iw) { tw = iw; th = iw / inv_ar; }
                if (th > ih) { th = ih; tw = ih * inv_ar; }
                it.params.crop_w = (float) (tw / iw).clamp (0.08, 1.0);
                it.params.crop_h = (float) (th / ih).clamp (0.08, 1.0);
                it.params.crop_x = (float) (cx - it.params.crop_w * 0.5).clamp (0.0, 1.0 - it.params.crop_w);
                it.params.crop_y = (float) (cy - it.params.crop_h * 0.5).clamp (0.0, 1.0 - it.params.crop_h);
                it.params.crop_enabled = true;
            } else {
                crop_flipped = !crop_flipped;
                it.crop_flipped = crop_flipped;
                apply_crop_aspect_centered (it);
            }
            it.is_edited = true; it.save_sidecar ();
            rebuild_module_panels ();
            canvas.queue_draw ();
        });

        var ratio_row = new Box (Orientation.HORIZONTAL, 6);
        ratio_row.append (ratio_drop);
        ratio_row.append (btn_flip);
        b_cr.append (ratio_row);
        crop_px_lbl = new Label ("Output crop: —");
        update_crop_panel_label (it);
        crop_px_lbl.xalign = 0.0f;
        crop_px_lbl.add_css_class ("caption");
        crop_px_lbl.add_css_class ("numeric");
        b_cr.append (crop_px_lbl);
        Box? row_cx = null; Box? row_cy = null; Box? row_cw = null; Box? row_ch = null;
        void sync_crop_rows () {
            updating_ui = true;
            if (row_cx != null) {
                var sc = row_cx.get_last_child () as Scale;
                var lb = (row_cx.get_first_child () as Box).get_last_child () as Label;
                if (sc != null) sc.set_value ((double) it.params.crop_x);
                if (lb != null) lb.label = "%.2f".printf ((double) it.params.crop_x);
            }
            if (row_cy != null) {
                var sc = row_cy.get_last_child () as Scale;
                var lb = (row_cy.get_first_child () as Box).get_last_child () as Label;
                if (sc != null) sc.set_value ((double) it.params.crop_y);
                if (lb != null) lb.label = "%.2f".printf ((double) it.params.crop_y);
            }
            if (row_cw != null) {
                var sc = row_cw.get_last_child () as Scale;
                var lb = (row_cw.get_first_child () as Box).get_last_child () as Label;
                if (sc != null) sc.set_value ((double) it.params.crop_w);
                if (lb != null) lb.label = "%.2f".printf ((double) it.params.crop_w);
            }
            if (row_ch != null) {
                var sc = row_ch.get_last_child () as Scale;
                var lb = (row_ch.get_first_child () as Box).get_last_child () as Label;
                if (sc != null) sc.set_value ((double) it.params.crop_h);
                if (lb != null) lb.label = "%.2f".printf ((double) it.params.crop_h);
            }
            updating_ui = false;
        }
        row_cx = make_slider_row ("Left X", 0.0, 0.92, 0.01, it.params.crop_x, (v) => {
            it.params.crop_enabled = true;
            double nx = v.clamp (0.0, double.max (0.0, 1.0 - (double) it.params.crop_w));
            it.params.crop_x = (float) nx;
            sync_crop_rows ();
            update_crop_panel_label (it);
        });
        row_cy = make_slider_row ("Top Y", 0.0, 0.92, 0.01, it.params.crop_y, (v) => {
            it.params.crop_enabled = true;
            double ny = v.clamp (0.0, double.max (0.0, 1.0 - (double) it.params.crop_h));
            it.params.crop_y = (float) ny;
            sync_crop_rows ();
            update_crop_panel_label (it);
        });
        row_cw = make_slider_row ("Width", 0.08, 1.0, 0.01, it.params.crop_w, (v) => {
            it.params.crop_enabled = true;
            double nw = v.clamp (0.08, 1.0);
            if (crop_aspect > 0.01 && rendered_surface != null) {
                double img_r = (double) rendered_surface.get_width () / double.max (1.0, (double) rendered_surface.get_height ());
                double nh = nw * img_r / crop_aspect;
                if (nh > 1.0) { nh = 1.0; nw = (nh * crop_aspect / img_r).clamp (0.08, 1.0); }
                if (it.params.crop_y + (float) nh > 1.0f) it.params.crop_y = (float) double.max (0.0, 1.0 - nh);
                it.params.crop_h = (float) nh;
            }
            if (it.params.crop_x + (float) nw > 1.0f) it.params.crop_x = (float) double.max (0.0, 1.0 - nw);
            it.params.crop_w = (float) nw;
            sync_crop_rows ();
            update_crop_panel_label (it);
        });
        row_ch = make_slider_row ("Height", 0.08, 1.0, 0.01, it.params.crop_h, (v) => {
            it.params.crop_enabled = true;
            double nh = v.clamp (0.08, 1.0);
            if (crop_aspect > 0.01 && rendered_surface != null) {
                double img_r = (double) rendered_surface.get_width () / double.max (1.0, (double) rendered_surface.get_height ());
                double nw = nh * crop_aspect / img_r;
                if (nw > 1.0) { nw = 1.0; nh = (nw * img_r / crop_aspect).clamp (0.08, 1.0); }
                if (it.params.crop_x + (float) nw > 1.0f) it.params.crop_x = (float) double.max (0.0, 1.0 - nw);
                it.params.crop_w = (float) nw;
            }
            if (it.params.crop_y + (float) nh > 1.0f) it.params.crop_y = (float) double.max (0.0, 1.0 - nh);
            it.params.crop_h = (float) nh;
            sync_crop_rows ();
            update_crop_panel_label (it);
        });
        b_cr.append (row_cx);
        b_cr.append (row_cy);
        b_cr.append (row_cw);
        b_cr.append (row_ch);
        rev_cr.set_child (b_cr);
        side_box.append (m_cr);

        /* 6. Rotate & Perspective */
        CheckButton chk_gm; Revealer rev_gm;
        var m_gm = make_module_box ("3. Rotate & Perspective", it.params.geom_enabled, out chk_gm, out rev_gm, () => {
            it.params.geom_enabled = false; it.params.rotate_deg = 0.0f; it.params.persp_v = 0.0f; it.params.persp_h = 0.0f;
            invalidate_baked_geometry (true);
            it.is_edited = true; it.save_sidecar ();
            rebuild_module_panels ();
            rebuild_screen_buf_for_crop_async ();
        });
        chk_gm.toggled.connect (() => {
            if (updating_ui) return;
            it.params.geom_enabled = chk_gm.active;
            it.is_edited = true; it.save_sidecar ();
            rebuild_screen_buf_for_crop_async ();
        });
        geom_grid_active = rev_gm.reveal_child;
        rev_gm.notify["reveal-child"].connect (() => {
            geom_grid_active = rev_gm.reveal_child;
            if (!geom_grid_active) rebuild_screen_buf_for_crop_async ();
            canvas.queue_draw ();
        });
        var b_gm = new Box (Orientation.VERTICAL, 6);
        b_gm.append (make_slider_row ("Rotation (deg)", -45.0, 45.0, 0.1, it.params.rotate_deg, (v) => { if (baked_full_buf != null) invalidate_baked_geometry (true); it.params.geom_enabled = true; it.params.rotate_deg = (float) v; schedule_geometry_bake (); }));
        b_gm.append (make_slider_row ("Vertical Keystone", -2.5, 2.5, 0.02, it.params.persp_v, (v) => { if (baked_full_buf != null) invalidate_baked_geometry (true); it.params.geom_enabled = true; it.params.persp_v = (float) v; schedule_geometry_bake (); }));
        b_gm.append (make_slider_row ("Horizontal Keystone", -2.5, 2.5, 0.02, it.params.persp_h, (v) => { if (baked_full_buf != null) invalidate_baked_geometry (true); it.params.geom_enabled = true; it.params.persp_h = (float) v; schedule_geometry_bake (); }));
        rev_gm.set_child (b_gm);
        side_box.append (m_gm);

        /* 3. White Balance */
        CheckButton chk_wb; Revealer rev_wb;
        var m_wb = make_module_box ("4. White Balance", it.params.wb_enabled, out chk_wb, out rev_wb, () => { it.params.wb_enabled = true; it.params.wb_temp = 5500.0f; it.params.wb_tint = 0.0f; it.is_edited = true; it.save_sidecar (); rebuild_module_panels (); rerender_preview (); });
        chk_wb.toggled.connect (() => { it.params.wb_enabled = chk_wb.active; it.is_edited = true; it.save_sidecar (); rerender_preview (); });
        var b_wb = new Box (Orientation.VERTICAL, 6);
        var btn_wb_pick = new ToggleButton.with_label (wb_pick_active ? "Click or Drag Area (Esc = Cancel)" : "Pick Neutral (Click / Drag Area)");
        btn_wb_pick.active = wb_pick_active;
        btn_wb_pick.tooltip_text = "Click a neutral grey or white area on the image to balance colors";
        btn_wb_pick.toggled.connect (() => {
            wb_pick_active = btn_wb_pick.active;
            btn_wb_pick.label = wb_pick_active ? "Click or Drag Area (Esc = Cancel)" : "Pick Neutral (Click / Drag Area)";
            set_eyedropper_cursor (wb_pick_active);
        });
        b_wb.append (btn_wb_pick);
        b_wb.append (make_slider_row ("Temperature (K)", 1400, 12000, 50, it.params.wb_temp, (v) => { it.params.wb_temp = (float) v; }));
        b_wb.append (make_slider_row ("Tint", -2.5, 2.5, 0.02, it.params.wb_tint, (v) => { it.params.wb_tint = (float) v; }));
        rev_wb.set_child (b_wb);
        side_box.append (m_wb);

        /* 1. Exposure */
        CheckButton chk_exp; Revealer rev_exp;
        var m_exp = make_module_box ("5. Exposure", it.params.exp_enabled, out chk_exp, out rev_exp, () => { it.params.exp_enabled = true; it.params.exp_ev = 0.0f; it.params.exp_highlights = 0.0f; it.params.exp_shadows = 0.0f; it.params.exp_black = 0.0f; it.is_edited = true; it.save_sidecar (); rebuild_module_panels (); rerender_preview (); }, () => add_extra_instance (it, 1), 1);
        chk_exp.toggled.connect (() => { it.params.exp_enabled = chk_exp.active; it.is_edited = true; it.save_sidecar (); rerender_preview (); });
        var b_exp = new Box (Orientation.VERTICAL, 6);
        b_exp.append (make_slider_row ("Exposure (EV)", -4.0, 4.0, 0.05, it.params.exp_ev, (v) => { it.params.exp_ev = (float) v; }));
        b_exp.append (make_slider_row ("Highlights", -2.5, 2.5, 0.05, it.params.exp_highlights, (v) => { it.params.exp_highlights = (float) v; }));
        b_exp.append (make_slider_row ("Shadows", -2.5, 2.5, 0.05, it.params.exp_shadows, (v) => { it.params.exp_shadows = (float) v; }));
        b_exp.append (make_slider_row ("Black Point", -0.05, 0.05, 0.002, it.params.exp_black, (v) => { it.params.exp_black = (float) v; }));
        b_exp.append (make_mask_controls (1, it.params.exp_mask, (m) => { it.params.exp_mask = m; }));
        rev_exp.set_child (b_exp);
        side_box.append (m_exp);
        append_extra_instances_for_kind (it, 1);

        /* 2. AgX Tone Mapping */
        CheckButton chk_agx; Revealer rev_agx;
        var m_agx = make_module_box ("6. AgX Tone Mapping", it.params.agx_enabled, out chk_agx, out rev_agx, () => { it.params.agx_enabled = true; it.params.agx_contrast = 1.06f; it.params.agx_white_ev = 4.0f; it.params.agx_black_ev = -8.0f; it.params.agx_punch = 0.22f; it.params.agx_shoulder = 0.50f; it.params.agx_vignette = 0.0f; it.is_edited = true; it.save_sidecar (); rebuild_module_panels (); rerender_preview (); }, null, 2);
        chk_agx.toggled.connect (() => { it.params.agx_enabled = chk_agx.active; it.is_edited = true; it.save_sidecar (); rerender_preview (); });
        var b_agx = new Box (Orientation.VERTICAL, 6);
        var btn_auto_agx = new Button.with_label ("Auto Range (Black / White EV)");
        btn_auto_agx.tooltip_text = "Automatically measure dynamic range of this photo";
        btn_auto_agx.clicked.connect (() => {
            if (proxy_buf != null) {
                PhotoLabEngine.Params.compute_auto_agx (proxy_buf, ref it.params);
                it.is_edited = true; it.save_sidecar ();
                rebuild_module_panels ();
                rerender_preview ();
            }
        });
        b_agx.append (btn_auto_agx);
        b_agx.append (make_slider_row ("Contrast", 0.5, 2.0, 0.02, it.params.agx_contrast, (v) => { it.params.agx_contrast = (float) v; }));
        b_agx.append (make_slider_row ("Highlights Roll-off", 0.0, 1.0, 0.02, it.params.agx_shoulder, (v) => { it.params.agx_shoulder = (float) v; }));
        b_agx.append (make_slider_row ("White Relative EV", 1.0, 6.5, 0.1, it.params.agx_white_ev, (v) => { it.params.agx_white_ev = (float) v; }));
        b_agx.append (make_slider_row ("Black Relative EV", -12.0, -2.0, 0.2, it.params.agx_black_ev, (v) => { it.params.agx_black_ev = (float) v; }));
        b_agx.append (make_slider_row ("Saturation Punch", 0.0, 1.0, 0.02, it.params.agx_punch, (v) => { it.params.agx_punch = (float) v; }));
        b_agx.append (make_slider_row ("Vignette", -1.0, 0.5, 0.02, it.params.agx_vignette, (v) => { it.params.agx_vignette = (float) v; }));
        b_agx.append (make_mask_controls (2, it.params.agx_mask, (m) => { it.params.agx_mask = m; }));
        rev_agx.set_child (b_agx);
        side_box.append (m_agx);
        append_extra_instances_for_kind (it, 2);

        /* 4. Color Balance */
        CheckButton chk_cb; Revealer rev_cb;
        var m_cb = make_module_box ("7. Color Balance", it.params.cb_enabled, out chk_cb, out rev_cb, () => { it.params.cb_enabled = false; it.params.cb_vibrance = 0.0f; it.params.cb_saturation = 0.0f; it.params.cb_shadows_warm = 0.0f; it.params.cb_highlights_warm = 0.0f; it.is_edited = true; it.save_sidecar (); rebuild_module_panels (); rerender_preview (); }, () => add_extra_instance (it, 6), 6);
        chk_cb.toggled.connect (() => { it.params.cb_enabled = chk_cb.active; it.is_edited = true; it.save_sidecar (); rerender_preview (); });
        var b_cb = new Box (Orientation.VERTICAL, 6);
        b_cb.append (make_slider_row ("Vibrance", -1.0, 1.0, 0.05, it.params.cb_vibrance, (v) => { it.params.cb_vibrance = (float) v; }));
        b_cb.append (make_slider_row ("Saturation", -1.0, 1.0, 0.05, it.params.cb_saturation, (v) => { it.params.cb_saturation = (float) v; }));
        b_cb.append (make_slider_row ("Shadows Warmth", -2.5, 2.5, 0.02, it.params.cb_shadows_warm, (v) => { it.params.cb_shadows_warm = (float) v; }));
        b_cb.append (make_slider_row ("Highlights Warmth", -2.5, 2.5, 0.02, it.params.cb_highlights_warm, (v) => { it.params.cb_highlights_warm = (float) v; }));
        b_cb.append (make_mask_controls (6, it.params.cb_mask, (m) => { it.params.cb_mask = m; }));
        rev_cb.set_child (b_cb);
        side_box.append (m_cb);
        append_extra_instances_for_kind (it, 6);

        /* 8. Local Contrast */
        CheckButton chk_lc; Revealer rev_lc;
        var m_lc = make_module_box ("8. Local Contrast", it.params.lc_enabled, out chk_lc, out rev_lc, () => { it.params.lc_enabled = true; it.params.lc_amount = 0.25f; it.params.lc_radius = 25.0f; it.is_edited = true; it.save_sidecar (); rebuild_module_panels (); rerender_preview (); }, () => add_extra_instance (it, 3), 4);
        chk_lc.toggled.connect (() => { it.params.lc_enabled = chk_lc.active; it.is_edited = true; it.save_sidecar (); rerender_preview (); });
        var b_lc = new Box (Orientation.VERTICAL, 6);
        b_lc.append (make_slider_row ("Clarity / Amount", -2.5, 2.5, 0.05, it.params.lc_amount, (v) => { it.params.lc_amount = (float) v; }));
        b_lc.append (make_slider_row ("Radius (px)", 5.0, 80.0, 1.0, it.params.lc_radius, (v) => { it.params.lc_radius = (float) v; }));
        b_lc.append (make_mask_controls (4, it.params.lc_mask, (m) => { it.params.lc_mask = m; }));
        rev_lc.set_child (b_lc);
        side_box.append (m_lc);
        append_extra_instances_for_kind (it, 3);

        /* 9. Denoise */
        CheckButton chk_dn; Revealer rev_dn;
        var m_dn = make_module_box ("9. Denoise", it.params.denoise_enabled, out chk_dn, out rev_dn, () => { it.params.denoise_enabled = true; it.params.denoise_luma = 0.12f; it.params.denoise_chroma = 0.18f; it.params.denoise_blotches = 0.0f; it.is_edited = true; it.save_sidecar (); rebuild_module_panels (); rerender_preview (); }, () => add_extra_instance (it, 4), 3);
        chk_dn.toggled.connect (() => { it.params.denoise_enabled = chk_dn.active; it.is_edited = true; it.save_sidecar (); rerender_preview (); });
        var b_dn = new Box (Orientation.VERTICAL, 6);
        b_dn.append (make_slider_row ("Luma Denoise", 0.0, 1.0, 0.02, it.params.denoise_luma, (v) => { it.params.denoise_luma = (float) v; }));
        b_dn.append (make_slider_row ("Chroma Denoise", 0.0, 1.0, 0.02, it.params.denoise_chroma, (v) => { it.params.denoise_chroma = (float) v; }));
        b_dn.append (make_mask_controls (3, it.params.denoise_mask, (m) => { it.params.denoise_mask = m; }));
        rev_dn.set_child (b_dn);
        side_box.append (m_dn);
        append_extra_instances_for_kind (it, 4);

        /* 10. Sharpen */
        CheckButton chk_sh; Revealer rev_sh;
        var m_sh = make_module_box ("10. Sharpen", it.params.sharp_enabled, out chk_sh, out rev_sh, () => { it.params.sharp_enabled = true; it.params.sharp_amount = 0.45f; it.params.sharp_radius = 1.2f; it.params.sharp_threshold = 0.015f; it.is_edited = true; it.save_sidecar (); rebuild_module_panels (); rerender_preview (); }, () => add_extra_instance (it, 5), 5);
        chk_sh.toggled.connect (() => { it.params.sharp_enabled = chk_sh.active; it.is_edited = true; it.save_sidecar (); rerender_preview (); });
        var b_sh = new Box (Orientation.VERTICAL, 6);
        b_sh.append (make_slider_row ("Amount", 0.0, 2.0, 0.05, it.params.sharp_amount, (v) => { it.params.sharp_amount = (float) v; }));
        b_sh.append (make_slider_row ("Radius (px)", 0.5, 4.0, 0.1, it.params.sharp_radius, (v) => { it.params.sharp_radius = (float) v; }));
        b_sh.append (make_slider_row ("Noise Threshold", 0.0, 0.1, 0.002, it.params.sharp_threshold, (v) => { it.params.sharp_threshold = (float) v; }));
        b_sh.append (make_mask_controls (5, it.params.sharp_mask, (m) => { it.params.sharp_mask = m; }));
        rev_sh.set_child (b_sh);
        side_box.append (m_sh);
        append_extra_instances_for_kind (it, 5);

        updating_ui = false;
        side_box.queue_resize ();
        side_scroll.queue_draw ();
        restoring_scroll = false;
        if (saved_vscroll > 0.0) {
            double target_v = saved_vscroll;
            Idle.add (() => {
                if (side_scroll != null) {
                    var va = side_scroll.get_vadjustment ();
                    double max_v = double.max (0.0, va.upper - va.page_size);
                    va.set_value (target_v.clamp (0.0, max_v));
                    last_panel_scroll = va.value;
                }
                return false;
            });
        }
    }

    private void update_histogram_from_bgra (uint8[] bgra, int npix) {
        for (int i = 0; i < 256; i++) {
            hist_r[i] = 0; hist_g[i] = 0; hist_b[i] = 0;
        }
        int step = (npix > 250000) ? 4 : 1;
        for (int i = 0; i < npix; i += step) {
            hist_b[bgra[i * 4 + 0]]++;
            hist_g[bgra[i * 4 + 1]]++;
            hist_r[bgra[i * 4 + 2]]++;
        }
        histogram_area.queue_draw ();
    }

    private void on_draw_histogram (DrawingArea area, Cairo.Context cr, int w, int h) {
        cr.set_source_rgb (0.10, 0.10, 0.11);
        cr.paint ();

        cr.set_source_rgba (1.0, 1.0, 1.0, 0.08);
        cr.set_line_width (1.0);
        for (int g = 1; g < 4; g++) {
            double gx = (w * g) / 4.0;
            cr.move_to (gx, 0);
            cr.line_to (gx, h);
        }
        cr.stroke ();

        int max_v = 1;
        for (int i = 2; i < 254; i++) {
            if (hist_r[i] > max_v) max_v = hist_r[i];
            if (hist_g[i] > max_v) max_v = hist_g[i];
            if (hist_b[i] > max_v) max_v = hist_b[i];
        }

        for (int ch = 0; ch < 3; ch++) {
            if (ch == 0) cr.set_source_rgba (0.95, 0.28, 0.28, 0.55);
            else if (ch == 1) cr.set_source_rgba (0.28, 0.88, 0.42, 0.55);
            else cr.set_source_rgba (0.32, 0.62, 0.98, 0.55);

            cr.move_to (0, h);
            for (int i = 0; i < 256; i++) {
                int val = (ch == 0) ? hist_r[i] : ((ch == 1) ? hist_g[i] : hist_b[i]);
                double norm = double.min (1.0, (double) val / (double) max_v);
                double px = (i / 255.0) * w;
                double py = h - norm * (h - 6.0);
                cr.line_to (px, py);
            }
            cr.line_to (w, h);
            cr.close_path ();
            cr.fill ();
        }
    }

    private double get_geom_auto_zoom (PhotoLabEngine.Params gp) {
        if (!gp.geom_enabled || (Math.fabs (gp.rotate_deg) <= 0.01 && Math.fabs (gp.persp_v) <= 0.001 && Math.fabs (gp.persp_h) <= 0.001)) return 1.0;
        double asp = 1.5;
        if (full_buf != null && full_buf.get_height () > 0) asp = (double) full_buf.get_width () / (double) full_buf.get_height ();
        else if (screen_buf != null && screen_buf.get_height () > 0) asp = (double) screen_buf.get_width () / (double) screen_buf.get_height ();
        double rad = (double) gp.rotate_deg * (Math.PI / 180.0);
        double cs = Math.cos (rad), sn = Math.sin (rad);
        double pv = (double) gp.persp_v * 0.35, ph = (double) gp.persp_h * 0.35;
        return double.max (1.0, double.max (Math.fabs (cs) + Math.fabs (sn) / asp, Math.fabs (cs) + Math.fabs (sn) * asp) * (1.0 + (Math.fabs (pv) + Math.fabs (ph)) * 0.45));
    }

    private void screen_norm_to_sensor_norm (double snx, double sny, out double rx, out double ry) {
        rx = snx; ry = sny;
        if (current_index < 0 || current_index >= items.length) return;
        var gp = items[current_index].params;
        if (!gp.geom_enabled || (Math.fabs (gp.rotate_deg) <= 0.01 && Math.fabs (gp.persp_v) <= 0.001 && Math.fabs (gp.persp_h) <= 0.001)) return;
        double asp = 1.5;
        if (full_buf != null && full_buf.get_height () > 0) asp = (double) full_buf.get_width () / (double) full_buf.get_height ();
        else if (screen_buf != null && screen_buf.get_height () > 0) asp = (double) screen_buf.get_width () / (double) screen_buf.get_height ();
        double rad = (double) gp.rotate_deg * (Math.PI / 180.0);
        double cs = Math.cos (rad), sn = Math.sin (rad);
        double pv = (double) gp.persp_v * 0.35, ph = (double) gp.persp_h * 0.35;
        double auto_zoom = double.max (1.0, double.max (Math.fabs (cs) + Math.fabs (sn) / asp, Math.fabs (cs) + Math.fabs (sn) * asp) * (1.0 + (Math.fabs (pv) + Math.fabs (ph)) * 0.45));
        double dx = (snx - 0.5) / auto_zoom, dy = (sny - 0.5) / auto_zoom;
        double denom = double.max (0.25, 1.0 + pv * dy + ph * dx);
        dx /= denom; dy /= denom;
        rx = 0.5 + (dx * cs - dy * sn * (1.0 / asp));
        ry = 0.5 + (dx * sn * asp + dy * cs);
    }

    private void sensor_norm_to_screen_norm (double rx, double ry, out double snx, out double sny) {
        snx = rx; sny = ry;
        if (current_index < 0 || current_index >= items.length) return;
        var gp = items[current_index].params;
        if (!gp.geom_enabled || (Math.fabs (gp.rotate_deg) <= 0.01 && Math.fabs (gp.persp_v) <= 0.001 && Math.fabs (gp.persp_h) <= 0.001)) return;
        double asp = 1.5;
        if (full_buf != null && full_buf.get_height () > 0) asp = (double) full_buf.get_width () / (double) full_buf.get_height ();
        else if (screen_buf != null && screen_buf.get_height () > 0) asp = (double) screen_buf.get_width () / (double) screen_buf.get_height ();
        double rad = (double) gp.rotate_deg * (Math.PI / 180.0);
        double cs = Math.cos (rad), sn = Math.sin (rad);
        double pv = (double) gp.persp_v * 0.35, ph = (double) gp.persp_h * 0.35;
        double auto_zoom = double.max (1.0, double.max (Math.fabs (cs) + Math.fabs (sn) / asp, Math.fabs (cs) + Math.fabs (sn) * asp) * (1.0 + (Math.fabs (pv) + Math.fabs (ph)) * 0.45));
        double u = rx - 0.5, v = ry - 0.5;
        double dx = u * cs + v * sn * (1.0 / asp);
        double dy = -u * sn * asp + v * cs;
        double denom = double.max (0.25, 1.0 - pv * dy - ph * dx);
        snx = 0.5 + (dx / denom) * auto_zoom;
        sny = 0.5 + (dy / denom) * auto_zoom;
    }

    private void widget_to_norm (double wx, double wy, out double nx, out double ny) {
        nx = 0.5; ny = 0.5;
        double dx, dy, disp_w, disp_h;
        if (!get_canvas_image_rect (out dx, out dy, out disp_w, out disp_h)) return;
        double lo = -0.5, hi = 1.5;
        if (!crop_overlay_active && active_mask_module > 0 && current_index >= 0 && current_index < items.length) {
            var am = get_active_mask (items[current_index]);
            if (am.type == 1 || am.type == 5) { lo = 0.0; hi = 1.0; }
            else if (am.type == 3) { double bm = double.min (0.04, (double) brush_cursor_r * 0.6); lo = -bm; hi = 1.0 + bm; }
        }
        double u = ((wx - dx) / disp_w).clamp (lo, hi);
        double v = ((wy - dy) / disp_h).clamp (lo, hi);
        if (!crop_overlay_active && current_index >= 0 && current_index < items.length) {
            var it = items[current_index];
            if (it.params.crop_enabled) {
                u = it.params.crop_x + u * it.params.crop_w;
                v = it.params.crop_y + v * it.params.crop_h;
            }
        }
        double snx = u.clamp (-0.5, 1.5), sny = v.clamp (-0.5, 1.5);
        if (active_mask_module > 0 || wb_pick_active) {
            double rx_s, ry_s;
            screen_norm_to_sensor_norm (snx, sny, out rx_s, out ry_s);
            nx = rx_s.clamp (-0.5, 1.5); ny = ry_s.clamp (-0.5, 1.5);
        } else { nx = snx; ny = sny; }
    }

    private void reload_presets_dropdown (string? select_name) {
        string[] labels = {
            "Preset: Custom / Current",
            "Neutral Camera Base",
            "Canon Portrait Skin",
            "Crisp Wildlife",
            "Soft Print AgX",
            "Warm Golden Hour",
            "B&W High Contrast"
        };
        user_presets = UserPresetManager.load_all ();
        int target_sel = 0;

        foreach (var entry in user_presets) {
            labels += "★ " + entry.name;
            if (select_name != null && entry.name == select_name) {
                target_sel = labels.length - 1;
            }
        }

        updating_ui = true;
        preset_drop.model = new StringList (labels);
        preset_drop.selected = (uint) target_sel;
        if (btn_del_preset != null) btn_del_preset.sensitive = (target_sel >= 7);
        updating_ui = false;
    }

    private void sync_crop_state_from_item (LabItem it) {
        crop_ratio_idx = it.crop_ratio_idx;
        crop_flipped = it.crop_flipped;
        double base_ar = get_crop_base_aspect (crop_ratio_idx);
        crop_aspect = (base_ar > 0.01) ? (crop_flipped ? (1.0 / base_ar) : base_ar) : 0.0;
    }

    private void apply_preset (int idx) {
        if (idx <= 0 || current_index < 0 || current_index >= items.length) return;
        var it = items[current_index];

        if (idx >= 7) {
            int uidx = idx - 7;
            if (uidx >= 0 && uidx < user_presets.length) {
                UserPresetManager.apply_preset (user_presets[uidx], it);
                sync_crop_state_from_item (it);
                it.is_edited = true; it.save_sidecar ();
                rebuild_module_panels ();
                rebuild_screen_buf_for_crop_async ();
            }
            return;
        }

        it.reset_to_defaults (proxy_buf);
        it.extra_layers = {};

        if (idx == 1) {
            /* Neutral Camera Base */
            if (it.is_raw) {
                it.params.agx_contrast = 1.02f;
                it.params.agx_punch = 0.18f;
            }
        } else if (idx == 2) {
            /* Canon Portrait Skin */
            it.params.exp_enabled = true;
            it.params.exp_highlights = -0.15f;
            it.params.exp_shadows = 0.12f;
            if (it.is_raw) {
                it.params.agx_contrast = 0.96f;
                it.params.agx_punch = 0.16f;
            }
            it.params.wb_enabled = true;
            it.params.wb_temp = 5650.0f;
            it.params.wb_tint = 0.06f;
            it.params.cb_enabled = true;
            it.params.cb_vibrance = 0.14f;
            it.params.cb_saturation = -0.05f;
            it.params.cb_highlights_warm = 0.07f;
            it.params.denoise_enabled = true;
        } else if (idx == 3) {
            /* Crisp Wildlife */
            it.params.exp_enabled = true;
            it.params.exp_ev += 0.12f;
            it.params.exp_highlights = -0.25f;
            it.params.exp_shadows = 0.25f;
            if (it.is_raw) {
                it.params.agx_contrast = 1.12f;
                it.params.agx_punch = 0.25f;
            }
            it.params.lc_enabled = true;
            it.params.lc_amount = 0.28f;
            it.params.sharp_enabled = true;
            it.params.sharp_amount = 0.65f;
        } else if (idx == 4) {
            /* Soft Print AgX */
            it.params.exp_enabled = true;
            it.params.exp_highlights = -0.35f;
            it.params.exp_shadows = 0.30f;
            if (it.is_raw) {
                it.params.agx_contrast = 0.92f;
                it.params.agx_white_ev = 4.8f;
                it.params.agx_punch = 0.10f;
            }
        } else if (idx == 5) {
            /* Warm Golden Hour */
            it.params.wb_enabled = true;
            it.params.wb_temp = 6400.0f;
            it.params.wb_tint = 0.06f;
            it.params.exp_enabled = true;
            it.params.exp_highlights = -0.20f;
            if (it.is_raw) {
                it.params.agx_contrast = 1.08f;
                it.params.agx_punch = 0.30f;
            }
            it.params.cb_enabled = true;
            it.params.cb_vibrance = 0.12f;
            it.params.cb_highlights_warm = 0.14f;
        } else if (idx == 6) {
            /* B&W High Contrast */
            if (it.is_raw) {
                it.params.agx_contrast = 1.30f;
                it.params.agx_punch = 0.25f;
            } else {
                it.params.exp_enabled = true;
                it.params.exp_highlights = -0.15f;
                it.params.exp_black = 0.015f;
            }
            it.params.cb_enabled = true;
            it.params.cb_saturation = -1.0f;
            it.params.lc_enabled = true;
            it.params.lc_amount = 0.45f;
        }

        it.is_edited = true; it.save_sidecar ();
        rebuild_module_panels ();
        rebuild_screen_buf_for_crop_async ();
    }

    private void update_filmstrip_highlight () {
        for (int i = 0; i < strip_buttons.length; i++) {
            if (i == current_index) {
                strip_buttons[i].remove_css_class ("flat");
                strip_buttons[i].add_css_class ("filmstrip-active");
            } else {
                strip_buttons[i].remove_css_class ("filmstrip-active");
                strip_buttons[i].add_css_class ("flat");
            }
        }
        if (current_index >= 0 && strip_buttons.length > 1) {
            var hadj = filmstrip_scroll.get_hadjustment ();
            double step = 110.0;
            double target = current_index * step - (hadj.page_size - step) / 2.0;
            hadj.set_value (target.clamp (0.0, double.max (0.0, hadj.upper - hadj.page_size)));
        }
    }

    private void rebuild_filmstrip () {
        string sig = items.length > 0 ? @"$(items.length):$(items[0].file_path)" : "";
        if (strip_folder_sig == sig && strip_buttons.length == items.length) {
            for (int si = 0; si < items.length; si++) {
                if (items[si].thumb_texture != null) {
                    var pic = strip_buttons[si].get_child () as Picture;
                    if (pic != null) pic.paintable = items[si].thumb_texture;
                }
            }
            update_filmstrip_highlight ();
            scroll_filmstrip_to_current ();
            return;
        }
        strip_folder_sig = sig;
        int my_gen = ++strip_generation;
        Widget? ch = filmstrip_box.get_first_child ();
        while (ch != null) {
            var next = ch.get_next_sibling ();
            filmstrip_box.remove (ch);
            ch = next;
        }
        strip_buttons = {};
        Picture[] pics = {};
        LabItem[] snapshot = items;

        for (int i = 0; i < snapshot.length; i++) {
            int idx = i;
            var it = snapshot[idx];
            var btn = new Button ();
            btn.focusable = false;
            btn.add_css_class (idx == current_index ? "filmstrip-active" : "flat");
            btn.width_request = 104;
            btn.height_request = 72;

            var pic = new Picture ();
            pic.width_request = 96;
            pic.height_request = 66;
            pic.can_shrink = true;
            pic.content_fit = ContentFit.CONTAIN;
            if (it.thumb_texture != null) pic.paintable = it.thumb_texture;

            btn.set_child (pic);
            btn.tooltip_text = (it.exif_tooltip != "") ? it.exif_tooltip : it.file_name;
            btn.clicked.connect (() => { load_index (idx); });
            filmstrip_box.append (btn);
            strip_buttons += btn;
            pics += pic;
        }

        busy_bar.visible = true;
        busy_bar.fraction = 0.0;
        int cur = 0;
        Idle.add (() => {
            if (my_gen != strip_generation || cur >= snapshot.length) {
                busy_bar.visible = false;
                return false;
            }
            var it = snapshot[cur];
            if (it.thumb_texture == null) {
                it.thumb_texture = decode_thumb_texture (it);
            }
            if (it.thumb_texture != null && cur < pics.length) {
                pics[cur].paintable = it.thumb_texture;
            }
            cur++;
            busy_bar.fraction = (double) cur / (double) snapshot.length;
            if (cur >= snapshot.length) {
                busy_bar.visible = false;
                scroll_filmstrip_to_current ();
                return false;
            }
            return true;
        });
    }

    private void scroll_filmstrip_to_current () {
        if (current_index < 0 || current_index >= strip_buttons.length) return;
        var btn = strip_buttons[current_index];
        var sw = filmstrip_box.get_parent ();
        while (sw != null && !(sw is ScrolledWindow)) sw = sw.get_parent ();
        var scroll = sw as ScrolledWindow;
        if (scroll == null) return;
        Timeout.add (30, () => {
            var hadj = scroll.get_hadjustment ();
            Graphene.Rect bounds = Graphene.Rect.zero ();
            if (btn.compute_bounds (filmstrip_box, out bounds)) {
                double target = bounds.get_x () + bounds.get_width () * 0.5 - hadj.get_page_size () * 0.5;
                hadj.set_value (target.clamp (hadj.get_lower (), double.max (hadj.get_lower (), hadj.get_upper () - hadj.get_page_size ())));
            }
            return false;
        });
    }

    private Gdk.Texture? decode_thumb_texture (LabItem it) {
        try {
            if (!it.is_raw) {
                var pb = rotate_pixbuf_by_exif (new Gdk.Pixbuf.from_file_at_scale (it.file_path, 128, 88, true), it.file_path);
                return Gdk.Texture.for_pixbuf (pb);
            }
            var meta = new GExiv2.Metadata ();
            meta.open_path (it.file_path);
            var props = meta.get_preview_properties ();
            if (props != null && props.length > 0) {
                var img_data = meta.get_preview_image (props[0]);
                var stream = new MemoryInputStream.from_data (img_data.get_data ());
                var pb = rotate_pixbuf_by_exif (new Gdk.Pixbuf.from_stream_at_scale (stream, 128, 88, true), it.file_path);
                return Gdk.Texture.for_pixbuf (pb);
            }
        } catch (Error e) {}
        return null;
    }
}

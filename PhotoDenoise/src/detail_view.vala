using Gtk;
using Adw;

namespace PhotoDenoise {

    public class DetailView : Gtk.Box {
        private unowned MainWindow main_win;
        public DenoiseItem? current_item { get; private set; }

        private Gtk.DrawingArea canvas;
        private Gtk.Label info_lbl;
        private Gtk.Label profile_status_lbl;
        private Gtk.Button btn_zoom;
        private Gtk.Scale strength_scale;
        private Gtk.ToggleButton btn_split_view;
        private Gtk.ToggleButton btn_before;
        private Gtk.ToggleButton btn_filmstrip;
        private Gtk.ToggleButton btn_panel;
        private RatingWidget rating_widget;
        private Gtk.Revealer filmstrip_revealer;
        private Gtk.ScrolledWindow filmstrip_scroll;
        private Gtk.Box filmstrip_box;
        private Gtk.Button[] strip_buttons = {};
        private string strip_sig = "";
        private Gtk.Box side_panel;
        private Gtk.Spinner spinner;

        private Gdk.Pixbuf? pb_before;
        private Gdk.Pixbuf? pb_after;

        private double zoom_level = 1.0;
        private int zoom_step = 0;
        private double pan_x = 0.0;
        private double pan_y = 0.0;
        private double drag_last_x = 0.0;
        private double drag_last_y = 0.0;
        private double mouse_x = 0.0;
        private double mouse_y = 0.0;

        private double split_ratio = 0.5;
        private bool dragging_split = false;
        private Mutex render_mutex = new Mutex ();
        private uint detail_timer = 0;
        private Gtk.Scale detail_scale;
        private uint64 render_gen = 0;

        public DetailView (MainWindow win) {
            Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
            this.main_win = win;
            setup_ui ();
            setup_controllers ();
        }

        private void setup_ui () {
            var top_bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            top_bar.margin_start = 10; top_bar.margin_end = 10;
            top_bar.margin_top = 6; top_bar.margin_bottom = 6;

            btn_filmstrip = new Gtk.ToggleButton.with_label ("Filmstrip (F)");
            btn_filmstrip.focusable = false;
            btn_filmstrip.active = true;
            btn_filmstrip.toggled.connect (() => { filmstrip_revealer.reveal_child = btn_filmstrip.active; });
            top_bar.append (btn_filmstrip);

            info_lbl = new Gtk.Label ("No image loaded");
            info_lbl.add_css_class ("heading");
            info_lbl.ellipsize = Pango.EllipsizeMode.END;
            info_lbl.hexpand = true; info_lbl.halign = Gtk.Align.START;
            top_bar.append (info_lbl);

            spinner = new Gtk.Spinner ();
            top_bar.append (spinner);

            btn_zoom = new Gtk.Button.with_label ("Fit (Z)");
            btn_zoom.focusable = false;
            btn_zoom.clicked.connect (() => { cycle_zoom_at (canvas.get_width () * 0.5, canvas.get_height () * 0.5); });
            top_bar.append (btn_zoom);

            btn_split_view = new Gtk.ToggleButton.with_label ("Split Line");
            btn_split_view.focusable = false; btn_split_view.active = true;
            btn_split_view.toggled.connect (() => canvas.queue_draw ());
            top_bar.append (btn_split_view);

            btn_before = new Gtk.ToggleButton.with_label ("Before (\\)");
            btn_before.focusable = false;
            btn_before.toggled.connect (() => canvas.queue_draw ());
            top_bar.append (btn_before);

            var btn_fit = new Gtk.Button.with_label ("Fit (X)");
            btn_fit.focusable = false;
            btn_fit.clicked.connect (() => reset_view ());
            top_bar.append (btn_fit);

            btn_panel = new Gtk.ToggleButton.with_label ("Panel (D)");
            btn_panel.focusable = false; btn_panel.active = true;
            btn_panel.toggled.connect (() => { side_panel.visible = btn_panel.active; });
            top_bar.append (btn_panel);

            append (top_bar);
            append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));

            var center_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            center_box.vexpand = true; center_box.hexpand = true;

            var left_vbox = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            left_vbox.hexpand = true; left_vbox.vexpand = true;

            canvas = new Gtk.DrawingArea ();
            canvas.hexpand = true; canvas.vexpand = true; canvas.focusable = true;
            canvas.set_draw_func (draw_canvas);
            left_vbox.append (canvas);

            filmstrip_revealer = new Gtk.Revealer ();
            filmstrip_revealer.transition_type = Gtk.RevealerTransitionType.SLIDE_UP;
            filmstrip_revealer.transition_duration = 140;
            filmstrip_revealer.reveal_child = true;

            filmstrip_scroll = new Gtk.ScrolledWindow ();
            filmstrip_scroll.height_request = 92; filmstrip_scroll.min_content_height = 92;
            filmstrip_scroll.vexpand = false;
            filmstrip_scroll.set_policy (Gtk.PolicyType.AUTOMATIC, Gtk.PolicyType.NEVER);

            var strip_css = new Gtk.CssProvider ();
            strip_css.load_from_string ("button.filmstrip-selected { background-color: rgba(135, 135, 140, 0.32); border: 2px solid rgba(155, 155, 160, 0.85); border-radius: 6px; }");
            Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), strip_css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);

            filmstrip_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            filmstrip_box.margin_top = 6; filmstrip_box.margin_bottom = 6;
            filmstrip_box.margin_start = 8; filmstrip_box.margin_end = 8;
            filmstrip_scroll.set_child (filmstrip_box);

            var strip_wheel = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.VERTICAL | Gtk.EventControllerScrollFlags.HORIZONTAL);
            strip_wheel.scroll.connect ((dx, dy) => {
                var hadj = filmstrip_scroll.get_hadjustment ();
                double d = (dy.abs () > dx.abs ()) ? dy : dx;
                hadj.set_value ((hadj.get_value () + d * 110.0).clamp (0.0, double.max (0.0, hadj.upper - hadj.page_size)));
                return true;
            });
            filmstrip_scroll.add_controller (strip_wheel);

            filmstrip_revealer.set_child (filmstrip_scroll);
            left_vbox.append (filmstrip_revealer);

            center_box.append (left_vbox);
            center_box.append (new Gtk.Separator (Gtk.Orientation.VERTICAL));

            side_panel = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
            side_panel.width_request = 320; side_panel.hexpand = false;
            side_panel.margin_start = 14; side_panel.margin_end = 14;
            side_panel.margin_top = 14; side_panel.margin_bottom = 14;

            var base_lbl = new Gtk.Label ("Base Profile: Neutral Camera Base");
            base_lbl.add_css_class ("caption"); base_lbl.add_css_class ("dim-label");
            base_lbl.halign = Gtk.Align.START;
            side_panel.append (base_lbl);

            profile_status_lbl = new Gtk.Label ("Sensor Profile: —");
            profile_status_lbl.wrap = true; profile_status_lbl.halign = Gtk.Align.START;
            side_panel.append (profile_status_lbl);

            side_panel.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));

            var str_title = new Gtk.Label ("Denoise Strength (%)");
            str_title.add_css_class ("heading"); str_title.halign = Gtk.Align.START;
            side_panel.append (str_title);

            strength_scale = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, 0, 100, 5); strength_scale.set_increments (5, 10);
            strength_scale.get_adjustment ().page_increment = 5;
            strength_scale.set_value (55); strength_scale.draw_value = true;
            strength_scale.value_pos = Gtk.PositionType.RIGHT;
            strength_scale.value_changed.connect (() => {
                if (current_item != null) {
                    double raw_sv = Math.round (strength_scale.get_value () / 5.0) * 5.0; if (Math.fabs (strength_scale.get_value () - raw_sv) > 0.01) { strength_scale.set_value (raw_sv); return; } current_item.denoise_strength = raw_sv / 100.0;
                    canvas.queue_draw ();
                }
            });
            var dbl_str = new Gtk.GestureClick ();
            dbl_str.set_button (1);
            dbl_str.pressed.connect ((n_press, x, y) => { if (n_press == 2) strength_scale.set_value (55); });
            strength_scale.add_controller (dbl_str);
            side_panel.append (strength_scale);

            var btn_reset_str = new Gtk.Button.with_label ("Reset Strength (55%)");
            btn_reset_str.add_css_class ("flat");
            btn_reset_str.clicked.connect (() => strength_scale.set_value (55));
            side_panel.append (btn_reset_str);

            var det_title = new Gtk.Label ("Detail & Edge Preservation (%)");
            det_title.add_css_class ("heading"); det_title.halign = Gtk.Align.START;
            side_panel.append (det_title);

            detail_scale = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, 0, 100, 5); detail_scale.set_increments (5, 10);
            detail_scale.get_adjustment ().page_increment = 5;
            detail_scale.set_value (65); detail_scale.draw_value = true;
            detail_scale.value_pos = Gtk.PositionType.RIGHT;
            detail_scale.value_changed.connect (() => {
                double raw_dv = Math.round (detail_scale.get_value () / 5.0) * 5.0; if (Math.fabs (detail_scale.get_value () - raw_dv) > 0.01) { detail_scale.set_value (raw_dv); return; } double dv = raw_dv / 100.0;
                if (current_item != null) current_item.detail_preservation = dv;
                PDEngine.set_detail_preservation (dv);
                if (detail_timer != 0) { Source.remove (detail_timer); detail_timer = 0; }
                detail_timer = Timeout.add (180, () => {
                    detail_timer = 0;
                    if (current_item != null) trigger_render ();
                    return false;
                });
            });
            var dbl_det = new Gtk.GestureClick ();
            dbl_det.set_button (1);
            dbl_det.pressed.connect ((n_press, x, y) => { if (n_press == 2) detail_scale.set_value (65); });
            detail_scale.add_controller (dbl_det);
            side_panel.append (detail_scale);

            var btn_reset_det = new Gtk.Button.with_label ("Reset Details (65%)");
            btn_reset_det.add_css_class ("flat");
            btn_reset_det.clicked.connect (() => detail_scale.set_value (65));
            side_panel.append (btn_reset_det);


            side_panel.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));

            var rate_lbl = new Gtk.Label ("Rating (Keys 0–5, R)");
            rate_lbl.add_css_class ("heading"); rate_lbl.halign = Gtk.Align.START;
            side_panel.append (rate_lbl);

            rating_widget = new RatingWidget (0);
            rating_widget.rating_changed.connect ((nr) => {
                if (current_item != null) {
                    current_item.save_rating_to_metadata (nr);
                    main_win.lighttable_view.rebuild_grid ();
                }
            });
            side_panel.append (rating_widget);



            var hint_lbl = new Gtk.Label (
                "Inspector Controls:\n• Wheel / + / -: Zoom at cursor\n• Z / Mid-Click: Fit → 100% → 200% → 400%\n• X / Right-DblClick: Reset Fit\n• Drag Split Line: Compare Before/After\n• Drag Image / Arrows: Pan\n• Space / PgDn: Next  |  BkSp / PgUp: Prev\n• \\ or B: Toggle Before  |  0–5, R: Rate"
            );
            hint_lbl.add_css_class ("caption"); hint_lbl.add_css_class ("dim-label");
            hint_lbl.halign = Gtk.Align.START; hint_lbl.valign = Gtk.Align.END;
            hint_lbl.vexpand = true;
            side_panel.append (hint_lbl);

            center_box.append (side_panel);
            append (center_box);
        }

        private void clamp_pan () {
            if (pb_after == null) return;
            double iw = (double) pb_after.width, ih = (double) pb_after.height;
            double cw = canvas.get_width (), ch = canvas.get_height ();
            if (iw <= 0 || ih <= 0 || cw <= 0 || ch <= 0) return;

            double fit = double.min (cw / iw, ch / ih);
            double scale = fit * zoom_level;
            double sw = iw * scale, sh = ih * scale;
            double edge_margin = 40.0;

            pan_x = (sw <= cw) ? 0.0 : pan_x.clamp (-((sw - cw) * 0.5 + edge_margin), (sw - cw) * 0.5 + edge_margin);
            pan_y = (sh <= ch) ? 0.0 : pan_y.clamp (-((sh - ch) * 0.5 + edge_margin), (sh - ch) * 0.5 + edge_margin);
        }

        private void step_zoom_at (double focus_x, double focus_y, bool zoom_in) {
            if (pb_after == null) return;
            double iw = (double) pb_after.width, ih = (double) pb_after.height;
            double cw = canvas.get_width (), ch = canvas.get_height ();
            if (iw <= 0 || ih <= 0 || cw <= 0 || ch <= 0) return;

            double fit = double.min (cw / iw, ch / ih);
            double cur_pct = fit * zoom_level * 100.0;
            double fit_pct = fit * 100.0;

            double[] stops = { 25.0, 33.0, 50.0, 67.0, 100.0, 150.0, 200.0, 300.0, 400.0 };
            double target_pct = cur_pct;

            if (zoom_in) {
                target_pct = 400.0;
                foreach (double s in stops) {
                    if (s > cur_pct + 2.0 && s > fit_pct + 2.0) { target_pct = s; break; }
                }
            } else {
                target_pct = fit_pct;
                for (int i = stops.length - 1; i >= 0; i--) {
                    if (stops[i] < cur_pct - 2.0 && stops[i] > fit_pct + 2.0) { target_pct = stops[i]; break; }
                }
            }

            if (target_pct <= fit_pct + 1.5) { reset_view (); return; }

            double old_z = zoom_level;
            zoom_level = (target_pct / 100.0) / fit;
            zoom_step = (Math.fabs (target_pct - 100.0) < 1.0) ? 1 : 0;

            pan_x -= (focus_x - cw * 0.5 - pan_x) * (zoom_level / old_z - 1.0);
            pan_y -= (focus_y - ch * 0.5 - pan_y) * (zoom_level / old_z - 1.0);

            clamp_pan ();
            btn_zoom.label = @"$((int) Math.round (target_pct))% (Z)";
            canvas.queue_draw ();
        }

        private void cycle_zoom_at (double px, double py) {
            if (pb_after == null) return;
            double iw = (double) pb_after.width, ih = (double) pb_after.height;
            double cw = canvas.get_width (), ch = canvas.get_height ();
            if (iw <= 0 || ih <= 0 || cw <= 0 || ch <= 0) return;

            double fit = double.min (cw / iw, ch / ih);
            if (zoom_level <= 1.02) zoom_step = 0;

            zoom_step = (zoom_step + 1) % 4;
            if (zoom_step == 0) { reset_view (); return; }

            double mult = (zoom_step == 1) ? 1.0 : ((zoom_step == 2) ? 2.0 : 4.0);
            double zoom_100 = double.max (1.2, 1.0 / fit);
            double new_zoom = zoom_100 * mult;

            double old_sc = fit * zoom_level, new_sc = fit * new_zoom;
            double img_x = (px - ((cw - iw * old_sc) * 0.5 + pan_x)) / old_sc;
            double img_y = (py - ((ch - ih * old_sc) * 0.5 + pan_y)) / old_sc;

            zoom_level = new_zoom;
            pan_x = px - img_x * new_sc - (cw - iw * new_sc) * 0.5;
            pan_y = py - img_y * new_sc - (ch - ih * new_sc) * 0.5;
            clamp_pan ();
            btn_zoom.label = (zoom_step == 1) ? "100% (Z)" : ((zoom_step == 2) ? "200% (Z)" : "400% (Z)");
            canvas.queue_draw ();
        }

        private void reset_view () {
            zoom_level = 1.0; zoom_step = 0; pan_x = 0.0; pan_y = 0.0;
            btn_zoom.label = "Fit (Z)";
            canvas.queue_draw ();
        }

        private double get_split_screen_x () {
            double cw = canvas.get_width ();
            return (cw > 20) ? (cw * split_ratio) : 200.0;
        }

        private void setup_controllers () {
            var motion = new Gtk.EventControllerMotion ();
            motion.motion.connect ((x, y) => {
                mouse_x = x; mouse_y = y;
                if (!btn_before.active && btn_split_view.active && pb_after != null) {
                    double lx = get_split_screen_x ();
                    if ((x - lx).abs () <= 12.0 || dragging_split) canvas.set_cursor_from_name ("ew-resize");
                    else if (zoom_level > 1.01) canvas.set_cursor_from_name ("grab");
                    else canvas.set_cursor_from_name ("default");
                }
            });
            canvas.add_controller (motion);

            var scroll_ctrl = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.VERTICAL);
            scroll_ctrl.scroll.connect ((dx, dy) => { step_zoom_at (mouse_x, mouse_y, dy < 0); return true; });
            canvas.add_controller (scroll_ctrl);

            var mid_click = new Gtk.GestureClick ();
            mid_click.set_button (2);
            mid_click.pressed.connect ((n_press, x, y) => { canvas.grab_focus (); cycle_zoom_at (x, y); });
            canvas.add_controller (mid_click);

            var left_click = new Gtk.GestureClick ();
            left_click.set_button (1);
            left_click.pressed.connect ((n_press, x, y) => {
                if (n_press == 2) {
                    main_win.main_stack.set_visible_child_name ("lighttable");
                }
            });
            canvas.add_controller (left_click);

            var right_click = new Gtk.GestureClick ();
            right_click.set_button (3);
            right_click.pressed.connect ((n_press, x, y) => { canvas.grab_focus (); if (n_press == 2) reset_view (); });
            canvas.add_controller (right_click);

            var drag = new Gtk.GestureDrag ();
            drag.set_button (1);
            drag.drag_begin.connect ((x, y) => {
                canvas.grab_focus ();
                dragging_split = false;
                if (!btn_before.active && btn_split_view.active && pb_after != null) {
                    if ((x - get_split_screen_x ()).abs () <= 14.0) { dragging_split = true; return; }
                }
                drag_last_x = pan_x; drag_last_y = pan_y;
            });
            drag.drag_update.connect ((ox, oy) => {
                if (dragging_split) {
                    double cw = canvas.get_width ();
                    if (cw > 20) {
                        split_ratio = (mouse_x / cw).clamp (0.04, 0.96);
                        canvas.queue_draw ();
                    }
                    return;
                }
                if (zoom_level > 1.01) {
                    pan_x = drag_last_x + ox; pan_y = drag_last_y + oy;
                    clamp_pan (); canvas.queue_draw ();
                }
            });
            drag.drag_end.connect ((ox, oy) => { dragging_split = false; });
            canvas.add_controller (drag);
        }

        private void draw_canvas (Gtk.DrawingArea area, Cairo.Context cr, int width, int height) {
            cr.set_source_rgb (0.11, 0.11, 0.12);
            cr.paint ();
            if (pb_after == null || pb_before == null) return;

            double iw = (double) pb_after.width, ih = (double) pb_after.height;
            double scale = double.min ((double) width / iw, (double) height / ih) * zoom_level;
            double draw_w = iw * scale, draw_h = ih * scale;
            double x0 = (width - draw_w) * 0.5 + pan_x, y0 = (height - draw_h) * 0.5 + pan_y;

            cr.save ();
            cr.rectangle (0, 0, width, height);
            cr.clip ();
            cr.translate (x0, y0);
            cr.scale (scale, scale);

            double alpha = (current_item != null) ? current_item.denoise_strength.clamp (0.0, 1.0) : 1.0;
            var filt = (scale >= 0.999) ? Cairo.Filter.NEAREST : Cairo.Filter.GOOD;

            if (btn_before.active || !btn_split_view.active) {
                Gdk.cairo_set_source_pixbuf (cr, pb_before, 0, 0);
                cr.get_source ().set_filter (filt);
                cr.paint ();
                if (!btn_before.active && alpha > 0.001) {
                    Gdk.cairo_set_source_pixbuf (cr, pb_after, 0, 0);
                    cr.get_source ().set_filter (filt);
                    cr.paint_with_alpha (alpha);
                }
            } else {
                double lx_img = ((double) width * split_ratio - x0) / scale;
                cr.save (); cr.rectangle (0, 0, lx_img, ih); cr.clip ();
                Gdk.cairo_set_source_pixbuf (cr, pb_before, 0, 0);
                cr.get_source ().set_filter (filt);
                cr.paint (); cr.restore ();

                cr.save (); cr.rectangle (lx_img, 0, iw - lx_img, ih); cr.clip ();
                Gdk.cairo_set_source_pixbuf (cr, pb_before, 0, 0);
                cr.get_source ().set_filter (filt);
                cr.paint ();
                if (alpha > 0.001) {
                    Gdk.cairo_set_source_pixbuf (cr, pb_after, 0, 0);
                    cr.get_source ().set_filter (filt);
                    cr.paint_with_alpha (alpha);
                }
                cr.restore ();
            }
            cr.restore ();


            if (!btn_before.active && btn_split_view.active) {
                double lx = (width * split_ratio).clamp (16.0, width - 16.0);
                cr.set_source_rgba (1.0, 1.0, 1.0, 0.85); cr.set_line_width (1.8);
                cr.move_to (lx, 0); cr.line_to (lx, height); cr.stroke ();
                cr.set_source_rgba (0.15, 0.15, 0.17, 0.9);
                cr.arc (lx, height * 0.5, 13, 0, 2 * Math.PI); cr.fill_preserve ();
                cr.set_source_rgb (1, 1, 1); cr.set_line_width (1.5); cr.stroke ();
            }
        }

        public void clear () {
            if (detail_timer != 0) { Source.remove (detail_timer); detail_timer = 0; }
            current_item = null;
            pb_before = null;
            pb_after = null;
            info_lbl.label = "No image loaded";
            canvas.queue_draw ();
        }

        public void load_item (DenoiseItem item) {
            this.current_item = item;
            info_lbl.label = @"$(item.filename)  •  $(item.camera_model)  •  ISO $(item.iso)";
            strength_scale.set_value (item.denoise_strength * 100.0);
            if (detail_scale != null) detail_scale.set_value (item.detail_preservation * 100.0);
            PDEngine.set_detail_preservation (item.detail_preservation);
            rating_widget.rating = item.rating;
            main_win.update_export_counter ();
            profile_status_lbl.label = item.has_onnx_profile
                ? @"Sensor Profile: AI ONNX Network ($(item.camera_model))"
                : (item.has_calibration_profile ? @"Sensor Profile: Math Profile ($(item.camera_model))" : "Sensor Profile: Default Model");
            rebuild_filmstrip ();
            trigger_render ();
            canvas.grab_focus ();
        }

        private void update_filmstrip_highlight () {
            uint n = main_win.items_store.get_n_items ();
            int cur_idx = -1;
            for (int i = 0; i < strip_buttons.length && i < (int) n; i++) {
                var it = (DenoiseItem) main_win.items_store.get_item ((uint) i);
                if (current_item != null && it.path == current_item.path) {
                    strip_buttons[i].remove_css_class ("flat");
                    strip_buttons[i].add_css_class ("filmstrip-selected");
                    cur_idx = i;
                } else {
                    strip_buttons[i].remove_css_class ("filmstrip-selected");
                    strip_buttons[i].add_css_class ("flat");
                }
            }
            if (cur_idx >= 0 && cur_idx < strip_buttons.length) {
                var target_btn = strip_buttons[cur_idx];
                Timeout.add (20, () => {
                    Graphene.Rect bounds;
                    if (target_btn.compute_bounds (filmstrip_box, out bounds)) {
                        var hadj = filmstrip_scroll.get_hadjustment ();
                        double center_x = bounds.origin.x + bounds.size.width * 0.5;
                        double target = center_x - hadj.page_size * 0.5;
                        hadj.set_value (target.clamp (0.0, double.max (0.0, hadj.upper - hadj.page_size)));
                    }
                    return false;
                });
            }
        }

        public void rebuild_filmstrip () {
            uint n = main_win.items_store.get_n_items ();
            string first_p = (n > 0) ? ((DenoiseItem) main_win.items_store.get_item (0)).path : "";
            string sig = @"$(n):$(first_p)";
            if (strip_sig == sig && strip_buttons.length == (int) n) {
                update_filmstrip_highlight ();
                return;
            }
            strip_sig = sig;
            Gtk.Widget? c = filmstrip_box.get_first_child ();
            while (c != null) { var next = c.get_next_sibling (); filmstrip_box.remove (c); c = next; }
            strip_buttons = {};

            for (uint i = 0; i < n; i++) {
                var it = (DenoiseItem) main_win.items_store.get_item (i);
                var btn = new Gtk.Button ();
                btn.focusable = false;
                btn.add_css_class ("flat");
                btn.width_request = 102;
                btn.height_request = 72;
                var pic = new Gtk.Picture ();
                pic.set_size_request (94, 64);
                pic.content_fit = Gtk.ContentFit.CONTAIN;
                if (it.cached_thumbnail != null) pic.paintable = it.cached_thumbnail;
                btn.set_child (pic);
                btn.tooltip_text = it.filename;
                btn.clicked.connect (() => load_item (it));
                filmstrip_box.append (btn);
                strip_buttons += btn;
            }
            update_filmstrip_highlight ();
        }

        private void trigger_render () {
            if (current_item == null) return;
            var item = current_item;
            string prof_path = Path.build_filename (main_win.profiles_dir, DenoiseItem.sanitize_camera_name (item.camera_model) + ".pdcal");
            if (!FileUtils.test (prof_path, FileTest.EXISTS)) prof_path = "";
            double str = 1.0;
            uint64 my_gen = ++render_gen;
            spinner.start ();

            new Thread<void*> ("darkroom-render", () => {
                render_mutex.lock ();
                if (my_gen != render_gen) {
                    render_mutex.unlock ();
                    return null;
                }
                uint8* b_ptr = null, a_ptr = null;
                int w = 0, h = 0;
                int res = PDEngine.render_preview_pair (item.path, prof_path, str, 3600, out b_ptr, out a_ptr, out w, out h);
                render_mutex.unlock ();

                if (res == 0 && b_ptr != null && a_ptr != null && w > 0 && h > 0) {
                    uint8* bp = b_ptr;
                    uint8* ap = a_ptr;
                    int img_w = w;
                    int img_h = h;
                    Idle.add (() => {
                        if (my_gen == render_gen) spinner.stop ();
                        if (current_item != null && current_item.path == item.path) {
                            size_t sz = (size_t) img_w * (size_t) img_h * 3;
                            uint8[] b_arr = new uint8[sz];
                            uint8[] a_arr = new uint8[sz];
                            GLib.Memory.copy (b_arr, bp, sz);
                            GLib.Memory.copy (a_arr, ap, sz);
                            pb_before = new Gdk.Pixbuf.from_bytes (new Bytes.take ((owned) b_arr), Gdk.Colorspace.RGB, false, 8, img_w, img_h, img_w * 3);
                            pb_after = new Gdk.Pixbuf.from_bytes (new Bytes.take ((owned) a_arr), Gdk.Colorspace.RGB, false, 8, img_w, img_h, img_w * 3);
                            clamp_pan ();
                            canvas.queue_draw ();
                        }
                        PDEngine.free_buffer (bp);
                        PDEngine.free_buffer (ap);
                        return false;
                    });
                } else {
                    Idle.add (() => { if (my_gen == render_gen) spinner.stop (); return false; });
                }
                return null;
            });
        }

        public bool handle_key (uint keyval, Gdk.ModifierType state) {
            if (current_item != null) {
                int rnum = -1;
                if (keyval == Gdk.Key.@0 || keyval == Gdk.Key.KP_0) rnum = 0;
                else if (keyval == Gdk.Key.@1 || keyval == Gdk.Key.KP_1) rnum = 1;
                else if (keyval == Gdk.Key.@2 || keyval == Gdk.Key.KP_2) rnum = 2;
                else if (keyval == Gdk.Key.@3 || keyval == Gdk.Key.KP_3) rnum = 3;
                else if (keyval == Gdk.Key.@4 || keyval == Gdk.Key.KP_4) rnum = 4;
                else if (keyval == Gdk.Key.@5 || keyval == Gdk.Key.KP_5) rnum = 5;
                if (rnum != -1) {
                    int next_r = (rnum == 0) ? (current_item.rating == 0 ? 1 : 0) : rnum;
                    current_item.save_rating_to_metadata (next_r);
                    rating_widget.rating = current_item.rating;
                    main_win.lighttable_view.rebuild_grid ();
                    return true;
                }
                if (keyval == Gdk.Key.r || keyval == Gdk.Key.R) {
                    int next_r = (current_item.rating == -1) ? 0 : -1;
                    current_item.save_rating_to_metadata (next_r);
                    rating_widget.rating = current_item.rating;
                    main_win.lighttable_view.rebuild_grid ();
                    return true;
                }
            }
            if (keyval == Gdk.Key.Escape) { main_win.main_stack.set_visible_child_name ("lighttable"); return true; }
            if (keyval == Gdk.Key.z || keyval == Gdk.Key.Z) { cycle_zoom_at (canvas.get_width () * 0.5, canvas.get_height () * 0.5); return true; }
            if (keyval == Gdk.Key.plus || keyval == Gdk.Key.equal || keyval == Gdk.Key.KP_Add) { step_zoom_at (canvas.get_width () * 0.5, canvas.get_height () * 0.5, true); return true; }
            if (keyval == Gdk.Key.minus || keyval == Gdk.Key.underscore || keyval == Gdk.Key.KP_Subtract) { step_zoom_at (canvas.get_width () * 0.5, canvas.get_height () * 0.5, false); return true; }
            if (keyval == Gdk.Key.x || keyval == Gdk.Key.X) { reset_view (); return true; }
            if (keyval == Gdk.Key.d || keyval == Gdk.Key.D) { btn_panel.active = !btn_panel.active; return true; }
            if (keyval == Gdk.Key.f || keyval == Gdk.Key.F) { btn_filmstrip.active = !btn_filmstrip.active; return true; }
            if (keyval == Gdk.Key.backslash || keyval == Gdk.Key.b || keyval == Gdk.Key.B) { btn_before.active = !btn_before.active; return true; }
            if (keyval == Gdk.Key.space || keyval == Gdk.Key.Page_Down) { navigate_relative (1); return true; }
            if (keyval == Gdk.Key.BackSpace || keyval == Gdk.Key.Page_Up) { navigate_relative (-1); return true; }

            if (zoom_level > 1.001) {
                if (keyval == Gdk.Key.Left)  { pan_x += 48.0; clamp_pan (); canvas.queue_draw (); return true; }
                if (keyval == Gdk.Key.Right) { pan_x -= 48.0; clamp_pan (); canvas.queue_draw (); return true; }
                if (keyval == Gdk.Key.Up)    { pan_y += 48.0; clamp_pan (); canvas.queue_draw (); return true; }
                if (keyval == Gdk.Key.Down)  { pan_y -= 48.0; clamp_pan (); canvas.queue_draw (); return true; }
            } else {
                if (keyval == Gdk.Key.Left)  { navigate_relative (-1); return true; }
                if (keyval == Gdk.Key.Right) { navigate_relative (1); return true; }
            }
            return false;
        }

        private void navigate_relative (int delta) {
            if (current_item == null) return;
            uint n = main_win.items_store.get_n_items ();
            for (uint i = 0; i < n; i++) {
                var it = (DenoiseItem) main_win.items_store.get_item (i);
                if (it.path == current_item.path) {
                    int target = (int)i + delta;
                    if (target >= 0 && target < (int)n) load_item ((DenoiseItem) main_win.items_store.get_item ((uint)target));
                    break;
                }
            }
        }
    }
}

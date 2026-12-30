using Gtk;
using Adw;

public class DetailViewPage : Box {
    private DrawingArea drawing_area;
    private CheckButton chk_mark;
    private ToggleButton btn_zoom_mode;
    private ToggleButton btn_exposure_mode;
    private Label lbl_hud;

    private PhotoItem[] items = {};
    private int current_index = -1;
    private Gdk.Pixbuf? cached_pixbuf = null;
    private Cairo.ImageSurface? exposure_surface = null;

    private double zoom_level = 1.0;
    private double pan_x = 0.0;
    private double pan_y = 0.0;
    private double drag_last_x = 0.0;
    private double drag_last_y = 0.0;
    private double mouse_x = 0.0;
    private double mouse_y = 0.0;
    private bool syncing_ui = false;

    public signal void back_requested (int final_index);
    public signal void mark_changed ();

    public DetailViewPage () {
        Object (orientation: Orientation.VERTICAL, spacing: 0);

        // --- HORNÍ NÁSTROJOVÁ LIŠTA DETAILU ---
        var toolbar = new Box (Orientation.HORIZONTAL, 10);
        toolbar.margin_top = 8;
        toolbar.margin_bottom = 8;
        toolbar.margin_start = 12;
        toolbar.margin_end = 12;

        var btn_back = new Button.from_icon_name ("go-previous-symbolic");
        btn_back.label = "Back to Grid (Esc)";
        btn_back.focusable = false;
        btn_back.clicked.connect (() => back_requested (current_index));

        chk_mark = new CheckButton.with_label ("Marked for Print (M / 0)");
        chk_mark.focusable = false;
        chk_mark.toggled.connect (() => {
            if (syncing_ui) return;
            if (current_index >= 0 && current_index < items.length) {
                items[current_index].checkbox.active = chk_mark.active;
                mark_changed ();
            }
        });

        btn_zoom_mode = new ToggleButton.with_label ("Wheel Loupe (Z)");
        btn_zoom_mode.focusable = false;
        btn_zoom_mode.toggled.connect (() => {
            drawing_area.queue_draw ();
        });

        btn_exposure_mode = new ToggleButton.with_label ("Clipping Alerts (O)");
        btn_exposure_mode.focusable = false;
        btn_exposure_mode.toggled.connect (() => {
            if (btn_exposure_mode.active && exposure_surface == null) {
                build_exposure_surface ();
            }
            drawing_area.queue_draw ();
        });

        var btn_reset = new Button.with_label ("Reset View (X)");
        btn_reset.focusable = false;
        btn_reset.clicked.connect (() => reset_view ());

        lbl_hud = new Label ("");
        lbl_hud.use_markup = true;
        lbl_hud.halign = Align.END;
        lbl_hud.hexpand = true;

        toolbar.append (btn_back);
        toolbar.append (new Separator (Orientation.VERTICAL));
        toolbar.append (chk_mark);
        toolbar.append (btn_zoom_mode);
        toolbar.append (btn_exposure_mode);
        toolbar.append (btn_reset);
        toolbar.append (lbl_hud);

        this.append (toolbar);
        this.append (new Separator (Orientation.HORIZONTAL));

        // --- VYKRESLOVACÍ PLÁTNO 1:1 ---
        drawing_area = new DrawingArea ();
        drawing_area.hexpand = true;
        drawing_area.vexpand = true;
        drawing_area.focusable = true;
        drawing_area.set_draw_func (on_draw);
        this.append (drawing_area);

        setup_controllers ();
    }

    public void show_photos (GenericArray<PhotoItem> all_items, int start_index) {
        PhotoItem[] arr = new PhotoItem[all_items.length];
        for (int i = 0; i < all_items.length; i++) {
            arr[i] = all_items[i];
        }
        this.items = arr;
        // Při novém otevření z mřížky začneme z čistého pohledu 1:1
        zoom_level = 1.0;
        pan_x = 0.0;
        pan_y = 0.0;
        drag_last_x = 0.0;
        drag_last_y = 0.0;
        load_index (start_index);
        drawing_area.grab_focus ();
    }

    private void load_index (int idx) {
        if (idx < 0 || idx >= items.length) return;
        current_index = idx;
        exposure_surface = null;

        // Záměrně zachováváme zoom_level, pan_x i pan_y pro přímé srovnávání výřezů mezi snímky!

        var item = items[current_index];
        try {
            var raw = new Gdk.Pixbuf.from_file (item.file_path);
            cached_pixbuf = raw.apply_embedded_orientation () ?? raw;
        } catch (Error e) {
            cached_pixbuf = null;
        }

        if (btn_exposure_mode.active) {
            build_exposure_surface ();
        }

        syncing_ui = true;
        chk_mark.active = item.checkbox.active;
        syncing_ui = false;

        lbl_hud.set_markup (@"<b>$(current_index + 1) / $(items.length)</b> · $(Markup.escape_text (item.file_name))");
        drawing_area.queue_draw ();
    }

    private void reset_view () {
        zoom_level = 1.0;
        pan_x = 0.0;
        pan_y = 0.0;
        drag_last_x = 0.0;
        drag_last_y = 0.0;
        btn_exposure_mode.active = false;
        drawing_area.queue_draw ();
    }

    private void build_exposure_surface () {
        if (cached_pixbuf == null) return;
        int w = cached_pixbuf.width;
        int h = cached_pixbuf.height;
        int n_channels = cached_pixbuf.n_channels;
        int rowstride = cached_pixbuf.rowstride;
        unowned uint8[] pixels = cached_pixbuf.get_pixels_with_length ();

        var surface = new Cairo.ImageSurface (Cairo.Format.RGB24, w, h);
        int dst_stride = surface.get_stride ();
        unowned uint8[] dst_data = surface.get_data ();

        for (int y = 0; y < h; y++) {
            int src_row = y * rowstride;
            int dst_row = y * dst_stride;
            for (int x = 0; x < w; x++) {
                int s = src_row + x * n_channels;
                int d = dst_row + x * 4;
                uint8 r = pixels[s];
                uint8 g = pixels[s + 1];
                uint8 b = pixels[s + 2];

                if (r >= 250 && g >= 250 && b >= 250) {
                    dst_data[d] = 0;
                    dst_data[d + 1] = 0;
                    dst_data[d + 2] = 255;
                } else if (r <= 5 && g <= 5 && b <= 5) {
                    dst_data[d] = 255;
                    dst_data[d + 1] = 0;
                    dst_data[d + 2] = 0;
                } else {
                    dst_data[d] = b;
                    dst_data[d + 1] = g;
                    dst_data[d + 2] = r;
                }
            }
        }
        surface.mark_dirty ();
        exposure_surface = surface;
    }

    private void on_draw (DrawingArea area, Cairo.Context cr, int width, int height) {
        double area_w = (double) width;
        double area_h = (double) height;
        if (area_w < 10.0 || area_h < 10.0) return;

        cr.set_source_rgb (0.14, 0.15, 0.16);
        cr.paint ();

        if (cached_pixbuf == null) return;

        double img_w = (double) cached_pixbuf.width;
        double img_h = (double) cached_pixbuf.height;

        double base_scale = double.min (area_w / img_w, area_h / img_h);
        double w = img_w * base_scale;
        double h = img_h * base_scale;

        double max_pan_x = double.max (0.0, (w * zoom_level - area_w) / 2.0) + 40.0;
        double max_pan_y = double.max (0.0, (h * zoom_level - area_h) / 2.0) + 40.0;
        pan_x = pan_x.clamp (-max_pan_x, max_pan_x);
        pan_y = pan_y.clamp (-max_pan_y, max_pan_y);

        cr.save ();
        cr.translate (area_w / 2.0 + pan_x, area_h / 2.0 + pan_y);
        cr.scale (zoom_level * base_scale, zoom_level * base_scale);

        double target_x = -img_w / 2.0;
        double target_y = -img_h / 2.0;

        if (btn_exposure_mode.active && exposure_surface != null) {
            cr.set_source_surface (exposure_surface, target_x, target_y);
        } else {
            Gdk.cairo_set_source_pixbuf (cr, cached_pixbuf, target_x, target_y);
        }

        cr.get_source ().set_filter (zoom_level > 2.0 ? Cairo.Filter.NEAREST : Cairo.Filter.BILINEAR);
        cr.paint ();
        cr.restore ();
    }

    private void setup_controllers () {
        var motion = new EventControllerMotion ();
        motion.motion.connect ((x, y) => {
            mouse_x = x;
            mouse_y = y;
        });
        drawing_area.add_controller (motion);

        var scroll = new EventControllerScroll (EventControllerScrollFlags.VERTICAL);
        scroll.scroll.connect ((dx, dy) => {
            if (!btn_zoom_mode.active) {
                if (dy > 0 && current_index + 1 < items.length) {
                    load_index (current_index + 1);
                } else if (dy < 0 && current_index > 0) {
                    load_index (current_index - 1);
                }
            } else {
                double old_zoom = zoom_level;
                double factor = (dy < 0) ? 1.2 : (1.0 / 1.2);
                zoom_level = (zoom_level * factor).clamp (1.0, 10.0);

                if (zoom_level == 1.0) {
                    pan_x = 0.0;
                    pan_y = 0.0;
                    drag_last_x = 0.0;
                    drag_last_y = 0.0;
                } else {
                    double cx = drawing_area.get_width () / 2.0;
                    double cy = drawing_area.get_height () / 2.0;
                    double vx = mouse_x - cx - pan_x;
                    double vy = mouse_y - cy - pan_y;
                    pan_x -= vx * (zoom_level / old_zoom - 1.0);
                    pan_y -= vy * (zoom_level / old_zoom - 1.0);
                    drag_last_x = pan_x;
                    drag_last_y = pan_y;
                }
                drawing_area.queue_draw ();
            }
            return true;
        });
        drawing_area.add_controller (scroll);

        var drag = new GestureDrag ();
        drag.drag_begin.connect ((x, y) => {
            drag_last_x = pan_x;
            drag_last_y = pan_y;
        });
                drag.drag_update.connect ((ox, oy) => {
            if (zoom_level > 1.0) {
                pan_x = drag_last_x + ox;
                pan_y = drag_last_y + oy;
                drawing_area.queue_draw ();
            }
        });
        drawing_area.add_controller (drag);

        var click = new GestureClick ();
        click.button = 0;
        click.set_propagation_phase (PropagationPhase.CAPTURE);
        click.released.connect ((n_press, x, y) => {
            uint btn = click.get_current_button ();
            if (btn == 1 && n_press == 2) {
                click.set_state (EventSequenceState.CLAIMED);
                back_requested (current_index);
            } else if (btn == 2) {
                btn_zoom_mode.active = !btn_zoom_mode.active;
            } else if (btn == 3) {
                if (n_press == 1) {
                    btn_exposure_mode.active = !btn_exposure_mode.active;
                } else if (n_press == 2) {
                    reset_view ();
                }
            }
        });
        drawing_area.add_controller (click);

        var keys = new EventControllerKey ();
        keys.set_propagation_phase (PropagationPhase.CAPTURE);
        keys.key_pressed.connect ((keyval, keycode, state) => {
            if (keyval == Gdk.Key.Escape) {
                back_requested (current_index);
                return true;
            } else if (keyval == Gdk.Key.space || keyval == Gdk.Key.Page_Down) {
                if (current_index + 1 < items.length) {
                    load_index (current_index + 1);
                }
                return true;
            } else if (keyval == Gdk.Key.BackSpace || keyval == Gdk.Key.Page_Up) {
                if (current_index > 0) {
                    load_index (current_index - 1);
                }
                return true;
            } else if (keyval == Gdk.Key.m || keyval == Gdk.Key.M || keyval == Gdk.Key.@0 || keyval == Gdk.Key.KP_0) {
                chk_mark.active = !chk_mark.active;
                return true;
            } else if (keyval == Gdk.Key.z || keyval == Gdk.Key.Z) {
                btn_zoom_mode.active = !btn_zoom_mode.active;
                return true;
            } else if (keyval == Gdk.Key.o || keyval == Gdk.Key.O) {
                btn_exposure_mode.active = !btn_exposure_mode.active;
                return true;
            } else if (keyval == Gdk.Key.x || keyval == Gdk.Key.X) {
                reset_view ();
                return true;
            } else if (keyval == Gdk.Key.plus || keyval == Gdk.Key.equal || keyval == Gdk.Key.KP_Add) {
                zoom_level = (zoom_level * 1.25).clamp (1.0, 10.0);
                drawing_area.queue_draw ();
                return true;
            } else if (keyval == Gdk.Key.minus || keyval == Gdk.Key.KP_Subtract) {
                zoom_level = (zoom_level / 1.25).clamp (1.0, 10.0);
                if (zoom_level == 1.0) {
                    reset_view ();
                } else {
                    drawing_area.queue_draw ();
                }
                return true;
            } else if (zoom_level <= 1.0 && (keyval == Gdk.Key.Left || keyval == Gdk.Key.Right)) {
                if (keyval == Gdk.Key.Right && current_index + 1 < items.length) load_index (current_index + 1);
                else if (keyval == Gdk.Key.Left && current_index > 0) load_index (current_index - 1);
                return true;
            } else if (keyval == Gdk.Key.Left || keyval == Gdk.Key.Right || keyval == Gdk.Key.Up || keyval == Gdk.Key.Down) {
                double step = 35.0 * zoom_level;
                if (keyval == Gdk.Key.Left) pan_x += step;
                if (keyval == Gdk.Key.Right) pan_x -= step;
                if (keyval == Gdk.Key.Up) pan_y += step;
                if (keyval == Gdk.Key.Down) pan_y -= step;
                drag_last_x = pan_x;
                drag_last_y = pan_y;
                drawing_area.queue_draw ();
                return true;
            }
            return false;
        });
        this.add_controller (keys);
    }
}

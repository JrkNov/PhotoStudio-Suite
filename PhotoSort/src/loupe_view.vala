using Gtk;
using Adw;

public class LoupeView : Box {
    private Label lbl_file_info;
    private Label lbl_exif_info;
    private DrawingArea rating_area;
    private ToggleButton btn_zoom_mode;
    private ToggleButton btn_exposure_mode;
    private DrawingArea drawing_area;

    private PhotoPair[] pairs = {};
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

    public signal void index_changed (int new_index);
    public signal void rating_updated (int index);
    public signal void delete_current_requested (int index);
    public signal void delete_unrated_requested ();
    public signal void viewport_changed (int index, double vx, double vy, double vw, double vh);

    public LoupeView () {
        Object (orientation: Orientation.VERTICAL, spacing: 0);

        // --- HORNÍ INFORMAČNÍ A HODNOTICÍ LIŠTA ---
        var top_bar = new Box (Orientation.HORIZONTAL, 12);
        top_bar.margin_top = 8;
        top_bar.margin_bottom = 8;
        top_bar.margin_start = 12;
        top_bar.margin_end = 12;

        var info_col = new Box (Orientation.VERTICAL, 2);
        info_col.hexpand = true;

        lbl_file_info = new Label ("<b>No photo loaded</b>");
        lbl_file_info.use_markup = true;
        lbl_file_info.halign = Align.START;
        lbl_file_info.ellipsize = Pango.EllipsizeMode.END;

        lbl_exif_info = new Label ("---");
        lbl_exif_info.halign = Align.START;
        lbl_exif_info.add_css_class ("dim-label");

        info_col.append (lbl_file_info);
        info_col.append (lbl_exif_info);

        // Velké klikací hodnocení: červený křížek + 5 žlutých hvězd s černým obrysem
        rating_area = new DrawingArea ();
        rating_area.width_request = 230;
        rating_area.height_request = 38;
        rating_area.valign = Align.CENTER;
        rating_area.set_draw_func (on_draw_rating_bar);

        var rating_click = new GestureClick ();
        rating_click.pressed.connect ((n_press, x, y) => {
            on_rating_clicked (x);
        });
        rating_area.add_controller (rating_click);

        // Tlačítka lupy a přepalů
        btn_zoom_mode = new ToggleButton.with_label ("Loupe (Z)");
        btn_zoom_mode.focusable = false;
        btn_zoom_mode.tooltip_text = "Toggle mouse wheel zoom (Z or Middle Click)";

        btn_exposure_mode = new ToggleButton.with_label ("Clipping (O)");
        btn_exposure_mode.focusable = false;
        btn_exposure_mode.tooltip_text = "Highlight blown highlights & crushed blacks (O or Right Click)";
        btn_exposure_mode.toggled.connect (() => {
            if (btn_exposure_mode.active && exposure_surface == null) {
                build_exposure_surface ();
            }
            drawing_area.queue_draw ();
        });

        var btn_reset = new Button.with_label ("1:1 (X)");
        btn_reset.focusable = false;
        btn_reset.tooltip_text = "Reset zoom and position (X)";
        btn_reset.clicked.connect (() => reset_view ());

        top_bar.append (info_col);
        top_bar.append (rating_area);
        top_bar.append (new Separator (Orientation.VERTICAL));
        top_bar.append (btn_zoom_mode);
        top_bar.append (btn_exposure_mode);
        top_bar.append (btn_reset);

        this.append (top_bar);
        this.append (new Separator (Orientation.HORIZONTAL));

        // --- VELKÉ PLÁTNO PRO PROHLÍŽENÍ A LUPU ---
        drawing_area = new DrawingArea ();
        drawing_area.hexpand = true;
        drawing_area.vexpand = true;
        drawing_area.focusable = true;
        drawing_area.set_draw_func (on_draw_photo);
        this.append (drawing_area);

        setup_controllers ();
    }

    public void set_pairs (PhotoPair[] all_pairs, int start_index) {
        this.pairs = all_pairs;
        if (pairs.length == 0) {
            current_index = -1;
            cached_pixbuf = null;
            exposure_surface = null;
            lbl_file_info.set_markup ("<b>No photos in folder</b>");
            lbl_exif_info.label = "---";
            rating_area.queue_draw ();
            drawing_area.queue_draw ();
            return;
        }
        int target = start_index.clamp (0, pairs.length - 1);
        show_index (target, false);
    }

    public void show_index (int idx, bool emit_signal) {
        if (idx < 0 || idx >= pairs.length) return;
        current_index = idx;
        exposure_surface = null;

        // Záměrně zachováváme zoom_level, pan_x a pan_y pro porovnávání série na oko ptáka!
        var p = pairs[current_index];
        string? path = p.get_preview_path ();
        if (path != null) {
            try {
                var raw = new Gdk.Pixbuf.from_file (path);
                cached_pixbuf = raw.apply_embedded_orientation () ?? raw;
            } catch (Error e) {
                cached_pixbuf = null;
            }
        } else {
            cached_pixbuf = null;
        }

        if (btn_exposure_mode.active) {
            build_exposure_surface ();
        }

        string raw_tag = (p.raw_path != null) ? @" + $(p.get_raw_ext ())" : "";
        lbl_file_info.set_markup (
            @"<b>[$(current_index + 1) / $(pairs.length)]  $(Markup.escape_text (p.get_display_file ()))$raw_tag</b>" +
            @"   <span alpha='75%'>($(p.width) × $(p.height) px)</span>"
        );
        lbl_exif_info.label = p.exif_summary;

        rating_area.queue_draw ();
        drawing_area.queue_draw ();
        drawing_area.grab_focus ();

        if (emit_signal) {
            index_changed (current_index);
        }
    }
    public void apply_rating (int target_rating, bool is_zero_key, bool toggle_same = false) {
        if (current_index < 0 || current_index >= pairs.length) return;
        var p = pairs[current_index];

        if (is_zero_key) {
            // Pokud fotka nemá hodnocení (0), stisk 0 nastaví 1 hvězdu; jinak vynuluje na 0
            p.rating = (p.rating == 0) ? 1 : 0;
        } else {
            int clamped = target_rating.clamp (0, 5);
            p.rating = (toggle_same && clamped > 0 && p.rating == clamped) ? 0 : clamped;
        }

        p.save_rating_to_metadata ();
        rating_area.queue_draw ();
        rating_updated (current_index);
    }

    private void on_draw_rating_bar (DrawingArea area, Cairo.Context cr, int w, int h) {
        int current_r = (current_index >= 0 && current_index < pairs.length) ? pairs[current_index].rating : 0;
        double cy = h / 2.0;

        // 1. Červený křížek vlevo (pozice 0 -> nulování hodnocení)
        double cross_x = 22.0;
        double cr_r = 9.0;
        cr.set_line_cap (Cairo.LineCap.ROUND);

        // Černý obrys křížku pro vysoký kontrast v obou motivech
        cr.set_source_rgb (0.0, 0.0, 0.0);
        cr.set_line_width (5.2);
        cr.move_to (cross_x - cr_r, cy - cr_r);
        cr.line_to (cross_x + cr_r, cy + cr_r);
        cr.move_to (cross_x + cr_r, cy - cr_r);
        cr.line_to (cross_x - cr_r, cy + cr_r);
        cr.stroke ();

        // Jasně červený křížek
        cr.set_source_rgb (0.92, 0.18, 0.18);
        cr.set_line_width (3.0);
        cr.move_to (cross_x - cr_r, cy - cr_r);
        cr.line_to (cross_x + cr_r, cy + cr_r);
        cr.move_to (cross_x + cr_r, cy - cr_r);
        cr.line_to (cross_x - cr_r, cy + cr_r);
        cr.stroke ();

        // 2. Pět velkých klikacích hvězdiček (1 až 5)
        double start_x = 60.0;
        double step_x = 36.0;
        double outer_r = 14.0;
        double inner_r = 6.2;

        for (int i = 1; i <= 5; i++) {
            double sx = start_x + (i - 1) * step_x;
            FilmstripView.build_star_path (cr, sx, cy, outer_r, inner_r);

            if (i <= current_r) {
                cr.set_source_rgb (1.0, 0.84, 0.0); // Sytě žlutá
            } else {
                cr.set_source_rgba (0.55, 0.57, 0.60, 0.35); // Neaktivní hvězda
            }
            cr.fill_preserve ();

            cr.set_source_rgb (0.0, 0.0, 0.0); // Ostrý černý okraj
            cr.set_line_width (1.8);
            cr.stroke ();
        }
    }

    private void on_rating_clicked (double click_x) {
        if (current_index < 0 || current_index >= pairs.length) return;
        if (click_x < 42.0) {
            apply_rating (0, false); // Klik na červený křížek vždy vynuluje na 0
            return;
        }
        int star = (int) ((click_x - 42.0) / 36.0) + 1;
        if (star >= 1 && star <= 5) {
            apply_rating (star, false, true);
        }
    }

    public void zoom_by_factor (double factor) {
        if (cached_pixbuf == null || zoom_level <= 1.005) return;
        double area_w = (double) drawing_area.get_width ();
        double area_h = (double) drawing_area.get_height ();
        if (area_w < 10.0 || area_h < 10.0) return;
        double base_scale = double.min (area_w / (double) cached_pixbuf.width, area_h / (double) cached_pixbuf.height);
        double old_disp_w = (double) cached_pixbuf.width * base_scale * zoom_level;
        double old_disp_h = (double) cached_pixbuf.height * base_scale * zoom_level;
        double cx = 0.5 - pan_x / old_disp_w;
        double cy = 0.5 - pan_y / old_disp_h;
        zoom_level = (zoom_level * factor).clamp (1.0, 10.0);
        if (zoom_level <= 1.01) {
            reset_view ();
        } else {
            pan_to_normalized_center (cx, cy);
        }
    }

    public void pan_to_normalized_center (double cx, double cy) {
        if (cached_pixbuf == null || zoom_level <= 1.005) return;
        double area_w = (double) drawing_area.get_width ();
        double area_h = (double) drawing_area.get_height ();
        if (area_w < 10.0 || area_h < 10.0) return;
        double img_w = (double) cached_pixbuf.width;
        double img_h = (double) cached_pixbuf.height;
        double base_scale = double.min (area_w / img_w, area_h / img_h);
        double disp_w = img_w * base_scale * zoom_level;
        double disp_h = img_h * base_scale * zoom_level;
        pan_x = (0.5 - cx.clamp (0.0, 1.0)) * disp_w;
        pan_y = (0.5 - cy.clamp (0.0, 1.0)) * disp_h;
        drag_last_x = pan_x;
        drag_last_y = pan_y;
        drawing_area.queue_draw ();
    }

    public void reset_view () {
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

    private void on_draw_photo (DrawingArea area, Cairo.Context cr, int width, int height) {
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

        if (current_index >= 0 && current_index < pairs.length) {
            if (zoom_level <= 1.005) {
                viewport_changed (current_index, 0.0, 0.0, 1.0, 1.0);
            } else {
                double disp_w = w * zoom_level;
                double disp_h = h * zoom_level;
                double img_left = area_w / 2.0 + pan_x - disp_w / 2.0;
                double img_top = area_h / 2.0 + pan_y - disp_h / 2.0;
                double x0 = ((-img_left) / disp_w).clamp (0.0, 1.0);
                double y0 = ((-img_top) / disp_h).clamp (0.0, 1.0);
                double x1 = ((area_w - img_left) / disp_w).clamp (0.0, 1.0);
                double y1 = ((area_h - img_top) / disp_h).clamp (0.0, 1.0);
                viewport_changed (current_index, x0, y0, double.max (0.01, x1 - x0), double.max (0.01, y1 - y0));
            }
        }
    }

    public bool handle_key_event (uint keyval, Gdk.ModifierType state) {
        bool shift = (state & Gdk.ModifierType.SHIFT_MASK) != 0;

        if (keyval == Gdk.Key.Delete || keyval == Gdk.Key.KP_Delete) {
            if (shift) {
                delete_unrated_requested ();
            } else if (current_index >= 0) {
                delete_current_requested (current_index);
            }
            return true;
        } else if (keyval == Gdk.Key.@0 || keyval == Gdk.Key.KP_0) {
            int target_r = (current_index >= 0 && current_index < pairs.length && pairs[current_index].rating == 0) ? 1 : 0;
            apply_rating (target_r, target_r == 0);
            return true;
        } else if (keyval == Gdk.Key.@1 || keyval == Gdk.Key.KP_1) {
            apply_rating (1, false);
            return true;
        } else if (keyval == Gdk.Key.@2 || keyval == Gdk.Key.KP_2) {
            apply_rating (2, false);
            return true;
        } else if (keyval == Gdk.Key.@3 || keyval == Gdk.Key.KP_3) {
            apply_rating (3, false);
            return true;
        } else if (keyval == Gdk.Key.@4 || keyval == Gdk.Key.KP_4) {
            apply_rating (4, false);
            return true;
        } else if (keyval == Gdk.Key.@5 || keyval == Gdk.Key.KP_5) {
            apply_rating (5, false);
            return true;
        } else if (keyval == Gdk.Key.space || keyval == Gdk.Key.Page_Down) {
            if (current_index + 1 < pairs.length) show_index (current_index + 1, true);
            return true;
        } else if (keyval == Gdk.Key.BackSpace || keyval == Gdk.Key.Page_Up) {
            if (current_index > 0) show_index (current_index - 1, true);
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
            if (zoom_level == 1.0) reset_view ();
            else drawing_area.queue_draw ();
            return true;
        } else if (keyval == Gdk.Key.Left || keyval == Gdk.Key.Right || keyval == Gdk.Key.Up || keyval == Gdk.Key.Down) {
            if (zoom_level <= 1.0) {
                if ((keyval == Gdk.Key.Right || keyval == Gdk.Key.Down) && current_index + 1 < pairs.length) show_index (current_index + 1, true);
                else if ((keyval == Gdk.Key.Left || keyval == Gdk.Key.Up) && current_index > 0) show_index (current_index - 1, true);
                return true;
            }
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
                // Stop na začátku i na konci bez cyklického přetáčení
                if (dy > 0 && current_index + 1 < pairs.length) {
                    show_index (current_index + 1, true);
                } else if (dy < 0 && current_index > 0) {
                    show_index (current_index - 1, true);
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
        click.pressed.connect ((n_press, x, y) => {
            drawing_area.grab_focus ();
            uint btn = click.get_current_button ();
            if (btn == 1 && n_press == 2) {
                if (zoom_level > 1.0) reset_view ();
                else btn_zoom_mode.active = !btn_zoom_mode.active;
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
    }
}

using Gtk;
using Adw;

public class DetailViewPage : Box {
    private Box top_bar;
    private Label lbl_title;
    private Button[] star_btns = {};
    private Label lbl_exif;
    private ToggleButton btn_zoom_mode;
    private ToggleButton btn_exposure_mode;
    private ToggleButton btn_slideshow;
    private ToggleButton btn_ken_burns;
    private ToggleButton btn_info;
    private ToggleButton btn_details;
    private Revealer details_revealer;
    private Label lbl_details_body;
    private DrawingArea drawing_area;

    private MediaItem[] items = {};
    private int current_index = -1;
    private Gdk.Pixbuf? current_pixbuf = null;
    private Cairo.ImageSurface? current_surface = null;
    private Cairo.ImageSurface? prev_surface = null;
    private Cairo.ImageSurface? exposure_surface = null;

    // Stav lupy
    private double zoom_level = 1.0;
    private double pan_x = 0.0;
    private double pan_y = 0.0;
    private double drag_last_x = 0.0;
    private double drag_last_y = 0.0;
    private double mouse_x = 0.0;
    private double mouse_y = 0.0;

    // Stav Slideshow (3.0 s snímek, 0.5 s prolínání, předškálovaný Cairo povrch)
    private uint anim_timer_id = 0;
    private int64 slide_start_us = 0;
    private bool active_is_ken_burns = false;
    private double kb_dir_x = 1.0;
    private double kb_dir_y = 1.0;

    // Uložený konečný stav předchozího snímku proti poskočení při prolínání
    private bool prev_was_ken_burns = false;
    private double prev_end_scale = 1.0;
    private double prev_end_ox = 0.0;
    private double prev_end_oy = 0.0;

    public signal void back_requested (int final_index);
    public signal void fullscreen_toggled ();
    public signal void rating_changed (MediaItem item);
    public signal void open_with_requested (int index);
    public signal void add_to_album_requested (int index);
    public signal void copy_to_folder_requested (int index);
    public signal void print_requested (int index);
    public signal void delete_requested (int index);

    public DetailViewPage () {
        Object (orientation: Orientation.VERTICAL, spacing: 0);

        top_bar = new Box (Orientation.HORIZONTAL, 8);
        top_bar.margin_top = 6;
        top_bar.margin_bottom = 6;
        top_bar.margin_start = 10;
        top_bar.margin_end = 10;

        var btn_back = new Button.from_icon_name ("go-previous-symbolic");
        btn_back.focusable = false;
        btn_back.tooltip_text = "Back to Library Grid (Esc)";
        btn_back.clicked.connect (() => {
            stop_slideshow ();
            back_requested (current_index);
        });

        var info_box = new Box (Orientation.VERTICAL, 1);
        info_box.hexpand = true;
        info_box.valign = Align.CENTER;

        lbl_title = new Label ("<b>Detail View</b>");
        lbl_title.use_markup = true;
        lbl_title.halign = Align.START;
        lbl_title.ellipsize = Pango.EllipsizeMode.END;

        lbl_exif = new Label ("---");
        lbl_exif.halign = Align.START;
        lbl_exif.add_css_class ("dim-label");

        info_box.append (lbl_title);
        info_box.append (lbl_exif);

        btn_zoom_mode = new ToggleButton.with_label ("Loupe (Z)");
        btn_zoom_mode.focusable = false;

        btn_exposure_mode = new ToggleButton.with_label ("Clipping (O)");
        btn_exposure_mode.focusable = false;
        btn_exposure_mode.toggled.connect (() => {
            if (btn_exposure_mode.active && exposure_surface == null) build_exposure_surface ();
            drawing_area.queue_draw ();
        });

        var btn_reset = new Button.with_label ("1:1 (X)");
        btn_reset.focusable = false;
        btn_reset.clicked.connect (() => reset_view ());

        btn_slideshow = new ToggleButton.with_label ("Slideshow (S)");
        btn_slideshow.focusable = false;
        btn_slideshow.tooltip_text = "Play standard 3s slideshow with 0.5s crossfade";
        btn_slideshow.toggled.connect (() => {
            if (btn_slideshow.active) {
                btn_ken_burns.active = false;
                start_slideshow (false);
            } else if (!btn_ken_burns.active) {
                stop_slideshow ();
            }
        });
        btn_ken_burns = new ToggleButton.with_label ("Ken Burns (B)");
        btn_ken_burns.focusable = false;
        btn_ken_burns.tooltip_text = "Play fullscreen fill Pan & Zoom slideshow (3s)";
        btn_ken_burns.toggled.connect (() => {
            if (btn_ken_burns.active) {
                btn_slideshow.active = false;
                start_slideshow (true);
            } else if (!btn_slideshow.active) {
                stop_slideshow ();
            }
        });

        btn_info = new ToggleButton.with_label ("Info (I)");
        btn_info.focusable = false;
        btn_info.active = true;
        btn_info.toggled.connect (() => {
            top_bar.visible = btn_info.active;
        });

        btn_details = new ToggleButton.with_label ("Details (D)");
        btn_details.focusable = false;
        btn_details.tooltip_text = "Show/Hide EXIF, GPS & Tags Sidebar (D)";
        btn_details.toggled.connect (() => {
            details_revealer.reveal_child = btn_details.active;
            if (btn_details.active) update_details_panel ();
        });

        var btn_fs = new Button.from_icon_name ("view-fullscreen-symbolic");
        btn_fs.focusable = false;
        btn_fs.tooltip_text = "Toggle Fullscreen (F11)";
        btn_fs.clicked.connect (() => fullscreen_toggled ());

        top_bar.append (btn_back);
        top_bar.append (info_box);
        var stars_box = new Box (Orientation.HORIZONTAL, 0);
        star_btns = new Button[5];
        for (int i = 0; i < 5; i++) {
            int r_val = i + 1;
            var sb = new Button.with_label ("☆");
            sb.focusable = false;
            sb.add_css_class ("flat");
            sb.add_css_class ("circular");
            sb.clicked.connect (() => {
                if (current_index >= 0 && current_index < items.length) {
                    apply_quick_rating (items[current_index].rating == r_val ? 0 : r_val);
                }
            });
            star_btns[i] = sb;
            stars_box.append (sb);
        }
        top_bar.append (stars_box);
        top_bar.append (btn_zoom_mode);
        top_bar.append (btn_exposure_mode);
        top_bar.append (btn_reset);
        top_bar.append (new Separator (Orientation.VERTICAL));
        int[] ss_secs = { 1, 2, 3, 5, 8 };
        var drop_ss_sec = new DropDown.from_strings ({ "1s", "2s", "3s", "5s", "8s" });
        drop_ss_sec.focusable = false;
        drop_ss_sec.tooltip_text = "Slideshow interval (seconds)";
        int cur_sec = AppConfig.get_default ().slideshow_seconds;
        uint def_i = 2;
        for (uint i = 0; i < ss_secs.length; i++) {
            if (ss_secs[i] == cur_sec) { def_i = i; break; }
        }
        drop_ss_sec.selected = def_i;
        drop_ss_sec.notify["selected"].connect (() => {
            uint si = drop_ss_sec.selected;
            if (si < ss_secs.length) {
                var c = AppConfig.get_default ();
                c.slideshow_seconds = ss_secs[si];
                c.save ();
            }
        });

        top_bar.append (btn_slideshow);
        top_bar.append (btn_ken_burns);
        top_bar.append (drop_ss_sec);
        var btn_del = new Button.from_icon_name ("user-trash-symbolic");
        btn_del.focusable = false;
        btn_del.tooltip_text = "Delete Photo (Del)";
        btn_del.clicked.connect (() => {
            if (current_index >= 0) {
                stop_slideshow ();
                delete_requested (current_index);
            }
        });

        top_bar.append (btn_info);
        top_bar.append (btn_details);
        top_bar.append (new Separator (Orientation.VERTICAL));
        top_bar.append (btn_del);
        top_bar.append (btn_fs);

        this.append (top_bar);

        var center_box = new Box (Orientation.HORIZONTAL, 0);
        center_box.hexpand = true;
        center_box.vexpand = true;

        drawing_area = new DrawingArea ();
        drawing_area.hexpand = true;
        drawing_area.vexpand = true;
        drawing_area.focusable = true;
        drawing_area.set_draw_func (on_draw);
        center_box.append (drawing_area);

        details_revealer = new Revealer ();
        details_revealer.transition_type = RevealerTransitionType.SLIDE_LEFT;
        details_revealer.transition_duration = 160;
        details_revealer.reveal_child = false;

        var side_scroll = new ScrolledWindow ();
        side_scroll.set_policy (PolicyType.NEVER, PolicyType.AUTOMATIC);
        side_scroll.width_request = 310;
        side_scroll.add_css_class ("background");

        var side_box = new Box (Orientation.VERTICAL, 8);
        side_box.margin_top = 12;
        side_box.margin_bottom = 12;
        side_box.margin_start = 14;
        side_box.margin_end = 14;

        lbl_details_body = new Label ("");
        lbl_details_body.xalign = 0.0f;
        lbl_details_body.yalign = 0.0f;
        lbl_details_body.wrap = true;
        lbl_details_body.wrap_mode = Pango.WrapMode.WORD_CHAR;
        lbl_details_body.selectable = true;
        side_box.append (lbl_details_body);

        side_scroll.set_child (side_box);
        details_revealer.set_child (side_scroll);
        center_box.append (details_revealer);

        this.append (center_box);

        setup_controllers ();
    }

    public void show_items (MediaItem[] all_items, int start_index) {
        this.items = all_items;
        if (items.length == 0) {
            current_index = -1;
            current_pixbuf = null;
            current_surface = null;
            prev_surface = null;
            drawing_area.queue_draw ();
            return;
        }
        load_index (start_index.clamp (0, items.length - 1), false);
    }

    public void toggle_details_panel () {
        btn_details.active = !btn_details.active;
    }

    public MediaItem? get_current_item () {
        return (current_index >= 0 && current_index < items.length) ? items[current_index] : null;
    }

    public int get_current_index () {
        return current_index;
    }

    private Cairo.ImageSurface? pixbuf_to_surface (Gdk.Pixbuf? pb) {
        if (pb == null) return null;
        int w = pb.width;
        int h = pb.height;
        Gdk.Pixbuf src = pb;
        if (w > 2560 || h > 2560) {
            double scale = 2560.0 / double.max (w, h);
            int nw = (int) (w * scale);
            int nh = (int) (h * scale);
            src = pb.scale_simple (nw, nh, Gdk.InterpType.BILINEAR) ?? pb;
        }
        var surface = new Cairo.ImageSurface (Cairo.Format.ARGB32, src.width, src.height);
        var cr = new Cairo.Context (surface);
        Gdk.cairo_set_source_pixbuf (cr, src, 0, 0);
        cr.paint ();
        return surface;
    }

    private void load_index (int idx, bool with_crossfade) {
        if (idx < 0 || idx >= items.length) return;

        if (with_crossfade && current_surface != null) {
            prev_surface = current_surface;
            prev_was_ken_burns = active_is_ken_burns;
            prev_end_scale = active_is_ken_burns ? 1.12 : 1.0;
            prev_end_ox = active_is_ken_burns ? (kb_dir_x * 26.0) : 0.0;
            prev_end_oy = active_is_ken_burns ? (kb_dir_y * 16.0) : 0.0;
        } else {
            prev_surface = null;
        }

        current_index = idx;
        exposure_surface = null;

        var m = items[current_index];
        if (m.exif_summary == "-" || m.exif_summary == "" || m.width == 0) {
            string p_exif = m.get_primary_path ();
            if (p_exif != "" && FileUtils.test (p_exif, FileTest.EXISTS)) {
                try {
                    var em = new GExiv2.Metadata ();
                    em.open_path (p_exif);
                    double focal = em.try_get_focal_length ();
                    double fnum = em.try_get_fnumber ();
                    int iso = em.try_get_iso_speed ();
                    int exp_n = 0, exp_d = 0;
                    em.try_get_exposure_time (out exp_n, out exp_d);
                    string[] parts = {};
                    if (focal > 0) parts += @"%.0f mm".printf (focal);
                    if (exp_n > 0 && exp_d > 0) parts += @"$exp_n/$exp_d s";
                    if (fnum > 0) parts += @"f/%.1f".printf (fnum);
                    if (iso > 0) parts += @"ISO $iso";
                    if (parts.length > 0) m.exif_summary = string.joinv (" · ", parts);
                    if (m.width == 0 && m.jpeg_path != null) {
                        int jw = 0, jh = 0;
                        Gdk.Pixbuf.get_file_info (m.jpeg_path, out jw, out jh);
                        m.width = jw; m.height = jh;
                    }
                } catch (Error e) {}
            }
        }
        current_pixbuf = decode_full_pixbuf (m);
        current_surface = pixbuf_to_surface (current_pixbuf);

        if (btn_exposure_mode.active) {
            build_exposure_surface ();
        }

        kb_dir_x = (current_index % 2 == 0) ? 1.0 : -1.0;
        kb_dir_y = ((current_index / 2) % 2 == 0) ? 1.0 : -1.0;
        slide_start_us = get_monotonic_time ();

        string star_icons = "";
        for (int s_i = 0; s_i < m.rating; s_i++) star_icons += "★";
        string stars = (m.rating > 0) ? @"   <span foreground='#F5C211' size='100%'>$star_icons</span>" : "";
        lbl_title.set_markup (@"<b>[$(current_index + 1) / $(items.length)]  $(Markup.escape_text (m.get_display_filename ()))</b>$stars");
        update_detail_stars ();
        lbl_exif.label = @"$(m.width) × $(m.height) px  ·  $(m.exif_summary)  ·  $(m.get_formatted_capture_date ())";
        if (details_revealer != null && details_revealer.reveal_child) update_details_panel ();

        drawing_area.queue_draw ();
        drawing_area.grab_focus ();
    }
    private Gdk.Pixbuf? decode_full_pixbuf (MediaItem m) {
        try {
            if (m.jpeg_path != null && FileUtils.test (m.jpeg_path, FileTest.EXISTS)) {
                var raw = new Gdk.Pixbuf.from_file (m.jpeg_path);
                return raw.apply_embedded_orientation () ?? raw;
            } else if (m.raw_path != null && FileUtils.test (m.raw_path, FileTest.EXISTS)) {
                var meta = new GExiv2.Metadata ();
                meta.open_path (m.raw_path);
                var previews = meta.get_preview_properties ();
                if (previews != null && previews.length > 0) {
                    var best = previews[previews.length - 1];
                    var img_data = meta.get_preview_image (best);
                    var stream = new MemoryInputStream.from_data (img_data.get_data ());
                    var raw = new Gdk.Pixbuf.from_stream (stream);
                    return raw.apply_embedded_orientation () ?? raw;
                }
            }
        } catch (Error e) {}
        return null;
    }

    public void start_slideshow (bool ken_burns) {
        if (items.length <= 1) {
            btn_slideshow.active = false;
            btn_ken_burns.active = false;
            return;
        }
        active_is_ken_burns = ken_burns;
        if (ken_burns && !btn_ken_burns.active) btn_ken_burns.active = true;
        if (!ken_burns && !btn_slideshow.active) btn_slideshow.active = true;
        reset_view ();
        slide_start_us = get_monotonic_time ();

        if (anim_timer_id == 0) {
            anim_timer_id = Timeout.add (16, () => {
                if (!btn_slideshow.active && !btn_ken_burns.active) {
                    anim_timer_id = 0;
                    return false;
                }
                double dur = (double) AppConfig.get_default ().slideshow_seconds.clamp (1, 10);
                double elapsed_sec = (get_monotonic_time () - slide_start_us) / 1000000.0;
                if (elapsed_sec >= dur) {
                    int next = (current_index + 1) % items.length;
                    load_index (next, true);
                } else {
                    drawing_area.queue_draw ();
                }
                return true;
            });
        }
    }

    public void stop_slideshow () {
        if (anim_timer_id != 0) {
            Source.remove (anim_timer_id);
            anim_timer_id = 0;
        }
        prev_surface = null;
        if (btn_slideshow.active) btn_slideshow.active = false;
        if (btn_ken_burns.active) btn_ken_burns.active = false;
        drawing_area.queue_draw ();
    }

    public void toggle_info_bar () {
        btn_info.active = !btn_info.active;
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
        if (current_pixbuf == null) return;
        int w = current_pixbuf.width;
        int h = current_pixbuf.height;
        int n_channels = current_pixbuf.n_channels;
        int rowstride = current_pixbuf.rowstride;
        unowned uint8[] pixels = current_pixbuf.get_pixels_with_length ();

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
                    dst_data[d] = 0; dst_data[d + 1] = 0; dst_data[d + 2] = 255;
                } else if (r <= 5 && g <= 5 && b <= 5) {
                    dst_data[d] = 255; dst_data[d + 1] = 0; dst_data[d + 2] = 0;
                } else {
                    dst_data[d] = b; dst_data[d + 1] = g; dst_data[d + 2] = r;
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

        var root_win = this.get_root () as Gtk.Window;
        bool is_fs = (root_win != null && root_win.fullscreened);
        if (is_fs || btn_slideshow.active) cr.set_source_rgb (0.0, 0.0, 0.0);
        else cr.set_source_rgb (0.10, 0.10, 0.11);
        cr.paint ();

        if (current_surface == null || current_pixbuf == null) return;

        // Režim Slideshow nebo Ken Burns (3.0 s snímek, 0.5 s crossfade prolínání)
        if (btn_slideshow.active || btn_ken_burns.active) {
            double elapsed = (get_monotonic_time () - slide_start_us) / 1000000.0;
            double alpha = (prev_surface != null && elapsed < 0.5) ? (elapsed / 0.5).clamp (0.0, 1.0) : 1.0;

            if (prev_surface != null && alpha < 1.0) {
                draw_slide_surface (cr, prev_surface, area_w, area_h, prev_was_ken_burns, prev_end_scale, prev_end_ox, prev_end_oy, 1.0);
            }

            double dur_kb = (double) AppConfig.get_default ().slideshow_seconds.clamp (1, 10);
            double kb_progress = (elapsed / dur_kb).clamp (0.0, 1.0);
            double kb_scale = active_is_ken_burns ? (1.0 + 0.12 * kb_progress) : 1.0;
            double kb_ox = active_is_ken_burns ? (kb_dir_x * 26.0 * kb_progress) : 0.0;
            double kb_oy = active_is_ken_burns ? (kb_dir_y * 16.0 * kb_progress) : 0.0;

            draw_slide_surface (cr, current_surface, area_w, area_h, active_is_ken_burns, kb_scale, kb_ox, kb_oy, alpha);
            return;
        }

        // Standardní interaktivní zobrazení s 1:1 lupou
        double img_w = (double) current_pixbuf.width;
        double img_h = (double) current_pixbuf.height;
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

        double tx = -img_w / 2.0;
        double ty = -img_h / 2.0;
        if (btn_exposure_mode.active && exposure_surface != null) {
            cr.set_source_surface (exposure_surface, tx, ty);
        } else {
            Gdk.cairo_set_source_pixbuf (cr, current_pixbuf, tx, ty);
        }
        cr.get_source ().set_filter (zoom_level > 2.0 ? Cairo.Filter.NEAREST : Cairo.Filter.BILINEAR);
        cr.paint ();
        cr.restore ();

    }

    private void draw_slide_surface (Cairo.Context cr, Cairo.ImageSurface? surface, double area_w, double area_h, bool fill_mode, double extra_scale, double ox, double oy, double alpha) {
        if (surface == null) return;
        double iw = (double) surface.get_width ();
        double ih = (double) surface.get_height ();
        double base_s = fill_mode ? double.max (area_w / iw, area_h / ih) : double.min (area_w / iw, area_h / ih);
        double s = base_s * extra_scale;

        cr.save ();
        cr.translate (area_w / 2.0 + ox, area_h / 2.0 + oy);
        cr.scale (s, s);
        cr.set_source_surface (surface, -iw / 2.0, -ih / 2.0);
        cr.get_source ().set_filter (Cairo.Filter.FAST);
        cr.paint_with_alpha (alpha);
        cr.restore ();
    }

    public bool handle_key_event (uint keyval) {
        if (keyval == Gdk.Key.F11) { fullscreen_toggled (); return true; }
        else if (keyval == Gdk.Key.Escape) { stop_slideshow (); back_requested (current_index); return true; }
        else if (keyval == Gdk.Key.i || keyval == Gdk.Key.I) { toggle_info_bar (); return true; }
        else if (keyval == Gdk.Key.d || keyval == Gdk.Key.D) { btn_details.active = !btn_details.active; return true; }
        else if (keyval == Gdk.Key.Delete || keyval == Gdk.Key.KP_Delete) {
            if (current_index >= 0) {
                stop_slideshow ();
                delete_requested (current_index);
            }
            return true;
        }
        else if (keyval == Gdk.Key.s || keyval == Gdk.Key.S) { btn_slideshow.active = !btn_slideshow.active; return true; }
        else if (keyval == Gdk.Key.b || keyval == Gdk.Key.B) { btn_ken_burns.active = !btn_ken_burns.active; return true; }
        else if (keyval == Gdk.Key.space || keyval == Gdk.Key.Page_Down) {
            if (current_index + 1 < items.length) load_index (current_index + 1, false);
            return true;
        } else if (keyval == Gdk.Key.BackSpace || keyval == Gdk.Key.Page_Up) {
            if (current_index > 0) load_index (current_index - 1, false);
            return true;
        } else if (keyval >= Gdk.Key.@0 && keyval <= Gdk.Key.@5) {
            apply_quick_rating ((int) (keyval - Gdk.Key.@0)); return true;
        } else if (keyval >= Gdk.Key.KP_0 && keyval <= Gdk.Key.KP_5) {
            apply_quick_rating ((int) (keyval - Gdk.Key.KP_0)); return true;
        } else if (keyval == Gdk.Key.z || keyval == Gdk.Key.Z) { btn_zoom_mode.active = !btn_zoom_mode.active; return true; }
        else if (keyval == Gdk.Key.o || keyval == Gdk.Key.O) { btn_exposure_mode.active = !btn_exposure_mode.active; return true; }
        else if (keyval == Gdk.Key.x || keyval == Gdk.Key.X) { reset_view (); return true; }
        else if (keyval == Gdk.Key.plus || keyval == Gdk.Key.equal || keyval == Gdk.Key.KP_Add) {
            zoom_level = (zoom_level * 1.25).clamp (1.0, 10.0); drawing_area.queue_draw (); return true;
        } else if (keyval == Gdk.Key.minus || keyval == Gdk.Key.KP_Subtract) {
            zoom_level = (zoom_level / 1.25).clamp (1.0, 10.0);
            if (zoom_level == 1.0) reset_view (); else drawing_area.queue_draw ();
            return true;
        } else if (keyval == Gdk.Key.Left || keyval == Gdk.Key.Right || keyval == Gdk.Key.Up || keyval == Gdk.Key.Down) {
            if (zoom_level > 1.0) {
                double step = 45.0 * zoom_level;
                if (keyval == Gdk.Key.Left) pan_x += step;
                if (keyval == Gdk.Key.Right) pan_x -= step;
                if (keyval == Gdk.Key.Up) pan_y += step;
                if (keyval == Gdk.Key.Down) pan_y -= step;
                drag_last_x = pan_x;
                drag_last_y = pan_y;
                drawing_area.queue_draw ();
            } else {
                if (keyval == Gdk.Key.Right && current_index + 1 < items.length) load_index (current_index + 1, false);
                else if (keyval == Gdk.Key.Left && current_index > 0) load_index (current_index - 1, false);
            }
            return true;
        }
        return false;
    }

    private void apply_quick_rating (int r) {
        if (current_index < 0 || current_index >= items.length) return;
        var m = items[current_index];
        int eff_r = (r == 0 && m.rating == 0) ? 1 : r;
        m.rating = eff_r.clamp (0, 5);
        var db = PhotoDatabase.get_default ();
        db.update_rating (m.id, m.rating);

        string[] flat_t;
        string[] hier_t;
        db.get_xmp_tag_arrays (m.id, out flat_t, out hier_t);
        MetadataWriter.write_item_metadata (m, flat_t, hier_t);

        if (m.badge_area != null) m.badge_area.queue_draw ();
        rating_changed (m);

        string star_icons = "";
        for (int s_i = 0; s_i < m.rating; s_i++) star_icons += "★";
        string stars = (m.rating > 0) ? @"   <span foreground='#F5C211' size='100%'>$star_icons</span>" : "";
        lbl_title.set_markup (@"<b>[$(current_index + 1) / $(items.length)]  $(Markup.escape_text (m.get_display_filename ()))</b>$stars");
        update_detail_stars ();
        if (details_revealer != null && details_revealer.reveal_child) update_details_panel ();
    }

    private void update_detail_stars () {
        int r = (current_index >= 0 && current_index < items.length) ? items[current_index].rating : 0;
        for (int i = 0; i < star_btns.length; i++) star_btns[i].label = (i < r) ? "★" : "☆";
    }

    private void update_details_panel () {
        if (lbl_details_body == null || current_index < 0 || current_index >= items.length) return;
        var m = items[current_index];
        string p = m.get_primary_path ();
        var sb = new StringBuilder ();
        sb.append (@"<b><span size='115%'>$(Markup.escape_text (m.get_display_filename ()))</span></b>\n\n");
        sb.append (@"<b>Folder:</b> $(Markup.escape_text (m.folder_path))\n");
        sb.append (@"<b>Resolution:</b> $(m.width) × $(m.height) px\n");
        sb.append (@"<b>Capture:</b> $(Markup.escape_text (m.get_formatted_capture_date ()))\n");
        if (m.rating > 0) {
            string st = ""; for (int i = 0; i < m.rating; i++) st += "★";
            sb.append (@"<b>Rating:</b> <span foreground='#F5C211'>$st</span>\n");
        }
        sb.append ("\n<b>EXIF &amp; File Details</b>\n");
        try {
            var fi = File.new_for_path (p).query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE);
            double mb = fi.get_size () / (1024.0 * 1024.0);
            char[] b_mb = new char[double.DTOSTR_BUF_SIZE];
            sb.append (@"File Size: $(mb.format (b_mb, "%.2f")) MB\n");
        } catch (Error e) {}
        try {
            var meta = new GExiv2.Metadata ();
            meta.open_path (p);
            string? cam = meta.try_get_tag_string ("Exif.Image.Model");
            string? lens = meta.try_get_tag_string ("Exif.Photo.LensModel");
            if (cam != null && cam.strip () != "") sb.append (@"Camera: $(Markup.escape_text (cam.strip ()))\n");
            if (lens != null && lens.strip () != "") sb.append (@"Lens: $(Markup.escape_text (lens.strip ()))\n");
        } catch (Error e) {}
        if (m.exif_summary != "") sb.append (@"Exposure: $(Markup.escape_text (m.exif_summary))\n");
        if (m.has_gps) {
            char[] b1 = new char[double.DTOSTR_BUF_SIZE]; char[] b2 = new char[double.DTOSTR_BUF_SIZE];
            string alt_str = "";
            try {
                var gmeta = new GExiv2.Metadata ();
                gmeta.open_path (p);
                double alt = 0.0;
                if (gmeta.try_get_gps_altitude (out alt) && alt.is_finite () && alt.abs () > 0.01) {
                    char[] b3 = new char[double.DTOSTR_BUF_SIZE];
                    alt_str = @"\nAltitude: $(alt.format (b3, "%.0f")) m a.s.l.";
                }
            } catch (Error e) {}
            sb.append (@"GPS: $(m.latitude.format (b1, "%.5f")), $(m.longitude.format (b2, "%.5f"))$alt_str\n");
        }
        string[] ft; string[] ht;
        PhotoDatabase.get_default ().get_xmp_tag_arrays (m.id, out ft, out ht);
        sb.append ("\n<b>Assigned Tags</b>\n");
        if (ht.length > 0) {
            foreach (string h in ht) sb.append (@"• $(Markup.escape_text (h.replace ("|", " / ")))\n");
        } else {
            sb.append ("<span alpha='60%'>No tags assigned</span>\n");
        }
        lbl_details_body.set_markup (sb.str);
    }

    private void setup_controllers () {
        var motion = new EventControllerMotion ();
        motion.motion.connect ((x, y) => { mouse_x = x; mouse_y = y; });
        drawing_area.add_controller (motion);

        var scroll = new EventControllerScroll (EventControllerScrollFlags.VERTICAL);
        scroll.scroll.connect ((dx, dy) => {
            if (!btn_zoom_mode.active) {
                if (dy > 0 && current_index + 1 < items.length) load_index (current_index + 1, false);
                else if (dy < 0 && current_index > 0) load_index (current_index - 1, false);
            } else {
                double old_zoom = zoom_level;
                double factor = (dy < 0) ? 1.2 : (1.0 / 1.2);
                zoom_level = (zoom_level * factor).clamp (1.0, 10.0);
                if (zoom_level == 1.0) { pan_x = 0.0; pan_y = 0.0; drag_last_x = 0.0; drag_last_y = 0.0; }
                else {
                    double cx = drawing_area.get_width () / 2.0;
                    double cy = drawing_area.get_height () / 2.0;
                    double vx = mouse_x - cx - pan_x;
                    double vy = mouse_y - cy - pan_y;
                    pan_x -= vx * (zoom_level / old_zoom - 1.0);
                    pan_y -= vy * (zoom_level / old_zoom - 1.0);
                    drag_last_x = pan_x; drag_last_y = pan_y;
                }
                drawing_area.queue_draw ();
            }
            return true;
        });
        drawing_area.add_controller (scroll);

        var drag = new GestureDrag ();
        drag.drag_begin.connect ((x, y) => { drag_last_x = pan_x; drag_last_y = pan_y; });
        drag.drag_update.connect ((ox, oy) => {
            if (zoom_level > 1.0) { pan_x = drag_last_x + ox; pan_y = drag_last_y + oy; drawing_area.queue_draw (); }
        });
        drawing_area.add_controller (drag);

        var click = new GestureClick ();
        click.button = 0;
        click.pressed.connect ((n_press, x, y) => {
            drawing_area.grab_focus ();
            uint btn = click.get_current_button ();
            if (btn == 1 && n_press == 2) {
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

    }
}

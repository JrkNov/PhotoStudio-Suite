using Gtk;
using Adw;

public class DetailViewPage : Box {
    private Box top_bar;
    private Label lbl_title;
    private Label lbl_exif;
    private ToggleButton btn_zoom_mode;
    private ToggleButton btn_exposure_mode;
    private ToggleButton btn_slideshow;
    private ToggleButton btn_ken_burns;
    private ToggleButton btn_info;
    private ToggleButton btn_details;
    private ScrolledWindow details_scroll;
    private Label lbl_details_body;
    private DrawingArea drawing_area;

    private MediaItem[] items = {};
    private int current_index = -1;
    private Gdk.Pixbuf? current_pixbuf = null;
    private Cairo.ImageSurface? current_surface = null;
    private Cairo.ImageSurface? prev_surface = null;
    private Cairo.ImageSurface? exposure_surface = null;
    private PrintOperation? active_print_op = null;

    // Stav lupy
    private double zoom_level = 1.0;
    private double pan_x = 0.0;
    private double pan_y = 0.0;
    private double drag_last_x = 0.0;
    private double drag_last_y = 0.0;
    private double mouse_x = 0.0;
    private double mouse_y = 0.0;
    private int64 last_wheel_us = 0;

    // Stav Slideshow (3.0 s snímek, 0.5 s prolínání, předškálovaný Cairo povrch)
    private uint anim_timer_id = 0;
    private int64 slide_start_us = 0;
    private int slideshow_seconds = 3;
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
    public signal void open_with_requested (int index);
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
        btn_details.tooltip_text = "Show or hide full EXIF, file, GPS, and tag details (D)";
        btn_details.toggled.connect (() => {
            details_scroll.visible = btn_details.active;
            if (btn_details.active && current_index >= 0 && current_index < items.length) update_details_panel (items[current_index]);
        });

        var btn_print = new Button.from_icon_name ("printer-symbolic");
        btn_print.focusable = false;
        btn_print.tooltip_text = "Print Image (Ctrl+P)";
        btn_print.clicked.connect (() => print_current_image ());

        var btn_copy = new Button.from_icon_name ("edit-copy-symbolic");
        btn_copy.focusable = false;
        btn_copy.tooltip_text = "Copy Photo to Folder";
        btn_copy.clicked.connect (() => copy_to_folder_requested (current_index));

        var btn_open_with = new Button.from_icon_name ("open-with-symbolic");
        btn_open_with.focusable = false;
        btn_open_with.tooltip_text = "Open With External Application...";
        btn_open_with.clicked.connect (() => open_with_requested (current_index));

        var btn_del = new Button.from_icon_name ("user-trash-symbolic");
        btn_del.focusable = false;
        btn_del.tooltip_text = "Move Photo to Trash";
        btn_del.clicked.connect (() => delete_requested (current_index));

        var btn_fs = new Button.from_icon_name ("view-fullscreen-symbolic");
        btn_fs.focusable = false;
        btn_fs.tooltip_text = "Toggle Fullscreen (F11)";
        btn_fs.clicked.connect (() => fullscreen_toggled ());

        top_bar.append (btn_back);
        top_bar.append (info_box);
        top_bar.append (btn_zoom_mode);
        top_bar.append (btn_exposure_mode);
        top_bar.append (btn_reset);
        top_bar.append (new Separator (Orientation.VERTICAL));
        int[] ss_secs = { 1, 2, 3, 5, 8 };
        var drop_ss_sec = new DropDown.from_strings ({ "1s", "2s", "3s", "5s", "8s" });
        drop_ss_sec.focusable = false;
        drop_ss_sec.tooltip_text = "Slideshow interval (seconds)";
        drop_ss_sec.selected = 2;
        drop_ss_sec.notify["selected"].connect (() => {
            uint si = drop_ss_sec.selected;
            if (si < ss_secs.length) slideshow_seconds = ss_secs[si];
        });

        top_bar.append (btn_slideshow);
        top_bar.append (btn_ken_burns);
        top_bar.append (drop_ss_sec);
        top_bar.append (btn_info);
        top_bar.append (btn_details);
        top_bar.append (new Separator (Orientation.VERTICAL));
        top_bar.append (btn_print);
        top_bar.append (btn_copy);
        top_bar.append (btn_open_with);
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

        details_scroll = new ScrolledWindow ();
        details_scroll.set_policy (PolicyType.NEVER, PolicyType.AUTOMATIC);
        details_scroll.width_request = 340;
        details_scroll.visible = false;

        var det_box = new Box (Orientation.VERTICAL, 8);
        det_box.margin_top = 12;
        det_box.margin_bottom = 12;
        det_box.margin_start = 14;
        det_box.margin_end = 14;

        lbl_details_body = new Label ("");
        lbl_details_body.use_markup = true;
        lbl_details_body.wrap = true;
        lbl_details_body.wrap_mode = Pango.WrapMode.WORD_CHAR;
        lbl_details_body.xalign = 0.0f;
        lbl_details_body.selectable = true;
        det_box.append (lbl_details_body);

        details_scroll.set_child (det_box);
        center_box.append (new Separator (Orientation.VERTICAL));
        center_box.append (details_scroll);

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
        current_pixbuf = decode_full_pixbuf (m);
        if (current_pixbuf != null && (m.width <= 0 || m.height <= 0)) { m.width = current_pixbuf.width; m.height = current_pixbuf.height; }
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
        lbl_exif.label = @"$(m.width) × $(m.height) px  ·  $(m.exif_summary)  ·  $(m.get_formatted_capture_date ())";
        update_details_panel (m);

        drawing_area.queue_draw ();
        if (!drawing_area.has_focus) drawing_area.grab_focus ();
    }
    private Gdk.Pixbuf? decode_full_pixbuf (MediaItem m) {
        try {
            if (m.jpeg_path != null && FileUtils.test (m.jpeg_path, FileTest.EXISTS)) {
                var raw = m.jpeg_path.down ().has_suffix (".svg") ? new Gdk.Pixbuf.from_file_at_scale (m.jpeg_path, 1280, 1280, true) : new Gdk.Pixbuf.from_file (m.jpeg_path);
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

    public void print_current_image () {
        if (current_pixbuf == null) return;
        Gdk.Pixbuf print_pb = current_pixbuf;
        string job_title = "PhotoView Image";
        if (current_index >= 0 && current_index < items.length) {
            job_title = items[current_index].get_display_filename ();
            if (items[current_index].jpeg_path != null && items[current_index].jpeg_path.down ().has_suffix (".svg")) {
                try { print_pb = new Gdk.Pixbuf.from_file_at_scale (items[current_index].jpeg_path, 4096, 4096, true); } catch (Error e) {}
            }
        }
        // Zplostit pripadny alfa kanal (PNG/SVG) na cisty RGB obraz s bilym pozadim pro plnou kompatibilitu s CUPS
        if (print_pb.has_alpha) {
            var flat = print_pb.composite_color_simple (print_pb.width, print_pb.height, Gdk.InterpType.BILINEAR, 255, 16, 0xffffffffU, 0xffffffffU);
            if (flat != null) print_pb = flat;
        }
        var op = new PrintOperation ();
        active_print_op = op;
        op.done.connect ((res) => { active_print_op = null; });
        op.set_job_name (job_title);
        op.set_use_full_page (false);
        op.set_allow_async (true);
        op.set_n_pages (1);
        op.set_unit (Unit.POINTS);
        op.set_embed_page_setup (true);
        var ps = new PageSetup ();
        ps.set_orientation (print_pb.width > print_pb.height ? PageOrientation.LANDSCAPE : PageOrientation.PORTRAIT);
        op.set_default_page_setup (ps);
        op.draw_page.connect ((ctx, page_nr) => {
            var cr = ctx.get_cairo_context ();
            double pw = ctx.get_width ();
            double ph = ctx.get_height ();
            double iw = (double) print_pb.width;
            double ih = (double) print_pb.height;
            double scale = double.min (pw / iw, ph / ih);
            double ox = (pw - iw * scale) / 2.0;
            double oy = (ph - ih * scale) / 2.0;
            cr.save ();
            cr.translate (ox, oy);
            cr.scale (scale, scale);
            Gdk.cairo_set_source_pixbuf (cr, print_pb, 0, 0);
            cr.get_source ().set_filter (Cairo.Filter.BILINEAR);
            cr.paint ();
            cr.restore ();
        });
        try {
            op.run (PrintOperationAction.PRINT_DIALOG, this.get_root () as Gtk.Window);
        } catch (Error e) { active_print_op = null; }
    }

    public void start_slideshow (bool ken_burns) {
        if (items.length <= 1) {
            btn_slideshow.active = false;
            btn_ken_burns.active = false;
            return;
        }
        active_is_ken_burns = ken_burns;
        reset_view ();
        slide_start_us = get_monotonic_time ();

        if (anim_timer_id == 0) {
            anim_timer_id = Timeout.add (16, () => {
                if (!btn_slideshow.active && !btn_ken_burns.active) {
                    anim_timer_id = 0;
                    return false;
                }
                double elapsed_sec = (get_monotonic_time () - slide_start_us) / 1000000.0;
                if (elapsed_sec >= (double) slideshow_seconds) {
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

    public void toggle_details_panel () {
        btn_details.active = !btn_details.active;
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

            double kb_progress = (elapsed / (double) slideshow_seconds).clamp (0.0, 1.0);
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
        else if (keyval == Gdk.Key.s || keyval == Gdk.Key.S) { btn_slideshow.active = !btn_slideshow.active; return true; }
        else if (keyval == Gdk.Key.b || keyval == Gdk.Key.B) { btn_ken_burns.active = !btn_ken_burns.active; return true; }
        else if (keyval == Gdk.Key.space || keyval == Gdk.Key.Page_Down) {
            if (current_index + 1 < items.length) load_index (current_index + 1, false);
            return true;
        } else if (keyval == Gdk.Key.BackSpace || keyval == Gdk.Key.Page_Up) {
            if (current_index > 0) load_index (current_index - 1, false);
            return true;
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

    private void update_details_panel (MediaItem m) {
        var sb = new StringBuilder ();
        string fname = Markup.escape_text (m.get_display_filename ());
        string fdir = Markup.escape_text (m.folder_path);
        string fmt = (m.raw_path != null && m.jpeg_path != null) ? "RAW + JPEG" : (m.raw_path != null ? "RAW" : ((m.jpeg_path != null && m.jpeg_path.down ().has_suffix (".svg")) ? "SVG" : "JPEG"));
        string stars = "";
        for (int i = 0; i < m.rating; i++) stars += "★";
        if (stars == "") stars = "None";

        sb.append (@"<span size='large'><b>$fname</b></span>

");
        sb.append (@"<b>Folder:</b> <span alpha='80%'>$fdir</span>
");
        sb.append (@"<b>Format:</b> $fmt · $(m.width) × $(m.height) px
");
        sb.append (@"<b>Capture:</b> $(Markup.escape_text (m.get_formatted_capture_date ()))
");
        sb.append (@"<b>Rating:</b> <span foreground='#F5C211'>$stars</span>
");

        string? main_p = m.jpeg_path ?? m.raw_path;
        string size_str = "";
        if (m.jpeg_path != null && FileUtils.test (m.jpeg_path, FileTest.EXISTS)) {
            try {
                var fi = File.new_for_path (m.jpeg_path).query_info ("standard::size", FileQueryInfoFlags.NONE);
                size_str += @"JPG: %.2f MB".printf (fi.get_size () / (1024.0 * 1024.0));
            } catch (Error e) {}
        }
        if (m.raw_path != null && FileUtils.test (m.raw_path, FileTest.EXISTS)) {
            try {
                var fi = File.new_for_path (m.raw_path).query_info ("standard::size", FileQueryInfoFlags.NONE);
                if (size_str != "") size_str += " · ";
                size_str += @"RAW: %.2f MB".printf (fi.get_size () / (1024.0 * 1024.0));
            } catch (Error e) {}
        }

        sb.append ("
<b>Full EXIF &amp; File Details</b>
");
        if (size_str != "") sb.append (@"<span alpha='85%'>File Size: $size_str</span>
");

        if (main_p != null) {
            try {
                var meta = new GExiv2.Metadata ();
                meta.open_path (main_p);
                string? cam = meta.try_get_tag_interpreted_string ("Exif.Image.Model");
                string? lens = meta.try_get_tag_interpreted_string ("Exif.Photo.LensModel") ?? meta.try_get_tag_interpreted_string ("Exif.CanonCs.LensType");
                string? foc = meta.try_get_tag_interpreted_string ("Exif.Photo.FocalLength");
                string? exp = meta.try_get_tag_interpreted_string ("Exif.Photo.ExposureTime");
                string? fnum = meta.try_get_tag_interpreted_string ("Exif.Photo.FNumber");
                string? iso = meta.try_get_tag_interpreted_string ("Exif.Photo.ISOSpeedRatings");
                string? prog = meta.try_get_tag_interpreted_string ("Exif.Photo.ExposureProgram");
                string? ev = meta.try_get_tag_interpreted_string ("Exif.Photo.ExposureBiasValue");
                string? met = meta.try_get_tag_interpreted_string ("Exif.Photo.MeteringMode");
                string? wb = meta.try_get_tag_interpreted_string ("Exif.Photo.WhiteBalance");
                string? fl = meta.try_get_tag_interpreted_string ("Exif.Photo.Flash");
                string? cs = meta.try_get_tag_interpreted_string ("Exif.Photo.ColorSpace");
                string? sw = meta.try_get_tag_interpreted_string ("Exif.Image.Software");

                if (cam != null && cam != "") sb.append (@"<span alpha='85%'>Camera: $(Markup.escape_text (cam))</span>
");
                if (lens != null && lens != "") sb.append (@"<span alpha='85%'>Lens: $(Markup.escape_text (lens))</span>
");
                if (foc != null && foc != "") sb.append (@"<span alpha='85%'>Focal Length: $(Markup.escape_text (foc))</span>
");
                if ((exp != null && exp != "") || (fnum != null && fnum != "") || (iso != null && iso != "")) {
                    sb.append (@"<span alpha='85%'>Exposure: $(Markup.escape_text (exp ?? "-")) · $(Markup.escape_text (fnum ?? "-")) · ISO $(Markup.escape_text (iso ?? "-"))</span>
");
                }
                if ((prog != null && prog != "") || (ev != null && ev != "") || (met != null && met != "")) {
                    sb.append (@"<span alpha='85%'>Program / Metering: $(Markup.escape_text (prog ?? "-")) · $(Markup.escape_text (ev ?? "0 EV")) · $(Markup.escape_text (met ?? "-"))</span>
");
                }
                if ((wb != null && wb != "") || (fl != null && fl != "") || (cs != null && cs != "")) {
                    sb.append (@"<span alpha='85%'>Optics / Color: WB: $(Markup.escape_text (wb ?? "-")) · Flash: $(Markup.escape_text (fl ?? "-")) · $(Markup.escape_text (cs ?? "-"))</span>
");
                }

                double lon = 0.0, lat = 0.0, alt = 0.0;
                if (meta.get_gps_info (out lon, out lat, out alt) && (lat != 0.0 || lon != 0.0)) {
                    char[] b1 = new char[double.DTOSTR_BUF_SIZE];
                    char[] b2 = new char[double.DTOSTR_BUF_SIZE];
                    sb.append (@"<span alpha='85%'>GPS: $(lat.format (b1, "%.5f")), $(lon.format (b2, "%.5f"))</span>\n");
                    if (alt.is_finite () && alt.abs () > 0.01) {
                        char[] b3 = new char[double.DTOSTR_BUF_SIZE];
                        sb.append (@"<span alpha='85%'>Altitude: $(alt.format (b3, "%.0f")) m a.s.l.</span>\n");
                    }
                }
                if (sw != null && sw != "") sb.append (@"<span alpha='85%'>Software: $(Markup.escape_text (sw))</span>
");

                string[]? htags = meta.try_get_tag_multiple ("Xmp.lr.hierarchicalSubject");
                string[]? ftags = meta.try_get_tag_multiple ("Xmp.dc.subject");
                string[]? show_tags = (htags != null && htags.length > 0) ? htags : ftags;
                if (show_tags != null && show_tags.length > 0) {
                    sb.append ("
<b>Embedded Keywords / Tags</b>
");
                    foreach (string t in show_tags) {
                        sb.append (@"<span alpha='85%'>• $(Markup.escape_text (t.replace ("|", " / ")))</span>
");
                    }
                }
            } catch (Error e) {}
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
                if (items.length <= 1 || dy.abs () < 0.01) return true;
                int64 now = get_monotonic_time ();
                if (now - last_wheel_us < 65000) return true;
                if (dy > 0) {
                    if (current_index + 1 < items.length) {
                        last_wheel_us = now;
                        load_index (current_index + 1, false);
                    }
                } else if (dy < 0) {
                    if (current_index > 0) {
                        last_wheel_us = now;
                        load_index (current_index - 1, false);
                    }
                }
                return true;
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
            if ((btn == 1 || btn == 3) && n_press == 2) {
                if (btn == 3) btn_exposure_mode.active = !btn_exposure_mode.active;
                zoom_level = 1.0;
                pan_x = 0.0;
                pan_y = 0.0;
                drag_last_x = 0.0;
                drag_last_y = 0.0;
                drawing_area.queue_draw ();
            } else if (btn == 2) {
                btn_zoom_mode.active = !btn_zoom_mode.active;
            } else if (btn == 3 && n_press == 1) {
                btn_exposure_mode.active = !btn_exposure_mode.active;
            }
        });
        drawing_area.add_controller (click);
    }
}

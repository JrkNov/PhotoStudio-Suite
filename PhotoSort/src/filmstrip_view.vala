using Gtk;
using Adw;

private class LoadedStripItem : Object {
    public PhotoPair pair;
    public Gdk.Pixbuf? thumb;
    public int current_num;
    public int total_num;
}

public class FilmstripView : Box {
    private ScrolledWindow scroll_win;
    private ListBox list_box;
    private ProgressBar progress_bar;
    private Label lbl_counter;

    private PhotoPair[] pairs = {};
    private int selected_index = -1;
    private uint load_generation = 0;
    private string cache_base_dir;
    private bool suppress_select_signal = false;
    private double vp_x = 0.0;
    private double vp_y = 0.0;
    private double vp_w = 1.0;
    private double vp_h = 1.0;

    public signal void selection_changed (int index);
    public signal void folder_loaded (PhotoPair[] all_pairs);
    public signal void viewport_pan_requested (double cx, double cy);
    public signal void viewport_zoom_requested (double factor);

    public FilmstripView () {
        Object (orientation: Orientation.VERTICAL, spacing: 0);

        cache_base_dir = Path.build_filename (Environment.get_user_cache_dir (), "photosort");
        DirUtils.create_with_parents (cache_base_dir, 0755);

        // Horní ukazatel průběhu a počtu snímků v pásu
        var top_info = new Box (Orientation.VERTICAL, 4);
        top_info.margin_top = 8;
        top_info.margin_bottom = 6;
        top_info.margin_start = 10;
        top_info.margin_end = 10;

        lbl_counter = new Label ("Ready");
        lbl_counter.halign = Align.START;
        lbl_counter.add_css_class ("dim-label");

        progress_bar = new ProgressBar ();
        progress_bar.visible = false;

        top_info.append (lbl_counter);
        top_info.append (progress_bar);
        this.append (top_info);
        this.append (new Separator (Orientation.HORIZONTAL));

        // Jednosloupcový seznam miniatur
        scroll_win = new ScrolledWindow ();
        scroll_win.set_policy (PolicyType.NEVER, PolicyType.AUTOMATIC);
        scroll_win.vexpand = true;
        scroll_win.hexpand = true;

        list_box = new ListBox ();
        list_box.selection_mode = SelectionMode.SINGLE;
        list_box.add_css_class ("navigation-sidebar");
        scroll_win.set_child (list_box);
        this.append (scroll_win);

        list_box.row_selected.connect ((row) => {
            if (suppress_select_signal) return;
            if (row != null) {
                int idx = row.get_index ();
                update_label_styles (idx);
                selection_changed (idx);
            }
        });
    }

    public PhotoPair[] get_pairs () {
        return pairs;
    }

    public int get_selected_index () {
        return selected_index;
    }

        public void select_index (int idx, bool scroll_to) {
        if (idx < 0 || idx >= pairs.length) return;
        int prev_idx = selected_index;
        selected_index = idx;
        update_label_styles (idx);
        if (prev_idx >= 0 && prev_idx < pairs.length && prev_idx != idx && pairs[prev_idx].thumb_overlay != null) {
            pairs[prev_idx].thumb_overlay.can_target = false;
            pairs[prev_idx].thumb_overlay.queue_draw ();
        }
        if (pairs[idx].thumb_overlay != null) {
            pairs[idx].thumb_overlay.can_target = (vp_w < 0.995 || vp_h < 0.995);
            pairs[idx].thumb_overlay.queue_draw ();
        }

        var row = list_box.get_row_at_index (idx);
        if (row != null) {
            suppress_select_signal = true;
            list_box.select_row (row);
            suppress_select_signal = false;
            if (scroll_to) {
                Idle.add (() => {
                    center_row_in_viewport (row);
                    return false;
                });
            }
        }
    }

    private void center_row_in_viewport (ListBoxRow row) {
        Graphene.Rect bounds;
        if (!row.compute_bounds (list_box, out bounds)) return;

        var vadj = scroll_win.get_vadjustment ();
        double viewport_h = vadj.get_page_size ();
        double row_center = bounds.origin.y + bounds.size.height / 2.0;
        double target_val = (row_center - viewport_h / 2.0).clamp (0.0, double.max (0.0, vadj.get_upper () - viewport_h));
        vadj.set_value (target_val);
    }


    public void update_viewport_rect (int idx, double x, double y, double w, double h) {
        if (idx != selected_index) return;
        if (Math.fabs (vp_x - x) < 0.002 && Math.fabs (vp_y - y) < 0.002 && Math.fabs (vp_w - w) < 0.002 && Math.fabs (vp_h - h) < 0.002) return;
        vp_x = x; vp_y = y; vp_w = w; vp_h = h;
        if (idx >= 0 && idx < pairs.length && pairs[idx].thumb_overlay != null) {
            pairs[idx].thumb_overlay.can_target = (vp_w < 0.995 || vp_h < 0.995);
            pairs[idx].thumb_overlay.queue_draw ();
        }
    }

    public void refresh_item_visuals (int idx) {
        if (idx >= 0 && idx < pairs.length) {
            if (pairs[idx].thumb_overlay != null) {
                pairs[idx].thumb_overlay.queue_draw ();
            }
        }
        update_counter_label ();
    }

    public void remove_indices_from_ui (int[] sorted_desc_indices) {
        foreach (int idx in sorted_desc_indices) {
            var row = list_box.get_row_at_index (idx);
            if (row != null) {
                list_box.remove (row);
            }
            PhotoPair[] next_arr = {};
            for (int i = 0; i < pairs.length; i++) {
                if (i != idx) next_arr += pairs[i];
            }
            pairs = next_arr;
        }
        update_counter_label ();
    }
    public void load_folder (string folder_path) {
        load_generation++;
        uint current_gen = load_generation;

        pairs = {};
        selected_index = -1;

        Widget? child = list_box.get_first_child ();
        while (child != null) {
            var next = child.get_next_sibling ();
            list_box.remove (child);
            child = next;
        }

        lbl_counter.label = "Scanning folder...";
        progress_bar.visible = true;
        progress_bar.fraction = 0.0;

        string dir_hash = Checksum.compute_for_string (ChecksumType.MD5, folder_path);
        string folder_cache_dir = Path.build_filename (cache_base_dir, dir_hash);
        DirUtils.create_with_parents (folder_cache_dir, 0755);

        new Thread<void> ("sort-scanner", () => {
            var map = new HashTable<string, PhotoPair> (str_hash, str_equal);
            var keys_order = new GenericArray<string> ();
            string[] raw_exts = { ".cr2", ".cr3", ".nef", ".arw", ".orf", ".rw2", ".raf", ".dng", ".pef", ".srw" };

            try {
                var dir = Dir.open (folder_path, 0);
                string? name = null;
                while ((name = dir.read_name ()) != null) {
                    string lower = name.down ();
                    int dot = name.last_index_of_char ('.');
                    if (dot <= 0) continue;

                    string base_n = name.substring (0, dot);
                    string ext = lower.substring (dot);
                    bool is_jpg = (ext == ".jpg" || ext == ".jpeg");
                    bool is_raw = (ext in raw_exts);
                    if (!is_jpg && !is_raw) continue;

                    PhotoPair? p = map.lookup (base_n);
                    if (p == null) {
                        p = new PhotoPair (base_n);
                        map.insert (base_n, p);
                        keys_order.add (base_n);
                    }
                    string full = Path.build_filename (folder_path, name);
                    if (is_jpg) p.jpeg_path = full;
                    else if (is_raw) p.raw_path = full;
                }
            } catch (Error e) {
                warning ("Folder read error: %s", e.message);
            }

            keys_order.sort ((a, b) => strcmp (a.collate_key_for_filename (), b.collate_key_for_filename ()));

            // Zobrazujeme pouze záznamy, které mají JPEG (jak jsi zadal)
            PhotoPair[] valid_pairs = {};
            foreach (string k in keys_order) {
                var p = map.lookup (k);
                if (p != null && p.jpeg_path != null) {
                    valid_pairs += p;
                }
            }

            int total = valid_pairs.length;
            if (total == 0) {
                Idle.add (() => {
                    if (current_gen != load_generation) return false;
                    lbl_counter.label = "No JPEG photos found.";
                    progress_bar.visible = false;
                    folder_loaded ({});
                    return false;
                });
                return;
            }

            for (int i = 0; i < total; i++) {
                if (current_gen != load_generation) return;

                var p = valid_pairs[i];
                string jpg = p.jpeg_path;
                string fname = Path.get_basename (jpg);
                string cache_file = Path.build_filename (folder_cache_dir, fname + ".jpg");

                Gdk.Pixbuf? thumb = null;
                try {
                    if (FileUtils.test (cache_file, FileTest.EXISTS)) {
                        thumb = new Gdk.Pixbuf.from_file (cache_file);
                    } else {
                        var raw = new Gdk.Pixbuf.from_file_at_scale (jpg, 300, 300, true);
                        thumb = raw.apply_embedded_orientation () ?? raw;
                        thumb.save (cache_file, "jpeg", "quality", "82");
                    }
                } catch (Error e) {}

                read_exif_and_rating (p);

                var item = new LoadedStripItem ();
                item.pair = p;
                item.thumb = thumb;
                item.current_num = i + 1;
                item.total_num = total;

                Idle.add (() => {
                    if (current_gen != load_generation) return false;
                    append_strip_row (item);
                    return false;
                });
            }
        });
    }

    private void read_exif_and_rating (PhotoPair p) {
        string? xmp_p = p.find_existing_xmp_path ();
        int xmp_rating = -1;
        if (xmp_p != null) {
            try {
                var xm = new GExiv2.Metadata ();
                xm.open_path (xmp_p);
                long xr = xm.try_get_tag_long ("Xmp.xmp.Rating");
                if (xr <= 0 && !xm.has_tag ("Xmp.xmp.Rating")) xr = xm.try_get_tag_long ("Exif.Image.Rating");
                if (xr >= 0 && xr <= 5) xmp_rating = (int) xr;
            } catch (Error e) {}
        }
        if (p.jpeg_path == null && p.raw_path == null) return;
        int w = 0, h = 0;
        Gdk.Pixbuf.get_file_info (p.jpeg_path, out w, out h);
        p.width = w;
        p.height = h;

        string? meta_src = (p.raw_path != null && FileUtils.test (p.raw_path, FileTest.EXISTS)) ? p.raw_path : p.jpeg_path;
        if (meta_src == null) { if (xmp_rating >= 0) p.rating = xmp_rating; return; }
        try {
            var meta = new GExiv2.Metadata ();
            meta.open_path (meta_src);

            var orient = meta.try_get_orientation ();
            if (orient == GExiv2.Orientation.ROT_90 || orient == GExiv2.Orientation.ROT_270) {
                p.width = h;
                p.height = w;
            }

            if (xmp_rating >= 0) {
                p.rating = xmp_rating;
            } else {
                long r = meta.try_get_tag_long ("Xmp.xmp.Rating");
                if (r <= 0) r = meta.try_get_tag_long ("Exif.Image.Rating");
                if (r > 0 && r <= 5) p.rating = (int) r;
            }

            double focal = meta.try_get_focal_length ();
            double fnum = meta.try_get_fnumber ();
            int iso = meta.try_get_iso_speed ();
            int exp_nom = 0, exp_den = 0;
            meta.try_get_exposure_time (out exp_nom, out exp_den);

            string[] parts = {};
            if (focal > 0) parts += @"%.0f mm".printf (focal);
            if (exp_nom > 0 && exp_den > 0) parts += @"$exp_nom/$exp_den s";
            if (fnum > 0) parts += @"f/%.1f".printf (fnum);
            if (iso > 0) parts += @"ISO $iso";
            if (parts.length > 0) p.exif_summary = string.joinv (" · ", parts);
        } catch (Error e) {}
    }

    private void append_strip_row (LoadedStripItem data) {
        var p = data.pair;
        var card = new Box (Orientation.VERTICAL, 4);
        card.margin_top = 6;
        card.margin_bottom = 6;
        card.margin_start = 8;
        card.margin_end = 8;

        // Překryv: obrázek miniatury + dole vykreslené žluté hvězdičky s černým okrajem
        var overlay = new Overlay ();
        var pic = new Picture ();
        pic.can_shrink = true;
        pic.content_fit = ContentFit.CONTAIN;
        pic.height_request = 185;
        if (data.thumb != null) {
            pic.set_paintable (Gdk.Texture.for_pixbuf (data.thumb));
        }
        overlay.set_child (pic);

        var stars_area = new DrawingArea ();
        stars_area.hexpand = true;
        stars_area.vexpand = true;
        stars_area.can_target = false;
        stars_area.set_draw_func ((area, cr, w, h) => {
            bool is_sel = (selected_index >= 0 && selected_index < pairs.length && pairs[selected_index] == p);
            if (is_sel && (vp_w < 0.995 || vp_h < 0.995) && p.width > 0 && p.height > 0) {
                double ir = (double) p.width / (double) p.height;
                double ar = (double) w / (double) h;
                double iw = (ir > ar) ? (double) w : (double) h * ir;
                double ih = (ir > ar) ? (double) w / ir : (double) h;
                double ix = ((double) w - iw) / 2.0;
                double iy = ((double) h - ih) / 2.0;

                double rx = ix + vp_x * iw;
                double ry = iy + vp_y * ih;
                double rw = vp_w * iw;
                double rh = vp_h * ih;

                cr.save ();
                cr.set_source_rgba (0.0, 0.0, 0.0, 0.52);
                cr.rectangle (ix, iy, iw, ih);
                cr.rectangle (rx, ry, rw, rh);
                cr.set_fill_rule (Cairo.FillRule.EVEN_ODD);
                cr.fill ();

                cr.set_source_rgba (0.0, 0.0, 0.0, 0.85);
                cr.set_line_width (2.4);
                cr.rectangle (rx, ry, rw, rh);
                cr.stroke ();

                cr.set_source_rgba (0.95, 0.95, 0.95, 0.95);
                cr.set_line_width (1.2);
                cr.rectangle (rx, ry, rw, rh);
                cr.stroke ();
                cr.restore ();
            }
            cr.save ();
            cr.translate (0.0, (double) h - 28.0);
            draw_stars_badge (cr, w, 28, p.rating);
            cr.restore ();
        });
        void pan_from_thumb_xy (double mx, double my) {
            int w = stars_area.get_width ();
            int h = stars_area.get_height ();
            if (w <= 10 || h <= 10 || p.width <= 0 || p.height <= 0) return;
            double ir = (double) p.width / (double) p.height;
            double ar = (double) w / (double) h;
            double iw = (ir > ar) ? (double) w : (double) h * ir;
            double ih = (ir > ar) ? (double) w / ir : (double) h;
            double ix = ((double) w - iw) / 2.0;
            double iy = ((double) h - ih) / 2.0;
            double cx = ((mx - ix) / iw).clamp (0.0, 1.0);
            double cy = ((my - iy) / ih).clamp (0.0, 1.0);
            viewport_pan_requested (cx, cy);
        }

        var thumb_click = new GestureClick ();
        thumb_click.button = 1;
        thumb_click.set_propagation_phase (PropagationPhase.CAPTURE);
        thumb_click.pressed.connect ((n_press, x, y) => {
            if (selected_index >= 0 && selected_index < pairs.length && pairs[selected_index] == p && (vp_w < 0.995 || vp_h < 0.995)) {
                thumb_click.set_state (EventSequenceState.CLAIMED);
                pan_from_thumb_xy (x, y);
            }
        });
        stars_area.add_controller (thumb_click);

        var thumb_drag = new GestureDrag ();
        thumb_drag.button = 1;
        thumb_drag.set_propagation_phase (PropagationPhase.CAPTURE);
        double start_x = 0.0, start_y = 0.0;
        thumb_drag.drag_begin.connect ((x, y) => {
            start_x = x; start_y = y;
            if (selected_index >= 0 && selected_index < pairs.length && pairs[selected_index] == p && (vp_w < 0.995 || vp_h < 0.995)) {
                thumb_drag.set_state (EventSequenceState.CLAIMED);
                pan_from_thumb_xy (x, y);
            }
        });
        thumb_drag.drag_update.connect ((ox, oy) => {
            if (selected_index >= 0 && selected_index < pairs.length && pairs[selected_index] == p && (vp_w < 0.995 || vp_h < 0.995)) {
                pan_from_thumb_xy (start_x + ox, start_y + oy);
            }
        });
        stars_area.add_controller (thumb_drag);

        var thumb_scroll = new EventControllerScroll (EventControllerScrollFlags.VERTICAL);
        thumb_scroll.set_propagation_phase (PropagationPhase.CAPTURE);
        thumb_scroll.scroll.connect ((dx, dy) => {
            if (selected_index >= 0 && selected_index < pairs.length && pairs[selected_index] == p && (vp_w < 0.995 || vp_h < 0.995)) {
                viewport_zoom_requested ((dy < 0) ? 1.18 : (1.0 / 1.18));
                return true;
            }
            return false;
        });
        stars_area.add_controller (thumb_scroll);

        overlay.add_overlay (stars_area);
        p.thumb_overlay = stars_area;

        string disp_name = p.get_display_file ();
        if (p.raw_path != null) disp_name += @" + $(p.get_raw_ext ())";

        var lbl = new Label (null);
        lbl.ellipsize = Pango.EllipsizeMode.END;
        lbl.set_markup (@"<span size='85%' alpha='75%'>$(Markup.escape_text (disp_name))</span>");
        p.thumb_label = lbl;

        card.append (overlay);
        card.append (lbl);

        pairs += p;
        list_box.append (card);

        if (data.current_num == 1) {
            select_index (0, false);
            selection_changed (0);
        }

        if (data.current_num < data.total_num) {
            progress_bar.visible = true;
            progress_bar.fraction = (double) data.current_num / (double) data.total_num;
            lbl_counter.label = @"Loading: $(data.current_num) / $(data.total_num)";
        } else {
            progress_bar.visible = false;
            update_counter_label ();
            folder_loaded (pairs);
        }
    }

    private void draw_stars_badge (Cairo.Context cr, int w, int h, int rating) {
        if (rating <= 0) return;
        double star_r = 8.5;
        double spacing = 20.0;
        double total_w = (rating - 1) * spacing;
        double start_x = w / 2.0 - total_w / 2.0;
        double cy = h / 2.0;

        for (int i = 0; i < rating; i++) {
            double cx = start_x + i * spacing;
            build_star_path (cr, cx, cy, star_r, star_r * 0.44);
            cr.set_source_rgb (1.0, 0.84, 0.0); // Sytě žlutá výplň
            cr.fill_preserve ();
            cr.set_source_rgb (0.0, 0.0, 0.0); // Ostrý černý okraj
            cr.set_line_width (1.6);
            cr.stroke ();
        }
    }

    public static void build_star_path (Cairo.Context cr, double cx, double cy, double outer_r, double inner_r) {
        cr.new_path ();
        for (int i = 0; i < 10; i++) {
            double angle = -Math.PI / 2.0 + i * (Math.PI / 5.0);
            double r = (i % 2 == 0) ? outer_r : inner_r;
            double x = cx + Math.cos (angle) * r;
            double y = cy + Math.sin (angle) * r;
            if (i == 0) cr.move_to (x, y);
            else cr.line_to (x, y);
        }
        cr.close_path ();
    }

    private void update_label_styles (int active_idx) {
        for (int i = 0; i < pairs.length; i++) {
            var p = pairs[i];
            if (p.thumb_label == null) continue;
            string disp = p.get_display_file ();
            if (p.raw_path != null) disp += @" + $(p.get_raw_ext ())";
            string esc = Markup.escape_text (disp);
            if (i == active_idx) {
                p.thumb_label.set_markup (@"<span size='90%' weight='bold'>$esc</span>");
            } else {
                p.thumb_label.set_markup (@"<span size='85%' alpha='75%'>$esc</span>");
            }
        }
    }

    private void update_counter_label () {
        int rated = 0;
        for (int i = 0; i < pairs.length; i++) {
            if (pairs[i].rating > 0) rated++;
        }
        lbl_counter.label = @"Photos: $(pairs.length) · Rated (★): $rated · Unrated: $(pairs.length - rated)";
    }
}

using Gtk;
using Adw;

public class LighttableView : Box {
    private FlowBox grid;
    private Label lbl_folder;
    private DropDown filter_drop;
    private DropDown format_drop;
    private DropDown rating_drop;
    private ProgressBar export_bar;
    private Label lbl_status;
    private Box thumb_info_box;
    private Gtk.Spinner thumb_spinner;
    private Label lbl_thumb_info;
    private ProgressBar thumb_bar;
    private int thumb_total = 0;
    private int thumb_done = 0;
    private uint folder_gen = 0;
    private uint thumb_job_gen = 0;
    private Mutex gexiv2_mtx = Mutex ();

    private LabItem[] items = {};
    private LabItem? style_clipboard = null;
    public string current_folder { get; private set; default = ""; }

    public signal void open_in_darkroom (LabItem[] all_items, int index);
    public signal void folder_opened (string folder_path);

    public LighttableView () {
        Object (orientation: Orientation.HORIZONTAL, spacing: 0);

        var left_box = new Box (Orientation.VERTICAL, 0);
        left_box.hexpand = true;

        var toolbar = new Box (Orientation.HORIZONTAL, 8);
        toolbar.margin_top = 8;
        toolbar.margin_bottom = 8;
        toolbar.margin_start = 12;
        toolbar.margin_end = 12;

        lbl_folder = new Label ("No folder opened");
        lbl_folder.halign = Align.START;
        lbl_folder.hexpand = true;
        lbl_folder.ellipsize = Pango.EllipsizeMode.START;
        lbl_folder.add_css_class ("heading");

        string[] f_opts = { "All Photos", "Edited Only", "Unedited Only" };
        filter_drop = new DropDown.from_strings (f_opts);
        filter_drop.notify["selected"].connect (() => { Idle.add (() => { rebuild_grid (); return false; }); });

        var btn_sel_all = new Button.with_label ("Select All");
        btn_sel_all.add_css_class ("flat");
        btn_sel_all.clicked.connect (() => grid.select_all ());

        thumb_info_box = new Box (Orientation.HORIZONTAL, 6);
        thumb_info_box.valign = Align.CENTER;
        thumb_info_box.visible = false;
        thumb_spinner = new Gtk.Spinner ();
        lbl_thumb_info = new Label ("");
        lbl_thumb_info.add_css_class ("caption");
        thumb_bar = new ProgressBar ();
        thumb_bar.valign = Align.CENTER;
        thumb_bar.width_request = 100;
        thumb_info_box.append (thumb_spinner);
        thumb_info_box.append (lbl_thumb_info);
        thumb_info_box.append (thumb_bar);

        toolbar.append (lbl_folder);
        toolbar.append (thumb_info_box);
        format_drop = new DropDown.from_strings ({ "All Formats", "RAW Only", "JPEG Only" });
        format_drop.notify["selected"].connect (() => { Idle.add (() => { rebuild_grid (); return false; }); });
        rating_drop = new DropDown.from_strings ({ "All Ratings", "Unrated (0)", "1+ ★", "2+ ★", "3+ ★", "4+ ★", "5 ★", "Rejected (✕)" });
        rating_drop.notify["selected"].connect (() => { Idle.add (() => { rebuild_grid (); return false; }); });
        toolbar.append (filter_drop);
        toolbar.append (format_drop);
        toolbar.append (rating_drop);
        toolbar.append (btn_sel_all);

        var scroll = new ScrolledWindow ();
        scroll.vexpand = true;
        scroll.hexpand = true;

        grid = new FlowBox ();
        grid.valign = Align.START;
        grid.halign = Align.FILL;
        grid.min_children_per_line = 3;
        grid.max_children_per_line = 12;
        grid.selection_mode = SelectionMode.MULTIPLE;
        grid.activate_on_single_click = false;
        grid.column_spacing = 5;
        grid.row_spacing = 5;
        grid.margin_top = 10;
        grid.margin_bottom = 10;
        grid.margin_start = 12;
        grid.margin_end = 12;
        grid.homogeneous = true;
        grid.child_activated.connect ((child) => {
            int idx = child.get_index ();
            var vis = get_filtered_items ();
            if (idx >= 0 && idx < vis.length) {
                open_in_darkroom (vis, idx);
            }
        });

        scroll.set_child (grid);
        left_box.append (toolbar);
        left_box.append (new Separator (Orientation.HORIZONTAL));
        left_box.append (scroll);

        var right_panel = new Box (Orientation.VERTICAL, 10);
        right_panel.width_request = 340;
        right_panel.hexpand = false;
        right_panel.halign = Align.END;
        right_panel.hexpand = false;
        right_panel.margin_top = 12;
        right_panel.margin_bottom = 12;
        right_panel.margin_start = 12;
        right_panel.margin_end = 12;

        var lbl_hist = new Label ("<b>History Stack (Batch Style)</b>");
        lbl_hist.use_markup = true;
        lbl_hist.halign = Align.START;

        var btn_copy = new Button.with_label ("Copy Style from Selected");
        btn_copy.clicked.connect (() => copy_style_selected ());

        var btn_paste = new Button.with_label ("Paste Style to Selected");
        btn_paste.clicked.connect (() => paste_style_selected ());

        var btn_reset = new Button.with_label ("Reset Selected Edits");
        btn_reset.clicked.connect (() => reset_selected_edits ());

        var lbl_exp = new Label ("<b>Batch Export to JPEG</b>");
        lbl_exp.use_markup = true;
        lbl_exp.halign = Align.START;

        var btn_export = new Button.with_label ("Export… (Ctrl+E)");
        btn_export.add_css_class ("suggested-action");
        btn_export.clicked.connect (() => batch_export_selected ());

        export_bar = new ProgressBar ();
        export_bar.visible = false;

        lbl_status = new Label ("Ready.");
        lbl_status.wrap = true;
        lbl_status.max_width_chars = 34;
        lbl_status.wrap_mode = Pango.WrapMode.WORD_CHAR;
        lbl_status.max_width_chars = 28;
        lbl_status.ellipsize = Pango.EllipsizeMode.END;
        lbl_status.halign = Align.START;
        lbl_status.halign = Align.START;
        lbl_status.wrap = true;
        lbl_status.add_css_class ("dim-label");

        right_panel.append (lbl_hist);
        right_panel.append (btn_copy);
        right_panel.append (btn_paste);
        var btn_spaste = new Button.with_label ("Selective Paste Modules…");
        btn_spaste.clicked.connect (() => selective_paste_selected ());
        right_panel.append (btn_spaste);
        right_panel.append (btn_reset);
        right_panel.append (new Separator (Orientation.HORIZONTAL));
        right_panel.append (lbl_exp);
        right_panel.append (btn_export);
        right_panel.append (export_bar);
        right_panel.append (lbl_status);

        this.append (left_box);
        this.append (new Separator (Orientation.VERTICAL));
        this.append (right_panel);
    }

    public LabItem[] get_all_items () { return items; }
    public void select_all_items () { grid.select_all (); grid.grab_focus (); }

    public void load_folder (string dir_path, string? auto_open_file = null) {
        current_folder = dir_path;
        lbl_folder.label = dir_path;
        string[] exts = { ".cr2", ".cr3", ".nef", ".arw", ".dng", ".orf", ".rw2", ".raf", ".pef", ".srw", ".jpg", ".jpeg", ".png" };
        string[] paths = {};
        try {
            var d = Dir.open (dir_path, 0);
            string? name = null;
            while ((name = d.read_name ()) != null) {
                if (name.has_prefix (".")) continue;
                string full = Path.build_filename (dir_path, name);
                if (FileUtils.test (full, FileTest.IS_DIR)) continue;
                int dot = name.last_index_of_char ('.');
                if (dot <= 0) continue;
                string ext = name.substring (dot).down ();
                if (ext in exts) paths += full;
            }
        } catch (Error e) {}

        for (int a = 0; a < paths.length - 1; a++) {
            for (int b = a + 1; b < paths.length; b++) {
                if (strcmp (paths[a], paths[b]) > 0) { string tmp = paths[a]; paths[a] = paths[b]; paths[b] = tmp; }
            }
        }
        folder_gen++;
        uint my_gen = folder_gen;
        thumb_total = 0;
        thumb_done = 0;
        if (paths.length > 0) {
            thumb_info_box.visible = true;
            thumb_spinner.start ();
            lbl_thumb_info.label = @"Scanning: 0 / $(paths.length)";
            thumb_bar.fraction = 0.0;
        }
        items = {};
        rebuild_grid ();
        folder_opened (dir_path);
        lbl_status.label = @"Scanning $(paths.length) photo(s)…";

        string[] scan_paths = paths;
        string? auto_f = auto_open_file;
        new Thread<void> ("lt-folder-scan", () => {
            LabItem[] loaded = new LabItem[scan_paths.length];
            int focus_idx = -1;
            for (int i = 0; i < scan_paths.length; i++) {
                if (folder_gen != my_gen) return;
                gexiv2_mtx.lock (); loaded[i] = new LabItem (scan_paths[i]); gexiv2_mtx.unlock ();
                if (auto_f != null && scan_paths[i] == auto_f) focus_idx = i;
                if ((i + 1) % 8 == 0 || i + 1 == scan_paths.length) {
                    int done_n = i + 1;
                    int tot_n = scan_paths.length;
                    Idle.add (() => {
                        if (folder_gen != my_gen) return false;
                        lbl_thumb_info.label = @"Scanning: $(done_n) / $(tot_n)";
                        thumb_bar.fraction = (double) done_n / (double) tot_n;
                        return false;
                    });
                }
            }
            Idle.add (() => {
                if (folder_gen != my_gen) return false;
                items = loaded;
                thumb_spinner.stop ();
                thumb_info_box.visible = false;
                rebuild_grid ();
                lbl_status.label = @"Loaded $(items.length) photo(s).";
                load_initial_thumbs_async (items, my_gen);
                if (focus_idx >= 0) {
                    open_in_darkroom (items, focus_idx);
                }
                return false;
            });
        });
    }

    private LabItem[] get_filtered_items () {
        uint mode = filter_drop.selected;
        LabItem[] res = {};
        foreach (var it in items) {
            if (mode == 1 && !it.is_edited) continue;
            if (mode == 2 && it.is_edited) continue;
            uint fmt_f = (format_drop != null) ? format_drop.selected : 0;
            if (fmt_f == 1 && !it.is_raw) continue;
            if (fmt_f == 2 && it.is_raw) continue;
            uint rf = (rating_drop != null) ? rating_drop.selected : 0;
            if (rf == 1 && it.rating != 0) continue;
            if (rf == 2 && it.rating < 1) continue;
            if (rf == 3 && it.rating < 2) continue;
            if (rf == 4 && it.rating < 3) continue;
            if (rf == 5 && it.rating < 4) continue;
            if (rf == 6 && it.rating < 5) continue;
            if (rf == 7 && it.rating != -1) continue;
            res += it;
        }
        return res;
    }

    public void rebuild_grid (string? focus_path = null) {
        var prev_sel = get_selected_items ();
        var sw = grid.get_parent () as ScrolledWindow;
        if (sw == null && grid.get_parent () != null) sw = grid.get_parent ().get_parent () as ScrolledWindow;
        double saved_v = (sw != null) ? sw.vadjustment.value : 0.0;
        string? keep_path = focus_path;
        string keep_base = "";
        int keep_orig_idx = -1;
        if (keep_path == null) {
            var cur_sel = get_selected_items ();
            if (cur_sel.length > 0) {
                keep_path = cur_sel[0].file_path;
                keep_base = cur_sel[0].base_name;
            }
        }
        if (keep_path != null) {
            for (int oi = 0; oi < items.length; oi++) {
                if (items[oi].file_path == keep_path) {
                    keep_orig_idx = oi;
                    if (keep_base == "") keep_base = items[oi].base_name;
                    break;
                }
            }
        }
        foreach (var item in items) { item.card_pic = null; item.card_rating = null; }
        grid.unselect_all ();
        grid.remove_all ();
        var vis = get_filtered_items ();
        foreach (var it in vis) {
            var card = new Box (Orientation.VERTICAL, 3);
            card.width_request = 186;
            card.hexpand = true;
            card.height_request = 212;
            card.hexpand = false;
            card.vexpand = false;
            card.halign = Align.CENTER;
            card.valign = Align.START;
            card.margin_top = 10; card.margin_bottom = 4;
            card.margin_start = 2; card.margin_end = 2;

            var pic_frame = new Overlay ();
            var bg_slot = new DrawingArea ();
            bg_slot.set_size_request (198, 136);
            pic_frame.set_child (bg_slot);
            var pic = new Picture ();
            pic.set_size_request (198, 136);
            pic.hexpand = true; pic.vexpand = true;
            pic.can_shrink = true;
            pic.content_fit = ContentFit.CONTAIN;
            pic_frame.add_overlay (pic);
            it.card_pic = pic;
            load_card_thumb (it, pic);

            var top_badges = new Box (Orientation.HORIZONTAL, 4);
            var lbl_type = new Label (it.is_raw ? "RAW" : "JPG");
            lbl_type.add_css_class ("caption");
            top_badges.append (lbl_type);

            if (it.is_edited) {
                var lbl_ed = new Label ("● Edited");
                lbl_ed.add_css_class ("caption");
                lbl_ed.add_css_class ("accent");
                top_badges.append (lbl_ed);
            }

            var lbl_name = new Label (it.file_name);
            lbl_name.ellipsize = Pango.EllipsizeMode.MIDDLE;
            lbl_name.add_css_class ("caption");

            var rw = new RatingWidget (it.rating, 132, 20);
            rw.halign = Align.CENTER;
            it.card_rating = rw;
            rw.rating_chosen.connect ((nr) => {
                it.write_rating (nr);
                rw.rating = it.rating;
                rw.queue_draw ();
                sync_paired_rating_in_grid (it);
                if (rating_drop.selected != 0) rebuild_grid (it.file_path);
            });
            card.append (pic_frame);
            card.append (rw);
            card.append (top_badges);
            card.append (lbl_name);
            if (it.exif_tooltip != "") card.tooltip_text = it.exif_tooltip;
            var fbc = new FlowBoxChild ();
            fbc.set_child (card);
            grid.append (fbc);
            foreach (var s in prev_sel) {
                if (s == it) {
                    var last = grid.get_last_child () as FlowBoxChild;
                    if (last != null) grid.select_child (last);
                    break;
                }
            }
        }
        bool focused_keep = false;
        if (keep_path != null) {
            var vis_after = get_filtered_items ();
            int target_k = -1;
            for (int k = 0; k < vis_after.length; k++) {
                if (vis_after[k].file_path == keep_path) { target_k = k; break; }
            }
            if (target_k < 0 && keep_base != "") {
                for (int k = 0; k < vis_after.length; k++) {
                    if (vis_after[k].base_name == keep_base) { target_k = k; break; }
                }
            }
            if (target_k < 0 && keep_orig_idx >= 0) {
                int best_next = int.MAX, best_prev = -1, prev_k = -1;
                for (int k = 0; k < vis_after.length; k++) {
                    for (int oi = 0; oi < items.length; oi++) {
                        if (items[oi].file_path == vis_after[k].file_path) {
                            if (oi > keep_orig_idx && oi < best_next) { best_next = oi; target_k = k; }
                            if (oi < keep_orig_idx && oi > best_prev) { best_prev = oi; prev_k = k; }
                            break;
                        }
                    }
                }
                if (target_k < 0) target_k = prev_k;
            }
            if (target_k >= 0) {
                int k = target_k;
                if (true) {
                    var sel_child = grid.get_child_at_index (k);
                    if (sel_child != null) {
                        grid.unselect_all ();
                        grid.select_child (sel_child);
                        focused_keep = true;
                        var target_c = sel_child;
                        Idle.add (() => {
                            if (target_c.get_parent () == grid) {
                                target_c.grab_focus ();
                                if (sw != null) {
                                    Graphene.Rect bounds = Graphene.Rect.zero ();
                                    if (target_c.compute_bounds (grid, out bounds)) {
                                        double vh = sw.vadjustment.page_size;
                                        double max_v = double.max (0.0, sw.vadjustment.upper - vh);
                                        double target_v = (bounds.origin.y + bounds.size.height * 0.5 - vh * 0.5).clamp (0.0, max_v);
                                        sw.vadjustment.value = target_v;
                                    }
                                }
                            }
                            return false;
                        });
                    }
                }
            }
        }
        if (!focused_keep) {
            var first_c = grid.get_child_at_index (0);
            Idle.add (() => {
                if (first_c != null && first_c.get_parent () == grid) first_c.grab_focus ();
                if (sw != null && saved_v > 0.0) sw.vadjustment.value = saved_v;
                return false;
            });
        }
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

    private static bool is_thumb_cache_fresh (string sidecar_p, string cache_p) {
        if (!FileUtils.test (cache_p, FileTest.EXISTS)) return false;
        try {
            var fs = File.new_for_path (sidecar_p).query_info (FileAttribute.TIME_MODIFIED, FileQueryInfoFlags.NONE);
            var fc = File.new_for_path (cache_p).query_info (FileAttribute.TIME_MODIFIED, FileQueryInfoFlags.NONE);
            return fc.get_attribute_uint64 (FileAttribute.TIME_MODIFIED) >= fs.get_attribute_uint64 (FileAttribute.TIME_MODIFIED);
        } catch (Error e) { return false; }
    }

    private void load_card_thumb (LabItem it, Picture pic) {
        if (it.thumb_texture != null) {
            pic.paintable = it.thumb_texture;
            return;
        }
        string cp = it.get_cached_thumb_path ();
        string ref_p = FileUtils.test (it.get_sidecar_path (), FileTest.EXISTS) ? it.get_sidecar_path () : it.file_path;
        if (is_thumb_cache_fresh (ref_p, cp)) {
            try {
                var cpb = new Gdk.Pixbuf.from_file (cp);
                it.thumb_texture = Gdk.Texture.for_pixbuf (cpb);
                pic.paintable = it.thumb_texture;
                return;
            } catch (Error e) {}
        }
    }

    private void load_initial_thumbs_async (LabItem[] list, uint my_gen) {
        if (list.length == 0) return;
        LabItem[] queue = list;
        uint t_gen = ++thumb_job_gen;
        thumb_total = 0; thumb_done = 0;
        update_thumb_progress (queue.length, 0);
        new Thread<void> ("lt-init-thumbs", () => {
            for (int i = 0; i < queue.length; i++) {
                if (folder_gen != my_gen || thumb_job_gen != t_gen) return;
                var it = queue[i];
                Gdk.Pixbuf? pb = null;
                if (it.thumb_texture == null) {
                    string cp = it.get_cached_thumb_path ();
                    if (FileUtils.test (it.get_sidecar_path (), FileTest.EXISTS)) {
                        if (is_thumb_cache_fresh (it.get_sidecar_path (), cp)) {
                            try { pb = new Gdk.Pixbuf.from_file (cp); } catch (Error e) {}
                        }
                        if (pb == null) {
                            it.sync_layers_to_params ();
                            PhotoLabEngine.Params ep = it.params;
                            ep.ai_denoise_mode = 0;
                            double mc1 = double.max (0.05, double.min (ep.crop_w, ep.crop_h)); int req_e = ep.crop_enabled ? ((mc1 < 0.40) ? 0 : (int) (420.0 / mc1).clamp (420, 2600)) : 380;
                            var sbuf = PhotoLabEngine.ImageBuffer.load_with_params (it.file_path, req_e, it.resolve_effective_orientation (), ref ep, false);
                            if (sbuf != null) {
                                int sw = sbuf.get_width (), sh = sbuf.get_height (), ow = 0, oh = 0;
                                uint8[] bgra = new uint8[sw * sh * 4];
                                if (sbuf.process_to_bgra (ref ep, bgra, out ow, out oh) && ow > 0 && oh > 0) {
                                    pb = new Gdk.Pixbuf (Gdk.Colorspace.RGB, false, 8, ow, oh);
                                    unowned uint8[] dst = pb.get_pixels ();
                                    int rs = pb.rowstride;
                                    for (int y = 0; y < oh; y++) for (int x = 0; x < ow; x++) {
                                        int si = (y * ow + x) * 4, di = y * rs + x * 3;
                                        dst[di] = bgra[si + 2]; dst[di + 1] = bgra[si + 1]; dst[di + 2] = bgra[si];
                                    }
                                    try { pb.save (cp, "jpeg", "quality", "85"); } catch (Error e) {}
                                }
                            }
                        }
                    } else if (!it.is_raw) {
                        try {
                            pb = new Gdk.Pixbuf.from_file_at_scale (it.file_path, 640, 480, true);
                            pb = rotate_pixbuf_by_exif (pb, it.file_path);
                        } catch (Error e) {}
                    } else {
                        if (is_thumb_cache_fresh (it.file_path, cp)) {
                            try { pb = new Gdk.Pixbuf.from_file (cp); } catch (Error e) {}
                        }
                        if (pb == null) {
                            it.sync_layers_to_params ();
                            PhotoLabEngine.Params rp = it.params;
                            rp.ai_denoise_mode = 0;
                            var rbuf = PhotoLabEngine.ImageBuffer.load_with_params (it.file_path, 380, it.resolve_effective_orientation (), ref rp, false);
                            if (rbuf != null) {
                                if (it.auto_agx_pending) {
                                    PhotoLabEngine.Params.compute_auto_agx (rbuf, ref it.params);
                                    it.auto_agx_pending = false;
                                    rp = it.params;
                                    rp.ai_denoise_mode = 0;
                                }
                                int rw = rbuf.get_width (), rh = rbuf.get_height (), ow = 0, oh = 0;
                                uint8[] bgra = new uint8[rw * rh * 4];
                                if (rbuf.process_to_bgra (ref rp, bgra, out ow, out oh) && ow > 0 && oh > 0) {
                                    pb = new Gdk.Pixbuf (Gdk.Colorspace.RGB, false, 8, ow, oh);
                                    unowned uint8[] dst = pb.get_pixels ();
                                    int rs = pb.rowstride;
                                    for (int y = 0; y < oh; y++) for (int x = 0; x < ow; x++) {
                                        int si = (y * ow + x) * 4, di = y * rs + x * 3;
                                        dst[di] = bgra[si + 2]; dst[di + 1] = bgra[si + 1]; dst[di + 2] = bgra[si];
                                    }
                                    try { pb.save (cp, "jpeg", "quality", "85"); } catch (Error e) {}
                                }
                            }
                        }
                    }
                }
                Gdk.Pixbuf? ready_pb = pb;
                Idle.add (() => {
                    if (folder_gen != my_gen || thumb_job_gen != t_gen) return false;
                    if (ready_pb != null) {
                        it.thumb_texture = Gdk.Texture.for_pixbuf (ready_pb);
                        if (it.card_pic != null && it.card_pic.get_parent () != null) it.card_pic.set_paintable (it.thumb_texture);
                    }
                    update_thumb_progress (0, 1);
                    return false;
                });
            }
        });
    }

    private LabItem[] get_selected_items () {
        var vis = get_filtered_items ();
        LabItem[] sel = {};
        grid.selected_foreach ((fb, child) => {
            int idx = child.get_index ();
            if (idx >= 0 && idx < vis.length) sel += vis[idx];
        });
        return sel;
    }

    private void update_thumb_progress (int add_total, int add_done) {
        thumb_total += add_total;
        thumb_done += add_done;
        if (thumb_total <= 0 || thumb_done >= thumb_total) {
            thumb_total = 0;
            thumb_done = 0;
            thumb_spinner.stop ();
            thumb_info_box.visible = false;
        } else {
            thumb_info_box.visible = true;
            thumb_spinner.start ();
            lbl_thumb_info.label = @"Thumbnails: $(thumb_done + 1) / $(thumb_total)";
            thumb_bar.fraction = ((double) thumb_done / (double) thumb_total).clamp (0.0, 1.0);
        }
    }

    private void render_thumbs_async (LabItem[] list) {
        if (list.length == 0) return;
        LabItem[] queue = list;
        uint my_gen = folder_gen;
        uint t_gen = ++thumb_job_gen;
        thumb_total = 0; thumb_done = 0;
        update_thumb_progress (queue.length, 0);
        new Thread<void> ("lt-render-thumbs", () => {
            for (int i = 0; i < queue.length; i++) {
                if (folder_gen != my_gen || thumb_job_gen != t_gen) return;
                var it = queue[i];
                it.sync_layers_to_params ();
                PhotoLabEngine.Params p = it.params;
                p.ai_denoise_mode = 0;
                double mc2 = double.max (0.05, double.min (p.crop_w, p.crop_h)); int req_e2 = p.crop_enabled ? ((mc2 < 0.40) ? 0 : (int) (420.0 / mc2).clamp (420, 2600)) : 380;
                var small_buf = PhotoLabEngine.ImageBuffer.load_with_params (it.file_path, req_e2, it.resolve_effective_orientation (), ref p, false);
                Gdk.Pixbuf? ready_pb = null;
                if (small_buf != null) {
                    if (it.is_raw && it.auto_agx_pending) {
                        PhotoLabEngine.Params.compute_auto_agx (small_buf, ref it.params);
                        it.auto_agx_pending = false;
                        p = it.params;
                        p.ai_denoise_mode = 0;
                    }
                    int w = small_buf.get_width ();
                    int h = small_buf.get_height ();
                    uint8[] bgra = new uint8[w * h * 4];
                    int ow = 0, oh = 0;
                    if (small_buf.process_to_bgra (ref p, bgra, out ow, out oh) && ow > 0 && oh > 0) {
                        var pb = new Gdk.Pixbuf (Gdk.Colorspace.RGB, false, 8, ow, oh);
                        unowned uint8[] dst = pb.get_pixels ();
                        int rs = pb.rowstride;
                        for (int y = 0; y < oh; y++) {
                            for (int x = 0; x < ow; x++) {
                                int si = (y * ow + x) * 4;
                                int di = y * rs + x * 3;
                                dst[di] = bgra[si + 2];
                                dst[di + 1] = bgra[si + 1];
                                dst[di + 2] = bgra[si];
                            }
                        }
                        try { pb.save (it.get_cached_thumb_path (), "jpeg", "quality", "85"); } catch (Error e) {}
                        ready_pb = pb;
                    }
                }
                bool is_last = (i + 1 == queue.length);
                Idle.add (() => {
                    if (folder_gen != my_gen || thumb_job_gen != t_gen) return false;
                    if (ready_pb != null) {
                        it.thumb_texture = Gdk.Texture.for_pixbuf (ready_pb);
                        if (it.card_pic != null && it.card_pic.get_parent () != null) it.card_pic.set_paintable (it.thumb_texture);
                    }
                    update_thumb_progress (0, 1);
                    if (is_last) {
                        int qlen = queue.length;
                        lbl_status.label = @"Done — updated $qlen photo(s).";
                        Timeout.add (4000, () => {
                            if (lbl_status != null && lbl_status.label.has_prefix ("Done")) lbl_status.label = "Ready.";
                            return false;
                        });
                        if (filter_drop.selected != 0) rebuild_grid ();
                    }
                    return false;
                });
            }
        });
    }

    private void copy_style_selected () {
        var sel = get_selected_items ();
        if (sel.length == 0) { lbl_status.label = "Select 1 photo to copy style."; return; }
        sel[0].sync_layers_to_params ();
        style_clipboard = sel[0];
        StyleClipboard.source_item = sel[0];
        lbl_status.label = @"Copied style from $(sel[0].file_name).";
    }

    private void paste_style_selected () {
        var src = StyleClipboard.source_item ?? style_clipboard;
        if (src == null) { lbl_status.label = "Clipboard is empty."; return; }
        var sel = get_selected_items ();
        if (sel.length == 0) { lbl_status.label = "Select target photo(s) first."; return; }
        bool[] all_mods = { true, true, true, true, true, true, true, true, true, true, true };
        LabItem[] updated = {};
        foreach (var it in sel) {
            if (it == src) continue;
            StyleClipboard.apply_to_item (src, it, all_mods, true);
            it.thumb_texture = null;
            FileUtils.unlink (it.get_cached_thumb_path ());
            updated += it;
        }
        rebuild_grid ();
        render_thumbs_async (updated);
        lbl_status.label = @"Pasted style to $(updated.length) photo(s).";
    }

    private void selective_paste_selected () {
        var sel = get_selected_items ();
        var src = StyleClipboard.source_item ?? style_clipboard;
        if (src == null || sel.length == 0) { lbl_status.label = "Copy style first, then select target photo(s)."; return; }
        var dlg = new CopyModulesDialog (this.get_root () as Gtk.Window, @"Selective Paste to $(sel.length) Photo(s)", "Apply to Selected");
        dlg.applied.connect ((mods, masks) => {
            LabItem[] updated = {};
            foreach (var dst in sel) {
                if (dst == src) continue;
                StyleClipboard.apply_to_item (src, dst, mods, masks);
                dst.thumb_texture = null;
                FileUtils.unlink (dst.get_cached_thumb_path ());
                updated += dst;
            }
            rebuild_grid ();
            render_thumbs_async (updated);
            lbl_status.label = @"Selectively pasted modules to $(updated.length) photo(s).";
        });
        dlg.present ();
    }

    private void reset_selected_edits () {
        var sel = get_selected_items ();
        if (sel.length == 0) { lbl_status.label = "Select photo(s) to reset."; return; }
        foreach (var it in sel) {
            it.reset_to_defaults (null);
            it.is_edited = false;
            it.thumb_texture = null;
            FileUtils.unlink (it.get_cached_thumb_path ());
            FileUtils.unlink (it.get_sidecar_path ());
        }
        rebuild_grid ();
        render_thumbs_async (sel);
        lbl_status.label = @"Reset $(sel.length) photo(s).";
    }


    private void batch_export_selected () {
        var sel = get_selected_items ();
        if (sel.length == 0) { lbl_status.label = "Select photo(s) to export."; return; }
        var dlg = new ExportDialog (this.get_root () as Gtk.Window, sel);
        dlg.present ();
    }


    private void sync_paired_rating_in_grid (LabItem src) {
        string sdir = Path.get_dirname (src.file_path);
        for (int j = 0; j < items.length; j++) {
            if (items[j] != src && items[j].base_name == src.base_name && Path.get_dirname (items[j].file_path) == sdir) {
                items[j].rating = src.rating;
                if (items[j].card_rating != null && items[j].card_rating.get_parent () != null) {
                    items[j].card_rating.rating = src.rating;
                    items[j].card_rating.queue_draw ();
                }
            }
        }
    }

    public bool handle_key_event (uint keyval) {
        int rnum = -1;
        if (keyval == Gdk.Key.@0 || keyval == Gdk.Key.KP_0) rnum = 0;
        else if (keyval == Gdk.Key.@1 || keyval == Gdk.Key.KP_1) rnum = 1;
        else if (keyval == Gdk.Key.@2 || keyval == Gdk.Key.KP_2) rnum = 2;
        else if (keyval == Gdk.Key.@3 || keyval == Gdk.Key.KP_3) rnum = 3;
        else if (keyval == Gdk.Key.@4 || keyval == Gdk.Key.KP_4) rnum = 4;
        else if (keyval == Gdk.Key.@5 || keyval == Gdk.Key.KP_5) rnum = 5;
        bool is_rej = (keyval == Gdk.Key.r || keyval == Gdk.Key.R);
        if (rnum == -1 && !is_rej) return false;

        var sel = get_selected_items ();
        if (sel.length == 0) return false;
        foreach (var it in sel) {
            if (is_rej) it.toggle_rejected ();
            else it.apply_rating_shortcut (rnum);
            sync_paired_rating_in_grid (it);
            if (it.card_rating != null && it.card_rating.get_parent () != null) {
                it.card_rating.rating = it.rating;
                it.card_rating.queue_draw ();
            }
        }
        if (rating_drop.selected != 0) rebuild_grid (sel[0].file_path);
        return true;
    }

    public void focus_and_refresh_from_darkroom (string? cur_path) {
        LabItem[] refresh_list = {};
        foreach (var it in items) {
            if (cur_path != null && it.file_path == cur_path) {
                it.thumb_texture = null;
                FileUtils.unlink (it.get_cached_thumb_path ());
                refresh_list += it;
                break;
            }
        }
        foreach (var it in items) {
            if ((cur_path == null || it.file_path != cur_path) && (it.is_edited || FileUtils.test (it.get_sidecar_path (), FileTest.EXISTS))) {
                it.is_edited = true;
                if (!FileUtils.test (it.get_cached_thumb_path (), FileTest.EXISTS)) {
                    it.thumb_texture = null;
                    refresh_list += it;
                }
            }
        }
        rebuild_grid (cur_path);
        if (refresh_list.length > 0) render_thumbs_async (refresh_list);
    }
}

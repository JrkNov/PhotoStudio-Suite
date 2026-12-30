using Gtk;
using Adw;

public class PhotoItem : Object {
    public string file_path { get; set; }
    public string file_name { get; set; }
    public CheckButton checkbox { get; set; }
    public Label title_label { get; set; }
    public int width { get; set; default = 0; }
    public int height { get; set; default = 0; }
    public string capture_date { get; set; default = "-"; }
    public string exif_summary { get; set; default = "-"; }

    public PhotoItem (string path, string name, CheckButton chk, Label lbl) {
        this.file_path = path;
        this.file_name = name;
        this.checkbox = chk;
        this.title_label = lbl;
    }
}

private class LoadedThumbData : Object {
    public string orig_path;
    public string file_name;
    public Gdk.Pixbuf? thumb_pixbuf;
    public int width;
    public int height;
    public string capture_date;
    public string exif_summary;
    public int current_num;
    public int total_num;
}

public class GridViewPage : Box {
    private FlowBox flow_box;
    private Picture preview_pic;
    private Label lbl_filename;
    private Label lbl_resolution;
    private Label lbl_date;
    private Label lbl_exif;
    private Label lbl_dpi;
    private Label lbl_status;
    private ProgressBar progress_bar;

    private DropDown drop_paper;
    private DropDown drop_layout;
    private DropDown drop_orient;
    private CheckButton chk_date;
    private CheckButton chk_exif;
    private Entry entry_watermark;

    private GenericArray<PhotoItem> items = new GenericArray<PhotoItem> ();
    private int selected_index = -1;
    private uint load_generation = 0;
    private Mutex exiv_mutex = Mutex ();
    private string cache_base_dir;

    public signal void open_detail_requested (GenericArray<PhotoItem> all_items, int index);
    public signal void open_print_requested ();

    public GridViewPage () {
        Object (orientation: Orientation.HORIZONTAL, spacing: 0);

        cache_base_dir = Path.build_filename (Environment.get_user_cache_dir (), "photoprint");
        DirUtils.create_with_parents (cache_base_dir, 0755);

        // --- LEVÝ OVLÁDACÍ PANEL (360 px) ---
        var left_scroll = new ScrolledWindow ();
        left_scroll.set_policy (PolicyType.NEVER, PolicyType.AUTOMATIC);
        left_scroll.width_request = 360;
        left_scroll.hexpand = false;

        var left_box = new Box (Orientation.VERTICAL, 10);
        left_box.margin_top = 12;
        left_box.margin_bottom = 12;
        left_box.margin_start = 12;
        left_box.margin_end = 12;

        // Živý náhled vybrané fotky
        var preview_frame = new Frame (null);
        preview_frame.height_request = 220;
        preview_pic = new Picture ();
        preview_pic.can_shrink = true;
        preview_pic.content_fit = ContentFit.CONTAIN;
        preview_frame.set_child (preview_pic);
        left_box.append (preview_frame);

        // Karta s EXIF informacemi a DPI
        lbl_filename = create_info_label ("<b>File:</b> Select a photo...");
        lbl_resolution = create_info_label ("<b>Resolution:</b> ---");
        lbl_date = create_info_label ("<b>Capture Date:</b> ---");
        lbl_exif = create_info_label ("<b>EXIF:</b> ---");
        lbl_dpi = create_info_label ("<b>Theoretical DPI:</b> ---");

        var info_box = new Box (Orientation.VERTICAL, 4);
        info_box.add_css_class ("card");
        var inner_info = new Box (Orientation.VERTICAL, 4);
        inner_info.margin_top = 10;
        inner_info.margin_bottom = 10;
        inner_info.margin_start = 12;
        inner_info.margin_end = 12;
        inner_info.append (lbl_filename);
        inner_info.append (lbl_resolution);
        inner_info.append (lbl_date);
        inner_info.append (lbl_exif);
        inner_info.append (lbl_dpi);
        info_box.append (inner_info);
        left_box.append (info_box);

        left_box.append (create_section_title ("Selection Assistant:"));
        var r1 = new Box (Orientation.HORIZONTAL, 6);
        var b_land = new Button.with_label ("Landscape (+ Square)");
        b_land.hexpand = true;
        b_land.clicked.connect (() => select_by_orientation (true));
        var b_port = new Button.with_label ("Portrait (+ Square)");
        b_port.hexpand = true;
        b_port.clicked.connect (() => select_by_orientation (false));
        r1.append (b_land);
        r1.append (b_port);
        left_box.append (r1);

        var r2 = new Box (Orientation.HORIZONTAL, 6);
        var b_all = new Button.with_label ("Select All");
        b_all.hexpand = true;
        b_all.clicked.connect (() => { for (int i = 0; i < items.length; i++) items[i].checkbox.active = true; update_status_count (); });
        var b_clr = new Button.with_label ("Clear Selection");
        b_clr.hexpand = true;
        b_clr.clicked.connect (() => { for (int i = 0; i < items.length; i++) items[i].checkbox.active = false; update_status_count (); });
        r2.append (b_all);
        r2.append (b_clr);
        left_box.append (r2);

        // Nastavení papíru a rozvržení
        var paper_model = new StringList ({ "10 × 15 cm Paper", "13 × 18 cm Paper", "A4 Paper (21 × 29.7 cm)" });
        drop_paper = new DropDown (paper_model, null);

        var layout_model = new StringList ({ "Fill & Crop (Borderless)", "Fit Entire Photo (White Borders)" });
        drop_layout = new DropDown (layout_model, null);

        var orient_model = new StringList ({ "Landscape", "Portrait" });
        drop_orient = new DropDown (orient_model, null);

        left_box.append (create_section_title ("Paper Format:"));
        left_box.append (drop_paper);
        left_box.append (create_section_title ("Layout Style:"));
        left_box.append (drop_layout);
        left_box.append (create_section_title ("Paper Orientation:"));
        left_box.append (drop_orient);

        // Doplňky tisku
        chk_date = new CheckButton.with_label ("Print Date & Time");
        chk_exif = new CheckButton.with_label ("Print EXIF Metadata");
        entry_watermark = new Entry ();
        entry_watermark.placeholder_text = "Custom Watermark (e.g. © George 2026)";

        left_box.append (create_section_title ("Print Overlays:"));
        left_box.append (chk_date);
        left_box.append (chk_exif);
        left_box.append (entry_watermark);

        // Stavový řádek, ProgressBar a akční tlačítko
        lbl_status = new Label ("Ready");
        lbl_status.halign = Align.START;
        lbl_status.add_css_class ("dim-label");
        left_box.append (lbl_status);

        progress_bar = new ProgressBar ();
        progress_bar.visible = false;
        left_box.append (progress_bar);

        var btn_preview = new Button.with_label ("PRINT PREVIEW");
        btn_preview.add_css_class ("suggested-action");
        btn_preview.add_css_class ("pill");
        btn_preview.height_request = 42;
        btn_preview.clicked.connect (() => open_print_requested ());
        left_box.append (btn_preview);

        left_scroll.set_child (left_box);
        this.append (left_scroll);
        this.append (new Separator (Orientation.VERTICAL));

        // --- PRAVÁ STRANA: KOMPAKTNÍ MŘÍŽKA VĚTŠÍCH NÁHLEDŮ ---
        var right_scroll = new ScrolledWindow ();
        right_scroll.set_policy (PolicyType.NEVER, PolicyType.AUTOMATIC);
        right_scroll.hexpand = true;
        right_scroll.vexpand = true;

        flow_box = new FlowBox ();
        flow_box.valign = Align.START;
        flow_box.homogeneous = true;
        flow_box.max_children_per_line = 20;
        flow_box.min_children_per_line = 2;
        flow_box.selection_mode = SelectionMode.SINGLE;
        flow_box.activate_on_single_click = false;
        flow_box.row_spacing = 6;
        flow_box.column_spacing = 6;
        flow_box.margin_top = 8;
        flow_box.margin_bottom = 8;
        flow_box.margin_start = 8;
        flow_box.margin_end = 8;

        right_scroll.set_child (flow_box);
        this.append (right_scroll);

        flow_box.selected_children_changed.connect (() => {
            var selected = flow_box.get_selected_children ();
            if (selected.length () > 0) {
                int idx = selected.data.get_index ();
                select_photo (idx);
            }
        });

        flow_box.child_activated.connect ((child) => {
            open_detail_requested (items, child.get_index ());
        });

        var cfg_init = AppConfig.get_default ();
        drop_paper.selected = (uint) cfg_init.paper_idx.clamp (0, 2);
        drop_layout.selected = (uint) cfg_init.layout_idx.clamp (0, 1);
        drop_orient.selected = (uint) cfg_init.orient_idx.clamp (0, 1);
        drop_paper.notify["selected"].connect (() => { var c = AppConfig.get_default (); c.paper_idx = (int) drop_paper.selected; c.save (); update_dpi_display (); });
        drop_layout.notify["selected"].connect (() => { var c = AppConfig.get_default (); c.layout_idx = (int) drop_layout.selected; c.save (); update_dpi_display (); });
        drop_orient.notify["selected"].connect (() => { var c = AppConfig.get_default (); c.orient_idx = (int) drop_orient.selected; c.save (); update_dpi_display (); });

        var key_ctrl = new EventControllerKey ();
        key_ctrl.key_pressed.connect ((keyval, keycode, state) => {
            if (keyval == Gdk.Key.m || keyval == Gdk.Key.M || keyval == Gdk.Key.@0 || keyval == Gdk.Key.KP_0) {
                if (selected_index >= 0 && selected_index < items.length) {
                    var item = items[selected_index];
                    item.checkbox.active = !item.checkbox.active;
                    update_status_count ();
                    return true;
                }
            }
            return false;
        });
        flow_box.add_controller (key_ctrl);
    }

    public GenericArray<PhotoItem> get_items () {
        return items;
    }

    public int get_selected_index () {
        return selected_index;
    }

    public void focus_photo_at (int idx) {
        if (idx >= 0 && idx < items.length) {
            var child = flow_box.get_child_at_index (idx);
            if (child != null) {
                flow_box.select_child (child);
                child.grab_focus ();
            }
        }
        update_status_count ();
    }

    private Label create_section_title (string text) {
        var lbl = new Label ("<b>" + text + "</b>");
        lbl.use_markup = true;
        lbl.halign = Align.START;
        lbl.margin_top = 4;
        return lbl;
    }

    private Label create_info_label (string markup) {
        var lbl = new Label (markup);
        lbl.use_markup = true;
        lbl.halign = Align.START;
        lbl.ellipsize = Pango.EllipsizeMode.END;
        return lbl;
    }

    public void load_folder (string folder_path) {
        load_generation++;
        uint current_gen = load_generation;

        items = new GenericArray<PhotoItem> ();
        selected_index = -1;
        preview_pic.set_paintable (null);

        Widget? child = flow_box.get_first_child ();
        while (child != null) {
            var next = child.get_next_sibling ();
            flow_box.remove (child);
            child = next;
        }

        lbl_status.label = "Scanning folder...";
        progress_bar.visible = true;
        progress_bar.fraction = 0.0;

        string dir_hash = Checksum.compute_for_string (ChecksumType.MD5, folder_path);
        string folder_cache_dir = Path.build_filename (cache_base_dir, dir_hash);
        DirUtils.create_with_parents (folder_cache_dir, 0755);

                new Thread<void> ("thumb-worker", () => {
            var paths = new GenericArray<string> ();
            try {
                var dir = Dir.open (folder_path, 0);
                string? name = null;
                while ((name = dir.read_name ()) != null) {
                    string lower = name.down ();
                    if (lower.has_suffix (".jpg") || lower.has_suffix (".jpeg") || lower.has_suffix (".png")) {
                        paths.add (Path.build_filename (folder_path, name));
                    }
                }
            } catch (Error e) {
                warning ("Chyba čtení složky: %s", e.message);
            }

            paths.sort ((a, b) => strcmp (a.collate_key_for_filename (), b.collate_key_for_filename ()));
            int total = paths.length;

            if (total == 0) {
                Idle.add (() => {
                    if (current_gen != load_generation) return false;
                    lbl_status.label = "No supported photos found in this folder.";
                    progress_bar.visible = false;
                    return false;
                });
                return;
            }

            for (int i = 0; i < total; i++) {
                if (current_gen != load_generation) return;

                string path = paths[i];
                string fname = Path.get_basename (path);
                int64 mtime = 0;
                try { var fi = File.new_for_path (path).query_info (FileAttribute.TIME_MODIFIED, FileQueryInfoFlags.NONE); mtime = (int64) fi.get_modification_date_time ().to_unix (); } catch (Error e) {}
                string cache_file = Path.build_filename (folder_cache_dir, @"$(fname)_$(mtime).jpg");

                Gdk.Pixbuf? thumb = null;
                try {
                    if (FileUtils.test (cache_file, FileTest.EXISTS)) {
                        thumb = new Gdk.Pixbuf.from_file (cache_file);
                    } else {
                        var raw = new Gdk.Pixbuf.from_file_at_scale (path, 280, 280, true);
                        thumb = raw.apply_embedded_orientation () ?? raw;
                        thumb.save (cache_file, "jpeg", "quality", "82");
                    }
                } catch (Error e) {
                    // Poškozený obrázek přeskočíme
                }

                var data = new LoadedThumbData ();
                data.orig_path = path;
                data.file_name = fname;
                data.thumb_pixbuf = thumb;
                data.current_num = i + 1;
                data.total_num = total;
                extract_metadata_bg (path, data);

                Idle.add (() => {
                    if (current_gen != load_generation) return false;
                    append_ready_card (data);
                    return false;
                });
            }
        });
    }

    private void extract_metadata_bg (string file_path, LoadedThumbData data) {
        exiv_mutex.lock ();
        int w = 0, h = 0;
        Gdk.Pixbuf.get_file_info (file_path, out w, out h);
        data.width = w;
        data.height = h;
        data.capture_date = "-";
        data.exif_summary = "-";

        try {
            var meta = new GExiv2.Metadata ();
            meta.open_path (file_path);

            var orient = meta.try_get_orientation ();
            if (orient == GExiv2.Orientation.ROT_90 || orient == GExiv2.Orientation.ROT_270) {
                data.width = h;
                data.height = w;
            }

            string? dt = meta.try_get_tag_string ("Exif.Photo.DateTimeOriginal")
                      ?? meta.try_get_tag_string ("Exif.Image.DateTime");
            if (dt != null && dt.length >= 16) {
                data.capture_date = dt.substring (0, 16);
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

            if (parts.length > 0) {
                data.exif_summary = string.joinv (" · ", parts);
            }
        } catch (Error e) {
            // PNG nebo obrázek bez EXIFu
        } finally {
            exiv_mutex.unlock ();
        }
    }

    private void append_ready_card (LoadedThumbData data) {
        var card = new Box (Orientation.VERTICAL, 4);
        card.margin_top = 3;
        card.margin_bottom = 3;
        card.margin_start = 3;
        card.margin_end = 3;

        var img = new Image ();
        img.pixel_size = 230;
        if (data.thumb_pixbuf != null) {
            img.set_from_paintable (Gdk.Texture.for_pixbuf (data.thumb_pixbuf));
        } else {
            img.icon_name = "image-missing";
        }

        var bottom_row = new Box (Orientation.HORIZONTAL, 4);
        bottom_row.halign = Align.CENTER;

        var chk = new CheckButton ();
        chk.can_focus = false;
        chk.toggled.connect (() => update_status_count ());

        var lbl = new Label (null);
        lbl.max_width_chars = 24;
        lbl.ellipsize = Pango.EllipsizeMode.END;
        lbl.set_markup (@"<span size='85%' alpha='70%'>$(Markup.escape_text (data.file_name))</span>");

        bottom_row.append (chk);
        bottom_row.append (lbl);

        card.append (img);
        card.append (bottom_row);

        var item = new PhotoItem (data.orig_path, data.file_name, chk, lbl);
        item.width = data.width;
        item.height = data.height;
        item.capture_date = data.capture_date;
        item.exif_summary = data.exif_summary;
        items.add (item);

        flow_box.append (card);

        if (data.current_num == 1) {
            var first_child = flow_box.get_child_at_index (0);
            if (first_child != null) {
                flow_box.select_child (first_child);
                first_child.grab_focus ();
            }
        }
        if (data.current_num < data.total_num) {
            progress_bar.visible = true;
            progress_bar.fraction = (double) data.current_num / (double) data.total_num;
            lbl_status.label = @"Loading: $(data.current_num) / $(data.total_num) photos...";
        } else {
            progress_bar.visible = false;
            update_status_count ();
        }
    }

    private void select_photo (int idx) {
        if (idx < 0 || idx >= items.length) return;
        selected_index = idx;

        for (int i = 0; i < items.length; i++) {
            var it = items[i];
            string escaped = Markup.escape_text (it.file_name);
            if (i == idx) {
                it.title_label.set_markup (@"<span size='90%' weight='bold'>$escaped</span>");
            } else {
                it.title_label.set_markup (@"<span size='85%' alpha='70%'>$escaped</span>");
            }
        }

        var item = items[idx];
        try {
            var pixbuf = new Gdk.Pixbuf.from_file_at_scale (item.file_path, 800, 800, true);
            var oriented = pixbuf.apply_embedded_orientation () ?? pixbuf;
            preview_pic.set_paintable (Gdk.Texture.for_pixbuf (oriented));
        } catch (Error e) {
            preview_pic.set_paintable (null);
        }

        lbl_filename.set_markup (@"<b>File:</b> $(Markup.escape_text (item.file_name))");
        lbl_resolution.set_markup (@"<b>Resolution:</b> $(item.width) × $(item.height) px");
        lbl_date.set_markup (@"<b>Capture Date:</b> $(item.capture_date)");
        lbl_exif.set_markup (@"<b>EXIF:</b> $(item.exif_summary)");
        update_dpi_display ();
    }

    private void update_dpi_display () {
        if (selected_index < 0 || selected_index >= items.length) return;
        var item = items[selected_index];
        if (item.width == 0 || item.height == 0) return;

        double paper_w = 150.0 / 25.4;
        double paper_h = 100.0 / 25.4;
        if (drop_paper.selected == 1) {
            paper_w = 180.0 / 25.4;
            paper_h = 130.0 / 25.4;
        } else if (drop_paper.selected == 2) {
            paper_w = 297.0 / 25.4;
            paper_h = 210.0 / 25.4;
        }

        if (drop_orient.selected == 1) {
            double tmp = paper_w;
            paper_w = paper_h;
            paper_h = tmp;
        }

        double photo_ratio = (double) item.width / (double) item.height;
        double paper_ratio = paper_w / paper_h;
        double dpi = (drop_layout.selected == 0)
            ? ((photo_ratio > paper_ratio) ? item.height / paper_h : item.width / paper_w)
            : ((photo_ratio > paper_ratio) ? item.width / paper_w : item.height / paper_h);

        lbl_dpi.set_markup (@"<b>Theoretical DPI:</b> %.0f DPI".printf (dpi));
    }

    private void select_by_orientation (bool landscape_mode) {
        for (int i = 0; i < items.length; i++) {
            var it = items[i];
            int w = it.width;
            int h = it.height;
            if (w <= 0 || h <= 0) {
                Gdk.Pixbuf.get_file_info (it.file_path, out w, out h);
                it.width = w;
                it.height = h;
            }
            if (w > 0 && h > 0) it.checkbox.active = landscape_mode ? (w >= h) : (h >= w);
        }
        drop_orient.selected = landscape_mode ? 0 : 1;
        update_status_count ();
    }

    private void update_status_count () {
        int marked = 0;
        for (int i = 0; i < items.length; i++) {
            if (items[i].checkbox.active) marked++;
        }
        lbl_status.label = @"Total $(items.length) photos · Marked for print: $marked";
    }

    public PhotoItem[] get_marked_items () {
        PhotoItem[] marked = {};
        for (int i = 0; i < items.length; i++) {
            if (items[i].checkbox.active) {
                marked += items[i];
            }
        }
        return marked;
    }

    public PrintJobSettings get_print_settings () {
        var s = new PrintJobSettings ();
        s.paper_format = (drop_paper.selected == 1) ? "13x18" : (drop_paper.selected == 2 ? "A4" : "10x15");
        s.layout_style = (drop_layout.selected == 0) ? "Fill" : "Fit";
        s.orientation = (drop_orient.selected == 0) ? "Landscape" : "Portrait";
        s.print_date = chk_date.active;
        s.print_exif = chk_exif.active;
        s.watermark_text = entry_watermark.text;
        return s;
    }

    public void move_selection (int delta) {
        if (items.length == 0) return;
        int cur = get_selected_index ();
        if (cur < 0) cur = 0;
        int next = (cur + delta).clamp (0, items.length - 1);
        focus_photo_at (next);
    }

    public void move_selection_row (int row_delta) {
        var first = flow_box.get_child_at_index (0);
        int cell_w = (first != null && first.get_width () > 10) ? first.get_width () : 210;
        int gap = (int) flow_box.column_spacing;
        int cols = int.max (1, (flow_box.get_width () + gap) / (cell_w + gap));
        move_selection (row_delta * cols);
    }

    public void activate_selected () {
        int idx = get_selected_index ();
        if (idx >= 0 && idx < items.length) {
            open_detail_requested (items, idx);
        }
    }
}

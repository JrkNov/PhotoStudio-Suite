using Gtk;
using Adw;

public class ExportDialog : Adw.Window {
    private LabItem[] export_items;
    private Entry folder_entry;
    private Entry prefix_entry;
    private Entry suffix_entry;
    private Label preview_name_lbl;
    private DropDown prof_drop;
    private Entry prof_name_entry;
    private Button btn_prof_del;
    private string[] prof_names = {};
    private string prof_ini_path;
    private bool loading_profile = false;
    private DropDown fmt_drop;
    private SpinButton qual_spin;
    private SpinButton max_w_spin;
    private SpinButton max_h_spin;
    private CheckButton chk_upscale;
    private CheckButton chk_lanczos;
    private DropDown collision_drop;
    private ProgressBar progress_bar;
    private Label status_lbl;
    private Label gpu_lbl;
    private uint gpu_timer_id = 0;
    private Button btn_export;
    private Button btn_cancel;
    private bool cancel_requested = false;
    private bool is_running = false;

    public ExportDialog (Gtk.Window parent, LabItem[] items) {
        Object (
            transient_for: parent,
            modal: true,
            title: items.length == 1 ? "Export Image (1 file)" : @"Batch Export ($(items.length) files)",
            default_width: 1220,
            default_height: 680
        );
        this.export_items = items;

        var tv = new Adw.ToolbarView ();
        var hb = new Adw.HeaderBar ();
        tv.add_top_bar (hb);

        var content = new Box (Orientation.VERTICAL, 14);
        content.margin_top = 14;
        content.margin_bottom = 14;
        content.margin_start = 18;
        content.margin_end = 18;
        var cols_box = new Box (Orientation.HORIZONTAL, 22);
        cols_box.homogeneous = true;
        var col_left = new Box (Orientation.VERTICAL, 12);
        var col_right = new Box (Orientation.VERTICAL, 12);
        cols_box.append (col_left);
        cols_box.append (col_right);
        content.append (cols_box);

        string cfg_dir = Path.build_filename (Environment.get_user_config_dir (), "photolab");
        DirUtils.create_with_parents (cfg_dir, 0755);
        prof_ini_path = Path.build_filename (cfg_dir, "export_profiles.ini");

        /* 0. Ulozene profily exportu (max 10) */
        var grp_prof = new Adw.PreferencesGroup ();
        grp_prof.title = "Export Profiles (max 10)";
        var row_prof = new Adw.ActionRow ();
        row_prof.title = "Profile";
        row_prof.title_lines = 1;
        var pbox = new Box (Orientation.HORIZONTAL, 6);
        pbox.valign = Align.CENTER;
        prof_drop = new DropDown.from_strings ({ "Custom / Current" });
        prof_drop.width_request = 105;
        prof_name_entry = new Entry ();
        prof_name_entry.placeholder_text = "Profile name…";
        prof_name_entry.width_chars = 8;
        var btn_prof_save = new Button.with_label ("Save");
        btn_prof_save.add_css_class ("suggested-action");
        btn_prof_save.clicked.connect (on_save_profile);
        btn_prof_del = new Button.from_icon_name ("user-trash-symbolic");
        btn_prof_del.tooltip_text = "Delete selected profile";
        btn_prof_del.sensitive = false;
        btn_prof_del.clicked.connect (on_delete_profile);
        pbox.append (prof_drop); pbox.append (prof_name_entry); pbox.append (btn_prof_save); pbox.append (btn_prof_del);
        row_prof.add_suffix (pbox);
        grp_prof.add (row_prof);
        col_left.append (grp_prof);

        /* 1. Cilova slozka a pojmenovani */
        var grp_dir = new Adw.PreferencesGroup ();
        grp_dir.title = "Destination &amp; Naming";
        grp_dir.description = "Spaces in Prefix/Suffix are preserved (e.g. Wallpaper  or _BlueTit).";

        var row_dir = new Adw.ActionRow ();
        row_dir.title = "Output Folder";
        var dir_box = new Box (Orientation.HORIZONTAL, 6);
        dir_box.valign = Align.CENTER;
        folder_entry = new Entry ();
        folder_entry.hexpand = true;
        folder_entry.width_chars = 24;
        folder_entry.text = (items.length > 0) ? Path.build_filename (Path.get_dirname (items[0].file_path), "export") : Environment.get_home_dir ();
        var btn_browse = new Button.from_icon_name ("folder-open-symbolic");
        btn_browse.tooltip_text = "Choose output folder";
        btn_browse.clicked.connect (on_browse_folder);
        dir_box.append (folder_entry);
        dir_box.append (btn_browse);
        row_dir.add_suffix (dir_box);
        grp_dir.add (row_dir);

        var row_fix = new Adw.PreferencesRow ();
        var fix_box = new Box (Orientation.HORIZONTAL, 10);
        fix_box.homogeneous = true;
        fix_box.margin_top = 8; fix_box.margin_bottom = 8;
        fix_box.margin_start = 12; fix_box.margin_end = 12;
        var col_p = new Box (Orientation.VERTICAL, 4);
        var lbl_p = new Label ("Prefix"); lbl_p.halign = Align.START; lbl_p.add_css_class ("caption"); lbl_p.add_css_class ("dim-label");
        prefix_entry = new Entry ();
        prefix_entry.placeholder_text = "e.g. Wallpaper ";
        col_p.append (lbl_p); col_p.append (prefix_entry);
        var col_s = new Box (Orientation.VERTICAL, 4);
        var lbl_s = new Label ("Suffix"); lbl_s.halign = Align.START; lbl_s.add_css_class ("caption"); lbl_s.add_css_class ("dim-label");
        suffix_entry = new Entry ();
        suffix_entry.placeholder_text = "e.g. _BlueTit";
        col_s.append (lbl_s); col_s.append (suffix_entry);
        fix_box.append (col_p); fix_box.append (col_s);
        row_fix.set_child (fix_box);
        grp_dir.add (row_fix);

        var row_prev = new Adw.ActionRow ();
        row_prev.title = "Filename Preview";
        preview_name_lbl = new Label ("");
        preview_name_lbl.add_css_class ("caption");
        preview_name_lbl.add_css_class ("dim-label");
        preview_name_lbl.valign = Align.CENTER;
        row_prev.add_suffix (preview_name_lbl);
        grp_dir.add (row_prev);

        var row_col = new Adw.ActionRow ();
        row_col.title = "If File Exists";
        collision_drop = new DropDown.from_strings ({ "Auto-rename (_01, _02…)", "Overwrite existing" });
        collision_drop.valign = Align.CENTER;
        row_col.add_suffix (collision_drop);
        grp_dir.add (row_col);
        col_left.append (grp_dir);

        /* 2. Format a komprese */
        var grp_fmt = new Adw.PreferencesGroup ();
        grp_fmt.title = "Format &amp; Quality";

        var row_fmt = new Adw.ActionRow ();
        row_fmt.title = "File Format";
        fmt_drop = new DropDown.from_strings ({ "JPEG (.jpg)", "PNG (.png)" });
        fmt_drop.valign = Align.CENTER;
        row_fmt.add_suffix (fmt_drop);
        grp_fmt.add (row_fmt);

        var row_q = new Adw.ActionRow ();
        row_q.title = "JPEG Quality (%)";
        qual_spin = new SpinButton.with_range (50, 100, 1);
        qual_spin.value = 92;
        qual_spin.valign = Align.CENTER;
        row_q.add_suffix (qual_spin);
        grp_fmt.add (row_q);

        fmt_drop.notify["selected"].connect (() => {
            if (fmt_drop.selected == 1) {
                row_q.title = "PNG Compression Level (1–9)";
                qual_spin.set_range (1, 9);
                qual_spin.value = 6;
            } else {
                row_q.title = "JPEG Quality (%)";
                qual_spin.set_range (50, 100);
                qual_spin.value = 92;
            }
        });
        col_right.append (grp_fmt);

        /* 3. Velikost platna a resampling */
        var grp_size = new Adw.PreferencesGroup ();
        grp_size.title = "Dimensions &amp; Resampling";
        grp_size.description = "Fits image within bounding box preserving aspect ratio (0 = native resolution).";

        var row_dim = new Adw.ActionRow ();
        row_dim.title = "Max Width × Height (px)";
        var dim_box = new Box (Orientation.HORIZONTAL, 6);
        dim_box.valign = Align.CENTER;
        max_w_spin = new SpinButton.with_range (0, 16000, 100);
        max_w_spin.value = 0;
        var lbl_x = new Label ("×");
        max_h_spin = new SpinButton.with_range (0, 16000, 100);
        max_h_spin.value = 0;
        dim_box.append (max_w_spin);
        dim_box.append (lbl_x);
        dim_box.append (max_h_spin);
        row_dim.add_suffix (dim_box);
        grp_size.add (row_dim);

        var row_up = new Adw.ActionRow ();
        row_up.title = "Allow Upscaling";
        row_up.subtitle = "Enlarge images smaller than target bounding box";
        chk_upscale = new CheckButton ();
        chk_upscale.valign = Align.CENTER;
        row_up.add_suffix (chk_upscale);
        row_up.activatable_widget = chk_upscale;
        grp_size.add (row_up);

        var row_lanc = new Adw.ActionRow ();
        row_lanc.title = "High-Quality Lanczos3 Resampling";
        row_lanc.subtitle = "Recommended for crisp detail when resizing or upscaling";
        chk_lanczos = new CheckButton ();
        chk_lanczos.active = true;
        chk_lanczos.valign = Align.CENTER;
        row_lanc.add_suffix (chk_lanczos);
        row_lanc.activatable_widget = chk_lanczos;
        grp_size.add (row_lanc);
        col_right.append (grp_size);
        prefix_entry.changed.connect (update_name_preview);
        suffix_entry.changed.connect (update_name_preview);
        fmt_drop.notify["selected"].connect (update_name_preview);
        prof_drop.notify["selected"].connect (on_profile_selected);
        reload_profiles (null);
        update_name_preview ();

        /* 4. Prubeh a akcni tlacitka */
        progress_bar = new ProgressBar ();
        progress_bar.show_text = true;
        progress_bar.visible = false;
        content.append (progress_bar);

        var status_row = new Box (Orientation.HORIZONTAL, 12);
        status_lbl = new Label ("All EXIF, ratings, and hierarchical keywords are preserved automatically.");
        status_lbl.add_css_class ("caption");
        status_lbl.add_css_class ("dim-label");
        status_lbl.halign = Align.START;
        status_lbl.hexpand = true;

        gpu_lbl = new Label ("GPU: —");
        gpu_lbl.add_css_class ("caption");
        gpu_lbl.add_css_class ("dim-label");
        gpu_lbl.add_css_class ("numeric");
        gpu_lbl.halign = Align.END;

        status_row.append (status_lbl);
        status_row.append (gpu_lbl);
        content.append (status_row);

        start_gpu_monitor ();
        this.close_request.connect (() => {
            if (gpu_timer_id != 0) { Source.remove (gpu_timer_id); gpu_timer_id = 0; }
            return false;
        });

        var btn_box = new Box (Orientation.HORIZONTAL, 8);
        btn_box.halign = Align.END;
        btn_box.margin_top = 6;
        btn_cancel = new Button.with_label ("Close");
        btn_cancel.clicked.connect (() => {
            if (is_running) {
                cancel_requested = true;
                status_lbl.label = "Cancelling after current image…";
            } else {
                this.close ();
            }
        });
        btn_export = new Button.with_label (items.length == 1 ? "Export Image" : @"Export $(items.length) Images");
        btn_export.add_css_class ("suggested-action");
        btn_export.clicked.connect (start_export);
        btn_box.append (btn_cancel);
        btn_box.append (btn_export);
        content.append (btn_box);

        var scroll = new ScrolledWindow ();
        scroll.set_policy (PolicyType.NEVER, PolicyType.AUTOMATIC);
        scroll.set_child (content);
        tv.set_content (scroll);
        this.set_content (tv);
    }

    private void start_gpu_monitor () {
        update_gpu_once ();
        gpu_timer_id = Timeout.add (900, () => {
            update_gpu_once ();
            return true;
        });
    }

    private void update_gpu_once () {
        if (gpu_lbl == null) return;
        for (int c = 0; c < 4; c++) {
            string sys_p = @"/sys/class/drm/card$(c)/device/gpu_busy_percent";
            if (FileUtils.test (sys_p, FileTest.EXISTS)) {
                try {
                    string val = "";
                    if (FileUtils.get_contents (sys_p, out val)) {
                        gpu_lbl.label = @"GPU: $(val.strip ()) %";
                        return;
                    }
                } catch (Error e) {}
            }
        }
        new Thread<void> ("export-gpu-mon", () => {
            try {
                string out_s = "";
                string err_s = "";
                int st = 0;
                if (Process.spawn_command_line_sync ("nvidia-smi --query-gpu=utilization.gpu --format=csv,noheader,nounits", out out_s, out err_s, out st) && st == 0) {
                    string line = out_s.strip ().split ("
")[0].strip ();
                    if (line.length > 0) {
                        Idle.add (() => {
                            if (gpu_lbl != null) gpu_lbl.label = @"GPU: $(line) %";
                            return false;
                        });
                    }
                }
            } catch (Error e) {}
        });
    }

    private void on_browse_folder () {
        var fd = new FileDialog ();
        fd.title = "Select Export Folder";
        string cur = folder_entry.text.strip ();
        if (cur != "" && FileUtils.test (cur, FileTest.IS_DIR)) {
            fd.initial_folder = File.new_for_path (cur);
        }
        fd.select_folder.begin (this, null, (obj, res) => {
            try {
                var f = fd.select_folder.end (res);
                if (f != null && f.get_path () != null) folder_entry.text = f.get_path ();
            } catch (Error e) {}
        });
    }

    private string resolve_unique_path (string dir, string stem, string ext, bool overwrite) {
        string candidate = Path.build_filename (dir, stem + ext);
        if (overwrite || !FileUtils.test (candidate, FileTest.EXISTS)) return candidate;
        for (int n = 1; n < 9999; n++) {
            string alt = Path.build_filename (dir, "%s_%02d%s".printf (stem, n, ext));
            if (!FileUtils.test (alt, FileTest.EXISTS)) return alt;
        }
        return candidate;
    }

    private static void copy_meta_source (GExiv2.Metadata dst_meta, string src_path) {
        if (!FileUtils.test (src_path, FileTest.EXISTS)) return;
        try {
            var src_meta = new GExiv2.Metadata ();
            src_meta.open_path (src_path);
            foreach (unowned string tag in src_meta.get_exif_tags ()) {
                if (tag == "Exif.Image.Orientation" || tag.has_prefix ("Exif.Thumbnail.") || tag.has_prefix ("Exif.Canon.") || tag.has_prefix ("Exif.Nikon") || tag.has_prefix ("Exif.Sony")) continue;
                string? raw_val = src_meta.try_get_tag_interpreted_string (tag);
                string? val = src_meta.try_get_tag_string (tag);
                bool ok = false;
                if (val != null) {
                    try { ok = dst_meta.try_set_tag_string (tag, val); } catch (Error e) { ok = false; }
                }
                if (!ok && raw_val != null) {
                    try { dst_meta.try_set_tag_string (tag, raw_val); } catch (Error e) {}
                }
            }
            /* Explicitni prenos racionalnich a ciselnych expozicnich tagu (CR3 / RAW -> JPEG) */
            int num = 0, den = 0;
            if (src_meta.get_exposure_time (out num, out den) && num > 0 && den > 0) {
                try { dst_meta.try_set_tag_string ("Exif.Photo.ExposureTime", @"$num/$den"); } catch (Error e) {}
            }
            double fn = src_meta.get_fnumber ();
            if (fn > 0.0) {
                int fn100 = (int) Math.round (fn * 100.0);
                try { dst_meta.try_set_tag_string ("Exif.Photo.FNumber", @"$fn100/100"); } catch (Error e) {}
            }
            int iso = src_meta.get_iso_speed ();
            if (iso > 0) {
                try { dst_meta.try_set_tag_long ("Exif.Photo.ISOSpeedRatings", iso); } catch (Error e) {}
                try { dst_meta.try_set_tag_long ("Exif.Photo.PhotographicSensitivity", iso); } catch (Error e) {}
            }
            double fl = src_meta.get_focal_length ();
            if (fl > 0.0) {
                int fl10 = (int) Math.round (fl * 10.0);
                try { dst_meta.try_set_tag_string ("Exif.Photo.FocalLength", @"$fl10/10"); } catch (Error e) {}
            }
            foreach (unowned string tag in src_meta.get_xmp_tags ()) {
                if (tag == "Xmp.dc.subject" || tag == "Xmp.lr.hierarchicalSubject") continue;
                string? val = src_meta.try_get_tag_string (tag);
                if (val != null) { try { dst_meta.try_set_tag_string (tag, val); } catch (Error e) {} }
            }
            foreach (unowned string tag in src_meta.get_iptc_tags ()) {
                if (tag == "Iptc.Application2.Keywords") continue;
                string? val = src_meta.try_get_tag_string (tag);
                if (val != null) { try { dst_meta.try_set_tag_string (tag, val); } catch (Error e) {} }
            }
            double lat = 0.0, lon = 0.0, alt = 0.0;
            if (src_meta.get_gps_info (out lon, out lat, out alt) && (lat != 0.0 || lon != 0.0)) {
                try { dst_meta.set_gps_info (lon, lat, alt); } catch (Error e) {}
            }
        } catch (Error e) {}
    }

    private static void copy_all_metadata_and_srgb (LabItem it, string dst_path) {
        try {
            var dst_meta = new GExiv2.Metadata ();
            dst_meta.open_path (dst_path);

            int dot = it.file_path.last_index_of_char ('.');
            string base_p = (dot > 0) ? it.file_path.substring (0, dot) : it.file_path;

            /* 1. Zdrojovy soubor (CR3/ARW/NEF/JPG) + pripadny sestersky JPG */
            copy_meta_source (dst_meta, it.file_path);
            string[] side_jpgs = { base_p + ".jpg", base_p + ".JPG", base_p + ".jpeg", base_p + ".JPEG" };
            foreach (unowned string sj in side_jpgs) {
                if (sj != it.file_path && FileUtils.test (sj, FileTest.EXISTS)) {
                    copy_meta_source (dst_meta, sj);
                    break;
                }
            }

            /* 2. XMP sidecar (zapisuje EXIF i XMP tagy upravene v PhotoLeader/PhotoLab) */
            string[] xmps = { it.file_path + ".xmp", base_p + ".xmp" };
            foreach (unowned string xp in xmps) {
                if (FileUtils.test (xp, FileTest.EXISTS)) {
                    copy_meta_source (dst_meta, xp);
                    break;
                }
            }

            /* 3. Zachovani pravých XMP Bag/Seq poli (klíčová slova) */
            string[] bag_tags = { "Xmp.dc.subject", "Xmp.lr.hierarchicalSubject", "Iptc.Application2.Keywords" };
            foreach (unowned string btag in bag_tags) {
                string[]? vals = null;
                foreach (unowned string xp in xmps) {
                    if (FileUtils.test (xp, FileTest.EXISTS)) {
                        var xm = new GExiv2.Metadata ();
                        xm.open_path (xp);
                        vals = xm.try_get_tag_multiple (btag);
                        if (vals != null && vals.length > 0) break;
                    }
                }
                if ((vals == null || vals.length == 0) && FileUtils.test (it.file_path, FileTest.EXISTS)) {
                    var sm = new GExiv2.Metadata ();
                    sm.open_path (it.file_path);
                    vals = sm.try_get_tag_multiple (btag);
                }
                if (vals == null || vals.length == 0) {
                    foreach (string ext_j in new string[] { ".jpg", ".JPG", ".jpeg", ".JPEG" }) {
                        if (FileUtils.test (base_p + ext_j, FileTest.EXISTS)) {
                            var jm = new GExiv2.Metadata ();
                            jm.open_path (base_p + ext_j);
                            vals = jm.try_get_tag_multiple (btag);
                            if (vals != null && vals.length > 0) break;
                        }
                    }
                }
                if (vals != null && vals.length > 0) {
                    try { dst_meta.try_set_tag_multiple (btag, vals); } catch (Error e) {}
                }
            }

            try {
                dst_meta.try_set_tag_string ("Xmp.xmp.Rating", it.rating.to_string ());
                dst_meta.try_set_tag_string ("Exif.Image.Orientation", "1");
                dst_meta.try_set_tag_string ("Exif.Photo.ColorSpace", "1");
                dst_meta.try_set_tag_string ("Xmp.tiff.ICCProfile", "sRGB IEC61966-2.1");
            } catch (Error e) {}

            dst_meta.save_file (dst_path);
        } catch (Error e) {}

        // Spolehlivy prenos klicovych slov (XMP + IPTC) a GPS ze vsech zdroju paru
        int dot2 = it.file_path.last_index_of_char ('.');
        string base2 = (dot2 > 0) ? it.file_path.substring (0, dot2) : it.file_path;
        string[] all_srcs = { it.file_path + ".xmp", base2 + ".xmp", base2 + ".jpg", base2 + ".JPG", base2 + ".jpeg", base2 + ".JPEG", it.file_path };
        string[] found_flat = {};
        string[] found_hier = {};
        bool has_gps = false;
        double glon = 0.0, glat = 0.0, galt = 0.0;

        foreach (unowned string sp in all_srcs) {
            if (!FileUtils.test (sp, FileTest.EXISTS)) continue;
            if (sp.has_suffix (".xmp")) {
                string xml = "";
                try {
                    if (FileUtils.get_contents (sp, out xml) && xml != "") {
                        foreach (unowned string bname in new string[] { "lr:hierarchicalSubject", "dc:subject" }) {
                            int p0 = xml.index_of ("<" + bname);
                            int p1 = (p0 >= 0) ? xml.index_of ("</" + bname + ">", p0) : -1;
                            if (p0 >= 0 && p1 > p0) {
                                string sub = xml.substring (p0, p1 - p0);
                                int cur = 0;
                                while (true) {
                                    int li0 = sub.index_of ("<rdf:li", cur);
                                    if (li0 < 0) break;
                                    int gt = sub.index_of_char ('>', li0);
                                    int li1 = (gt > 0) ? sub.index_of ("</rdf:li>", gt) : -1;
                                    if (gt < 0 || li1 < 0) break;
                                    string val = sub.substring (gt + 1, li1 - gt - 1).strip ();
                                    if (val != "") {
                                        if (bname == "lr:hierarchicalSubject" && !(val in found_hier)) found_hier += val;
                                        if (bname == "dc:subject" && !(val in found_flat)) found_flat += val;
                                    }
                                    cur = li1 + 9;
                                }
                            }
                        }
                    }
                } catch (Error e) {}
            }
            if (sp.has_suffix (".xmp") && !has_gps) {
                string xml2 = "";
                if (FileUtils.get_contents (sp, out xml2) && xml2 != "") {
                    int la0 = xml2.index_of ("exif:GPSLatitude=\"");
                    int lo0 = xml2.index_of ("exif:GPSLongitude=\"");
                    if (la0 >= 0 && lo0 >= 0) {
                        int la1 = xml2.index_of_char ('"', la0 + 18);
                        int lo1 = xml2.index_of_char ('"', lo0 + 19);
                        if (la1 > la0 && lo1 > lo0) {
                            double xla = parse_xmp_coord_ed (xml2.substring (la0 + 18, la1 - la0 - 18));
                            double xlo = parse_xmp_coord_ed (xml2.substring (lo0 + 19, lo1 - lo0 - 19));
                            if (Math.fabs (xla) > 1e-6 || Math.fabs (xlo) > 1e-6) { glat = xla; glon = xlo; has_gps = true; }
                        }
                    }
                }
            }
            try {
                var m = new GExiv2.Metadata ();
                m.open_path (sp);
                if (found_flat.length == 0) {
                    var f1 = m.try_get_tag_multiple ("Xmp.dc.subject");
                    if (f1 != null) foreach (string x in f1) if (x.strip () != "" && !(x.strip () in found_flat)) found_flat += x.strip ();
                    var f2 = m.try_get_tag_multiple ("Iptc.Application2.Keywords");
                    if (f2 != null) foreach (string x in f2) if (x.strip () != "" && !(x.strip () in found_flat)) found_flat += x.strip ();
                }
                if (found_hier.length == 0) {
                    var h1 = m.try_get_tag_multiple ("Xmp.lr.hierarchicalSubject");
                    if (h1 != null) foreach (string x in h1) if (x.strip () != "" && !(x.strip () in found_hier)) found_hier += x.strip ();
                }
                if (!has_gps) {
                    double lo = 0, la = 0, al = 0;
                    if (m.get_gps_info (out lo, out la, out al) && (Math.fabs (lo) > 1e-6 || Math.fabs (la) > 1e-6)) {
                        glon = lo; glat = la; galt = al; has_gps = true;
                    }
                }
            } catch (Error e) {}
        }

        if (found_flat.length == 0 && found_hier.length > 0) {
            foreach (string h in found_hier) {
                string[] parts = h.replace ("|", "/").split ("/");
                string leaf = parts[parts.length - 1].strip ();
                if (leaf != "" && !(leaf in found_flat)) found_flat += leaf;
            }
        }

        try {
            var tm = new GExiv2.Metadata ();
            tm.open_path (dst_path);
            if (has_gps) tm.set_gps_info (glon, glat, galt);
            if (found_flat.length > 0) {
                tm.try_set_tag_string ("Iptc.Envelope.CharacterSet", "\x1b%G");
                tm.try_set_tag_multiple ("Xmp.dc.subject", found_flat);
                tm.try_set_tag_multiple ("Iptc.Application2.Keywords", found_flat);
            }
            if (found_hier.length > 0) {
                tm.try_set_tag_multiple ("Xmp.lr.hierarchicalSubject", found_hier);
            }
            tm.try_set_tag_long ("Xmp.xmp.Rating", it.rating);
            tm.save_file (dst_path);
            PhotoStudioMeta.copy_authorship_and_iptc (it.file_path, dst_path);
        } catch (Error e) {}
    }

    private static double parse_num_inv_ed (string s) {
        string t = s.strip ();
        int dot = t.index_of_char ('.');
        if (dot < 0) dot = t.index_of_char (',');
        if (dot < 0) return (double) int64.parse (t);
        double w = (double) int64.parse (t.substring (0, dot));
        string fs = t.substring (dot + 1);
        double f = 0.0, d = 10.0;
        for (int i = 0; i < fs.length && fs[i].isdigit (); i++) { f += (double) (fs[i] - '0') / d; d *= 10.0; }
        return w + f;
    }
    private static double parse_xmp_coord_ed (string raw) {
        string t = raw.strip ();
        if (t.length < 3) return 0.0;
        char h = t[t.length - 1];
        double sg = (h == 'S' || h == 's' || h == 'W' || h == 'w') ? -1.0 : 1.0;
        if (h.isalpha ()) t = t.substring (0, t.length - 1);
        int c = t.index_of_char (',');
        return (c > 0) ? sg * (parse_num_inv_ed (t.substring (0, c)) + parse_num_inv_ed (t.substring (c + 1)) / 60.0) : sg * parse_num_inv_ed (t);
    }
    private void update_name_preview () {
        string sample = (export_items.length > 0) ? Path.get_basename (export_items[0].file_path) : "2026-10-11_08-30-03.cr3";
        int dot = sample.last_index_of_char ('.');
        string base_s = (dot > 0) ? sample.substring (0, dot) : sample;
        string ext = (fmt_drop.selected == 1) ? ".png" : ".jpg";
        preview_name_lbl.label = prefix_entry.text.replace ("/", "_") + base_s + suffix_entry.text.replace ("/", "_") + ext;
    }

    private KeyFile load_kf () {
        var kf = new KeyFile ();
        try { if (FileUtils.test (prof_ini_path, FileTest.EXISTS)) kf.load_from_file (prof_ini_path, KeyFileFlags.NONE); } catch (Error e) {}
        return kf;
    }

    private void reload_profiles (string? select_name) {
        loading_profile = true;
        var kf = load_kf ();
        string[] groups = kf.get_groups ();
        string[] labels = { "Custom / Current" };
        prof_names = {};
        uint sel_idx = 0;
        string last_p = "";
        try { if (kf.has_key ("_meta", "last")) last_p = kf.get_string ("_meta", "last"); } catch (Error e) {}
        string target = select_name ?? last_p;
        foreach (string g in groups) {
            if (g == "_meta") continue;
            if (prof_names.length >= 10) break;
            prof_names += g;
            labels += g;
            if (target != "" && g == target) sel_idx = (uint) prof_names.length;
        }
        prof_drop.model = new StringList (labels);
        prof_drop.selected = sel_idx;
        loading_profile = false;
        if (sel_idx > 0) on_profile_selected ();
    }

    private void on_profile_selected () {
        if (loading_profile) return;
        int idx = (int) prof_drop.selected - 1;
        btn_prof_del.sensitive = (idx >= 0 && idx < prof_names.length);
        if (idx < 0 || idx >= prof_names.length) return;
        string g = prof_names[idx];
        prof_name_entry.text = g;
        var kf = load_kf ();
        try {
            if (kf.has_key (g, "folder") && kf.get_string (g, "folder") != "") folder_entry.text = kf.get_string (g, "folder");
            prefix_entry.text = kf.has_key (g, "prefix") ? kf.get_string (g, "prefix") : "";
            suffix_entry.text = kf.has_key (g, "suffix") ? kf.get_string (g, "suffix") : "";
            if (kf.has_key (g, "collision")) collision_drop.selected = (uint) kf.get_integer (g, "collision");
            if (kf.has_key (g, "format")) fmt_drop.selected = (uint) kf.get_integer (g, "format");
            if (kf.has_key (g, "quality")) qual_spin.value = kf.get_integer (g, "quality");
            if (kf.has_key (g, "max_w")) max_w_spin.value = kf.get_integer (g, "max_w");
            if (kf.has_key (g, "max_h")) max_h_spin.value = kf.get_integer (g, "max_h");
            if (kf.has_key (g, "upscale")) chk_upscale.active = kf.get_boolean (g, "upscale");
            if (kf.has_key (g, "lanczos")) chk_lanczos.active = kf.get_boolean (g, "lanczos");
            kf.set_string ("_meta", "last", g);
            FileUtils.set_contents (prof_ini_path, kf.to_data ());
        } catch (Error e) {}
        update_name_preview ();
    }

    private void on_save_profile () {
        string name = prof_name_entry.text.strip ();
        if (name == "" || name == "_meta") return;
        var kf = load_kf ();
        if (!kf.has_group (name) && prof_names.length >= 10) {
            status_lbl.label = "Maximum 10 profiles reached. Delete one first.";
            return;
        }
        kf.set_string (name, "folder", folder_entry.text);
        kf.set_string (name, "prefix", prefix_entry.text);
        kf.set_string (name, "suffix", suffix_entry.text);
        kf.set_integer (name, "collision", (int) collision_drop.selected);
        kf.set_integer (name, "format", (int) fmt_drop.selected);
        kf.set_integer (name, "quality", (int) qual_spin.value);
        kf.set_integer (name, "max_w", (int) max_w_spin.value);
        kf.set_integer (name, "max_h", (int) max_h_spin.value);
        kf.set_boolean (name, "upscale", chk_upscale.active);
        kf.set_boolean (name, "lanczos", chk_lanczos.active);
        kf.set_string ("_meta", "last", name);
        try { FileUtils.set_contents (prof_ini_path, kf.to_data ()); } catch (Error e) {}
        reload_profiles (name);
        status_lbl.label = @"Saved profile: $(name)";
    }

    private void on_delete_profile () {
        int idx = (int) prof_drop.selected - 1;
        if (idx < 0 || idx >= prof_names.length) return;
        string name = prof_names[idx];
        var kf = load_kf ();
        try {
            kf.remove_group (name);
            kf.set_string ("_meta", "last", "");
            FileUtils.set_contents (prof_ini_path, kf.to_data ());
        } catch (Error e) {}
        prof_name_entry.text = "";
        reload_profiles (null);
        status_lbl.label = @"Deleted profile: $(name)";
    }

    private static string format_duration (double sec) {
        int tot = (int) Math.round (double.max (0.0, sec));
        int h = tot / 3600, m = (tot % 3600) / 60, sc = tot % 60;
        return (h > 0) ? "%d:%02d:%02d".printf (h, m, sc) : "%02d:%02d".printf (m, sc);
    }

    private static double estimate_item_weight (LabItem it, bool has_gpu) {
        double w = it.is_raw ? 1.0 : 0.35;
        if (it.params.ai_denoise_mode >= 1 && (it.params.ai_denoise_strength > 0.001f || it.params.ai_denoise_strength < -0.5f)) w += has_gpu ? 5.5 : 28.0;
        if (it.params.lens_enabled) w += has_gpu ? 0.15 : 0.45;
        if (it.params.geom_enabled) w += has_gpu ? 0.15 : 0.40;
        if (it.params.lc_enabled && Math.fabs (it.params.lc_amount) > 0.005f) w += has_gpu ? 0.25 : 0.70;
        if (it.params.denoise_enabled && (it.params.denoise_luma > 0.005f || it.params.denoise_chroma > 0.005f)) w += has_gpu ? 0.30 : 1.10;
        if (it.params.sharp_enabled && it.params.sharp_amount > 0.005f) w += has_gpu ? 0.20 : 0.65;
        return w;
    }

    private void start_export () {
        if (is_running) return;
        string out_dir = folder_entry.text.strip ();
        if (out_dir.length == 0) return;
        DirUtils.create_with_parents (out_dir, 0755);

        int format = (int) fmt_drop.selected;
        string ext = (format == 1) ? ".png" : ".jpg";
        int quality = (int) qual_spin.value;
        int max_w = (int) max_w_spin.value;
        int max_h = (int) max_h_spin.value;
        bool allow_up = chk_upscale.active;
        bool lanczos = chk_lanczos.active;
        bool overwrite = (collision_drop.selected == 1);

        is_running = true;
        cancel_requested = false;
        btn_export.sensitive = false;
        btn_cancel.label = "Cancel";
        progress_bar.visible = true;
        progress_bar.fraction = 0.0;

        LabItem[] work_items = export_items;
        int total = work_items.length;
        bool has_gpu = PhotoLabEngine.is_gpu_available ();
        double[] weights = new double[total];
        double total_weight = 0.0;
        for (int wi = 0; wi < total; wi++) { weights[wi] = estimate_item_weight (work_items[wi], has_gpu); total_weight += weights[wi]; }
        if (total_weight <= 0.001) total_weight = 1.0;
        int64 start_us = GLib.get_monotonic_time ();
        int done_cnt = 0;
        double done_weight = 0.0;
        string cur_fn = "";
        uint timer_id = Timeout.add (250, () => {
            if (!is_running) return false;
            double el = (double) (GLib.get_monotonic_time () - start_us) / 1000000.0;
            string eta = (done_weight > 0.05 && el > 0.2) ? @"~$(format_duration ((el / done_weight) * double.max (0.0, total_weight - done_weight)))" : "calculating…";
            status_lbl.label = (cur_fn != "") ? @"$(cur_fn) · Elapsed: $(format_duration (el)) · Remaining: $(eta)" : @"Elapsed: $(format_duration (el)) · Remaining: $(eta)";
            return true;
        });

        new Thread<void> ("photolab-export", () => {
            int ok_count = 0;
            for (int i = 0; i < total; i++) {
                if (cancel_requested) break;
                var it = work_items[i];
                it.sync_layers_to_params ();
                PhotoLabEngine.Params p = it.params;

                string fname = Path.get_basename (it.file_path);
                int dot = fname.last_index_of_char ('.');
                string base_stem = (dot > 0) ? fname.substring (0, dot) : fname;
                string pfx = prefix_entry.text.replace ("/", "_");
                string sfx = suffix_entry.text.replace ("/", "_");
                string stem = pfx + base_stem + sfx;
                string dst_path = resolve_unique_path (out_dir, stem, ext, overwrite);

                int idx_copy = i;
                string fn_copy = Path.get_basename (dst_path);
                double w_prev = (idx_copy > 0) ? weights[idx_copy - 1] : 0.0;
                Idle.add (() => {
                    done_cnt = idx_copy;
                    done_weight += w_prev;
                    cur_fn = @"$(idx_copy + 1)/$(total): $(fn_copy)";
                    progress_bar.fraction = (done_weight / total_weight).clamp (0.0, 1.0);
                    progress_bar.text = cur_fn;
                    return false;
                });

                int eff_orient = it.resolve_effective_orientation ();
                bool ok = PhotoLabEngine.export_image_ex (it.file_path, dst_path, ref p, format, quality, max_w, max_h, allow_up, lanczos, eff_orient);
                if (ok) {
                    copy_all_metadata_and_srgb (it, dst_path);
                    ok_count++;
                }
            }

            int final_ok = ok_count;
            bool was_cancelled = cancel_requested;
            Idle.add (() => {
                is_running = false;
                if (timer_id != 0) { Source.remove (timer_id); timer_id = 0; }
                double tot_s = (double) (GLib.get_monotonic_time () - start_us) / 1000000.0;
                string tot_str = format_duration (tot_s);
                double avg_s = (final_ok > 0) ? (tot_s / (double) final_ok) : 0.0;
                btn_export.sensitive = true;
                btn_cancel.label = "Close";
                progress_bar.fraction = 1.0;
                progress_bar.text = was_cancelled ? @"Cancelled ($(final_ok)/$(total) in $(tot_str))" : @"Done ($(final_ok)/$(total) exported in $(tot_str) · %.1f s/photo)".printf (avg_s);
                status_lbl.label = @"Completed in $(tot_str) (%.1f s/photo) · Saved to: $(out_dir)".printf (avg_s);
                return false;
            });
        });
    }
}

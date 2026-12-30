using Gtk;
using Adw;

public class RenameEngine : Object {
    public static string sanitize_token (string raw) {
        var sb = new StringBuilder ();
        unichar c;
        int idx = 0;
        string s = raw.strip ();
        while (s.get_next_char (ref idx, out c)) {
            if (c.isalnum () || c == '-' || c == '_') {
                sb.append_unichar (c);
            } else {
                sb.append_c ('_');
            }
        }
        string cleaned = sb.str;
        while (cleaned.contains ("__")) {
            cleaned = cleaned.replace ("__", "_");
        }
        while (cleaned.has_prefix ("_") || cleaned.has_prefix (".")) {
            cleaned = cleaned.substring (1);
        }
        while (cleaned.has_suffix ("_") || cleaned.has_suffix (".")) {
            cleaned = cleaned.substring (0, cleaned.length - 1);
        }
        return cleaned;
    }

    public static string render_pattern (string pattern, string exif_dt, string orig_base, string custom_text, int seq_num) {
        string yyyy = "0000", mm = "00", dd = "00", hh = "00", mi = "00", ss = "00";
        if (exif_dt.length >= 19) {
            yyyy = exif_dt.substring (0, 4);
            mm = exif_dt.substring (5, 2);
            dd = exif_dt.substring (8, 2);
            hh = exif_dt.substring (11, 2);
            mi = exif_dt.substring (14, 2);
            ss = exif_dt.substring (17, 2);
        } else {
            var now = new DateTime.now_local ();
            yyyy = now.format ("%Y");
            mm = now.format ("%m");
            dd = now.format ("%d");
            hh = now.format ("%H");
            mi = now.format ("%M");
            ss = now.format ("%S");
        }

        string clean_text = sanitize_token (custom_text);
        string res = pattern;
        res = res.replace ("{YYYY}", yyyy);
        res = res.replace ("{MM}", mm);
        res = res.replace ("{DD}", dd);
        res = res.replace ("{HH}", hh);
        res = res.replace ("{mm}", mi);
        res = res.replace ("{ss}", ss);
        res = res.replace ("{ORIG}", orig_base);
        res = res.replace ("{TEXT}", clean_text);
        res = res.replace ("{SEQ2}", "%02d".printf (seq_num));
        res = res.replace ("{SEQ3}", "%03d".printf (seq_num));
        res = res.replace ("{SEQ4}", "%04d".printf (seq_num));

        // Odstraníme případná zdvojená podtržítka, pokud byl {TEXT} prázdný
        while (res.contains ("__")) {
            res = res.replace ("__", "_");
        }
        if (res.has_prefix ("_")) res = res.substring (1);
        if (res.has_suffix ("_")) res = res.substring (0, res.length - 1);
        return (res != "") ? res : orig_base;
    }

    public static string read_exif_date (string path) {
        try {
            var meta = new GExiv2.Metadata ();
            meta.open_path (path);
            string? dt = meta.try_get_tag_string ("Exif.Photo.DateTimeOriginal")
                ?? meta.try_get_tag_string ("Exif.Image.DateTime");
            if (dt != null && dt.length >= 10) return dt;
        } catch (Error e) {}
        try {
            string so = "", se = ""; int st = 0;
            Process.spawn_sync (null, { "exiv2", "-g", "Exif.Photo.DateTimeOriginal", "-Pv", path }, null, SpawnFlags.SEARCH_PATH, null, out so, out se, out st);
            if (st == 0 && so.strip ().length >= 10) return so.strip ();
        } catch (Error e2) {}
        return "";
    }
}

public class BatchRenameDialog : Adw.Window {
    private DropDown drop_presets;
    private Entry entry_pattern;
    private Entry entry_text;
    private CheckButton chk_lower_ext;
    private Label lbl_preview;

    private MediaItem[] targets;
    public signal void rename_completed (int renamed_count);

    public BatchRenameDialog (Gtk.Window parent, MediaItem[] items) {
        Object (transient_for: parent, modal: true, title: "Batch Rename Photos", default_width: 520, default_height: 360);
        this.targets = items;

        var cfg = AppConfig.get_default ();
        var tv = new Adw.ToolbarView ();
        tv.add_top_bar (new Adw.HeaderBar ());

        var box = new Box (Orientation.VERTICAL, 10);
        box.margin_top = 14;
        box.margin_bottom = 14;
        box.margin_start = 16;
        box.margin_end = 16;

        var lbl_info = new Label (@"Renaming <b>$(items.length)</b> photo item(s) (JPEG + RAW pairs stay matched):");
        lbl_info.use_markup = true;
        lbl_info.halign = Align.START;

        var preset_row = new Box (Orientation.HORIZONTAL, 6);
        drop_presets = new DropDown.from_strings (cfg.rename_presets);
        drop_presets.hexpand = true;
        drop_presets.notify["selected"].connect (() => {
            if (drop_presets.selected < cfg.rename_presets.length) {
                entry_pattern.text = cfg.rename_presets[drop_presets.selected];
            }
        });

        var btn_save_preset = new Button.with_label ("Save Preset");
        btn_save_preset.tooltip_text = "Save current pattern (including custom {TEXT} if entered) to presets";
        btn_save_preset.clicked.connect (() => {
            string pat_to_save = entry_pattern.text.strip ();
            string txt_tok = RenameEngine.sanitize_token (entry_text.text);
            if (txt_tok != "" && pat_to_save.contains ("{TEXT}")) pat_to_save = pat_to_save.replace ("{TEXT}", txt_tok);
            cfg.add_rename_preset (pat_to_save);
            drop_presets.model = new StringList (cfg.rename_presets);
            drop_presets.selected = 0;
            entry_pattern.text = pat_to_save;
        });

        var btn_del_preset = new Button.from_icon_name ("user-trash-symbolic");
        btn_del_preset.tooltip_text = "Delete selected preset";
        btn_del_preset.clicked.connect (() => {
            if (drop_presets.selected < cfg.rename_presets.length) {
                cfg.remove_rename_preset (cfg.rename_presets[drop_presets.selected]);
                drop_presets.model = new StringList (cfg.rename_presets);
                drop_presets.selected = 0;
            }
        });

        preset_row.append (drop_presets);
        preset_row.append (btn_save_preset);
        preset_row.append (btn_del_preset);

        entry_pattern = new Entry ();
        entry_pattern.text = (cfg.rename_presets.length > 0) ? cfg.rename_presets[0] : "{YYYY}-{MM}-{DD}_{HH}{mm}{ss}_{SEQ3}";
        entry_pattern.tooltip_text = "Tokens: {YYYY} {MM} {DD} {HH} {mm} {ss} {SEQ2} {SEQ3} {SEQ4} {ORIG} {TEXT}";
        entry_pattern.changed.connect (() => update_preview ());

        entry_text = new Entry ();
        entry_text.placeholder_text = "Optional {TEXT} label (e.g. Kingfisher, Podyji)...";
        entry_text.changed.connect (() => update_preview ());

        chk_lower_ext = new CheckButton.with_label ("Convert file extensions to lowercase (.JPG → .jpg, .CR3 → .cr3)");
        chk_lower_ext.active = true;
        chk_lower_ext.toggled.connect (() => update_preview ());

        lbl_preview = new Label ("");
        lbl_preview.halign = Align.START;
        lbl_preview.add_css_class ("dim-label");

        var btn_run = new Button.with_label ("Apply Batch Rename");
        btn_run.add_css_class ("suggested-action");
        btn_run.halign = Align.END;
        btn_run.clicked.connect (() => execute_rename ());

        box.append (lbl_info);
        box.append (preset_row);
        box.append (entry_pattern);
        box.append (entry_text);
        box.append (chk_lower_ext);
        box.append (lbl_preview);
        box.append (btn_run);

        tv.set_content (box);
        this.set_content (tv);
        update_preview ();
    }
    private void update_preview () {
        if (targets.length == 0) return;
        var first = targets[0];
        string clean_b = first.base_name;
        int h_pos = clean_b.index_of_char ('#');
        if (h_pos > 0) clean_b = clean_b.substring (0, h_pos);
        string sample = RenameEngine.render_pattern (entry_pattern.text, first.capture_date, clean_b, entry_text.text, 1);
        string ext = ".jpg";
        string p = first.get_primary_path ();
        int dot = p.last_index_of_char ('.');
        if (dot >= 0) {
            ext = p.substring (dot);
            if (chk_lower_ext.active) ext = ext.down ();
        }
        lbl_preview.set_markup (@"<b>Preview:</b> $(Markup.escape_text (sample + ext))");
    }

    private static string get_ext (string path, bool lower) {
        string bn = Path.get_basename (path);
        int dot = bn.last_index_of_char ('.');
        if (dot < 0) return "";
        string e = bn.substring (dot);
        return lower ? e.down () : e;
    }

    private static bool is_stem_taken_in_dir (string dir, string stem) {
        string[] check_exts = { ".jpg", ".jpeg", ".png", ".cr2", ".cr3", ".nef", ".arw", ".orf", ".rw2", ".raf", ".dng", ".pef", ".srw" };
        foreach (string e in check_exts) {
            if (FileUtils.test (Path.build_filename (dir, stem + e), FileTest.EXISTS)) return true;
            if (FileUtils.test (Path.build_filename (dir, stem + e.up ()), FileTest.EXISTS)) return true;
        }
        return false;
    }

    private void execute_rename () {
        var db = PhotoDatabase.get_default ();
        int n = targets.length;
        if (n == 0) { this.close (); return; }

        string?[] tmp_jpg = new string?[n];
        string?[] tmp_raw = new string?[n];
        string?[] tmp_xmp = new string?[n];
        string?[] tmp_dtxmp = new string?[n];
        string?[] tmp_pl_j = new string?[n];
        string?[] tmp_pl_r = new string?[n];
        string[] jpg_ext = new string[n];
        string[] raw_ext = new string[n];
        string[] clean_orig_base = new string[n];
        string[] suffix_tag = new string[n];

        string token = "%lld".printf (get_monotonic_time ());
        for (int i = 0; i < n; i++) {
            var m = targets[i];
            string b = m.base_name;
            int h_idx = b.index_of_char ('#');
            suffix_tag[i] = (h_idx > 0) ? b.substring (h_idx) : "";
            clean_orig_base[i] = (h_idx > 0) ? b.substring (0, h_idx) : b;

            if (m.jpeg_path != null && FileUtils.test (m.jpeg_path, FileTest.EXISTS)) {
                jpg_ext[i] = get_ext (m.jpeg_path, chk_lower_ext.active);
                string t = Path.build_filename (m.folder_path, @".__ren_$(token)_$(i)_j$(jpg_ext[i])");
                if (FileUtils.rename (m.jpeg_path, t) == 0) {
                    tmp_jpg[i] = t;
                    if (FileUtils.test (m.jpeg_path + ".photolab.json", FileTest.EXISTS)) {
                        string tpl = Path.build_filename (m.folder_path, @".__ren_$(token)_$(i)_plj.json");
                        if (FileUtils.rename (m.jpeg_path + ".photolab.json", tpl) == 0) tmp_pl_j[i] = tpl;
                    }
                    if (FileUtils.test (m.jpeg_path + ".xmp", FileTest.EXISTS) && tmp_dtxmp[i] == null) {
                        string tdx = Path.build_filename (m.folder_path, @".__ren_$(token)_$(i)_dx.xmp");
                        if (FileUtils.rename (m.jpeg_path + ".xmp", tdx) == 0) tmp_dtxmp[i] = tdx;
                    }
                    string oxj = Path.build_filename (m.folder_path, clean_orig_base[i] + ".xmp");
                    if (FileUtils.test (oxj, FileTest.EXISTS) && tmp_xmp[i] == null) {
                        string tx = Path.build_filename (m.folder_path, @".__ren_$(token)_$(i)_x.xmp");
                        if (FileUtils.rename (oxj, tx) == 0) tmp_xmp[i] = tx;
                    }
                }
            }
            if (m.raw_path != null && FileUtils.test (m.raw_path, FileTest.EXISTS)) {
                raw_ext[i] = get_ext (m.raw_path, chk_lower_ext.active);
                string t = Path.build_filename (m.folder_path, @".__ren_$(token)_$(i)_r$(raw_ext[i])");
                if (FileUtils.rename (m.raw_path, t) == 0) {
                    tmp_raw[i] = t;
                    string ox = Path.build_filename (m.folder_path, clean_orig_base[i] + ".xmp");
                    if (FileUtils.test (ox, FileTest.EXISTS)) {
                        string tx = Path.build_filename (m.folder_path, @".__ren_$(token)_$(i)_x.xmp");
                        if (FileUtils.rename (ox, tx) == 0) tmp_xmp[i] = tx;
                    }
                    if (FileUtils.test (m.raw_path + ".xmp", FileTest.EXISTS)) {
                        string tdx = Path.build_filename (m.folder_path, @".__ren_$(token)_$(i)_dx.xmp");
                        if (FileUtils.rename (m.raw_path + ".xmp", tdx) == 0) tmp_dtxmp[i] = tdx;
                    }
                    if (FileUtils.test (m.raw_path + ".photolab.json", FileTest.EXISTS)) {
                        string tplr = Path.build_filename (m.folder_path, @".__ren_$(token)_$(i)_plr.json");
                        if (FileUtils.rename (m.raw_path + ".photolab.json", tplr) == 0) tmp_pl_r[i] = tplr;
                    }
                } else if (tmp_jpg[i] != null && m.jpeg_path != null) {
                    // Rollback JPG pri selhani RAW, aby par zustal neroztrzeny
                    FileUtils.rename (tmp_jpg[i], m.jpeg_path);
                    tmp_jpg[i] = null;
                }
            }
        }

        int count = 0;
        db.begin_transaction ();
        for (int i = 0; i < n; i++) {
            var m = targets[i];
            if (tmp_jpg[i] == null && tmp_raw[i] == null) continue;

            string desired = RenameEngine.render_pattern (entry_pattern.text, m.capture_date, clean_orig_base[i], entry_text.text, i + 1);
            string resolved = desired;
            int dup_idx = 1;
            while (is_stem_taken_in_dir (m.folder_path, resolved)) {
                resolved = @"$(desired)_$dup_idx";
                dup_idx++;
            }

            string? final_jpg = null;
            string? final_raw = null;
            if (tmp_jpg[i] != null) {
                string dst = Path.build_filename (m.folder_path, resolved + jpg_ext[i]);
                if (FileUtils.rename (tmp_jpg[i], dst) == 0) {
                    final_jpg = dst;
                    if (tmp_pl_j[i] != null) FileUtils.rename (tmp_pl_j[i], dst + ".photolab.json");
                    if (tmp_raw[i] == null && tmp_xmp[i] != null) FileUtils.rename (tmp_xmp[i], Path.build_filename (m.folder_path, resolved + ".xmp"));
                    if (tmp_raw[i] == null && tmp_dtxmp[i] != null) FileUtils.rename (tmp_dtxmp[i], dst + ".xmp");
                }
            }
            if (tmp_raw[i] != null) {
                string dst = Path.build_filename (m.folder_path, resolved + raw_ext[i]);
                if (FileUtils.rename (tmp_raw[i], dst) == 0) {
                    final_raw = dst;
                    if (tmp_xmp[i] != null) FileUtils.rename (tmp_xmp[i], Path.build_filename (m.folder_path, resolved + ".xmp"));
                    if (tmp_dtxmp[i] != null) FileUtils.rename (tmp_dtxmp[i], dst + ".xmp");
                    if (tmp_pl_r[i] != null) FileUtils.rename (tmp_pl_r[i], dst + ".photolab.json");
                }
            }

            if (final_jpg != null || final_raw != null) {
                m.jpeg_path = final_jpg;
                m.raw_path = final_raw;
                m.base_name = resolved + suffix_tag[i];
                db.update_photo_paths (m.id, m.folder_path, final_jpg, final_raw, m.base_name);
                count++;
            }
        }
        db.commit_transaction ();

        rename_completed (count);
        this.close ();
    }
}

public class ImportDialog : Adw.Window {
    private Entry entry_src;
    private Entry entry_dst;
    private Entry entry_from_date;
    private string[] selected_files = {};
    private DropDown drop_presets;
    private Entry entry_pattern;
    private Entry entry_text;
    private DropDown drop_album;
    private CheckButton chk_skip_dups;
    private CheckButton chk_lower_ext;
    private CheckButton chk_fill_author;
    private CheckButton chk_date_subfolder;
    private CheckButton chk_eject_after;
    private Label lbl_preview;
    private Label lbl_status;
    private ProgressBar progress_bar;
    private Button btn_import;
    private Button btn_cancel;
    private bool import_running = false;
    private bool cancel_requested = false;

    private PhotoDatabase.AlbumInfo[] albums;
    public signal void import_completed (string dest_folder, int imported_count, string eject_source_path);

    public ImportDialog (Gtk.Window parent) {
        Object (transient_for: parent, modal: true, title: "Import Photos from Card / Folder", default_width: 560, default_height: 470);

        var cfg = AppConfig.get_default ();
        var tv = new Adw.ToolbarView ();
        tv.add_top_bar (new Adw.HeaderBar ());

        var box = new Box (Orientation.VERTICAL, 8);
        box.margin_top = 12;
        box.margin_bottom = 14;
        box.margin_start = 16;
        box.margin_end = 16;

        // Zdrojová složka nebo konkrétní vybrané soubory (Klik / Shift+Klik)
        var src_row = new Box (Orientation.HORIZONTAL, 6);
        entry_src = new Entry ();
        entry_src.placeholder_text = "Source folder, SD card, or selected files...";
        entry_src.hexpand = true;
        entry_src.changed.connect (() => {
            if (!entry_src.text.has_prefix ("Selected ")) {
                selected_files = {};
            }
        });

        var btn_src_files = new Button.with_label ("Select Files...");
        btn_src_files.tooltip_text = "Pick specific photos using Click / Shift+Click / Ctrl+Click (auto-pairs RAW+JPG)";
        btn_src_files.clicked.connect (() => pick_multiple_files ());

        var btn_src = new Button.with_label ("Select Folder...");
        btn_src.tooltip_text = "Import an entire folder or memory card";
        btn_src.clicked.connect (() => {
            selected_files = {};
            pick_folder (entry_src, "Select Source Folder or Card");
        });

        src_row.append (entry_src);
        src_row.append (btn_src_files);
        src_row.append (btn_src);

        // Volitelny datumovy filtr (od data) + nativni GTK4 Calendar v Popoveru
        var date_filter_row = new Box (Orientation.HORIZONTAL, 6);
        var lbl_df = new Label ("From date (optional):");
        lbl_df.add_css_class ("dim-label");
        entry_from_date = new Entry ();
        entry_from_date.placeholder_text = "YYYY-MM-DD (e.g. 2026-11-15) — skip older photos";
        entry_from_date.hexpand = true;

        var cal_pop = new Popover ();
        var cal_box = new Box (Orientation.VERTICAL, 6);
        cal_box.margin_top = 6; cal_box.margin_bottom = 6;
        cal_box.margin_start = 6; cal_box.margin_end = 6;
        var calendar = new Calendar ();
        bool sync_cal = false;

        calendar.day_selected.connect (() => {
            if (sync_cal) return;
            var dt = calendar.get_date ();
            entry_from_date.text = dt.format ("%Y-%m-%d");
            cal_pop.popdown ();
        });

        var cal_btns = new Box (Orientation.HORIZONTAL, 6);
        cal_btns.halign = Align.END;
        var btn_today = new Button.with_label ("Today");
        btn_today.add_css_class ("flat");
        btn_today.clicked.connect (() => {
            var now = new DateTime.now_local ();
            sync_cal = true;
            calendar.select_day (now);
            sync_cal = false;
            entry_from_date.text = now.format ("%Y-%m-%d");
            cal_pop.popdown ();
        });
        var btn_clear_dt = new Button.with_label ("Clear");
        btn_clear_dt.add_css_class ("flat");
        btn_clear_dt.clicked.connect (() => {
            entry_from_date.text = "";
            cal_pop.popdown ();
        });
        cal_btns.append (btn_clear_dt);
        cal_btns.append (btn_today);
        cal_box.append (calendar);
        cal_box.append (cal_btns);
        cal_pop.set_child (cal_box);

        var btn_cal = new MenuButton ();
        btn_cal.icon_name = "x-office-calendar-symbolic";
        btn_cal.tooltip_text = "Pick start date from calendar";
        btn_cal.popover = cal_pop;
        cal_pop.show.connect (() => {
            string cur = entry_from_date.text.strip ().replace (":", "-");
            if (cur.length >= 10) {
                int y = int.parse (cur.substring (0, 4));
                int m = int.parse (cur.substring (5, 2));
                int d = int.parse (cur.substring (8, 2));
                if (y > 1970 && m >= 1 && m <= 12 && d >= 1 && d <= 31) {
                    var parsed = new DateTime.local (y, m, d, 12, 0, 0);
                    if (parsed != null) {
                        sync_cal = true;
                        calendar.select_day (parsed);
                        sync_cal = false;
                    }
                }
            }
        });

        date_filter_row.append (lbl_df);
        date_filter_row.append (entry_from_date);
        date_filter_row.append (btn_cal);

        // Cílová složka
        var dst_row = new Box (Orientation.HORIZONTAL, 6);
        entry_dst = new Entry ();
        entry_dst.text = cfg.last_import_dest;
        entry_dst.hexpand = true;
        var btn_dst = new Button.with_label ("Browse...");
        btn_dst.clicked.connect (() => pick_folder (entry_dst, "Select Destination Folder"));
        dst_row.append (entry_dst);
        dst_row.append (btn_dst);
        // Šablona přejmenování
        var preset_row = new Box (Orientation.HORIZONTAL, 6);
        drop_presets = new DropDown.from_strings (cfg.rename_presets);
        drop_presets.hexpand = true;
        drop_presets.notify["selected"].connect (() => {
            if (drop_presets.selected < cfg.rename_presets.length) {
                entry_pattern.text = cfg.rename_presets[drop_presets.selected];
            }
        });
        var btn_save_p = new Button.with_label ("Save Preset");
        btn_save_p.tooltip_text = "Save current pattern (including custom {TEXT} if entered) to presets";
        btn_save_p.clicked.connect (() => {
            string pat_to_save = entry_pattern.text.strip ();
            string txt_tok = RenameEngine.sanitize_token (entry_text.text);
            if (txt_tok != "" && pat_to_save.contains ("{TEXT}")) pat_to_save = pat_to_save.replace ("{TEXT}", txt_tok);
            cfg.add_rename_preset (pat_to_save);
            drop_presets.model = new StringList (cfg.rename_presets);
            drop_presets.selected = 0;
            entry_pattern.text = pat_to_save;
        });
        var btn_del_p = new Button.from_icon_name ("user-trash-symbolic");
        btn_del_p.tooltip_text = "Delete selected preset";
        btn_del_p.clicked.connect (() => {
            if (drop_presets.selected < cfg.rename_presets.length) {
                cfg.remove_rename_preset (cfg.rename_presets[drop_presets.selected]);
                drop_presets.model = new StringList (cfg.rename_presets);
                drop_presets.selected = 0;
            }
        });
        preset_row.append (drop_presets);
        preset_row.append (btn_save_p);
        preset_row.append (btn_del_p);

        entry_pattern = new Entry ();
        entry_pattern.text = (cfg.rename_presets.length > 0) ? cfg.rename_presets[0] : "{YYYY}-{MM}-{DD}_{HH}{mm}{ss}_{SEQ3}";

        entry_text = new Entry ();
        entry_text.placeholder_text = "Event / Subject {TEXT} (e.g. Wildlife_Podyji)...";

        // Cílové virtuální Album
        albums = PhotoDatabase.get_default ().get_all_albums ();
        string[] alb_names = { "Do not assign to album" };
        foreach (var a in albums) alb_names += a.name;
        drop_album = new DropDown.from_strings (alb_names);

        chk_date_subfolder = new CheckButton.with_label ("Create dated subfolder (YYYY-MM-DD_TEXT)");
        chk_date_subfolder.active = true;

        chk_skip_dups = new CheckButton.with_label ("Skip duplicate files already in catalog");
        chk_skip_dups.active = true;

        chk_lower_ext = new CheckButton.with_label ("Convert extensions to lowercase (.jpg, .cr3)");
        chk_lower_ext.active = true;
        chk_fill_author = new CheckButton.with_label ("Fill empty Artist & Copyright from settings");
        chk_fill_author.active = false;

        lbl_preview = new Label ("");
        lbl_preview.halign = Align.START;
        lbl_preview.wrap = true;

        entry_dst.changed.connect (() => {
            sync_subfolder_with_dest ();
            update_import_preview ();
        });
        entry_pattern.changed.connect (() => update_import_preview ());
        entry_text.changed.connect (() => update_import_preview ());
        chk_date_subfolder.toggled.connect (() => update_import_preview ());
        chk_lower_ext.toggled.connect (() => update_import_preview ());

        lbl_status = new Label ("Ready to import.");
        lbl_status.halign = Align.START;
        lbl_status.ellipsize = Pango.EllipsizeMode.END;
        lbl_status.add_css_class ("dim-label");

        progress_bar = new ProgressBar ();
        progress_bar.visible = false;
        progress_bar.show_text = true;

        var action_row = new Box (Orientation.HORIZONTAL, 10);
        action_row.halign = Align.END;

        btn_cancel = new Button.with_label ("Cancel Import");
        btn_cancel.add_css_class ("destructive-action");
        btn_cancel.visible = false;
        btn_cancel.clicked.connect (() => {
            cancel_requested = true;
            btn_cancel.sensitive = false;
            lbl_status.label = "Cancelling after current file...";
        });

        btn_import = new Button.with_label ("Start Import");
        btn_import.add_css_class ("suggested-action");
        btn_import.clicked.connect (() => run_import ());

        action_row.append (btn_cancel);
        action_row.append (btn_import);

        this.close_request.connect (() => {
            if (import_running) {
                cancel_requested = true;
                btn_cancel.sensitive = false;
                lbl_status.label = "Cancelling before closing...";
                return true;
            }
            return false;
        });

        box.append (src_row);
        box.append (date_filter_row);
        box.append (dst_row);
        box.append (preset_row);
        box.append (entry_pattern);
        box.append (entry_text);
        box.append (drop_album);
        box.append (chk_date_subfolder);
        chk_eject_after = new CheckButton.with_label ("Safely eject memory card / camera after import");
        box.append (chk_eject_after);
        box.append (chk_skip_dups);
        box.append (chk_lower_ext);
        box.append (chk_fill_author);
        box.append (lbl_preview);
        box.append (lbl_status);
        box.append (progress_bar);
        sync_subfolder_with_dest ();
        update_import_preview ();
        box.append (action_row);

        tv.set_content (box);
        this.set_content (tv);
    }

    private static bool has_date_prefix (string name) {
        if (name.length < 10) return false;
        return name[0].isdigit () && name[1].isdigit () && name[2].isdigit () && name[3].isdigit () &&
               name[4] == '-' && name[5].isdigit () && name[6].isdigit () &&
               name[7] == '-' && name[8].isdigit () && name[9].isdigit ();
    }

    private void sync_subfolder_with_dest () {
        string dst = entry_dst.text.strip ();
        while (dst.length > 1 && dst.has_suffix ("/")) dst = dst.substring (0, dst.length - 1);
        if (dst == "") return;
        string leaf = Path.get_basename (dst);
        chk_date_subfolder.active = !has_date_prefix (leaf);
    }

    private void update_import_preview () {
        var now = new DateTime.now_local ();
        string sample_dt = now.format ("%Y:%m:%d %H:%M:%S");
        string fname = RenameEngine.render_pattern (entry_pattern.text, sample_dt, "IMG_1234", entry_text.text, 1);
        string ext = chk_lower_ext.active ? ".cr3" : ".CR3";
        string dst = entry_dst.text.strip ();
        while (dst.length > 1 && dst.has_suffix ("/")) dst = dst.substring (0, dst.length - 1);
        string leaf = (dst != "") ? Path.get_basename (dst) + "/" : "";
        string sub = "";
        if (chk_date_subfolder.active) {
            string d_part = now.format ("%Y-%m-%d");
            string clean_txt = RenameEngine.sanitize_token (entry_text.text);
            sub = (clean_txt != "") ? @"$(d_part)_$clean_txt/" : @"$d_part/";
        }
        lbl_preview.set_markup (@"<b>Preview:</b> <tt>$(Markup.escape_text (leaf + sub + fname + ext))</tt>");
    }

    private void pick_folder (Entry target_entry, string title) {
        var dlg = new FileDialog ();
        dlg.title = title;
        dlg.select_folder.begin (this, null, (obj, res) => {
            try {
                var f = dlg.select_folder.end (res);
                string? p = f.get_path ();
                if (p != null) target_entry.text = p;
            } catch (Error e) {}
        });
    }

    private void pick_multiple_files () {
        var dlg = new FileDialog ();
        dlg.title = "Select Photos to Import (Click / Shift+Click)";
        var filter = new FileFilter ();
        filter.name = "Photos & RAW (JPG, CR3, CR2, NEF, ARW, DNG, RAF, ORF, RW2)";
        if (AppConfig.get_default ().last_import_src != "" && FileUtils.test (AppConfig.get_default ().last_import_src, FileTest.IS_DIR)) {
            dlg.set_initial_folder (File.new_for_path (AppConfig.get_default ().last_import_src));
        }
        filter.add_mime_type ("image/*");
        string[] patterns = { "*.cr3", "*.CR3", "*.cr2", "*.CR2", "*.nef", "*.NEF", "*.arw", "*.ARW", "*.dng", "*.DNG", "*.raf", "*.RAF", "*.orf", "*.ORF", "*.rw2", "*.RW2" };
        foreach (string pat in patterns) filter.add_pattern (pat);
        var filters = new GLib.ListStore (typeof (FileFilter));
        filters.append (filter);
        dlg.set_filters (filters);

        dlg.open_multiple.begin (this, null, (obj, res) => {
            try {
                var list_model = dlg.open_multiple.end (res);
                string[] picked = {};
                uint n = list_model.get_n_items ();
                for (uint i = 0; i < n; i++) {
                    var f = list_model.get_item (i) as File;
                    string? path = (f != null) ? f.get_path () : null;
                    if (path != null) picked += path;
                }
                if (picked.length > 0) {
                    selected_files = picked;
                    string parent_dir = Path.get_dirname (picked[0]);
                    entry_src.text = @"Selected $(picked.length) file(s) from $parent_dir";
                    AppConfig.get_default ().last_import_src = parent_dir; AppConfig.get_default ().save ();
                    lbl_status.label = @"Ready to import $(picked.length) selected file(s) (RAW+JPG pairs included automatically).";
                }
            } catch (Error e) {}
        });
    }

    private static void write_import_xmp_metadata (string[] src_files, string dst_raw_path) {
        int dot = dst_raw_path.last_index_of_char ('.');
        if (dot <= 0) return;
        string xmp_path = dst_raw_path.substring (0, dot) + ".xmp";
        if (!FileUtils.test (xmp_path, FileTest.EXISTS)) {
            string min_xmp = "<?xpacket begin=\"\ufeff\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?>\n<x:xmpmeta xmlns:x=\"adobe:ns:meta/\">\n <rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\">\n  <rdf:Description rdf:about=\"\" xmlns:xmp=\"http://ns.adobe.com/xap/1.0/\" xmlns:exif=\"http://ns.adobe.com/exif/1.0/\" xmlns:tiff=\"http://ns.adobe.com/tiff/1.0/\"/>\n </rdf:RDF>\n</x:xmpmeta>\n<?xpacket end=\"w\"?>\n";
            try { FileUtils.set_contents (xmp_path, min_xmp); } catch (Error e) { return; }
        }
        try {
            var xm = new GExiv2.Metadata ();
            xm.open_path (xmp_path);
            bool got_gps = false;
            string[] tags = { "Exif.Photo.DateTimeOriginal", "Exif.Image.Model", "Exif.Photo.LensModel", "Exif.Photo.ExposureTime", "Exif.Photo.FNumber", "Exif.Photo.ISOSpeedRatings", "Exif.Photo.FocalLength" };
            foreach (string sf in src_files) {
                try {
                    var sm = new GExiv2.Metadata ();
                    sm.open_path (sf);
                    foreach (string t in tags) {
                        string? cur = xm.try_get_tag_string (t);
                        if (cur == null || cur == "") {
                            string? val = sm.try_get_tag_string (t);
                            if (val != null && val != "") xm.try_set_tag_string (t, val);
                        }
                    }
                    if (!got_gps) {
                        double lon = 0, lat = 0, alt = 0;
                        if (sm.get_gps_info (out lon, out lat, out alt) && (Math.fabs (lon) > 1e-6 || Math.fabs (lat) > 1e-6)) {
                            xm.set_gps_info (lon, lat, alt);
                            got_gps = true;
                        }
                    }
                } catch (Error e2) {}
            }
            xm.save_file (xmp_path);
            PhotoStudioMeta.populate_xmp_from_sources (xmp_path, dst_raw_path, null, 0);
        } catch (Error e1) {}
    }

    private void run_import () {
        string src_dir = entry_src.text.strip ();
        string dst_root = entry_dst.text.strip ();
        if (dst_root == "" || (selected_files.length == 0 && !FileUtils.test (src_dir, FileTest.IS_DIR))) {
            lbl_status.label = "Please select valid source files/folder and destination folder.";
            return;
        }

        var cfg = AppConfig.get_default ();
        cfg.last_import_dest = dst_root;
        cfg.save ();

        string[] media_exts = { ".jpg", ".jpeg", ".png", ".cr2", ".cr3", ".nef", ".arw", ".orf", ".rw2", ".raf", ".dng", ".pef", ".srw" };
        string[] found_files = {};

        if (selected_files.length > 0) {
            var seen = new HashTable<string, bool> (str_hash, str_equal);
            foreach (string sp in selected_files) {
                if (!seen.contains (sp) && FileUtils.test (sp, FileTest.EXISTS)) {
                    seen.insert (sp, true);
                    found_files += sp;
                }
                // Automaticky pribereme i sparovany RAW nebo JPG se stejnym nazvem ve stejne slozce
                string dir = Path.get_dirname (sp);
                string bname = Path.get_basename (sp);
                int dot = bname.last_index_of_char ('.');
                string stem = (dot > 0) ? bname.substring (0, dot) : bname;
                foreach (string ext in media_exts) {
                    string cand_low = Path.build_filename (dir, stem + ext);
                    string cand_up = Path.build_filename (dir, stem + ext.up ());
                    if (!seen.contains (cand_low) && FileUtils.test (cand_low, FileTest.EXISTS)) {
                        seen.insert (cand_low, true);
                        found_files += cand_low;
                    }
                    if (!seen.contains (cand_up) && FileUtils.test (cand_up, FileTest.EXISTS)) {
                        seen.insert (cand_up, true);
                        found_files += cand_up;
                    }
                }
            }
        } else {
            collect_files_recursive (src_dir, media_exts, ref found_files);
        }

        if (found_files.length == 0) {
            lbl_status.label = "No supported photos found to import.";
            return;
        }

        // Seskupíme páry podle (složka + základní název)
        var pair_map = new HashTable<string, GenericArray<string>> (str_hash, str_equal);
        string[] pair_keys = {};

        foreach (string fpath in found_files) {
            string dir = Path.get_dirname (fpath);
            string name = Path.get_basename (fpath);
            int dot = name.last_index_of_char ('.');
            string base_n = (dot > 0) ? name.substring (0, dot) : name;
            string key = dir + "/" + base_n;

            if (!pair_map.contains (key)) {
                pair_keys += key;
                var ga = new GenericArray<string> ();
                ga.add (fpath);
                pair_map.insert (key, ga);
            } else {
                pair_map.lookup (key).add (fpath);
            }
        }

        import_running = true;
        cancel_requested = false;
        btn_import.sensitive = false;
        btn_import.remove_css_class ("suggested-action");
        btn_cancel.visible = true;
        btn_cancel.sensitive = true;
        progress_bar.visible = true;
        progress_bar.fraction = 0.0;
        progress_bar.text = @"0 / $(pair_keys.length)";
        lbl_status.label = @"Starting import of $(pair_keys.length) item(s)...";

        string pattern_val = entry_pattern.text;
        string text_val = entry_text.text;
        string min_date_val = entry_from_date.text.strip ().replace (":", "-");
        bool use_date_sub = chk_date_subfolder.active;
        bool skip_dups = chk_skip_dups.active;
        bool lower_ext = chk_lower_ext.active;
        bool fill_author = chk_fill_author.active;
        // Seradit soubory podle nazvu/poradi na karte
        for (int a = 0; a < pair_keys.length - 1; a++) {
            for (int b = a + 1; b < pair_keys.length; b++) {
                if (strcmp (pair_keys[a], pair_keys[b]) > 0) {
                    string tmp_k = pair_keys[a];
                    pair_keys[a] = pair_keys[b];
                    pair_keys[b] = tmp_k;
                }
            }
        }
        int total_groups = pair_keys.length;

        new Thread<void> ("import-worker", () => {
            int imported = 0;
            int skipped = 0;
            int seq_counter = 1;
            string last_target_dir = dst_root;
            var db = PhotoDatabase.get_default ();

            for (int i = 0; i < total_groups; i++) {
                if (cancel_requested) break;
                var ga = pair_map.lookup (pair_keys[i]);
                if (ga == null || ga.length == 0) continue;
                string[] group = {};
                for (int g = 0; g < ga.length; g++) group += ga[g];

                string primary = group[0];
                string orig_b = Path.get_basename (primary);
                int d_idx = orig_b.last_index_of_char ('.');
                if (d_idx > 0) orig_b = orig_b.substring (0, d_idx);

                int cur_idx = i + 1;
                int imp_so_far = imported;
                int skip_so_far = skipped;
                double frac = (double) cur_idx / (double) total_groups;
                string fname_show = Path.get_basename (primary);
                Idle.add (() => {
                    progress_bar.fraction = frac;
                    progress_bar.text = @"$cur_idx / $total_groups ($((int) (frac * 100))%)";
                    lbl_status.label = @"Checking $cur_idx / $total_groups: $fname_show (imported: $imp_so_far, skipped: $skip_so_far)";
                    return false;
                });

                string exif_dt = "";
                foreach (string gf in group) {
                    exif_dt = RenameEngine.read_exif_date (gf);
                    if (exif_dt.length >= 10) break;
                }
                if (exif_dt.length < 10) {
                    try {
                        var fi = File.new_for_path (primary).query_info (FileAttribute.TIME_MODIFIED, FileQueryInfoFlags.NONE);
                        var mdt = new DateTime.from_unix_local ((int64) fi.get_attribute_uint64 (FileAttribute.TIME_MODIFIED));
                        if (mdt != null) exif_dt = mdt.format ("%Y:%m:%d %H:%M:%S");
                    } catch (Error e) {}
                }
                if (min_date_val.length >= 10 && exif_dt.length >= 10) {
                    string photo_day = exif_dt.substring (0, 10).replace (":", "-");
                    if (strcmp (photo_day, min_date_val.substring (0, 10)) < 0) {
                        skipped++;
                        continue;
                    }
                }
                string new_base = RenameEngine.render_pattern (pattern_val, exif_dt, orig_b, text_val, seq_counter);

                string target_dir = dst_root;
                if (use_date_sub) {
                    string date_part = (exif_dt.length >= 10)
                        ? exif_dt.substring (0, 10).replace (":", "-")
                        : new DateTime.now_local ().format ("%Y-%m-%d");
                    string clean_txt = RenameEngine.sanitize_token (text_val);
                    string sub = (clean_txt != "") ? @"$(date_part)_$clean_txt" : date_part;
                    target_dir = Path.build_filename (dst_root, sub);
                }
                DirUtils.create_with_parents (target_dir, 0755);
                last_target_dir = target_dir;

                string resolved_base = new_base;
                int burst_idx = 1;
                while (true) {
                    bool name_taken = false;
                    foreach (string src_file in group) {
                        int dot = src_file.last_index_of_char ('.');
                        string ext = (dot >= 0) ? src_file.substring (dot) : "";
                        if (lower_ext) ext = ext.down ();
                        if (FileUtils.test (Path.build_filename (target_dir, resolved_base + ext), FileTest.EXISTS)) {
                            name_taken = true;
                            break;
                        }
                    }
                    if (!name_taken) break;
                    resolved_base = @"$(new_base)_$burst_idx";
                    burst_idx++;
                }

                if (skip_dups) {
                    bool group_is_dup = false;
                    foreach (string sf_chk in group) {
                        try {
                            var info = File.new_for_path (sf_chk).query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE);
                            if (db.is_duplicate_in_catalog (info.get_size (), exif_dt, orig_b)) {
                                group_is_dup = true;
                                break;
                            }
                        } catch (Error e) {}
                    }
                    if (group_is_dup) {
                        skipped++;
                        continue;
                    }
                }

                bool any_copied = false;
                bool announced_copy = false;
                foreach (string src_file in group) {
                    int dot = src_file.last_index_of_char ('.');
                    string ext = (dot >= 0) ? src_file.substring (dot) : "";
                    if (lower_ext) ext = ext.down ();

                    string dst_file = Path.build_filename (target_dir, resolved_base + ext);
                    string low_e = ext.down ();
                    bool is_raw_ext = (low_e == ".cr2" || low_e == ".cr3" || low_e == ".nef" || low_e == ".arw" || low_e == ".orf" || low_e == ".rw2" || low_e == ".raf" || low_e == ".dng" || low_e == ".pef" || low_e == ".srw");
                    if (!announced_copy) {
                        announced_copy = true;
                        Idle.add (() => {
                            lbl_status.label = @"Importing $cur_idx / $total_groups: $fname_show";
                            return false;
                        });
                    }
                    try {
                        File.new_for_path (src_file).copy (File.new_for_path (dst_file), FileCopyFlags.NONE);
                        any_copied = true;
                        if (is_raw_ext) write_import_xmp_metadata (group, dst_file);
                    } catch (Error e) {}
                }

                if (any_copied) { if (fill_author) { var acfg = AppConfig.get_default ();
                        string a_n = acfg.artist_name.strip (), c_t = acfg.copyright_text.strip ();
                        if (a_n != "" || c_t != "") {
                            foreach (string ext in new string[] { "jpg", "JPG", "jpeg", "JPEG", "xmp", "XMP", "cr3.xmp", "CR3.xmp", "nef.xmp", "arw.xmp", "dng.xmp" }) {
                                PhotoStudioAuthor.write_to_file (Path.build_filename (target_dir, resolved_base + "." + ext), a_n, c_t, true);
                            }
                        } } imported++; seq_counter++; }
            }

            string final_dir = last_target_dir;
            int final_imported = imported;
            int final_skipped = skipped;
            bool was_cancelled = cancel_requested;
            Idle.add (() => {
                import_running = false;
                btn_import.sensitive = true;
                btn_import.add_css_class ("suggested-action");
                btn_cancel.visible = false;
                string ej = chk_eject_after.active ? (selected_files.length > 0 ? Path.get_dirname (selected_files[0]) : src_dir) : "";
                if (was_cancelled) {
                    lbl_status.label = @"Import cancelled! Imported $final_imported item(s).";
                    if (final_imported > 0) import_completed (final_dir, final_imported, "");
                } else if (final_imported == 0) {
                    progress_bar.visible = false;
                    lbl_status.label = @"0 files imported ($final_skipped skipped by date filter or already in catalog).";
                } else {
                    import_completed (final_dir, final_imported, ej);
                    this.close ();
                }
                return false;
            });
        });
    }

    private void collect_files_recursive (string dir_path, string[] exts, ref string[] out_files) {
        string[] local = out_files;
        try {
            var dir = Dir.open (dir_path, 0);
            string? name = null;
            while ((name = dir.read_name ()) != null) {
                if (name.has_prefix (".")) continue;
                string full = Path.build_filename (dir_path, name);
                if (FileUtils.test (full, FileTest.IS_DIR)) {
                    collect_files_recursive (full, exts, ref local);
                } else {
                    int dot = name.last_index_of_char ('.');
                    if (dot > 0 && (name.substring (dot).down () in exts)) {
                        local += full;
                    }
                }
            }
        } catch (Error e) {}
        out_files = local;
    }
}

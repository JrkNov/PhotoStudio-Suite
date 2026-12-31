using Gtk;
using Adw;

public class PhotoClipboardProvider : Gdk.ContentProvider {
    private string[] paths;
    private bool is_cut;

    public PhotoClipboardProvider (string[] file_paths, bool cut) {
        paths = file_paths;
        is_cut = cut;
    }

    public override Gdk.ContentFormats ref_formats () {
        var b = new Gdk.ContentFormatsBuilder ();
        b.add_mime_type ("x-special/gnome-copied-files");
        b.add_mime_type ("text/uri-list");
        b.add_gtype (typeof (Gdk.FileList));
        return b.to_formats ();
    }

    public override Gdk.ContentFormats ref_storable_formats () {
        return ref_formats ();
    }

    public override bool get_value (ref Value value) throws Error {
        if (value.holds (typeof (Gdk.FileList))) {
            var flist = new SList<GLib.File> ();
            foreach (string p in paths) flist.append (File.new_for_path (p));
            value.set_boxed (new Gdk.FileList.from_list (flist));
            return true;
        }
        return false;
    }

    public override async bool write_mime_type_async (string mime_type, OutputStream stream, int io_priority, Cancellable? cancellable) throws Error {
        var sb = new StringBuilder ();
        if (mime_type == "x-special/gnome-copied-files") {
            sb.append (is_cut ? "cut" : "copy");
            foreach (string p in paths) {
                sb.append_c ('\n');
                sb.append (File.new_for_path (p).get_uri ());
            }
        } else if (mime_type == "text/uri-list") {
            foreach (string p in paths) {
                sb.append (File.new_for_path (p).get_uri ());
                sb.append_c ('\n');
            }
        } else {
            return false;
        }
        size_t written = 0;
        return yield stream.write_all_async (sb.str.data, io_priority, cancellable, out written);
    }
}

public class PhotoLeaderWindow : Adw.ApplicationWindow {
    private Adw.ViewStack main_stack;
    private Adw.HeaderBar header_bar;
    private LibrarySidebarView sidebar_view;
    private LibraryGridView grid_view;
    private LibraryListView list_view;
    private Stack view_stack;
    private ToggleButton btn_mode_grid;
    private ToggleButton btn_mode_list;
    private DetailViewPage detail_view;
    private FullMapView full_map_view;
    private MiniMapPanel mini_map_panel;
    private TagAndMetaPanel tag_meta_panel;
    private Picture inspector_pic;
    private Button[] insp_star_btns = {};
    private uint inspector_gen = 0;
    private float inspector_ratio = 1.5f;
    private int last_insp_w = 0;
    private Box? right_panel_box = null;
    private Label lbl_insp_title;
    private Label lbl_insp_meta;
    private Expander exp_insp_exif;
    private Label lbl_insp_exif_full;
    private Button btn_remove_from_album;
    private Adw.ToastOverlay toast_overlay;
    private Button btn_eject_media;
    private MenuButton fav_menu_btn;
    private Menu fav_submenu = new Menu ();
    private VolumeMonitor? vol_monitor = null;

    private string current_folder = "";
    private MediaItem[] clipboard_items = {};
    private bool clipboard_is_cut = false;
    private string[] clipboard_folders = {};
    private bool clipboard_folders_is_cut = false;
    private bool folder_tree_focused = false;
    private string[] current_multi_folders = {};
    private bool current_recursive = false;
    private int64 current_album_id = 0;
    private string current_album_name = "";
    private int64 filter_tag_id = 0;
    private int64 filter_tag2_id = 0;
    private string search_query = "";
    private string filter_tag_path = "";
    private int filter_min_rating = 0;
    private bool filter_only_unrated = false;
    private string? pending_single_file = null;
    private bool skip_next_detail_sync = false;
    private FileMonitor? active_dir_monitor = null;
    private uint dir_monitor_debounce_id = 0;
    private int64 ignore_fs_until_us = 0;
    private double saved_sidebar_scroll = 0.0;

    public PhotoLeaderWindow (Adw.Application app, string? initial_path = null) {
        Object (application: app, title: "PhotoLeader", default_width: 1500, default_height: 900);

        var gtk_settings = Gtk.Settings.get_default ();
        if (gtk_settings != null) gtk_settings.gtk_icon_theme_name = "Adwaita";

        var config = AppConfig.get_default ();

        toast_overlay = new Adw.ToastOverlay ();
        var toolbar_view = new Adw.ToolbarView ();
        header_bar = new Adw.HeaderBar ();

        var btn_open = new Button.from_icon_name ("folder-open-symbolic");
        btn_open.tooltip_text = "Open Folder into Catalog";
        btn_open.clicked.connect (() => open_folder_dialog ());
        header_bar.pack_start (btn_open);

        fav_menu_btn = new MenuButton ();
        fav_menu_btn.icon_name = "starred-symbolic";
        fav_menu_btn.tooltip_text = "Favorite Folders (up to 10)";
        header_bar.pack_start (fav_menu_btn);

        var btn_import = new Button.with_label ("Import");
        btn_import.tooltip_text = "Import & Rename Photos from Card or Folder";
        btn_import.clicked.connect (() => open_import_dialog ());
        header_bar.pack_start (btn_import);

        btn_eject_media = new Button.from_icon_name ("media-eject-symbolic");
        btn_eject_media.visible = false;
        btn_eject_media.clicked.connect (() => eject_removable_media ());
        header_bar.pack_start (btn_eject_media);
        setup_volume_monitor ();

        main_stack = new Adw.ViewStack ();
        var switcher = new Adw.ViewSwitcher ();
        switcher.stack = main_stack;
        switcher.policy = Adw.ViewSwitcherPolicy.WIDE;
        header_bar.set_title_widget (switcher);
        var mode_box = new Box (Orientation.HORIZONTAL, 0);
        mode_box.add_css_class ("linked");
        btn_mode_grid = new ToggleButton (); btn_mode_grid.icon_name = "view-grid-symbolic"; btn_mode_grid.tooltip_text = "Thumbnail Grid View (G)"; btn_mode_grid.active = true;
        btn_mode_list = new ToggleButton (); btn_mode_list.icon_name = "view-list-symbolic"; btn_mode_list.tooltip_text = "Detailed Exposure & Metadata Table View (G)"; btn_mode_list.group = btn_mode_grid;
        btn_mode_grid.toggled.connect (() => {
            if (view_stack == null) return;
            if (btn_mode_grid.active) {
                var sel = list_view.get_selected_items ();
                view_stack.visible_child_name = "grid";
                sidebar_view.set_sort_section_visible (true);
                if (sel.length > 0) grid_view.pending_select_photo_id = sel[0].id;
                reload_current_view ();
            } else {
                var sel = (view_stack != null && view_stack.visible_child_name == "list") ? list_view.get_selected_items () : grid_view.get_selected_items ();
                list_view.sync_sort_from_config ();
                list_view.set_items (grid_view.get_all_items (), sel);
                view_stack.visible_child_name = "list";
                sidebar_view.set_sort_section_visible (false);
                list_view.focus_list ();
            }
        });
        mode_box.append (btn_mode_grid); mode_box.append (btn_mode_list);
        header_bar.pack_start (mode_box);

        var menu = new Menu ();

        var file_section = new Menu ();
        file_section.append ("Open Folder...", "win.open_folder");
        file_section.append_submenu ("Favorite Folders", fav_submenu);
        file_section.append ("Import from Card / Folder...", "win.import_photos");
        file_section.append ("Batch Rename Photos...", "win.batch_rename");
        menu.append_section (null, file_section);

        var sub_sec = new Menu ();
        var wf_sub = new Menu ();
        wf_sub.append ("Develop in PhotoLab", "win.run_photolab");
        wf_sub.append ("Cull Current Folder in PhotoSort", "win.run_photosort");
        wf_sub.append ("Print Selected... (Ctrl+P)", "win.system_print");
        wf_sub.append ("Print Selected in PhotoPrint", "win.run_photoprint");
        sub_sec.append_submenu ("Workflow & External Tools", wf_sub);

        var meta_sub = new Menu ();
        meta_sub.append ("Write XMP Sidecars for RAW", "win.write_raw_xmp");
        meta_sub.append ("Import Embedded Tags When Scanning", "win.import_embedded_tags");
        meta_sub.append ("Author & Copyright Settings...", "win.author_settings");
        sub_sec.append_submenu ("Metadata & Author", meta_sub);

        var bkp_sub = new Menu ();
        bkp_sub.append ("Backup Catalog Now", "win.backup_now");
        bkp_sub.append ("Set Backup Folder...", "win.set_backup_dir");
        bkp_sub.append ("Restore Catalog from Backup...", "win.restore_backup");
        bkp_sub.append ("Clean Missing Files from Catalog", "win.clean_missing");
        sub_sec.append_submenu ("Catalog & Backup", bkp_sub);

        var view_sub = new Menu ();
        view_sub.append ("System Theme", "app.theme('system')");
        view_sub.append ("Light Theme", "app.theme('light')");
        view_sub.append ("Dark Theme", "app.theme('dark')");
        view_sub.append ("Toggle Info Bar in Detail (I)", "win.toggle_detail_info");
        view_sub.append ("Toggle Details Panel in Detail (D)", "win.toggle_detail_sidebar");
        sub_sec.append_submenu ("Appearance & Detail View", view_sub);
        menu.append_section (null, sub_sec);

        var help_section = new Menu ();
        help_section.append ("User Guide & Help (F1)", "win.show_help");
        menu.append_section (null, help_section);

        var btn_help = new Button.from_icon_name ("help-browser-symbolic");
        btn_help.tooltip_text = "User Guide (F1)";
        btn_help.action_name = "win.show_help";
        var btn_about_suite = new Button.from_icon_name ("help-about-symbolic");
        btn_about_suite.tooltip_text = "About PhotoLeader";
        btn_about_suite.clicked.connect (() => PhotoStudioAbout.show (this, "PhotoLeader", "photoleader", "6.11.1", "DAM Photo Catalog, SD Card Importer, Metadata & GPS Map Manager."));
        header_bar.pack_end (btn_about_suite);
        header_bar.pack_end (btn_help);

        var menu_btn = new MenuButton ();
        menu_btn.icon_name = "open-menu-symbolic";
        menu_btn.menu_model = menu;
        header_bar.pack_end (menu_btn);

        toolbar_view.add_top_bar (header_bar);

        // --- KARTA 1: KNIHOVNA (3-PANELOVÉ ROZVRŽENÍ) ---
        var cfg_layout = AppConfig.get_default ();
        var outer_paned = new Paned (Orientation.HORIZONTAL);
        outer_paned.wide_handle = true;
        outer_paned.position = cfg_layout.left_pane_width.clamp (330, 900);
        outer_paned.resize_start_child = false;
        outer_paned.resize_end_child = true;
        outer_paned.shrink_start_child = false;

        var inner_paned = new Paned (Orientation.HORIZONTAL);
        inner_paned.wide_handle = true;
        inner_paned.position = cfg_layout.inner_pane_pos.clamp (400, 3200);
        inner_paned.resize_start_child = true;
        inner_paned.resize_end_child = false;

        this.close_request.connect (() => {
            var c = AppConfig.get_default ();
            c.left_pane_width = outer_paned.position;
            c.inner_pane_pos = inner_paned.position;
            c.save ();
            return false;
        });

        sidebar_view = new LibrarySidebarView ();
        sidebar_view.width_request = 330;
        outer_paned.set_start_child (sidebar_view);

        grid_view = new LibraryGridView ();
        list_view = new LibraryListView ();
        view_stack = new Stack ();
        view_stack.transition_type = StackTransitionType.CROSSFADE;
        view_stack.transition_duration = 110;
        view_stack.add_named (grid_view, "grid");
        view_stack.add_named (list_view, "list");
        view_stack.visible_child_name = "grid";
        inner_paned.set_start_child (view_stack);
        uint list_sel_tid = 0;
        list_view.item_activated.connect ((it) => {
            var all = list_view.get_sorted_items ();
            int idx = 0;
            for (int i = 0; i < all.length; i++) if (all[i].id == it.id) { idx = i; break; }
            skip_next_detail_sync = true;
            detail_view.show_items (all, idx);
            main_stack.visible_child_name = "detail";
        });
        list_view.selection_changed.connect ((sel_items) => {
            if (list_sel_tid != 0) { Source.remove (list_sel_tid); list_sel_tid = 0; }
            MediaItem[] snap = new MediaItem[sel_items.length];
            for (int i = 0; i < sel_items.length; i++) snap[i] = sel_items[i];
            list_sel_tid = Timeout.add (65, () => {
                list_sel_tid = 0;
                tag_meta_panel.set_selection (snap);
                mini_map_panel.update_selection (snap);
                update_inspector_info (snap);
                return false;
            });
        });
        list_view.open_with_requested.connect (() => open_selected_with_dialog ());
        list_view.add_to_album_requested.connect (() => add_selected_to_album_dialog ());
        list_view.copy_to_folder_requested.connect (() => copy_selected_dialog ());
        list_view.single_rename_requested.connect (() => open_single_rename_dialog ());
        list_view.rename_requested.connect (() => open_batch_rename_dialog ());
        list_view.move_to_folder_requested.connect (() => move_selected_dialog ());
        list_view.print_requested.connect (() => launch_photoprint ());
        list_view.delete_requested.connect (() => delete_selected_photos_dialog ());
        list_view.table_sort_changed.connect ((sm) => {
            var cfg = AppConfig.get_default ();
            if (cfg.sort_mode != sm) {
                cfg.sort_mode = sm;
                cfg.save ();
                sidebar_view.sync_sort_dropdown ();
                reload_current_view ();
            }
        });

        var right_panel = build_right_panel ();
        inner_paned.set_end_child (right_panel);
        inner_paned.notify["position"].connect (() => Idle.add (() => { sync_right_panel_sizes (); return false; }));
        this.notify["default-width"].connect (() => Idle.add (() => { sync_right_panel_sizes (); return false; }));
        this.notify["maximized"].connect (() => Timeout.add (60, () => { sync_right_panel_sizes (); return false; }));
        inner_paned.shrink_end_child = false;
        inner_paned.shrink_start_child = false;

        outer_paned.set_end_child (inner_paned);
        main_stack.add_titled_with_icon (outer_paned, "library", "Library", "view-grid-symbolic");

        // --- KARTA 2: DETAIL & LUPA / SLIDESHOW ---
        detail_view = new DetailViewPage ();
        main_stack.add_titled_with_icon (detail_view, "detail", "Detail & Loupe", "zoom-in-symbolic");

        // --- KARTA 3: INTERAKTIVNÍ MAPA OPENSTREETMAP ---
        full_map_view = new FullMapView ();
        full_map_view.return_to_grid_requested.connect (() => { Idle.add (() => { main_stack.visible_child_name = "library"; return false; }); });
        main_stack.add_titled_with_icon (full_map_view, "map", "Map", "mark-location-symbolic");

        toolbar_view.set_content (main_stack);
        toast_overlay.set_child (toolbar_view);
        this.set_content (toast_overlay);
        this.maximize ();
        this.notify["is-active"].connect (() => { if (this.is_active && main_stack.visible_child_name == "library") Timeout.add (120, () => { if (!(this.get_focus () is Gtk.Editable)) grid_view.focus_grid (); return false; }); });

        connect_signals ();
        register_actions ();
        sidebar_view.refresh_tag_filter ();

        open_target_path (initial_path ?? config.last_folder);
    }
    private void sync_right_panel_sizes () {
        if (right_panel_box == null) return;
        int pw = right_panel_box.get_width () - right_panel_box.margin_start - right_panel_box.margin_end;
        if (pw > 100) {
            if (pw != last_insp_w) {
                last_insp_w = pw;
                int th = ((int) Math.round ((double) pw / (double) inspector_ratio)).clamp (120, 2400);
                if (inspector_pic.height_request != th) inspector_pic.height_request = th;
            }
            if (mini_map_panel != null) mini_map_panel.sync_width_aspect (pw);
        }
    }

    public void open_target_path (string? raw_path) {
        if (raw_path == null || raw_path == "") return;
        var config = AppConfig.get_default ();

        if (FileUtils.test (raw_path, FileTest.IS_REGULAR)) {
            string dir = Path.get_dirname (raw_path);
            pending_single_file = raw_path;
            if (!dir.has_prefix (config.library_root)) sidebar_view.set_root_folder (dir);
            open_folder (dir);
        } else if (FileUtils.test (raw_path, FileTest.IS_DIR)) {
            pending_single_file = null;
            if (!raw_path.has_prefix (config.library_root)) sidebar_view.set_root_folder (raw_path);
            open_folder (raw_path);
        }
    }

    private Widget build_right_panel () {
        var scroll = new ScrolledWindow ();
        scroll.set_policy (PolicyType.NEVER, PolicyType.AUTOMATIC);
        scroll.width_request = 350;

        var box = new Box (Orientation.VERTICAL, 8);
        right_panel_box = box;
        box.margin_top = 10;
        box.margin_bottom = 12;
        box.margin_start = 10;
        box.margin_end = 10;

        inspector_pic = new Picture ();
        inspector_pic.hexpand = true;
        inspector_pic.halign = Align.FILL;
        inspector_pic.can_shrink = true;
        inspector_pic.content_fit = ContentFit.COVER;
        inspector_pic.height_request = 260;
        inspector_pic.tooltip_text = "Double-click to open in Detail & Loupe";
        var insp_dbl = new GestureClick ();
        insp_dbl.set_button (1);
        insp_dbl.released.connect ((n_press, x, y) => {
            if (n_press == 2) {
                grid_view.activate_selected ();
            }
        });
        inspector_pic.add_controller (insp_dbl);



        lbl_insp_title = new Label ("<b>Select a photo...</b>");
        lbl_insp_title.use_markup = true;
        lbl_insp_title.halign = Align.START;
        lbl_insp_title.wrap = true;
        lbl_insp_title.wrap_mode = Pango.WrapMode.WORD_CHAR;
        lbl_insp_title.max_width_chars = 32;

        lbl_insp_meta = new Label ("---");
        lbl_insp_meta.halign = Align.START;
        lbl_insp_meta.wrap = true;
        lbl_insp_meta.wrap_mode = Pango.WrapMode.WORD_CHAR;
        lbl_insp_meta.max_width_chars = 32;

        exp_insp_exif = new Expander ("Full EXIF & File Details");
        exp_insp_exif.expanded = false;
        lbl_insp_exif_full = new Label ("Select a single photo to inspect full EXIF tags.");
        lbl_insp_exif_full.halign = Align.START;
        lbl_insp_exif_full.wrap = true;
        lbl_insp_exif_full.wrap_mode = Pango.WrapMode.WORD_CHAR;
        lbl_insp_exif_full.max_width_chars = 32;
        lbl_insp_exif_full.selectable = true;
        lbl_insp_exif_full.margin_top = 4;
        lbl_insp_exif_full.margin_start = 6;
        exp_insp_exif.set_child (lbl_insp_exif_full);

        tag_meta_panel = new TagAndMetaPanel ();
        mini_map_panel = new MiniMapPanel ();

        var lbl_org = new Label ("<b>Organize &amp; Workflow</b>");
        lbl_org.use_markup = true;
        lbl_org.halign = Align.START;
        lbl_org.margin_top = 4;

        var btn_rename = new Button.with_label ("Batch Rename Selected / Folder...");
        btn_rename.clicked.connect (() => open_batch_rename_dialog ());

        var btn_copy = new Button.with_label ("Copy Selected to Folder...");
        btn_copy.tooltip_text = "Export/copy selected files (RAW+JPG+XMP) to an external working folder without modifying your catalog";
        btn_copy.clicked.connect (() => copy_selected_dialog ());

        var btn_move = new Button.with_label ("Move Selected to Folder...");
        btn_move.clicked.connect (() => move_selected_dialog ());

        var btn_delete = new Button.with_label ("Delete Selected Photos... (Del)");
        btn_delete.add_css_class ("destructive-action");
        btn_delete.clicked.connect (() => delete_selected_photos_dialog ());

        var btn_add_alb = new Button.with_label ("Add Selected to Album...");
        btn_add_alb.clicked.connect (() => add_selected_to_album_dialog ());

        btn_remove_from_album = new Button.with_label ("Remove from Current Album");
        btn_remove_from_album.visible = false;
        btn_remove_from_album.clicked.connect (() => remove_selected_from_current_album ());

        var btn_lab = new Button.with_label ("Develop Selected in PhotoLab");
        btn_lab.clicked.connect (() => launch_photolab ());

        var btn_sort = new Button.with_label ("Cull Folder in PhotoSort");
        btn_sort.clicked.connect (() => launch_photosort ());

        var btn_print = new Button.with_label ("Print Selected via PhotoPrint");
        btn_print.add_css_class ("suggested-action");
        btn_print.clicked.connect (() => launch_photoprint ());

        var insp_stars_box = new Box (Orientation.HORIZONTAL, 2);
        insp_stars_box.halign = Align.CENTER;
        var btn_clr_r = new Button.with_label ("×");
        btn_clr_r.add_css_class ("flat");
        btn_clr_r.add_css_class ("circular");
        btn_clr_r.tooltip_text = "Clear Rating (0 ★) for Selected";
        btn_clr_r.clicked.connect (() => apply_batch_rating (0));
        insp_stars_box.append (btn_clr_r);

        insp_star_btns = new Button[5];
        for (int i = 0; i < 5; i++) {
            int r_val = i + 1;
            var sb = new Button.with_label ("☆");
            sb.add_css_class ("flat");
            sb.add_css_class ("circular");
            sb.tooltip_text = @"Rate Selected $r_val ★";
            sb.clicked.connect (() => {
                var sel = (view_stack != null && view_stack.visible_child_name == "list") ? list_view.get_selected_items () : grid_view.get_selected_items ();
                bool all_same_r = (sel.length > 0);
                foreach (var it in sel) if (it.rating != r_val) { all_same_r = false; break; }
                if (all_same_r) apply_batch_rating (0);
                else apply_batch_rating (r_val);
            });
            insp_star_btns[i] = sb;
            insp_stars_box.append (sb);
        }

        box.append (inspector_pic);
        box.append (insp_stars_box);
        box.append (lbl_insp_title);
        box.append (lbl_insp_meta);
        box.append (exp_insp_exif);
        box.append (new Separator (Orientation.HORIZONTAL));
        box.append (tag_meta_panel.assigned_header_box);
        box.append (new Separator (Orientation.HORIZONTAL));
        box.append (mini_map_panel);
        box.append (new Separator (Orientation.HORIZONTAL));
        box.append (tag_meta_panel);
        box.append (new Separator (Orientation.HORIZONTAL));
        var lbl_wf = new Label ("<b>Workflow &amp; Output</b>");
        lbl_wf.use_markup = true;
        lbl_wf.halign = Align.START;
        lbl_wf.margin_top = 4;

        lbl_org.label = "<b>File Operations</b>";
        lbl_org.margin_top = 6;
        btn_delete.margin_top = 8;

        var btn_open_with = new Button.with_label ("Open Selected With...");
        btn_open_with.tooltip_text = "Open selected photo(s) in an external editor such as Darktable or GIMP";
        btn_open_with.clicked.connect (() => open_selected_with_dialog ());

        box.append (lbl_wf);
        box.append (btn_add_alb);
        box.append (btn_remove_from_album);
        box.append (btn_lab);
        box.append (btn_sort);
        box.append (btn_open_with);
        box.append (btn_print);
        box.append (new Separator (Orientation.HORIZONTAL));
        var btn_single_rename = new Button.with_label ("Rename File... (F2)");
        btn_single_rename.tooltip_text = "Rename selected photo base filename (applies to paired JPG/RAW and XMP)";
        btn_single_rename.clicked.connect (() => open_single_rename_dialog ());

        box.append (lbl_org);
        box.append (btn_single_rename);
        box.append (btn_rename);
        box.append (btn_copy);
        box.append (btn_move);
        box.append (btn_delete);

        scroll.set_child (box);
        return scroll;
    }

    private void connect_signals () {
        sidebar_view.folders_multi_selected.connect ((paths, recursive) => {
            folder_tree_focused = true;
            current_multi_folders = paths;
            current_folder = (paths.length > 0) ? paths[0] : "";
            current_album_id = 0;
            current_recursive = recursive;
            sync_tag_scope_counts ();
            reload_current_view ();
        });
        sidebar_view.folder_selected.connect ((path, recursive) => {
            folder_tree_focused = true;
            current_multi_folders = {};
            search_query = "";
            sidebar_view.clear_search_silently ();
            current_folder = path;
            current_album_id = 0;
            current_recursive = recursive;
            sidebar_view.select_folder (path);
            watch_current_folder (path);
            sync_tag_scope_counts ();
            reload_current_view ();
        });
        sidebar_view.album_selected.connect ((aid, aname) => { filter_tag_id = 0; open_album (aid, aname); });
        sidebar_view.album_renamed.connect ((aid, new_name) => { if (current_album_id == aid) open_album (aid, new_name); });
        sidebar_view.tag2_filter_selected.connect ((tid2) => { filter_tag2_id = tid2; if (filter_tag_id > 0) reload_current_view (); });
        sidebar_view.map_area_pick_requested.connect (() => {
            main_stack.visible_child_name = "map";
            full_map_view.start_area_selection ();
        });
        sidebar_view.map_area_cleared.connect (() => {
            PhotoDatabase.get_default ().geo_filter_active = false;
            reload_current_view ();
        });
        sidebar_view.extra_filters_changed.connect ((untagged_only, no_gps_only) => {
            var db = PhotoDatabase.get_default ();
            db.filter_untagged_only = untagged_only;
            db.filter_no_gps_only = no_gps_only;
            reload_current_view ();
        });
        full_map_view.area_filter_selected.connect ((min_lat, max_lat, min_lon, max_lon) => {
            var db = PhotoDatabase.get_default ();
            db.geo_filter_active = true;
            db.geo_min_lat = min_lat;
            db.geo_max_lat = max_lat;
            db.geo_min_lon = min_lon;
            db.geo_max_lon = max_lon;
            sidebar_view.set_map_area_filter_ui (true, min_lat, max_lat, min_lon, max_lon);
            main_stack.visible_child_name = "library";
            reload_current_view ();
            toast_overlay.add_toast (new Adw.Toast ("Filtered photos by selected map area."));
        });
        sidebar_view.tag_filter_selected.connect ((tid, tpath) => { filter_tag_id = tid; filter_tag_path = tpath; reload_current_view (); });
        sidebar_view.filter_changed.connect ((min_r, only_unrated) => { filter_min_rating = min_r; filter_only_unrated = only_unrated; reload_current_view (); });
        sidebar_view.folder_renamed.connect ((old_p, new_p) => { if (current_folder == old_p) open_folder (new_p); });
        sidebar_view.folder_copy_requested.connect ((src_dir) => copy_folder_to_work_dialog (src_dir));
        sidebar_view.folder_move_requested.connect ((src_dir) => move_folder_dialog (src_dir));
        sidebar_view.folder_delete_requested.connect ((dir_path) => delete_folder_dialog (dir_path));
        sidebar_view.sort_changed.connect (() => reload_current_view ());
        sidebar_view.search_changed.connect ((q) => {
            search_query = q.strip ();
            reload_current_view ();
        });

        tag_meta_panel.author_save_requested.connect ((artist, copyright) => {
            var sel = (view_stack != null && view_stack.visible_child_name == "list") ? list_view.get_selected_items () : grid_view.get_selected_items ();
            if (sel.length == 0) return;
            MediaItem[] batch = sel;
            int total = batch.length;
            ignore_fs_until_us = get_monotonic_time () + 30000000;
            new Thread<void> ("author-save-worker", () => {
                for (int i = 0; i < total; i++) {
                    var item = batch[i];
                    ignore_fs_until_us = get_monotonic_time () + 5000000;
                    if (item.jpeg_path != null && FileUtils.test (item.jpeg_path, FileTest.EXISTS)) PhotoStudioAuthor.write_to_file (item.jpeg_path, artist, copyright, false);
                    string sxmp = Path.build_filename (item.folder_path, item.base_name + ".xmp");
                    if (item.raw_path != null && !FileUtils.test (sxmp, FileTest.EXISTS)) {
                        try { FileUtils.set_contents (sxmp, "<?xpacket begin=\"\xef\xbb\xbf\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?>\n<x:xmpmeta xmlns:x=\"adobe:ns:meta/\">\n <rdf:RDF xmlns:rdf=\"http://w3.org\">\n  <rdf:Description rdf:about=\"\" xmlns:xmp=\"http://adobe.com\"/>\n </rdf:RDF>\n</x:xmpmeta>\n<?xpacket end=\"w\"?>\n"); } catch (Error e) {}
                        PhotoStudioMeta.populate_xmp_from_sources (sxmp, item.raw_path, item.jpeg_path, item.rating);
                    }
                    if (FileUtils.test (sxmp, FileTest.EXISTS)) PhotoStudioAuthor.write_to_file (sxmp, artist, copyright, false);
                    if (item.raw_path != null && FileUtils.test (item.raw_path + ".xmp", FileTest.EXISTS)) PhotoStudioAuthor.write_to_file (item.raw_path + ".xmp", artist, copyright, false);
                    int done = i + 1;
                    if (done == 1 || done % 5 == 0 || done == total) {
                        Idle.add (() => { grid_view.set_external_progress (done, total, "Saving Author..."); return false; });
                    }
                }
                Idle.add (() => {
                    ignore_fs_until_us = get_monotonic_time () + 2000000;
                    grid_view.set_external_progress (0, 0, "");
                    update_inspector_info (batch);
                    toast_overlay.add_toast (new Adw.Toast (@"Artist and Copyright saved to $total item(s)."));
                    return false;
                });
            });
        });
        tag_meta_panel.tags_structure_changed.connect (() => sync_tag_scope_counts ());
        tag_meta_panel.batch_progress.connect ((done, total, msg) => { ignore_fs_until_us = get_monotonic_time () + 1500000; grid_view.set_external_progress (done, total, msg); });
        tag_meta_panel.metadata_modified.connect (() => {
            ignore_fs_until_us = get_monotonic_time () + 1500000;
            var sel = (view_stack != null && view_stack.visible_child_name == "list") ? list_view.get_selected_items () : grid_view.get_selected_items ();
            update_inspector_info (sel);
        if (view_stack != null && view_stack.visible_child_name == "list") list_view.refresh_visible ();
            mini_map_panel.update_selection (sel);
            toast_overlay.add_toast (new Adw.Toast ("Metadata and XMP/EXIF updated."));
        });

        mini_map_panel.open_full_map_requested.connect (() => {
            Idle.add (() => { main_stack.visible_child_name = "map"; return false; });
        });

        mini_map_panel.gps_assigned_from_map.connect ((lat, lon) => {
            ignore_fs_until_us = get_monotonic_time () + 3000000;
            update_inspector_info (grid_view.get_selected_items ());
            toast_overlay.add_toast (new Adw.Toast (@"Assigned GPS (%.5f, %.5f) from map.".printf (lat, lon)));
        });

        grid_view.open_with_requested.connect (() => open_selected_with_dialog ());
        grid_view.add_to_album_requested.connect (() => add_selected_to_album_dialog ());
        grid_view.copy_to_folder_requested.connect (() => copy_selected_dialog ());
        grid_view.single_rename_requested.connect (() => open_single_rename_dialog ());
        grid_view.rename_requested.connect (() => open_batch_rename_dialog ());
        grid_view.move_to_folder_requested.connect (() => move_selected_dialog ());
        grid_view.print_requested.connect (() => launch_photoprint ());
        grid_view.delete_requested.connect (() => delete_selected_photos_dialog ());

        var gv_click = new GestureClick ();
        gv_click.set_button (0);
        gv_click.pressed.connect ((n, x, y) => { folder_tree_focused = false; });
        grid_view.add_controller (gv_click);
        grid_view.selection_changed.connect ((sel_items) => {
            tag_meta_panel.set_selection (sel_items);
            mini_map_panel.update_selection (sel_items);
            update_inspector_info (sel_items);

            if (pending_single_file != null) {
                var all = grid_view.get_items ();
                for (int i = 0; i < all.length; i++) {
                    if (all[i].jpeg_path == pending_single_file || all[i].raw_path == pending_single_file) {
                        pending_single_file = null;
                        detail_view.show_items (all, i);
                        main_stack.visible_child_name = "detail";
                        break;
                    }
                }
            }
        });

        grid_view.folder_loaded.connect ((all) => {
            if (view_stack != null && view_stack.visible_child_name == "list") list_view.set_items (all, (list_view.pending_select_index >= 0) ? null : grid_view.get_selected_items ());
            if (pending_single_file != null) {
                string target_base = Path.get_basename (pending_single_file);
                for (int i = 0; i < all.length; i++) {
                    bool match = (all[i].jpeg_path == pending_single_file || all[i].raw_path == pending_single_file);
                    if (!match && all[i].jpeg_path != null && Path.get_basename (all[i].jpeg_path) == target_base) match = true;
                    if (!match && all[i].raw_path != null && Path.get_basename (all[i].raw_path) == target_base) match = true;
                    if (match) {
                        pending_single_file = null;
                        skip_next_detail_sync = true;
                        detail_view.show_items (all, i);
                        main_stack.visible_child_name = "detail";
                        break;
                    }
                }
            }
        });

        grid_view.item_activated.connect ((all_items, idx) => {
            skip_next_detail_sync = true;
            detail_view.show_items (all_items, idx);
            main_stack.visible_child_name = "detail";
        });

        full_map_view.open_photo_detail.connect ((all_items, idx) => {
            skip_next_detail_sync = true;
            detail_view.show_items (all_items, idx);
            main_stack.visible_child_name = "detail";
        });

        detail_view.back_requested.connect ((final_idx) => {
            if (this.fullscreened) { this.unfullscreen (); header_bar.visible = true; }
            main_stack.visible_child_name = "library";
            if (final_idx >= 0) {
                Idle.add (() => {
                    grid_view.select_and_scroll_to (final_idx);
                    return false;
                });
            }
        });

        detail_view.fullscreen_toggled.connect (() => toggle_fullscreen_mode ());
        grid_view.item_rating_clicked.connect ((it, nr) => {
            ignore_fs_until_us = get_monotonic_time () + 2000000;
            it.rating = nr.clamp (0, 5);
            var db = PhotoDatabase.get_default ();
            db.update_rating (it.id, it.rating);
            string[] flat_t;
            string[] hier_t;
            db.get_xmp_tag_arrays (it.id, out flat_t, out hier_t);
            MetadataWriter.write_item_metadata (it, flat_t, hier_t);
            if (it.badge_area != null) it.badge_area.queue_draw ();
            update_inspector_info (grid_view.get_selected_items ());
        });
        detail_view.rating_changed.connect ((item) => update_inspector_info (grid_view.get_selected_items ()));
        detail_view.open_with_requested.connect ((idx) => { grid_view.select_and_scroll_to (idx); open_selected_with_dialog (); });
        detail_view.add_to_album_requested.connect ((idx) => { grid_view.select_and_scroll_to (idx); add_selected_to_album_dialog (); });
        detail_view.copy_to_folder_requested.connect ((idx) => { grid_view.select_and_scroll_to (idx); copy_selected_dialog (); });
        detail_view.print_requested.connect ((idx) => { grid_view.select_and_scroll_to (idx); launch_photoprint (); });
        detail_view.delete_requested.connect ((idx) => {
            grid_view.select_and_scroll_to (idx);
            delete_selected_photos_dialog (true);
        });

        bool force_close_after_save = false;
        this.close_request.connect (() => {
            if (!force_close_after_save && tag_meta_panel.pending_write_jobs > 0) {
                toast_overlay.add_toast (new Adw.Toast ("Saving XMP/EXIF metadata in background before closing..."));
                Timeout.add (250, () => {
                    if (tag_meta_panel.pending_write_jobs <= 0) {
                        force_close_after_save = true;
                        this.close ();
                        return false;
                    }
                    return true;
                });
                return true;
            }
            return false;
        });

        main_stack.notify["visible-child-name"].connect (() => {
            if (main_stack.visible_child_name != "library") {
                double cur_s = sidebar_view.get_scroll_pos ();
                if (cur_s > 0.0) saved_sidebar_scroll = cur_s;
            }
            if (main_stack.visible_child_name == "detail") {
                if (skip_next_detail_sync) {
                    skip_next_detail_sync = false;
                    return;
                }
                var all = grid_view.get_items ();
                var sel = (view_stack != null && view_stack.visible_child_name == "list") ? list_view.get_selected_items () : grid_view.get_selected_items ();
                int start_idx = 0;
                if (sel.length > 0) {
                    for (int i = 0; i < all.length; i++) {
                        if (all[i].id == sel[0].id) { start_idx = i; break; }
                    }
                }
                if (all.length > 0) detail_view.show_items (all, start_idx);
            } else if (main_stack.visible_child_name == "map") {
                detail_view.stop_slideshow ();
                full_map_view.load_items (grid_view.get_items (), grid_view.get_selected_items ());
            } else {
                detail_view.stop_slideshow ();
                sidebar_view.restore_scroll_pos (saved_sidebar_scroll);
                int last_idx = detail_view.get_current_index ();
                if (last_idx >= 0) {
                    Idle.add (() => {
                        grid_view.select_and_scroll_to (last_idx);
                        return false;
                    });
                }
            }
        });

        var win_keys = new EventControllerKey ();
        win_keys.set_propagation_phase (PropagationPhase.CAPTURE);
        win_keys.key_pressed.connect ((keyval, keycode, state) => {
            if (main_stack.visible_child_name == "detail") {
                if (!(this.get_focus () is Gtk.Editable) && (keyval == Gdk.Key.m || keyval == Gdk.Key.M)) {
                    detail_view.stop_slideshow ();
                    main_stack.visible_child_name = "map";
                    return true;
                }
                return detail_view.handle_key_event (keyval);
            }
            if (keyval == Gdk.Key.F1) { new HelpDialog (this).present (); return true; }
            if ((state & Gdk.ModifierType.CONTROL_MASK) != 0 && (keyval == Gdk.Key.t || keyval == Gdk.Key.T)) {
                tag_meta_panel.focus_tag_entry ();
                return true;
            }
            if (keyval == Gdk.Key.F2 && main_stack.visible_child_name == "library" && !(this.get_focus () is Gtk.Editable)) { if (folder_tree_focused) sidebar_view.trigger_rename_selected_folder (); else open_single_rename_dialog (); return true; }
            if ((keyval == Gdk.Key.Delete || keyval == Gdk.Key.KP_Delete) && main_stack.visible_child_name == "library" && folder_tree_focused && !(this.get_focus () is Gtk.Editable)) { string sf = sidebar_view.get_selected_folder (); if (sf != "") delete_folder_dialog (sf); return true; }
            if (keyval == Gdk.Key.F5) {
                if (current_folder != "" && search_query == "" && filter_tag_id == 0 && current_album_id == 0) {
                    grid_view.load_folder (current_folder, filter_min_rating, filter_only_unrated, current_recursive, true);
                } else {
                    reload_current_view ();
                }
                toast_overlay.add_toast (new Adw.Toast ("Rescanning folder and metadata from disk..."));
                return true;
            }
            if ((state & Gdk.ModifierType.CONTROL_MASK) != 0 && (state & Gdk.ModifierType.SHIFT_MASK) != 0) {
                if (keyval == Gdk.Key.c || keyval == Gdk.Key.C) {
                    if (tag_meta_panel.copy_gps_to_clipboard_or_sync ()) {
                        toast_overlay.add_toast (new Adw.Toast ("GPS coordinates copied to clipboard."));
                    }
                    return true;
                }
                if (keyval == Gdk.Key.v || keyval == Gdk.Key.V) {
                    if (tag_meta_panel.paste_gps_from_clipboard ()) {
                        toast_overlay.add_toast (new Adw.Toast ("GPS coordinates pasted to selection."));
                    }
                    return true;
                }
            }
            if ((state & Gdk.ModifierType.CONTROL_MASK) != 0 && (keyval == Gdk.Key.p || keyval == Gdk.Key.P)) {
                system_print_selected ();
                return true;
            }
            if ((state & Gdk.ModifierType.CONTROL_MASK) != 0 && (keyval == Gdk.Key.f || keyval == Gdk.Key.F)) {
                sidebar_view.focus_search ();
                return true;
            }
            if (keyval == Gdk.Key.F11) { toggle_fullscreen_mode (); return true; }
            if (!(this.get_focus () is Gtk.Editable)) {
                if (main_stack.visible_child_name == "library") {
                    bool is_list = (view_stack != null && view_stack.visible_child_name == "list");
                    if ((keyval == Gdk.Key.g || keyval == Gdk.Key.G) && (state & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.ALT_MASK)) == 0) {
                        if (btn_mode_grid.active) btn_mode_list.active = true; else btn_mode_grid.active = true;
                        return true;
                    }
                    if ((keyval == Gdk.Key.b || keyval == Gdk.Key.B) && (state & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.ALT_MASK)) == 0) {
                        var all_b = is_list ? list_view.get_sorted_items () : grid_view.get_all_items ();
                        var sel_b = is_list ? list_view.get_selected_items () : grid_view.get_selected_items ();
                        int idx_b = 0;
                        if (sel_b.length > 0) for (int i = 0; i < all_b.length; i++) if (all_b[i].id == sel_b[0].id) { idx_b = i; break; }
                        if (all_b.length > 0) {
                            skip_next_detail_sync = true;
                            detail_view.show_items (all_b, idx_b);
                            main_stack.visible_child_name = "detail";
                            Timeout.add (40, () => { detail_view.start_slideshow (true); return false; });
                        }
                        return true;
                    }
                    if (keyval == Gdk.Key.m || keyval == Gdk.Key.M) { main_stack.visible_child_name = "map"; return true; }
                    if (is_list) {
                        if (keyval == Gdk.Key.Up || keyval == Gdk.Key.BackSpace) { list_view.move_selection (-1); return true; }
                        if (keyval == Gdk.Key.Down || keyval == Gdk.Key.space) { list_view.move_selection (1); return true; }
                        if (keyval == Gdk.Key.Return || keyval == Gdk.Key.KP_Enter) { list_view.activate_selected (); return true; }
                        if (keyval == Gdk.Key.Delete || keyval == Gdk.Key.KP_Delete) { delete_selected_photos_dialog (); return true; }
                    } else {
                        if (keyval == Gdk.Key.Left) { grid_view.move_selection (-1); return true; }
                        if (keyval == Gdk.Key.Right) { grid_view.move_selection (1); return true; }
                        if (keyval == Gdk.Key.Up) { grid_view.move_selection_row (-1); return true; }
                        if (keyval == Gdk.Key.Down) { grid_view.move_selection_row (1); return true; }
                        if (keyval == Gdk.Key.Return || keyval == Gdk.Key.KP_Enter) { grid_view.activate_selected (); return true; }
                        if (keyval == Gdk.Key.Delete || keyval == Gdk.Key.KP_Delete) { delete_selected_photos_dialog (); return true; }
                    }
                } else if (main_stack.visible_child_name == "map") {
                    if (keyval == Gdk.Key.Escape || keyval == Gdk.Key.m || keyval == Gdk.Key.M) {
                        main_stack.visible_child_name = "library";
                        return true;
                    }
                    if (full_map_view.handle_key_event (keyval)) return true;
                }
                if (keyval >= Gdk.Key.@0 && keyval <= Gdk.Key.@5) {
                    apply_batch_rating ((int) (keyval - Gdk.Key.@0));
                    return true;
                }
                if (keyval >= Gdk.Key.KP_0 && keyval <= Gdk.Key.KP_5) {
                    apply_batch_rating ((int) (keyval - Gdk.Key.KP_0));
                    return true;
                }
            }
            return false;
        });
        ((Gtk.Widget) this).add_controller (win_keys);
    }

    private void show_author_settings_dialog () {
        var cfg = AppConfig.get_default ();
        var dlg = new Adw.Dialog () { title = "Default Author & Copyright", content_width = 420 };
        var outer = new Box (Orientation.VERTICAL, 0);
        outer.append (new Adw.HeaderBar ());
        var box = new Box (Orientation.VERTICAL, 10) { margin_top = 16, margin_bottom = 16, margin_start = 16, margin_end = 16 };
        var lbl = new Label ("Used by Import Wizard (optional) and 'Fill Mine' in the Metadata Inspector.") { wrap = true, xalign = 0.0f };
        lbl.add_css_class ("dim-label");
        var e_art = new Entry () { text = cfg.artist_name, placeholder_text = "Artist / Photographer name..." };
        var e_cop = new Entry () { text = cfg.copyright_text, placeholder_text = "e.g. © 2026 Jiří Novotný. All rights reserved." };
        var btn_s = new Button.with_label ("Save Settings") { halign = Align.END };
        btn_s.add_css_class ("suggested-action");
        btn_s.clicked.connect (() => { cfg.artist_name = e_art.text.strip (); cfg.copyright_text = e_cop.text.strip (); cfg.save (); toast_overlay.add_toast (new Adw.Toast ("Default Artist and Copyright saved.")); dlg.close (); });
        box.append (lbl); box.append (new Label ("Default Artist:") { xalign = 0.0f }); box.append (e_art); box.append (new Label ("Default Copyright:") { xalign = 0.0f }); box.append (e_cop); box.append (btn_s);
        outer.append (box); dlg.child = outer; dlg.present (this);
    }

    private void toggle_fullscreen_mode () {
        if (this.fullscreened) { this.unfullscreen (); header_bar.visible = true; }
        else { this.fullscreen (); header_bar.visible = false; }
    }
    private void apply_batch_rating (int r) {
        var sel = (view_stack != null && view_stack.visible_child_name == "list") ? list_view.get_selected_items () : grid_view.get_selected_items ();
        if (sel.length == 0) return;
        int effective_r = r;
        if (r == 0) {
            bool any_rated = false;
            foreach (var m in sel) {
                if (m.rating > 0) { any_rated = true; break; }
            }
            if (!any_rated) effective_r = 1;
        }
        ignore_fs_until_us = get_monotonic_time () + 2000000;
        var db = PhotoDatabase.get_default ();
        foreach (var m in sel) {
            m.rating = effective_r.clamp (0, 5);
            db.update_rating (m.id, m.rating);
            string[] flat_t;
            string[] hier_t;
            db.get_xmp_tag_arrays (m.id, out flat_t, out hier_t);
            MetadataWriter.write_item_metadata (m, flat_t, hier_t);
            if (m.badge_area != null) m.badge_area.queue_draw ();
        }
        update_inspector_info (sel);
        toast_overlay.add_toast (new Adw.Toast (@"Set rating to $r ★ for $(sel.length) item(s)."));
    }

    private Mount[] get_removable_mounts () {
        Mount[] res = {};
        if (vol_monitor == null) return res;
        foreach (var m in vol_monitor.get_mounts ()) {
            if (m.is_shadowed ()) continue;
            var root = m.get_root ();
            string? rp = (root != null) ? root.get_path () : null;
            bool in_media = (rp != null && (rp.has_prefix ("/media/") || rp.has_prefix ("/run/media/") || rp.has_prefix ("/mnt/")));
            if (m.can_eject () || (m.can_unmount () && in_media)) {
                res += m;
            }
        }
        return res;
    }

    private void refresh_eject_button () {
        if (btn_eject_media == null) return;
        var mounts = get_removable_mounts ();
        if (mounts.length == 0) {
            btn_eject_media.visible = false;
        } else {
            string[] names = {};
            foreach (var m in mounts) names += m.get_name ();
            btn_eject_media.tooltip_text = @"Safely Eject Card / Device ($(string.joinv (", ", names)))";
            btn_eject_media.visible = true;
        }
    }

    private void setup_volume_monitor () {
        vol_monitor = VolumeMonitor.get ();
        vol_monitor.mount_added.connect ((m) => refresh_eject_button ());
        vol_monitor.mount_removed.connect ((m) => refresh_eject_button ());
        vol_monitor.mount_changed.connect ((m) => refresh_eject_button ());
        refresh_eject_button ();
    }

    public void eject_removable_media (string? preferred_path = null) {
        var mounts = get_removable_mounts ();
        if (mounts.length == 0) {
            toast_overlay.add_toast (new Adw.Toast ("No removable memory card or camera mounted."));
            return;
        }
        Mount target = mounts[0];
        if (preferred_path != null && preferred_path != "") {
            foreach (var m in mounts) {
                var r = m.get_root ();
                string? rp = (r != null) ? r.get_path () : null;
                if (rp != null && (preferred_path == rp || preferred_path.has_prefix (rp + "/"))) {
                    target = m;
                    break;
                }
            }
        }
        string dev_name = target.get_name ();
        var mount_op = new Gtk.MountOperation (this);
        if (target.can_eject ()) {
            target.eject_with_operation.begin (MountUnmountFlags.NONE, mount_op, null, (obj, res) => {
                try {
                    target.eject_with_operation.end (res);
                    refresh_eject_button ();
                    toast_overlay.add_toast (new Adw.Toast (@"Safe to remove $dev_name."));
                } catch (Error e) {
                    toast_overlay.add_toast (new Adw.Toast (@"Could not eject $dev_name: $(e.message)"));
                }
            });
        } else if (target.can_unmount ()) {
            target.unmount_with_operation.begin (MountUnmountFlags.NONE, mount_op, null, (obj, res) => {
                try {
                    target.unmount_with_operation.end (res);
                    refresh_eject_button ();
                    toast_overlay.add_toast (new Adw.Toast (@"Safe to remove $dev_name."));
                } catch (Error e) {
                    toast_overlay.add_toast (new Adw.Toast (@"Could not unmount $dev_name: $(e.message)"));
                }
            });
        }
    }

    private void open_import_dialog () {
        var dlg = new ImportDialog (this);
        dlg.import_completed.connect ((dest_folder, count, eject_src) => {
            sidebar_view.rebuild_folder_tree ();
            sidebar_view.select_folder (dest_folder);
            open_folder (dest_folder);
            toast_overlay.add_toast (new Adw.Toast (@"Imported $count photo pair(s) into $(Path.get_basename (dest_folder))."));
            if (eject_src != "") {
                Timeout.add (350, () => {
                    eject_removable_media (eject_src);
                    return false;
                });
            }
        });
        dlg.present ();
    }

    private void open_single_rename_dialog () {
        var sel = (view_stack != null && view_stack.visible_child_name == "list") ? list_view.get_selected_items () : grid_view.get_selected_items ();
        if (sel.length == 0) return;
        var m = sel[0];

        string stem = m.base_name;
        int hash_idx = stem.index_of_char ('#');
        string suffix_tag = (hash_idx > 0) ? stem.substring (hash_idx) : "";
        if (hash_idx > 0) stem = stem.substring (0, hash_idx);

        var dlg = new Adw.AlertDialog ("Rename File", "Enter new base filename (applies to paired JPG/RAW and XMP):");
        var entry = new Entry ();
        entry.text = stem;
        entry.activates_default = true;
        dlg.set_extra_child (entry);
        dlg.add_response ("cancel", "Cancel");
        dlg.add_response ("ok", "Rename");
        dlg.set_response_appearance ("ok", Adw.ResponseAppearance.SUGGESTED);
        dlg.set_default_response ("ok");

        dlg.response.connect ((resp) => {
            if (resp != "ok") return;
            string new_stem = entry.text.strip ().replace ("/", "_");
            if (new_stem == "" || new_stem == stem) return;

            string jpg_ext = "";
            if (m.jpeg_path != null) {
                string jb = Path.get_basename (m.jpeg_path);
                int d = jb.last_index_of_char ('.');
                if (d >= 0) jpg_ext = jb.substring (d);
            }
            string raw_ext = "";
            if (m.raw_path != null) {
                string rb = Path.get_basename (m.raw_path);
                int d = rb.last_index_of_char ('.');
                if (d >= 0) raw_ext = rb.substring (d);
            }

            if ((m.jpeg_path != null && FileUtils.test (Path.build_filename (m.folder_path, new_stem + jpg_ext), FileTest.EXISTS)) ||
                (m.raw_path != null && FileUtils.test (Path.build_filename (m.folder_path, new_stem + raw_ext), FileTest.EXISTS))) {
                toast_overlay.add_toast (new Adw.Toast ("A file with that name already exists in this folder."));
                return;
            }

            string? new_jpg = null;
            string? new_raw = null;
            if (m.jpeg_path != null && FileUtils.test (m.jpeg_path, FileTest.EXISTS)) {
                string dst = Path.build_filename (m.folder_path, new_stem + jpg_ext);
                if (move_single_file (m.jpeg_path, dst)) {
                    new_jpg = dst;
                    if (FileUtils.test (m.jpeg_path + ".photolab.json", FileTest.EXISTS)) move_single_file (m.jpeg_path + ".photolab.json", dst + ".photolab.json");
                    if (FileUtils.test (m.jpeg_path + ".xmp", FileTest.EXISTS)) move_single_file (m.jpeg_path + ".xmp", dst + ".xmp");
                    string jx = Path.build_filename (m.folder_path, stem + ".xmp");
                    if (FileUtils.test (jx, FileTest.EXISTS)) move_single_file (jx, Path.build_filename (m.folder_path, new_stem + ".xmp"));
                }
            }
            if (m.raw_path != null && FileUtils.test (m.raw_path, FileTest.EXISTS)) {
                string dst = Path.build_filename (m.folder_path, new_stem + raw_ext);
                if (move_single_file (m.raw_path, dst)) {
                    new_raw = dst;
                    string old_xmp = Path.build_filename (m.folder_path, stem + ".xmp");
                    if (FileUtils.test (old_xmp, FileTest.EXISTS)) {
                        move_single_file (old_xmp, Path.build_filename (m.folder_path, new_stem + ".xmp"));
                    }
                    string old_dt_xmp = m.raw_path + ".xmp";
                    if (FileUtils.test (old_dt_xmp, FileTest.EXISTS)) {
                        move_single_file (old_dt_xmp, dst + ".xmp");
                    }
                    if (FileUtils.test (m.raw_path + ".photolab.json", FileTest.EXISTS)) move_single_file (m.raw_path + ".photolab.json", dst + ".photolab.json");
                }
            }
            if (new_jpg != null || new_raw != null) {
                ignore_fs_until_us = get_monotonic_time () + 1500000;
                grid_view.pending_select_photo_id = m.id;
                PhotoDatabase.get_default ().update_photo_paths (m.id, m.folder_path, new_jpg, new_raw, new_stem + suffix_tag);
                reload_current_view ();
                toast_overlay.add_toast (new Adw.Toast (@"Renamed to $new_stem."));
            }
        });
        dlg.present (this);
        Idle.add (() => { entry.grab_focus (); entry.select_region (0, -1); return false; });
    }

    private void open_batch_rename_dialog () {
        var targets = grid_view.get_selected_items ();
        if (targets.length == 0) {
            targets = grid_view.get_items ();
        }
        if (targets.length == 0) {
            toast_overlay.add_toast (new Adw.Toast ("No photos available to rename."));
            return;
        }
        var dlg = new BatchRenameDialog (this, targets);
        dlg.rename_completed.connect ((count) => {
            ignore_fs_until_us = get_monotonic_time () + 2000000;
            reload_current_view ();
            toast_overlay.add_toast (new Adw.Toast (@"Renamed $count photo pair(s)."));
        });
        dlg.present ();
    }

    private string build_full_exif_markup (MediaItem item) {
        var lines = new GenericArray<string> ();

        // Velikost souboru (JPG i RAW)
        string size_parts = "";
        if (item.jpeg_path != null && FileUtils.test (item.jpeg_path, FileTest.EXISTS)) {
            try {
                var info = File.new_for_path (item.jpeg_path).query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE);
                double mb = info.get_size () / (1024.0 * 1024.0);
                size_parts += @"JPG: %.2f MB".printf (mb);
            } catch (Error e) {}
        }
        if (item.raw_path != null && FileUtils.test (item.raw_path, FileTest.EXISTS)) {
            try {
                var info = File.new_for_path (item.raw_path).query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE);
                double mb = info.get_size () / (1024.0 * 1024.0);
                if (size_parts != "") size_parts += "  ·  ";
                size_parts += @"$(item.get_raw_extension ()): %.2f MB".printf (mb);
            } catch (Error e) {}
        }
        if (size_parts != "") lines.add (@"<span color='#9a9996'><b>File Size:</b></span> $size_parts");

        string path = item.get_primary_path ();
        if (path == "" || !FileUtils.test (path, FileTest.EXISTS)) {
            return string.joinv ("\n", lines.data);
        }

        try {
            var meta = new GExiv2.Metadata ();
            meta.open_path (path);

            string make_s = (meta.try_get_tag_interpreted_string ("Exif.Image.Make") ?? "").strip ();
            string model_s = (meta.try_get_tag_interpreted_string ("Exif.Image.Model") ?? "").strip ();
            string cam = (make_s != "" && model_s.down ().has_prefix (make_s.down ())) ? model_s : (make_s + " " + model_s).strip ();
            if (cam == "" && item.camera_model != "") cam = item.camera_model;
            if (cam != "") lines.add (@"<span color='#9a9996'><b>Camera:</b></span> $(Markup.escape_text (cam))");

            string? lens = meta.try_get_tag_interpreted_string ("Exif.Photo.LensModel");
            if (lens == null || lens.strip () == "") lens = meta.try_get_tag_interpreted_string ("Xmp.aux.Lens");
            if ((lens == null || lens.strip () == "") && item.lens_model != "") lens = item.lens_model;
            if (lens != null && lens.strip () != "") lines.add (@"<span color='#9a9996'><b>Lens:</b></span> $(Markup.escape_text (lens.strip ()))");

            string? fl = meta.try_get_tag_interpreted_string ("Exif.Photo.FocalLength");
            string? fl35 = meta.try_get_tag_interpreted_string ("Exif.Photo.FocalLengthIn35mmFilm");
            if (fl != null && fl.strip () != "") {
                string fl_str = fl.strip ();
                if (fl35 != null && fl35.strip () != "" && fl35.strip () != "0 mm") fl_str += @" (35mm eq: $(fl35.strip ()))";
                lines.add (@"<span color='#9a9996'><b>Focal Length:</b></span> $(Markup.escape_text (fl_str))");
            }

            string? exp_t = meta.try_get_tag_interpreted_string ("Exif.Photo.ExposureTime");
            string? fnum = meta.try_get_tag_interpreted_string ("Exif.Photo.FNumber");
            string? iso = meta.try_get_tag_interpreted_string ("Exif.Photo.ISOSpeedRatings");
            string[] exp_arr = {};
            if (exp_t != null && exp_t.strip () != "") exp_arr += exp_t.strip ();
            if (fnum != null && fnum.strip () != "") exp_arr += fnum.strip ();
            if (iso != null && iso.strip () != "") exp_arr += @"ISO $(iso.strip ())";
            if (exp_arr.length > 0) lines.add (@"<span color='#9a9996'><b>Exposure:</b></span> $(Markup.escape_text (string.joinv ("  ·  ", exp_arr)))");

            string? prog = meta.try_get_tag_interpreted_string ("Exif.Photo.ExposureProgram");
            string? bias = meta.try_get_tag_interpreted_string ("Exif.Photo.ExposureBiasValue");
            string? meter = meta.try_get_tag_interpreted_string ("Exif.Photo.MeteringMode");
            string[] mode_arr = {};
            if (prog != null && prog.strip () != "") mode_arr += prog.strip ();
            if (bias != null && bias.strip () != "") mode_arr += @"EV $(bias.strip ())";
            if (meter != null && meter.strip () != "") mode_arr += meter.strip ();
            if (mode_arr.length > 0) lines.add (@"<span color='#9a9996'><b>Program / Metering:</b></span> $(Markup.escape_text (string.joinv ("  ·  ", mode_arr)))");

            string? wb = meta.try_get_tag_interpreted_string ("Exif.Photo.WhiteBalance");
            string? flash = meta.try_get_tag_interpreted_string ("Exif.Photo.Flash");
            string? cs = meta.try_get_tag_interpreted_string ("Exif.Photo.ColorSpace");
            string[] opt_arr = {};
            if (wb != null && wb.strip () != "") opt_arr += @"WB: $(wb.strip ())";
            if (flash != null && flash.strip () != "") opt_arr += @"Flash: $(flash.strip ())";
            if (cs != null && cs.strip () != "") opt_arr += cs.strip ();
            if (opt_arr.length > 0) lines.add (@"<span color='#9a9996'><b>Optics / Color:</b></span> $(Markup.escape_text (string.joinv ("  ·  ", opt_arr)))");

            double lat = 0.0, lon = 0.0, alt = 0.0;
            if (meta.try_get_gps_info (out lon, out lat, out alt) && alt != 0.0) {
                lines.add (@"<span color='#9a9996'><b>Altitude:</b></span> %.1f m".printf (alt));
            }

            string? sw = meta.try_get_tag_interpreted_string ("Exif.Image.Software");
            if (sw != null && sw.strip () != "") lines.add (@"<span color='#9a9996'><b>Software:</b></span> $(Markup.escape_text (sw.strip ()))");

            string? artist = meta.try_get_tag_interpreted_string ("Exif.Image.Artist");
            if (artist != null && artist.strip () != "") lines.add (@"<span color='#9a9996'><b>Artist:</b></span> $(Markup.escape_text (artist.strip ()))");

            string? copy = meta.try_get_tag_interpreted_string ("Exif.Image.Copyright");
            if (copy != null && copy.strip () != "") lines.add (@"<span color='#9a9996'><b>Copyright:</b></span> $(Markup.escape_text (copy.strip ()))");
        } catch (Error e) {}

        return (lines.length > 0) ? string.joinv ("\n", lines.data) : "No extended EXIF metadata found.";
    }

    private void update_inspector_stars (MediaItem[] sel_items) {
        if (insp_star_btns.length < 5) return;
        int show_r = 0;
        if (sel_items.length == 1) {
            show_r = sel_items[0].rating;
        } else if (sel_items.length > 1) {
            int first_r = sel_items[0].rating;
            bool all_same = true;
            foreach (var it in sel_items) if (it.rating != first_r) { all_same = false; break; }
            if (all_same) show_r = first_r;
        }
        for (int i = 0; i < 5; i++) {
            var lbl = insp_star_btns[i].get_child () as Label;
            if (lbl == null) { lbl = new Label (""); insp_star_btns[i].set_child (lbl); }
            if (i < show_r) lbl.set_markup ("<span foreground='#F5C211' size='120%'>★</span>");
            else lbl.set_markup ("<span alpha='55%' size='120%'>☆</span>");
        }
    }

    private void update_inspector_info (MediaItem[] sel_items) {
        update_inspector_stars (sel_items);
        if (sel_items.length == 0) {
            inspector_pic.set_paintable (null);
            lbl_insp_title.set_markup ("<b>No selection</b>");
            lbl_insp_meta.label = "---";
            if (lbl_insp_exif_full != null) lbl_insp_exif_full.label = "No photo selected.";
            return;
        }

        var first = sel_items[0];
        string path = first.get_primary_path ();
        bool file_exists = (path != "" && FileUtils.test (path, FileTest.EXISTS));

        inspector_gen++;
        uint cur_gen = inspector_gen;
        if (file_exists) {
            string? jp = first.jpeg_path, rp = first.raw_path;
            new Thread<void> ("insp-load", () => {
                Gdk.Texture? tex = null;
                float rat = 1.5f;
                try {
                    Gdk.Pixbuf? raw = null;
                    if (jp != null && FileUtils.test (jp, FileTest.EXISTS)) raw = new Gdk.Pixbuf.from_file_at_scale (jp, 2048, 2048, true);
                    else if (rp != null && FileUtils.test (rp, FileTest.EXISTS)) {
                        var meta = new GExiv2.Metadata (); meta.open_path (rp);
                        var prevs = meta.get_preview_properties ();
                        if (prevs != null && prevs.length > 0) {
                            var img = meta.get_preview_image (prevs[prevs.length - 1]);
                            raw = new Gdk.Pixbuf.from_stream_at_scale (new MemoryInputStream.from_data (img.get_data ()), 2048, 2048, true);
                        }
                    }
                    if (raw != null) {
                        var ori = raw.apply_embedded_orientation () ?? raw;
                        if (ori.height > 0) rat = ((float) ori.width / (float) ori.height).clamp (0.5f, 2.5f);
                        tex = Gdk.Texture.for_pixbuf (ori);
                    }
                } catch (Error e) {}
                Idle.add (() => {
                    if (cur_gen != inspector_gen) return false;
                    if (tex != null) {
                        inspector_ratio = rat;
                        var par = inspector_pic.get_parent ();
                        int pw = (par != null) ? (par.get_width () - par.margin_start - par.margin_end) : 0;
                        if (pw > 100) { last_insp_w = pw; inspector_pic.height_request = ((int) Math.round ((double) pw / (double) rat)).clamp (120, 2400); }
                        inspector_pic.set_paintable (tex);
                    } else inspector_pic.set_paintable (null);
                    return false;
                });
            });
        } else inspector_pic.set_paintable (null);

        if (sel_items.length == 1) {
            string pair_info = first.is_pair () ? @"RAW + JPG ($(first.get_raw_extension ()))" : (first.is_raw_only () ? first.get_raw_extension () : "JPEG");
            string gps_str = first.has_gps ? @"%.5f, %.5f".printf (first.latitude, first.longitude).replace (",", ".") : "None";
            string alt_line = "";
            if (first.has_gps && file_exists) {
                try {
                    var gmeta = new GExiv2.Metadata ();
                    gmeta.open_path (first.get_primary_path ());
                    double alt = 0.0;
                    if (gmeta.try_get_gps_altitude (out alt) && alt.is_finite () && alt.abs () > 0.01) {
                        char[] b_alt = new char[double.DTOSTR_BUF_SIZE];
                        alt_line = @"\n<span color='#9a9996'><b>Altitude:</b></span> $(alt.format (b_alt, "%.0f")) m a.s.l.";
                    }
                } catch (Error e) {}
            }
            string status_line = file_exists
                ? @"<b>Folder:</b> $(Markup.escape_text (first.folder_path))"
                : @"<span color='#e01b24'><b>⚠ File missing on disk:</b></span> $(Markup.escape_text (first.folder_path))";
            lbl_insp_meta.tooltip_text = first.folder_path;
            lbl_insp_title.set_markup (@"<b>$(Markup.escape_text (first.get_display_filename ()))</b>");
            string stars_markup = (first.rating > 0)
                ? "<span color='#f5c211' size='large'>" + (first.rating == 1 ? "★" : first.rating == 2 ? "★★" : first.rating == 3 ? "★★★" : first.rating == 4 ? "★★★★" : "★★★★★") + "</span>"
                : "<span color='#9a9996'>0 ★</span>";
            lbl_insp_meta.set_markup (
                @"$status_line\n" +
                @"<span color='#9a9996'><b>Format:</b></span> $pair_info · $(first.width)×$(first.height)\n" +
                @"<span color='#9a9996'><b>Capture:</b></span> $(first.get_formatted_capture_date ())\n" +
                @"<span color='#9a9996'><b>GPS:</b></span> $gps_str · <span color='#9a9996'><b>Rating:</b></span> $stars_markup$alt_line"
            );
            if (lbl_insp_exif_full != null) lbl_insp_exif_full.set_markup (build_full_exif_markup (first));
        } else {
            lbl_insp_title.set_markup (@"<b>$(sel_items.length) photos selected</b>");
            lbl_insp_meta.label = "Ready for batch tagging, time shift, GPS edit, rename, move, or print.";
            if (lbl_insp_exif_full != null) lbl_insp_exif_full.label = "Select a single photo to view full EXIF details.";
        }
    }

    private void register_actions () {
        var key_ctrl = new EventControllerKey ();
        key_ctrl.set_propagation_phase (PropagationPhase.CAPTURE);
        key_ctrl.key_pressed.connect ((keyval, keycode, state) => {
            if (main_stack.visible_child_name != "library") return false;
            if (this.get_focus () is Gtk.Editable) return false;
            bool ctrl = (state & Gdk.ModifierType.CONTROL_MASK) != 0;
            if (!ctrl) return false;
            uint low = Gdk.keyval_to_lower (keyval);
            if (low == Gdk.Key.a) {
                if (folder_tree_focused) return true;
                if (view_stack != null && view_stack.visible_child_name == "list") list_view.select_all (); else grid_view.select_all ();
                return true;
            } else if (low == Gdk.Key.c) {
                if (folder_tree_focused) { copy_folders_to_clipboard (false); return true; }
                var sel = (view_stack != null && view_stack.visible_child_name == "list") ? list_view.get_selected_items () : grid_view.get_selected_items ();
                if (sel.length > 0) copy_items_to_system_clipboard (sel, false);
                return true;
            } else if (low == Gdk.Key.x) {
                if (folder_tree_focused) { copy_folders_to_clipboard (true); return true; }
                var sel = (view_stack != null && view_stack.visible_child_name == "list") ? list_view.get_selected_items () : grid_view.get_selected_items ();
                if (sel.length > 0) copy_items_to_system_clipboard (sel, true);
                return true;
            } else if (low == Gdk.Key.v) {
                if (folder_tree_focused && clipboard_folders.length > 0) { paste_clipboard_folders (); return true; }
                paste_clipboard_items ();
                return true;
            } else if (low == Gdk.Key.m) {
                if (folder_tree_focused) { move_folder_dialog (sidebar_view.get_selected_folder ()); return true; }
                move_selected_dialog ();
                return true;
            }
            return false;
        });
        ((Widget) this).add_controller (key_ctrl);

        var clean_act = new SimpleAction ("clean_missing", null);
        clean_act.activate.connect (() => {
            toast_overlay.add_toast (new Adw.Toast ("Checking catalog for missing files..."));
            new Thread<void> ("catalog-cleaner", () => {
                int removed = PhotoDatabase.get_default ().clean_missing_files ();
                Idle.add (() => {
                    reload_current_view ();
                    toast_overlay.add_toast (new Adw.Toast (@"Removed $removed missing file record(s) from catalog."));
                    return false;
                });
            });
        });
        this.add_action (clean_act);

        var open_act = new SimpleAction ("open_folder", null);
        open_act.activate.connect (() => open_folder_dialog ());
        this.add_action (open_act);

        var act_add_fav = new SimpleAction ("add_fav_folder", null);
        act_add_fav.activate.connect (() => {
            if (current_folder != "" && FileUtils.test (current_folder, FileTest.IS_DIR)) {
                AppConfig.get_default ().add_favorite_folder (current_folder);
                refresh_favorites_ui ();
            }
        });
        this.add_action (act_add_fav);

        var act_open_fav = new SimpleAction ("open_fav_folder", VariantType.INT32);
        act_open_fav.activate.connect ((param) => {
            int idx = param.get_int32 ();
            var favs = AppConfig.get_default ().favorite_folders;
            if (idx >= 0 && idx < favs.length) open_favorite_path (favs[idx]);
        });
        this.add_action (act_open_fav);

        var imp_act = new SimpleAction ("import_photos", null);
        imp_act.activate.connect (() => open_import_dialog ());
        this.add_action (imp_act);

        var ren_act = new SimpleAction ("batch_rename", null);
        ren_act.activate.connect (() => open_batch_rename_dialog ());
        this.add_action (ren_act);

        var lab_act = new SimpleAction ("run_photolab", null);
        lab_act.activate.connect (() => launch_photolab ());
        this.add_action (lab_act);

        var sort_act = new SimpleAction ("run_photosort", null);
        sort_act.activate.connect (() => launch_photosort ());
        this.add_action (sort_act);

        var auth_act = new SimpleAction ("author_settings", null);
        auth_act.activate.connect (() => show_author_settings_dialog ());
        this.add_action (auth_act);

        var help_act = new SimpleAction ("show_help", null);
        help_act.activate.connect (() => new HelpDialog (this).present ());
        this.add_action (help_act);

        var act_bkp_now = new SimpleAction ("backup_now", null);
        act_bkp_now.activate.connect (() => trigger_manual_backup ());
        this.add_action (act_bkp_now);

        var act_bkp_dir = new SimpleAction ("set_backup_dir", null);
        act_bkp_dir.activate.connect (() => choose_backup_folder_dialog (false));
        this.add_action (act_bkp_dir);



        var act_bkp_rst = new SimpleAction ("restore_backup", null);
        act_bkp_rst.activate.connect (() => restore_catalog_dialog ());
        this.add_action (act_bkp_rst);

        var cfg_xmp = AppConfig.get_default ();
        var act_xmp = new PropertyAction ("write_raw_xmp", cfg_xmp, "write-raw-xmp");
        this.add_action (act_xmp);
        var act_imp_tags = new PropertyAction ("import_embedded_tags", cfg_xmp, "import-embedded-tags");
        this.add_action (act_imp_tags);
        cfg_xmp.notify["import-embedded-tags"].connect (() => {
            cfg_xmp.save ();
            string st = cfg_xmp.import_embedded_tags ? "Enabled (imports XMP/IPTC keywords from scanned photos)" : "Disabled (keeps your tag tree clean from foreign photo tags)";
            toast_overlay.add_toast (new Adw.Toast (@"Import Embedded Tags: $st"));
        });
        cfg_xmp.notify["write-raw-xmp"].connect (() => {
            cfg_xmp.save ();
            string st = cfg_xmp.write_raw_xmp ? "Enabled (writes .xmp next to RAW)" : "Disabled (writes only to DB and JPEG)";
            toast_overlay.add_toast (new Adw.Toast (@"XMP Sidecar Writing: $st"));
        });

        // Automaticka denni zaloha na pozadi (3 sekundy po startu, rotace poslednich 7 kopii)
        Timeout.add_seconds (3, () => {
            var cfg_b = AppConfig.get_default ();
            string today = new DateTime.now_local ().format ("%Y-%m-%d");
            if (cfg_b.backup_folder != "" && cfg_b.last_auto_backup_date != today) {
                string? saved_path = PhotoDatabase.get_default ().backup_database_to_folder (cfg_b.backup_folder, 7);
                if (saved_path != null) {
                    cfg_b.last_auto_backup_date = today;
                    cfg_b.save ();
                }
            }
            return false;
        });

        var sys_print_act = new SimpleAction ("system_print", null);
        sys_print_act.activate.connect (() => system_print_selected ());
        this.add_action (sys_print_act);

        var act_d_info = new SimpleAction ("toggle_detail_info", null);
        act_d_info.activate.connect (() => detail_view.toggle_info_bar ());
        this.add_action (act_d_info);

        var act_d_side = new SimpleAction ("toggle_detail_sidebar", null);
        act_d_side.activate.connect (() => detail_view.toggle_details_panel ());
        this.add_action (act_d_side);


        var print_act = new SimpleAction ("run_photoprint", null);
        print_act.activate.connect (() => launch_photoprint ());
        this.add_action (print_act);
    }

    private void watch_current_folder (string folder_path) {
        if (dir_monitor_debounce_id > 0) {
            Source.remove (dir_monitor_debounce_id);
            dir_monitor_debounce_id = 0;
        }
        if (active_dir_monitor != null) {
            active_dir_monitor.cancel ();
            active_dir_monitor = null;
        }
        try {
            var dir_file = File.new_for_path (folder_path);
            active_dir_monitor = dir_file.monitor_directory (FileMonitorFlags.NONE, null);
            active_dir_monitor.changed.connect ((file, other_file, event_type) => {
                if (event_type != FileMonitorEvent.DELETED && event_type != FileMonitorEvent.CREATED && event_type != FileMonitorEvent.MOVED_IN && event_type != FileMonitorEvent.MOVED_OUT && event_type != FileMonitorEvent.CHANGES_DONE_HINT) {
                    return;
                }
                if (tag_meta_panel.pending_write_jobs > 0 || get_monotonic_time () < ignore_fs_until_us) {
                    return;
                }
                string name = file.get_basename () ?? "";
                string low = name.down ();
                // Ignorujeme docasne a .xmp soubory, reagujeme pouze na pridane/smazane obrazky
                if (low.has_prefix (".") || low.has_suffix (".xmp") || low.has_suffix (".tmp")) return;
                bool is_img = low.has_suffix (".jpg") || low.has_suffix (".jpeg") || low.has_suffix (".png") ||
                              low.has_suffix (".cr3") || low.has_suffix (".cr2") || low.has_suffix (".nef") ||
                              low.has_suffix (".arw") || low.has_suffix (".dng") || low.has_suffix (".raf") ||
                              low.has_suffix (".orf") || low.has_suffix (".rw2");
                if (!is_img) return;

                if (dir_monitor_debounce_id > 0) Source.remove (dir_monitor_debounce_id);
                dir_monitor_debounce_id = Timeout.add (2500, () => {
                    if (grid_view.is_scanning) return true;
                    dir_monitor_debounce_id = 0;
                    if (current_folder == folder_path && current_album_id == 0) {
                        reload_current_view ();
                    }
                    return false;
                });
            });
        } catch (Error e) {}
    }

    private void sync_tag_scope_counts () {
        var db_scope = PhotoDatabase.get_default ();
        db_scope.active_scope_folder = current_folder;
        db_scope.active_scope_recursive = current_recursive;
        db_scope.active_scope_album_id = current_album_id;
        tag_meta_panel.rebuild_tag_tree ();
        sidebar_view.refresh_tag_filter ();
    }

    public void open_folder (string folder_path) {
        if (!FileUtils.test (folder_path, FileTest.IS_DIR)) return;
        current_folder = folder_path;
        refresh_favorites_ui ();
        current_album_id = 0;
        sidebar_view.select_folder (folder_path);
        watch_current_folder (folder_path);
        current_album_name = "";
        btn_remove_from_album.visible = false;

        var cfg = AppConfig.get_default ();
        cfg.last_folder = folder_path;
        cfg.save ();
        sync_tag_scope_counts ();
        reload_current_view ();
    }

    public void open_album (int64 album_id, string album_name) {
        current_album_id = album_id;
        current_album_name = album_name;
        btn_remove_from_album.visible = true;
        sync_tag_scope_counts ();
        reload_current_view ();
    }

    private void reload_current_view () {
        if (filter_tag_id > 0) {
            grid_view.load_by_tag (filter_tag_id, filter_tag_path, filter_min_rating, filter_only_unrated, filter_tag2_id, current_folder, current_recursive, current_album_id, search_query);
        } else if (search_query != "") {
            grid_view.load_search (search_query, filter_min_rating, filter_only_unrated, current_folder, current_recursive);
        } else if (current_album_id > 0) {
            grid_view.load_album (current_album_id, current_album_name, filter_min_rating, filter_only_unrated);
        } else if (current_multi_folders.length >= 2) {
            grid_view.load_folders_multi (current_multi_folders, filter_min_rating, filter_only_unrated, current_recursive);
        } else if (current_folder != "") {
            grid_view.load_folder (current_folder, filter_min_rating, filter_only_unrated, current_recursive);
        }
    }

    private void delete_selected_photos_dialog (bool reopen_detail = false) {
        var sel = (view_stack != null && view_stack.visible_child_name == "list") ? list_view.get_selected_items () : grid_view.get_selected_items ();
        if (sel.length == 0) return;

        var dlg = new Adw.AlertDialog (
            @"Move $(sel.length) Selected Photo(s) to Trash?",
            "The selected files (JPG, RAW & XMP) will be moved to the system Trash and removed from your catalog."
        );
        dlg.add_response ("cancel", "Cancel");
        dlg.add_response ("trash", "Move to Trash");
        dlg.set_response_appearance ("trash", Adw.ResponseAppearance.DESTRUCTIVE);
        dlg.set_default_response ("trash");

        dlg.response.connect ((resp) => {
            if (resp != "trash") return;
            var db = PhotoDatabase.get_default ();
            int deleted_cnt = 0;
            int failed_cnt = 0;

            foreach (var m in sel) {
                string[] files_to_del = {};
                if (m.jpeg_path != null) { files_to_del += m.jpeg_path; if (FileUtils.test (m.jpeg_path + ".photolab.json", FileTest.EXISTS)) files_to_del += (m.jpeg_path + ".photolab.json"); }
                if (m.raw_path != null) { files_to_del += m.raw_path; if (FileUtils.test (m.raw_path + ".photolab.json", FileTest.EXISTS)) files_to_del += (m.raw_path + ".photolab.json"); }
                string xmp_p = Path.build_filename (m.folder_path, m.base_name + ".xmp");
                if (FileUtils.test (xmp_p, FileTest.EXISTS)) files_to_del += xmp_p;
                if (m.raw_path != null && FileUtils.test (m.raw_path + ".xmp", FileTest.EXISTS)) files_to_del += (m.raw_path + ".xmp");

                bool ok_all = true;
                foreach (string fp in files_to_del) {
                    if (!FileUtils.test (fp, FileTest.EXISTS)) continue;
                    try {
                        File.new_for_path (fp).trash ();
                    } catch (Error e) {
                        ok_all = false;
                    }
                }
                if (ok_all) {
                    if (m.id > 0) db.delete_photo_by_id (m.id);
                    deleted_cnt++;
                } else {
                    failed_cnt++;
                }
            }
            bool in_list = (view_stack != null && view_stack.visible_child_name == "list");
            int keep_idx = reopen_detail ? detail_view.get_current_index () : (in_list ? list_view.get_first_selected_index () : grid_view.get_first_selected_index ());
            ignore_fs_until_us = get_monotonic_time () + 1500000;
            grid_view.pending_select_index = keep_idx;
            if (in_list) list_view.pending_select_index = keep_idx;
            reload_current_view ();
            if (reopen_detail) {
                Timeout.add (120, () => {
                    var rem = grid_view.get_items ();
                    if (rem.length > 0) {
                        int next_i = keep_idx.clamp (0, rem.length - 1);
                        skip_next_detail_sync = true;
                        detail_view.show_items (rem, next_i);
                        main_stack.visible_child_name = "detail";
                    } else {
                        if (this.fullscreened) { this.unfullscreen (); header_bar.visible = true; }
                        main_stack.visible_child_name = "library";
                    }
                    return false;
                });
            }
            string tmsg = (failed_cnt > 0)
                ? @"Moved $deleted_cnt photo(s) to Trash ($failed_cnt could not be trashed)."
                : @"Moved $deleted_cnt photo(s) to Trash.";
            toast_overlay.add_toast (new Adw.Toast (tmsg));
        });
        dlg.present (this);
    }

    private void delete_folder_dialog (string dir_path) {
        var cfg = AppConfig.get_default ();
        string[] sel = sidebar_view.get_selected_folders (), targets = {};
        foreach (string d in sel) if (d != "" && d != cfg.library_root && FileUtils.test (d, FileTest.IS_DIR)) targets += d;
        if (targets.length == 0 && dir_path != "" && dir_path != cfg.library_root && FileUtils.test (dir_path, FileTest.IS_DIR)) targets += dir_path;
        if (targets.length == 0) return;

        string title = (targets.length == 1) ? @"Move Folder '$(Path.get_basename (targets[0]))' to Trash?" : @"Move $(targets.length) Selected Folders to Trash?";
        string body = (targets.length == 1)
            ? @"Folder '$(Path.get_basename (targets[0]))' and all files inside it will be moved to the system Trash and removed from your SQLite catalog."
            : @"$(targets.length) selected folders and all files inside them will be moved to the system Trash and removed from your SQLite catalog.";

        var dlg = new Adw.AlertDialog (title, body);
        dlg.add_response ("cancel", "Cancel");
        dlg.add_response ("trash", "Move to Trash");
        dlg.set_response_appearance ("trash", Adw.ResponseAppearance.DESTRUCTIVE);
        dlg.set_default_response ("trash");

        dlg.response.connect ((resp) => {
            if (resp != "trash") return;
            var db = PhotoDatabase.get_default ();
            bool need_fallback = (current_multi_folders.length > 0);
            string fallback_dir = Path.get_dirname (targets[0]);
            int moved_trash = 0;
            foreach (string sd in targets) {
                try {
                    File.new_for_path (sd).trash ();
                    db.delete_folder_records (sd);
                    moved_trash++;
                    if (current_folder == sd || current_folder.has_prefix (sd + "/")) need_fallback = true;
                } catch (Error e) {
                    toast_overlay.add_toast (new Adw.Toast (@"Could not move '$(Path.get_basename (sd))' to Trash: $(e.message)"));
                }
            }
            current_multi_folders = {};
            sidebar_view.rebuild_folder_tree ();
            if (need_fallback) {
                string target_open = (fallback_dir != "" && FileUtils.test (fallback_dir, FileTest.IS_DIR)) ? fallback_dir : cfg.library_root;
                sidebar_view.select_folder (target_open);
                open_folder (target_open);
            } else {
                reload_current_view ();
            }
            if (moved_trash > 0) toast_overlay.add_toast (new Adw.Toast (@"Moved $moved_trash folder(s) to Trash."));
        });
        dlg.present (this);
    }
    private void copy_folder_recursive_sync (string src_dir, string dst_dir, ref int copied_files) {
        DirUtils.create_with_parents (dst_dir, 0755);
        try {
            var d = Dir.open (src_dir, 0);
            string? name = null;
            while ((name = d.read_name ()) != null) {
                string src_item = Path.build_filename (src_dir, name);
                string dst_item = Path.build_filename (dst_dir, name);
                if (FileUtils.test (src_item, FileTest.IS_DIR)) {
                    copy_folder_recursive_sync (src_item, dst_item, ref copied_files);
                } else {
                    try {
                        File.new_for_path (src_item).copy (File.new_for_path (dst_item), FileCopyFlags.OVERWRITE);
                        copied_files++;
                    } catch (Error e) {}
                }
            }
        } catch (Error e) {}
    }

    private void copy_folder_to_work_dialog (string src_dir) {
        string[] sel = sidebar_view.get_selected_folders (), targets = {};
        foreach (string d in sel) if (d != "" && FileUtils.test (d, FileTest.IS_DIR)) targets += d;
        if (targets.length == 0 && src_dir != "" && FileUtils.test (src_dir, FileTest.IS_DIR)) targets += src_dir;
        if (targets.length == 0) return;

        var cfg = AppConfig.get_default ();
        var dialog = new FileDialog ();
        dialog.title = (targets.length == 1)
            ? @"Copy Folder '$(Path.get_basename (targets[0]))' Into Target Directory"
            : @"Copy $(targets.length) Selected Folders Into Target Directory";
        if (cfg.last_work_dir != "" && FileUtils.test (cfg.last_work_dir, FileTest.IS_DIR)) {
            dialog.set_initial_folder (File.new_for_path (cfg.last_work_dir));
        }

        dialog.select_folder.begin (this, null, (obj, res) => {
            try {
                var target_parent = dialog.select_folder.end (res);
                string? parent_path = target_parent.get_path ();
                if (parent_path == null) return;
                cfg.last_work_dir = parent_path;
                cfg.save ();

                toast_overlay.add_toast (new Adw.Toast (@"Copying $(targets.length) folder(s) in background..."));
                new Thread<void> ("folder-copy-worker", () => {
                    int total_files = 0, copied_dirs = 0;
                    foreach (string sd in targets) {
                        string final_dest = Path.build_filename (parent_path, Path.get_basename (sd));
                        if (final_dest == sd || final_dest.has_prefix (sd + "/")) continue;
                        int count = 0;
                        copy_folder_recursive_sync (sd, final_dest, ref count);
                        total_files += count; copied_dirs++;
                    }
                    Idle.add (() => {
                        sidebar_view.rebuild_folder_tree ();
                        toast_overlay.add_toast (new Adw.Toast (@"Copied $copied_dirs folder(s) ($total_files files) to $(Path.get_basename (parent_path))."));
                        return false;
                    });
                });
            } catch (Error e) {}
        });
    }
    private void copy_selected_dialog () {
        var sel = (view_stack != null && view_stack.visible_child_name == "list") ? list_view.get_selected_items () : grid_view.get_selected_items ();
        if (sel.length == 0) return;

        var dialog = new FileDialog ();
        dialog.title = "Copy Selected Photos to Working Folder";

        dialog.select_folder.begin (this, null, (obj, res) => {
            try {
                var folder = dialog.select_folder.end (res);
                string? dest_dir = folder.get_path ();
                if (dest_dir == null) return;

                var batch = new GenericArray<MediaItem> ();
                foreach (var m in sel) if (m != null) batch.add (m);
                int total = batch.length;
                if (total == 0) return;
                grid_view.set_external_progress (0, total, "Copying to folder");

                new Thread<void> ("bg-copy-folder", () => {
                    int copied_groups = 0;
                    for (int idx = 0; idx < total; idx++) {
                        var m = batch[idx];
                        bool any = false;
                        if (m.jpeg_path != null && FileUtils.test (m.jpeg_path, FileTest.EXISTS)) {
                            if (copy_single_file (m.jpeg_path, Path.build_filename (dest_dir, Path.get_basename (m.jpeg_path)))) { any = true; if (FileUtils.test (m.jpeg_path + ".photolab.json", FileTest.EXISTS)) copy_single_file (m.jpeg_path + ".photolab.json", Path.build_filename (dest_dir, Path.get_basename (m.jpeg_path) + ".photolab.json")); }
                        }
                        if (m.raw_path != null && FileUtils.test (m.raw_path, FileTest.EXISTS)) {
                            if (copy_single_file (m.raw_path, Path.build_filename (dest_dir, Path.get_basename (m.raw_path)))) {
                                any = true;
                                string src_xmp = Path.build_filename (m.folder_path, m.base_name + ".xmp");
                                if (FileUtils.test (src_xmp, FileTest.EXISTS)) {
                                    copy_single_file (src_xmp, Path.build_filename (dest_dir, m.base_name + ".xmp"));
                                }
                                if (FileUtils.test (m.raw_path + ".xmp", FileTest.EXISTS)) {
                                    copy_single_file (m.raw_path + ".xmp", Path.build_filename (dest_dir, Path.get_basename (m.raw_path) + ".xmp"));
                                }
                                if (FileUtils.test (m.raw_path + ".photolab.json", FileTest.EXISTS)) {
                                    copy_single_file (m.raw_path + ".photolab.json", Path.build_filename (dest_dir, Path.get_basename (m.raw_path) + ".photolab.json"));
                                }
                            }
                        }
                        if (any) copied_groups++;
                        int done_i = idx + 1;
                        Idle.add (() => {
                            grid_view.set_external_progress (done_i, total, "Copying to folder");
                            return false;
                        });
                    }
                    Idle.add (() => {
                        grid_view.set_external_progress (total, total, "Copying to folder");
                        toast_overlay.add_toast (new Adw.Toast (@"Copied $copied_groups item(s) to $(Path.get_basename (dest_dir))."));
                        return false;
                    });
                });
            } catch (Error e) {}
        });
    }

    private void move_selected_dialog () {
        var sel = (view_stack != null && view_stack.visible_child_name == "list") ? list_view.get_selected_items () : grid_view.get_selected_items ();
        if (sel.length == 0) return;

        var dialog = new FileDialog ();
        dialog.title = "Select Destination Folder";
        if (current_folder != "") dialog.set_initial_folder (File.new_for_path (current_folder));

        dialog.select_folder.begin (this, null, (obj, res) => {
            try {
                var folder = dialog.select_folder.end (res);
                string? dest_dir = folder.get_path ();
                if (dest_dir == null || dest_dir == current_folder) return;

                int conflicts = 0;
                foreach (var m in sel) {
                    bool hit = false;
                    if (m.jpeg_path != null && FileUtils.test (Path.build_filename (dest_dir, Path.get_basename (m.jpeg_path)), FileTest.EXISTS)) hit = true;
                    if (m.raw_path != null && FileUtils.test (Path.build_filename (dest_dir, Path.get_basename (m.raw_path)), FileTest.EXISTS)) hit = true;
                    if (hit) conflicts++;
                }

                if (conflicts == 0) {
                    execute_move_items (sel, dest_dir, "rename");
                } else {
                    var alert = new Adw.AlertDialog (
                        @"Filename Conflict ($conflicts file(s) already exist)",
                        @"Destination folder '$(Path.get_basename (dest_dir))' already contains $conflicts photo(s) with the same filename. How should PhotoLeader proceed?"
                    );
                    alert.add_response ("cancel", "Cancel");
                    alert.add_response ("skip", "Skip Existing");
                    alert.add_response ("overwrite", "Overwrite");
                    alert.add_response ("rename", "Auto-Rename (_1, _2...)");
                    alert.set_response_appearance ("rename", Adw.ResponseAppearance.SUGGESTED);
                    alert.set_response_appearance ("overwrite", Adw.ResponseAppearance.DESTRUCTIVE);
                    alert.set_default_response ("rename");
                    alert.response.connect ((resp) => {
                        if (resp == "rename" || resp == "skip" || resp == "overwrite") {
                            execute_move_items (sel, dest_dir, resp);
                        }
                    });
                    alert.present (this);
                }
            } catch (Error e) {}
        });
    }

    private void copy_folders_to_clipboard (bool is_cut) {
        string root_dir = AppConfig.get_default ().library_root;
        string[] sel = sidebar_view.get_selected_folders (), valid = {};
        foreach (string d in sel) if (d != "" && (!is_cut || d != root_dir) && FileUtils.test (d, FileTest.IS_DIR)) valid += d;
        if (valid.length == 0) return;
        clipboard_folders = valid;
        clipboard_folders_is_cut = is_cut;
        clipboard_items = {};
        var disp = Gdk.Display.get_default ();
        if (disp != null) disp.get_clipboard ().set_content (new PhotoClipboardProvider (valid, is_cut));
        string verb = is_cut ? "Cut to clipboard" : "Copied to clipboard";
        toast_overlay.add_toast (new Adw.Toast (@"$verb: $(valid.length) folder(s)."));
    }

    private void paste_clipboard_folders () {
        string target_parent = sidebar_view.get_selected_folder ();
        if (target_parent == "" || !FileUtils.test (target_parent, FileTest.IS_DIR) || clipboard_folders.length == 0) return;
        string[] src_dirs = clipboard_folders;
        bool is_cut = clipboard_folders_is_cut;
        if (is_cut) { clipboard_folders = {}; clipboard_folders_is_cut = false; }

        toast_overlay.add_toast (new Adw.Toast (is_cut ? "Moving folder(s)..." : "Copying folder(s) in background..."));
        new Thread<void> ("folder-clip-worker", () => {
            var db = PhotoDatabase.get_default ();
            int done = 0; string last_dst = "";
            foreach (string sd in src_dirs) {
                string dst = Path.build_filename (target_parent, Path.get_basename (sd));
                if (dst == sd || dst.has_prefix (sd + "/") || FileUtils.test (dst, FileTest.EXISTS)) continue;
                if (is_cut) {
                    bool ok = (FileUtils.rename (sd, dst) == 0);
                    if (!ok) { try { ok = File.new_for_path (sd).move (File.new_for_path (dst), FileCopyFlags.NONE); } catch (Error e) {} }
                    if (ok) { db.update_folder_prefix (sd, dst); last_dst = dst; done++; }
                } else {
                    int fc = 0;
                    copy_folder_recursive_sync (sd, dst, ref fc);
                    last_dst = dst; done++;
                }
            }
            Idle.add (() => {
                sidebar_view.rebuild_folder_tree ();
                if (last_dst != "") open_folder (last_dst);
                string act_lbl = is_cut ? "Moved" : "Copied";
                toast_overlay.add_toast (new Adw.Toast (@"$act_lbl $done folder(s) into $(Path.get_basename (target_parent))."));
                return false;
            });
        });
    }

    private void copy_items_to_system_clipboard (MediaItem[] sel, bool is_cut) {
        var copy_arr = new MediaItem[sel.length];
        string[] all_paths = {};
        int jpg_cnt = 0, raw_cnt = 0, xmp_cnt = 0;

        for (int i = 0; i < sel.length; i++) {
            var m = sel[i];
            copy_arr[i] = m;
            if (m.jpeg_path != null && FileUtils.test (m.jpeg_path, FileTest.EXISTS)) {
                all_paths += m.jpeg_path;
                jpg_cnt++;
                if (FileUtils.test (m.jpeg_path + ".photolab.json", FileTest.EXISTS)) all_paths += (m.jpeg_path + ".photolab.json");
            }
            if (m.raw_path != null && FileUtils.test (m.raw_path, FileTest.EXISTS)) {
                all_paths += m.raw_path;
                raw_cnt++;
                string xmp_p = Path.build_filename (m.folder_path, m.base_name + ".xmp");
                if (FileUtils.test (xmp_p, FileTest.EXISTS)) {
                    all_paths += xmp_p;
                    xmp_cnt++;
                }
                if (FileUtils.test (m.raw_path + ".xmp", FileTest.EXISTS)) {
                    all_paths += m.raw_path + ".xmp";
                    xmp_cnt++;
                }
                if (FileUtils.test (m.raw_path + ".photolab.json", FileTest.EXISTS)) all_paths += (m.raw_path + ".photolab.json");
            }
        }
        clipboard_items = (owned) copy_arr;
        clipboard_is_cut = is_cut;

        var disp = Gdk.Display.get_default ();
        if (disp != null && all_paths.length > 0) {
            disp.get_clipboard ().set_content (new PhotoClipboardProvider (all_paths, is_cut));
        }

        string[] parts = {};
        if (jpg_cnt > 0) parts += @"$jpg_cnt JPG";
        if (raw_cnt > 0) parts += @"$raw_cnt RAW";
        if (xmp_cnt > 0) parts += @"$xmp_cnt XMP";
        string detail = (parts.length > 0) ? @" ($(string.joinv (" + ", parts)))" : "";
        string verb = is_cut ? "Cut to clipboard" : "Copied to system clipboard";
        toast_overlay.add_toast (new Adw.Toast (@"$verb: $(sel.length) item(s)$detail."));
    }

    private void execute_move_items (MediaItem[] sel, string dest_dir, string mode) {
        var batch = new GenericArray<MediaItem> ();
        foreach (var m in sel) {
            if (m != null && m.folder_path != dest_dir) batch.add (m);
        }
        int total = batch.length;
        if (total == 0) return;

        ignore_fs_until_us = get_monotonic_time () + 5000000;
        grid_view.set_external_progress (0, total, "Moving files");

        new Thread<void> ("bg-move-items", () => {
            var db = PhotoDatabase.get_default ();
            int moved_count = 0;
            int skipped_count = 0;

            for (int idx = 0; idx < total; idx++) {
                var m = batch[idx];
                string stem = m.base_name;
                int hash_idx = stem.index_of_char ('#');
                if (hash_idx > 0) stem = stem.substring (0, hash_idx);

                string jpg_ext = "";
                if (m.jpeg_path != null) {
                    string jb = Path.get_basename (m.jpeg_path);
                    int d = jb.last_index_of_char ('.');
                    if (d >= 0) jpg_ext = jb.substring (d);
                }
                string raw_ext = "";
                if (m.raw_path != null) {
                    string rb = Path.get_basename (m.raw_path);
                    int d = rb.last_index_of_char ('.');
                    if (d >= 0) raw_ext = rb.substring (d);
                }

                string target_stem = stem;
                bool exists_in_dst = (m.jpeg_path != null && FileUtils.test (Path.build_filename (dest_dir, target_stem + jpg_ext), FileTest.EXISTS))
                                  || (m.raw_path != null && FileUtils.test (Path.build_filename (dest_dir, target_stem + raw_ext), FileTest.EXISTS));

                if (exists_in_dst) {
                    if (mode == "skip") {
                        skipped_count++;
                        continue;
                    } else if (mode == "rename") {
                        int n = 1;
                        while (true) {
                            string cand = @"$(stem)_$n";
                            bool taken = (m.jpeg_path != null && FileUtils.test (Path.build_filename (dest_dir, cand + jpg_ext), FileTest.EXISTS))
                                      || (m.raw_path != null && FileUtils.test (Path.build_filename (dest_dir, cand + raw_ext), FileTest.EXISTS));
                            if (!taken) { target_stem = cand; break; }
                            n++;
                        }
                    }
                }

                string? new_jpg = null;
                string? new_raw = null;
                if (m.jpeg_path != null && FileUtils.test (m.jpeg_path, FileTest.EXISTS)) {
                    string dst = Path.build_filename (dest_dir, target_stem + jpg_ext);
                    if (move_single_file (m.jpeg_path, dst)) { new_jpg = dst; if (FileUtils.test (m.jpeg_path + ".photolab.json", FileTest.EXISTS)) move_single_file (m.jpeg_path + ".photolab.json", dst + ".photolab.json"); }
                }
                if (m.raw_path != null && FileUtils.test (m.raw_path, FileTest.EXISTS)) {
                    string dst = Path.build_filename (dest_dir, target_stem + raw_ext);
                    if (move_single_file (m.raw_path, dst)) {
                        new_raw = dst;
                        string old_xmp = Path.build_filename (m.folder_path, stem + ".xmp");
                        if (FileUtils.test (old_xmp, FileTest.EXISTS)) {
                            move_single_file (old_xmp, Path.build_filename (dest_dir, target_stem + ".xmp"));
                        }
                        if (FileUtils.test (m.raw_path + ".xmp", FileTest.EXISTS)) {
                            move_single_file (m.raw_path + ".xmp", dst + ".xmp");
                        }
                        if (FileUtils.test (m.raw_path + ".photolab.json", FileTest.EXISTS)) {
                            move_single_file (m.raw_path + ".photolab.json", dst + ".photolab.json");
                        }
                    }
                }
                if (new_jpg != null || new_raw != null) {
                    string new_db_base = (target_stem != stem) ? ((hash_idx > 0) ? target_stem + m.base_name.substring (hash_idx) : target_stem) : "";
                    db.update_photo_paths (m.id, dest_dir, new_jpg, new_raw, new_db_base);
                    moved_count++;
                }
                int cur_done = idx + 1;
                Idle.add (() => {
                    ignore_fs_until_us = get_monotonic_time () + 3000000;
                    grid_view.set_external_progress (cur_done, total, "Moving files");
                    return false;
                });
            }

            Idle.add (() => {
                grid_view.set_external_progress (total, total, "Moving files");
                sidebar_view.rebuild_folder_tree ();
                reload_current_view ();
                string msg = (skipped_count > 0)
                    ? @"Moved $moved_count item(s), skipped $skipped_count existing."
                    : @"Moved $moved_count item(s).";
                toast_overlay.add_toast (new Adw.Toast (msg));
                return false;
            });
        });
    }

    private void paste_clipboard_items () {
        if (current_folder == "") return;
        if (clipboard_items.length > 0) {
            if (clipboard_is_cut) {
                var to_move = clipboard_items;
                clipboard_items = {};
                clipboard_is_cut = false;
                var disp_clr = Gdk.Display.get_default ();
                if (disp_clr != null) disp_clr.get_clipboard ().set_content (null);
                execute_move_items (to_move, current_folder, "rename");
            } else {
                execute_copy_items (clipboard_items, current_folder);
            }
            return;
        }
        // Pripadne vlozeni souboru zkopirovanych v externim spravci souboru
        var disp = Gdk.Display.get_default ();
        if (disp == null) return;
        disp.get_clipboard ().read_value_async.begin (typeof (Gdk.FileList), Priority.DEFAULT, null, (obj, res) => {
            try {
                var val = disp.get_clipboard ().read_value_async.end (res);
                unowned Gdk.FileList? fl = (Gdk.FileList?) val.get_boxed ();
                if (fl != null) {
                    var ext_paths = new GenericArray<string> ();
                    foreach (var f in fl.get_files ()) {
                        string? p = f.get_path ();
                        if (p != null && FileUtils.test (p, FileTest.IS_REGULAR)) ext_paths.add (p);
                    }
                    if (ext_paths.length > 0) {
                        new Thread<void> ("bg-paste-ext", () => {
                            int cnt = 0;
                            for (int i = 0; i < ext_paths.length; i++) {
                                string sp = ext_paths[i];
                                string dst = Path.build_filename (current_folder, Path.get_basename (sp));
                                if (sp != dst && copy_single_file (sp, dst)) cnt++;
                            }
                            Idle.add (() => {
                                reload_current_view ();
                                toast_overlay.add_toast (new Adw.Toast (@"Pasted $cnt file(s) from system clipboard."));
                                return false;
                            });
                        });
                    }
                }
            } catch (Error e) {}
        });
    }

    private void execute_copy_items (MediaItem[] sel, string dest_dir) {
        var batch = new GenericArray<MediaItem> ();
        foreach (var m in sel) {
            if (m != null) batch.add (m);
        }
        int total = batch.length;
        if (total == 0) return;

        ignore_fs_until_us = get_monotonic_time () + 5000000;
        grid_view.set_external_progress (0, total, "Copying files");

        new Thread<void> ("bg-copy-items", () => {
            int copied_count = 0;
            for (int idx = 0; idx < total; idx++) {
                var m = batch[idx];
                string stem = m.base_name;
                int hash_idx = stem.index_of_char ('#');
                if (hash_idx > 0) stem = stem.substring (0, hash_idx);
                string jpg_ext = "", raw_ext = "";
                if (m.jpeg_path != null) { string jb = Path.get_basename (m.jpeg_path); int d = jb.last_index_of_char ('.'); if (d >= 0) jpg_ext = jb.substring (d); }
                if (m.raw_path != null) { string rb = Path.get_basename (m.raw_path); int d = rb.last_index_of_char ('.'); if (d >= 0) raw_ext = rb.substring (d); }
                string target_stem = stem;
                bool exists_in_dst = (m.jpeg_path != null && FileUtils.test (Path.build_filename (dest_dir, target_stem + jpg_ext), FileTest.EXISTS))
                                  || (m.raw_path != null && FileUtils.test (Path.build_filename (dest_dir, target_stem + raw_ext), FileTest.EXISTS));
                if (exists_in_dst) {
                    int n = 1;
                    while (true) {
                        string cand = @"$(stem)_$n";
                        bool taken = (m.jpeg_path != null && FileUtils.test (Path.build_filename (dest_dir, cand + jpg_ext), FileTest.EXISTS))
                                  || (m.raw_path != null && FileUtils.test (Path.build_filename (dest_dir, cand + raw_ext), FileTest.EXISTS));
                        if (!taken) { target_stem = cand; break; }
                        n++;
                    }
                }
                bool ok_any = false;
                if (m.jpeg_path != null && FileUtils.test (m.jpeg_path, FileTest.EXISTS)) {
                    if (copy_single_file (m.jpeg_path, Path.build_filename (dest_dir, target_stem + jpg_ext))) { ok_any = true; if (FileUtils.test (m.jpeg_path + ".photolab.json", FileTest.EXISTS)) copy_single_file (m.jpeg_path + ".photolab.json", Path.build_filename (dest_dir, target_stem + jpg_ext + ".photolab.json")); }
                }
                if (m.raw_path != null && FileUtils.test (m.raw_path, FileTest.EXISTS)) {
                    if (copy_single_file (m.raw_path, Path.build_filename (dest_dir, target_stem + raw_ext))) {
                        ok_any = true;
                        string old_xmp = Path.build_filename (m.folder_path, stem + ".xmp");
                        if (FileUtils.test (old_xmp, FileTest.EXISTS)) copy_single_file (old_xmp, Path.build_filename (dest_dir, target_stem + ".xmp"));
                        if (FileUtils.test (m.raw_path + ".xmp", FileTest.EXISTS)) copy_single_file (m.raw_path + ".xmp", Path.build_filename (dest_dir, target_stem + raw_ext + ".xmp"));
                        if (FileUtils.test (m.raw_path + ".photolab.json", FileTest.EXISTS)) copy_single_file (m.raw_path + ".photolab.json", Path.build_filename (dest_dir, target_stem + raw_ext + ".photolab.json"));
                    }
                }
                if (ok_any) copied_count++;
                int cur_done = idx + 1;
                Idle.add (() => {
                    ignore_fs_until_us = get_monotonic_time () + 3000000;
                    grid_view.set_external_progress (cur_done, total, "Copying files");
                    return false;
                });
            }
            Idle.add (() => {
                grid_view.set_external_progress (total, total, "Copying files");
                reload_current_view ();
                toast_overlay.add_toast (new Adw.Toast (@"Copied $copied_count item(s)."));
                return false;
            });
        });
    }

    private bool copy_single_file (string src, string dst) {
        try {
            File.new_for_path (src).copy (File.new_for_path (dst), FileCopyFlags.OVERWRITE);
            return true;
        } catch (Error e) { return false; }
    }

    private bool move_single_file (string src, string dst) {
        if (FileUtils.rename (src, dst) == 0) return true;
        try {
            File.new_for_path (src).move (File.new_for_path (dst), FileCopyFlags.OVERWRITE);
            return true;
        } catch (Error e) { return false; }
    }

    private void add_selected_to_album_dialog () {
        var sel = (view_stack != null && view_stack.visible_child_name == "list") ? list_view.get_selected_items () : grid_view.get_selected_items ();
        if (sel.length == 0) return;

        var db = PhotoDatabase.get_default ();
        var albums = db.get_all_albums ();
        if (albums.length == 0) {
            toast_overlay.add_toast (new Adw.Toast ("Create an album in the left sidebar first (+)."));
            return;
        }

        var dialog = new Adw.AlertDialog ("Add to Virtual Album", @"Choose an album for $(sel.length) selected photo(s):");
        string[] names = {};
        foreach (var a in albums) names += a.name;

        var drop = new DropDown.from_strings (names);
        dialog.set_extra_child (drop);
        dialog.add_response ("cancel", "Cancel");
        dialog.add_response ("add", "Add to Album");
        dialog.set_response_appearance ("add", Adw.ResponseAppearance.SUGGESTED);
        dialog.set_default_response ("add");

        dialog.response.connect ((resp) => {
            if (resp == "add" && drop.selected < albums.length) {
                var target_album = albums[drop.selected];
                int64[] ids = {};
                foreach (var m in sel) { if (m.id > 0) ids += m.id; }
                db.add_photos_to_album (target_album.id, ids);
                sidebar_view.refresh_albums ();
                toast_overlay.add_toast (new Adw.Toast (@"Added $(ids.length) photo(s) to '$(target_album.name)'."));
            }
        });
        dialog.present (this);
    }

    private void remove_selected_from_current_album () {
        if (current_album_id <= 0) return;
        var sel = (view_stack != null && view_stack.visible_child_name == "list") ? list_view.get_selected_items () : grid_view.get_selected_items ();
        if (sel.length == 0) return;

        int64[] ids = {};
        foreach (var m in sel) { if (m.id > 0) ids += m.id; }
        PhotoDatabase.get_default ().remove_photos_from_album (current_album_id, ids);
        sidebar_view.refresh_albums ();
        reload_current_view ();
    }

    private void move_folder_dialog (string src_dir) {
        string root_dir = AppConfig.get_default ().library_root;
        string[] sel = sidebar_view.get_selected_folders (), targets = {};
        foreach (string d in sel) if (d != "" && d != root_dir) targets += d;
        if (targets.length == 0 && src_dir != "" && src_dir != root_dir) targets += src_dir;
        if (targets.length == 0) return;
        var dlg = new FileDialog ();
        dlg.title = (targets.length == 1) ? @"Move '$(Path.get_basename (targets[0]))' to Parent Folder" : @"Move $(targets.length) Selected Folders";
        dlg.set_initial_folder (File.new_for_path (Path.get_dirname (targets[0])));
        dlg.select_folder.begin (this, null, (obj, res) => {
            try {
                string? tp = dlg.select_folder.end (res).get_path ();
                if (tp == null) return;
                int moved = 0; string last = "";
                foreach (string sd in targets) {
                    string nd = Path.build_filename (tp, Path.get_basename (sd));
                    if (tp == sd || nd == sd || nd.has_prefix (sd + "/") || FileUtils.test (nd, FileTest.EXISTS)) continue;
                    bool ok_mv = (FileUtils.rename (sd, nd) == 0);
                    if (!ok_mv) { try { ok_mv = File.new_for_path (sd).move (File.new_for_path (nd), FileCopyFlags.NONE); } catch (Error e) {} }
                    if (ok_mv) {
                        PhotoDatabase.get_default ().update_folder_prefix (sd, nd);
                        last = nd; moved++;
                    }
                }
                sidebar_view.rebuild_folder_tree ();
                if (last != "") open_folder (last);
                toast_overlay.add_toast (new Adw.Toast (@"Moved $moved folder(s) to $(Path.get_basename (tp))."));
            } catch (Error e) {}
        });
    }
    private void choose_backup_folder_dialog (bool run_immediately_after) {
        var dlg = new FileDialog ();
        dlg.title = "Select Catalog Backup Folder (e.g. MegaCloud or External Drive)";
        var cfg = AppConfig.get_default ();
        if (cfg.backup_folder != "" && FileUtils.test (cfg.backup_folder, FileTest.IS_DIR)) {
            dlg.initial_folder = File.new_for_path (cfg.backup_folder);
        }
        dlg.select_folder.begin (this, null, (obj, res) => {
            try {
                var folder = dlg.select_folder.end (res);
                if (folder != null && folder.get_path () != null) {
                    cfg.backup_folder = folder.get_path ();
                    cfg.save ();
                    toast_overlay.add_toast (new Adw.Toast (@"Backup folder set: $(cfg.backup_folder)"));
                    if (run_immediately_after) {
                        trigger_manual_backup ();
                    }
                }
            } catch (Error e) {}
        });
    }

    private void trigger_manual_backup () {
        var cfg = AppConfig.get_default ();
        if (cfg.backup_folder == "") {
            choose_backup_folder_dialog (true);
            return;
        }
        string? saved = PhotoDatabase.get_default ().backup_database_to_folder (cfg.backup_folder, 7);
        if (saved != null) {
            cfg.last_auto_backup_date = new DateTime.now_local ().format ("%Y-%m-%d");
            cfg.save ();
            toast_overlay.add_toast (new Adw.Toast (@"Catalog backed up: $(Path.get_basename (saved))"));
        } else {
            toast_overlay.add_toast (new Adw.Toast ("Catalog backup failed — check folder permissions."));
        }
    }

    private void restore_catalog_dialog () {
        var confirm = new Adw.AlertDialog (
            "Restore Catalog from Backup?",
            "This will replace your current library database (albums, tag hierarchy, and photo index) with the selected backup file."
        );
        confirm.add_response ("cancel", "Cancel");
        confirm.add_response ("proceed", "Choose Backup File...");
        confirm.set_response_appearance ("proceed", Adw.ResponseAppearance.DESTRUCTIVE);
        confirm.set_default_response ("cancel");
        confirm.set_close_response ("cancel");

        confirm.response.connect ((resp) => {
            if (resp != "proceed") return;
            var fd = new FileDialog ();
            fd.title = "Select PhotoLeader Catalog Backup (.db)";
            var cfg = AppConfig.get_default ();
            if (cfg.backup_folder != "" && FileUtils.test (cfg.backup_folder, FileTest.IS_DIR)) {
                fd.initial_folder = File.new_for_path (cfg.backup_folder);
            }
            var filter = new FileFilter ();
            filter.name = "SQLite Catalog Backup (*.db)";
            filter.add_pattern ("*.db");
            var filters = new GLib.ListStore (typeof (FileFilter));
            filters.append (filter);
            fd.filters = filters;

            fd.open.begin (this, null, (obj, res) => {
                try {
                    var f = fd.open.end (res);
                    if (f != null && f.get_path () != null) {
                        if (PhotoDatabase.get_default ().restore_database_from_file (f.get_path ())) {
                            sidebar_view.refresh_albums ();
                            sidebar_view.refresh_tag_filter ();
                            tag_meta_panel.rebuild_tag_tree ();
                            reload_current_view ();
                            toast_overlay.add_toast (new Adw.Toast ("Catalog successfully restored from backup."));
                        } else {
                            toast_overlay.add_toast (new Adw.Toast ("Failed to restore catalog backup."));
                        }
                    }
                } catch (Error e) {}
            });
        });
        confirm.present (this);
    }

    private void open_selected_with_dialog () {
        var sel = (view_stack != null && view_stack.visible_child_name == "list") ? list_view.get_selected_items () : grid_view.get_selected_items ();
        if (sel.length == 0) {
            toast_overlay.add_toast (new Adw.Toast ("Select one or more photos first."));
            return;
        }
        var files = new GLib.List<GLib.File> ();
        foreach (var m in sel) {
            string path = (m.raw_path != null && m.raw_path != "") ? m.raw_path : (m.jpeg_path ?? "");
            if (path != "" && FileUtils.test (path, FileTest.EXISTS)) {
                files.append (File.new_for_path (path));
            }
        }
        if (files.length () == 0) return;

        var first_file = files.nth_data (0);
        string content_type = "image/jpeg";
        try {
            var info = first_file.query_info (FileAttribute.STANDARD_CONTENT_TYPE, FileQueryInfoFlags.NONE);
            string? ct = info.get_content_type ();
            if (ct != null && ct != "") content_type = ct;
        } catch (Error e) {}

        var apps = new GenericArray<AppInfo> ();
        var seen_ids = new GenericSet<string> (str_hash, str_equal);
        string[] query_types = { content_type, "image/jpeg", "image/png", "image/tiff", "image/x-dcraw" };
        foreach (string qt in query_types) {
            foreach (var app in AppInfo.get_all_for_type (qt)) {
                string id = app.get_id () ?? app.get_name ();
                if (!seen_ids.contains (id) && app.should_show ()) {
                    seen_ids.add (id);
                    apps.add (app);
                }
            }
        }
        apps.sort ((a, b) => a.get_name ().collate (b.get_name ()));

        var dlg = new Adw.Window ();
        dlg.set_transient_for (this);
        dlg.set_modal (true);
        dlg.set_title ("Open Selected Photo(s) With...");
        dlg.set_default_size (460, 540);

        var tv = new Adw.ToolbarView ();
        var hb = new Adw.HeaderBar ();
        var btn_cancel = new Button.with_label ("Cancel");
        btn_cancel.clicked.connect (() => dlg.close ());
        hb.pack_start (btn_cancel);
        tv.add_top_bar (hb);

        var list = new ListBox ();
        list.add_css_class ("boxed-list");
        list.selection_mode = SelectionMode.NONE;
        list.margin_top = 12; list.margin_bottom = 12;
        list.margin_start = 16; list.margin_end = 16;

        for (int i = 0; i < apps.length; i++) {
            var app = apps[i];
            var row = new Adw.ActionRow ();
            row.title = Markup.escape_text (app.get_name ());
            string? desc = app.get_description ();
            if (desc != null && desc != "") row.subtitle = Markup.escape_text (desc);
            row.activatable = true;

            var icon = app.get_icon ();
            if (icon != null) {
                var img = new Image.from_gicon (icon);
                img.pixel_size = 32;
                row.add_prefix (img);
            }
            var go_icon = new Image.from_icon_name ("go-next-symbolic");
            row.add_suffix (go_icon);

            row.activated.connect (() => {
                try {
                    app.launch (files, null);
                } catch (Error e) {
                    toast_overlay.add_toast (new Adw.Toast (@"Could not launch application: $(e.message)"));
                }
                dlg.close ();
            });
            list.append (row);
        }

        var scroll = new ScrolledWindow ();
        scroll.set_policy (PolicyType.NEVER, PolicyType.AUTOMATIC);
        scroll.vexpand = true;
        scroll.set_child (list);
        tv.set_content (scroll);
        dlg.set_content (tv);
        dlg.present ();
    }

    private void launch_photolab () {
        string target = (current_folder != "") ? current_folder : sidebar_view.get_selected_folder ();
        var sel = (view_stack != null && view_stack.visible_child_name == "list") ? list_view.get_selected_items () : grid_view.get_selected_items ();
        if (sel.length > 0) {
            target = sel[0].raw_path ?? sel[0].jpeg_path;
        }
        if (target == "") return;
        try { Process.spawn_async (null, { "photolab", target }, null, SpawnFlags.SEARCH_PATH, null, null); } catch (Error e) {}
    }

    private void launch_photosort () {
        string target = (current_folder != "") ? current_folder : sidebar_view.get_selected_folder ();
        if (target == "") return;
        try { Process.spawn_async (null, { "photosort", target }, null, SpawnFlags.SEARCH_PATH, null, null); } catch (Error e) {}
    }

    private Gdk.Pixbuf? load_printable_pixbuf (MediaItem item) {
        try {
            if (item.jpeg_path != null && FileUtils.test (item.jpeg_path, FileTest.EXISTS)) {
                var raw = new Gdk.Pixbuf.from_file (item.jpeg_path);
                return raw.apply_embedded_orientation () ?? raw;
            } else if (item.raw_path != null && FileUtils.test (item.raw_path, FileTest.EXISTS)) {
                var meta = new GExiv2.Metadata ();
                meta.open_path (item.raw_path);
                var prevs = meta.get_preview_properties ();
                if (prevs != null && prevs.length > 0) {
                    var img = meta.get_preview_image (prevs[prevs.length - 1]);
                    var raw = new Gdk.Pixbuf.from_stream (new MemoryInputStream.from_data (img.get_data ()));
                    return raw.apply_embedded_orientation () ?? raw;
                }
            }
        } catch (Error e) {}
        return null;
    }

    private void system_print_selected () {
        MediaItem[] targets = {};
        if (main_stack.visible_child_name == "detail") {
            var cur = detail_view.get_current_item ();
            if (cur != null) targets = { cur };
        } else {
            targets = grid_view.get_selected_items ();
        }
        if (targets.length == 0) {
            toast_overlay.add_toast (new Adw.Toast ("Select one or more photos to print."));
            return;
        }
        var op = new PrintOperation ();
        op.set_n_pages (targets.length);
        op.set_unit (Unit.POINTS);
        op.set_embed_page_setup (true);
        op.draw_page.connect ((ctx, page_nr) => {
            if (page_nr < 0 || page_nr >= targets.length) return;
            var pb = load_printable_pixbuf (targets[page_nr]);
            if (pb == null) return;
            var cr = ctx.get_cairo_context ();
            double pw = ctx.get_width ();
            double ph = ctx.get_height ();
            double iw = (double) pb.width;
            double ih = (double) pb.height;
            double scale = double.min (pw / iw, ph / ih);
            double ox = (pw - iw * scale) / 2.0;
            double oy = (ph - ih * scale) / 2.0;
            cr.save ();
            cr.translate (ox, oy);
            cr.scale (scale, scale);
            Gdk.cairo_set_source_pixbuf (cr, pb, 0, 0);
            cr.get_source ().set_filter (Cairo.Filter.BILINEAR);
            cr.paint ();
            cr.restore ();
        });
        try {
            op.run (PrintOperationAction.PRINT_DIALOG, this);
        } catch (Error e) {}
    }

    private void launch_photoprint () {
        var sel = (view_stack != null && view_stack.visible_child_name == "list") ? list_view.get_selected_items () : grid_view.get_selected_items ();
        if (sel.length == 0) return;
        string temp_dir = Path.build_filename (Environment.get_tmp_dir (), "photoleader_print_queue");
        DirUtils.create_with_parents (temp_dir, 0755);
        try {
            var d = Dir.open (temp_dir, 0);
            string? fn = null;
            while ((fn = d.read_name ()) != null) FileUtils.unlink (Path.build_filename (temp_dir, fn));
        } catch (Error e) {}

        int copied = 0;
        foreach (var item in sel) {
            string? src_path = item.jpeg_path ?? item.raw_path;
            if (src_path == null) continue;
            try {
                File.new_for_path (src_path).copy (File.new_for_path (Path.build_filename (temp_dir, Path.get_basename (src_path))), FileCopyFlags.OVERWRITE);
                copied++;
            } catch (Error e) {}
        }
        if (copied > 0) {
            try { Process.spawn_async (null, { "photoprint", temp_dir }, null, SpawnFlags.SEARCH_PATH, null, null); } catch (Error e) {}
        }
    }

    private void open_favorite_path (string target_dir) {
        var cfg = AppConfig.get_default ();
        if (!FileUtils.test (target_dir, FileTest.IS_DIR)) {
            cfg.remove_favorite_folder (target_dir);
            refresh_favorites_ui ();
            return;
        }
        if (cfg.library_root == "" || !target_dir.has_prefix (cfg.library_root)) {
            cfg.library_root = target_dir;
            cfg.save ();
            sidebar_view.set_root_folder (target_dir);
        }
        sidebar_view.collapse_all_except (target_dir);
        open_folder (target_dir);
    }

    private void refresh_favorites_ui () {
        var cfg = AppConfig.get_default ();
        fav_submenu.remove_all ();
        var add_sec = new Menu ();
        add_sec.append ("★ Add Current Folder to Favorites", "win.add_fav_folder");
        fav_submenu.append_section (null, add_sec);

        var list_sec = new Menu ();
        if (cfg.favorite_folders.length == 0) {
            list_sec.append ("(No favorite folders yet)", "win.noop_fav");
        } else {
            for (int i = 0; i < cfg.favorite_folders.length; i++) {
                string fp = cfg.favorite_folders[i];
                var item = new MenuItem (@"$(Path.get_basename (fp))  —  $fp", null);
                item.set_action_and_target_value ("win.open_fav_folder", new Variant.int32 (i));
                list_sec.append_item (item);
            }
        }
        fav_submenu.append_section (null, list_sec);

        if (fav_menu_btn == null) return;
        var pop = new Popover ();
        var box = new Box (Orientation.VERTICAL, 4);
        box.margin_top = 8; box.margin_bottom = 8; box.margin_start = 8; box.margin_end = 8;

        bool can_add = (current_folder != "" && FileUtils.test (current_folder, FileTest.IS_DIR) && !(current_folder in cfg.favorite_folders) && cfg.favorite_folders.length < 10);
        var btn_add = new Button.with_label (cfg.favorite_folders.length >= 10 ? "Favorites Full (10 / 10)" : "★ Add Current Folder to Favorites");
        btn_add.add_css_class ("flat");
        btn_add.sensitive = can_add;
        btn_add.clicked.connect (() => { pop.popdown (); cfg.add_favorite_folder (current_folder); refresh_favorites_ui (); });
        box.append (btn_add);
        box.append (new Separator (Orientation.HORIZONTAL));

        if (cfg.favorite_folders.length == 0) {
            var empty_lbl = new Label ("No favorite folders saved yet.
Open a folder and click Add above.");
            empty_lbl.add_css_class ("dim-label");
            empty_lbl.margin_top = 6; empty_lbl.margin_bottom = 6;
            box.append (empty_lbl);
        } else {
            for (int i = 0; i < cfg.favorite_folders.length; i++) {
                int idx = i;
                string fp = cfg.favorite_folders[i];
                var row = new Box (Orientation.HORIZONTAL, 2);
                var open_b = new Button ();
                open_b.add_css_class ("flat"); open_b.hexpand = true;
                var vb = new Box (Orientation.VERTICAL, 1);
                var t_lbl = new Label (Path.get_basename (fp));
                t_lbl.xalign = 0.0f; t_lbl.add_css_class ("heading");
                var p_lbl = new Label (fp);
                p_lbl.xalign = 0.0f; p_lbl.add_css_class ("dim-label"); p_lbl.add_css_class ("caption");
                p_lbl.ellipsize = Pango.EllipsizeMode.START; p_lbl.max_width_chars = 42;
                vb.append (t_lbl); vb.append (p_lbl);
                open_b.set_child (vb);
                open_b.clicked.connect (() => { pop.popdown (); open_favorite_path (fp); });

                var up_b = new Button.from_icon_name ("go-up-symbolic");
                up_b.add_css_class ("flat"); up_b.add_css_class ("circular");
                up_b.valign = Align.CENTER; up_b.tooltip_text = "Move Up";
                up_b.sensitive = (idx > 0);
                up_b.clicked.connect (() => { cfg.move_favorite_folder (idx, -1); refresh_favorites_ui (); });

                var dn_b = new Button.from_icon_name ("go-down-symbolic");
                dn_b.add_css_class ("flat"); dn_b.add_css_class ("circular");
                dn_b.valign = Align.CENTER; dn_b.tooltip_text = "Move Down";
                dn_b.sensitive = (idx + 1 < cfg.favorite_folders.length);
                dn_b.clicked.connect (() => { cfg.move_favorite_folder (idx, 1); refresh_favorites_ui (); });

                var del_b = new Button.from_icon_name ("window-close-symbolic");
                del_b.add_css_class ("flat"); del_b.add_css_class ("circular");
                del_b.valign = Align.CENTER; del_b.tooltip_text = "Remove from Favorites";
                del_b.clicked.connect (() => { cfg.remove_favorite_folder (fp); refresh_favorites_ui (); });
                row.append (open_b); row.append (up_b); row.append (dn_b); row.append (del_b);
                box.append (row);
            }
        }
        pop.set_child (box);
        fav_menu_btn.popover = pop;
    }

    private void open_folder_dialog () {
        var dialog = new FileDialog ();
        dialog.title = "Open Photography Folder";
        dialog.select_folder.begin (this, null, (obj, res) => {
            try {
                var folder = dialog.select_folder.end (res);
                string? p = folder.get_path ();
                if (p != null) {
                    detail_view.stop_slideshow ();
                    detail_view.show_items ({}, 0);
                    if (this.fullscreened) { this.unfullscreen (); header_bar.visible = true; }
                    main_stack.visible_child_name = "library";
                    current_multi_folders = {};
                    filter_tag_id = 0;
                    filter_tag2_id = 0;
                    search_query = "";
                    sidebar_view.clear_search_silently ();
                    sidebar_view.set_root_folder (p);
                    open_folder (p);
                    sync_tag_scope_counts ();
                }
            } catch (Error e) {}
        });
    }
}

public class PhotoLeaderApp : Adw.Application {
    public PhotoLeaderApp () {
        Object (application_id: "cz.jirka.photoleader", flags: ApplicationFlags.HANDLES_OPEN);
    }

    protected override void startup () {
        base.startup ();
        var config = AppConfig.get_default ();
        apply_theme (config.theme);

        var theme_action = new SimpleAction ("theme", VariantType.STRING);
        theme_action.activate.connect ((param) => {
            string val = param.get_string ();
            apply_theme (val);
            config.theme = val;
            config.save ();
        });
        this.add_action (theme_action);
    }

    private void apply_theme (string theme) {
        var style_mgr = Adw.StyleManager.get_default ();
        if (theme == "light") style_mgr.color_scheme = Adw.ColorScheme.FORCE_LIGHT;
        else if (theme == "dark") style_mgr.color_scheme = Adw.ColorScheme.FORCE_DARK;
        else style_mgr.color_scheme = Adw.ColorScheme.DEFAULT;
    }

    protected override void open (File[] files, string hint) {
        string? target = null;
        foreach (var f in files) {
            string? p = f.get_path ();
            if (p != null) { target = p; break; }
        }
        var win = this.active_window as PhotoLeaderWindow;
        if (win == null) win = new PhotoLeaderWindow (this, target);
        else if (target != null) win.open_target_path (target);
        win.present ();
    }

    protected override void activate () {
        var win = this.active_window ?? new PhotoLeaderWindow (this);
        win.present ();
    }
}

int main (string[] args) {
    return new PhotoLeaderApp ().run (args);
}

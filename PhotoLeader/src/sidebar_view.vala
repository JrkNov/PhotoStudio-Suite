using Gtk;
using Adw;

private class FolderRowWidget : Box {
    public string folder_path;
    public int depth;
    public bool expanded = false;
    public bool has_children = false;
    public Label lbl_arrow;

    public FolderRowWidget (string path, int depth, bool has_children, bool expanded) {
        Object (orientation: Orientation.HORIZONTAL, spacing: 4);
        this.folder_path = path;
        this.depth = depth;
        this.has_children = has_children;
        this.expanded = expanded;

        this.margin_top = 3;
        this.margin_bottom = 3;
        this.margin_start = 6 + depth * 14;
        this.margin_end = 6;

        lbl_arrow = new Label (has_children ? (expanded ? "▾" : "▸") : " ");
        lbl_arrow.width_request = 14;

        var icon = new Image.from_icon_name ("folder-symbolic");
        var lbl_name = new Label (Path.get_basename (path));
        lbl_name.halign = Align.START;
        lbl_name.hexpand = true;
        lbl_name.ellipsize = Pango.EllipsizeMode.END;

        this.append (lbl_arrow);
        this.append (icon);
        this.append (lbl_name);
    }
}

public class LibrarySidebarView : Box {
    private ScrolledWindow sidebar_scroll;
    private ListBox folder_list;
    private CheckButton chk_subfolders;
    private ListBox album_list;
    private DropDown drop_rating;
    private Label lbl_root_path;
    private DropDown drop_tag;
    private DropDown drop_tag2;
    private bool suppress_tag_notify = false;
    private SearchEntry search_entry;
    private Label lbl_sort;
    private DropDown drop_sort;
    private PhotoDatabase.TagNode[] cached_tags = {};

    private string root_folder = "";
    private string selected_folder = "";
    private HashTable<string, bool> expanded_dirs;

    public signal void folder_selected (string folder_path, bool recursive);
    public signal void folders_multi_selected (string[] folder_paths, bool recursive);
    public signal void album_selected (int64 album_id, string album_name);
    public signal void album_renamed (int64 album_id, string new_name);
    public signal void filter_changed (int min_rating, bool only_unrated);
    public signal void folder_renamed (string old_path, string new_path);
    public signal void folder_copy_requested (string folder_path);
    public signal void folder_move_requested (string folder_path);
    public signal void folder_delete_requested (string folder_path);
    public signal void refresh_requested ();
    public signal void search_changed (string query);
    public signal void sort_changed ();
    public signal void tag_filter_selected (int64 tag_id, string tag_path);
    public signal void tag2_filter_selected (int64 tag_id);
    public signal void map_area_pick_requested ();
    public signal void map_area_cleared ();
    public signal void extra_filters_changed (bool untagged_only, bool no_gps_only);

    private Box map_filter_active_box;
    private Label lbl_map_filter_coords;
    private Button btn_pick_map_area;

    public void set_map_area_filter_ui (bool active, double min_lat = 0.0, double max_lat = 0.0, double min_lon = 0.0, double max_lon = 0.0) {
        if (map_filter_active_box == null || btn_pick_map_area == null) return;
        map_filter_active_box.visible = active;
        btn_pick_map_area.visible = !active;
        if (active) {
            lbl_map_filter_coords.label = @"%.3f°–%.3f°N
%.3f°–%.3f°E".printf (min_lat, max_lat, min_lon, max_lon);
        }
    }

    private static Gtk.SearchEntry? find_search_entry_recursive (Gtk.Widget root) {
        if (root is Gtk.SearchEntry) return (Gtk.SearchEntry) root;
        for (Gtk.Widget? ch = root.get_first_child (); ch != null; ch = ch.get_next_sibling ()) {
            var found = find_search_entry_recursive (ch);
            if (found != null) return found;
        }
        return null;
    }

    private static void attach_dropdown_autofocus (Gtk.DropDown dd) {
        for (Gtk.Widget? ch = dd.get_first_child (); ch != null; ch = ch.get_next_sibling ()) {
            if (ch is Gtk.Popover) {
                var pop = (Gtk.Popover) ch;
                pop.map.connect (() => {
                    Timeout.add (60, () => {
                        if (pop.visible) {
                            var se = find_search_entry_recursive (pop);
                            if (se != null) se.grab_focus ();
                        }
                        return false;
                    });
                });
            }
        }
    }

    public LibrarySidebarView () {
        Object (orientation: Orientation.VERTICAL, spacing: 0);
        expanded_dirs = new HashTable<string, bool> (str_hash, str_equal);

        sidebar_scroll = new ScrolledWindow ();
        sidebar_scroll.set_policy (PolicyType.NEVER, PolicyType.AUTOMATIC);
        sidebar_scroll.vexpand = true;
        sidebar_scroll.hexpand = true;
        var scroll = sidebar_scroll;

        var content = new Box (Orientation.VERTICAL, 8);
        content.margin_top = 8;
        content.margin_bottom = 12;
        content.margin_start = 8;
        content.margin_end = 8;

        // --- 1. SEKCE: FYZICKÉ SLOŽKY NA DISKU ---
        var hdr_folders = new Box (Orientation.HORIZONTAL, 4);
        var lbl_f = new Label ("<b>Folders</b>");
        lbl_f.use_markup = true;
        lbl_f.halign = Align.START;
        lbl_f.hexpand = true;

        var btn_ref = new Button.from_icon_name ("view-refresh-symbolic");
        btn_ref.add_css_class ("flat");
        btn_ref.tooltip_text = "Rescan Current Folder (F5)";
        btn_ref.clicked.connect (() => refresh_requested ());

        var btn_up = new Button.from_icon_name ("go-up-symbolic");
        btn_up.add_css_class ("flat");
        btn_up.tooltip_text = "Show Parent Folder in Tree";
        btn_up.clicked.connect (() => {
            string cur = (selected_folder != "") ? selected_folder : root_folder;
            string parent_dir = Path.get_dirname (cur);
            if (parent_dir != "" && parent_dir != cur && FileUtils.test (parent_dir, FileTest.IS_DIR)) {
                string keep_sel = (selected_folder != "") ? selected_folder : cur;
                set_root_folder (parent_dir);
                select_folder (keep_sel);
            }
        });

        var btn_root = new Button.from_icon_name ("folder-open-symbolic");
        btn_root.add_css_class ("flat");
        btn_root.tooltip_text = "Change Library Root Folder";
        btn_root.clicked.connect (() => choose_root_dialog ());

        var btn_new_sub = new Button.from_icon_name ("folder-new-symbolic");
        btn_new_sub.add_css_class ("flat");
        btn_new_sub.tooltip_text = "New Subfolder in Selected Folder";
        btn_new_sub.clicked.connect (() => prompt_new_subfolder ());

        var btn_ren_dir = new Button.from_icon_name ("document-edit-symbolic");
        btn_ren_dir.add_css_class ("flat");
        btn_ren_dir.tooltip_text = "Rename Selected Folder";
        btn_ren_dir.clicked.connect (() => prompt_rename_folder ());

        var btn_copy_dir = new Button.from_icon_name ("edit-copy-symbolic");
        btn_copy_dir.add_css_class ("flat");
        btn_copy_dir.tooltip_text = "Copy Selected Folder to Another Directory...";
        btn_copy_dir.clicked.connect (() => {
            if (selected_folder != "") folder_copy_requested (selected_folder);
        });

        var btn_move_dir = new Button.from_icon_name ("folder-visiting-symbolic");
        btn_move_dir.add_css_class ("flat");
        btn_move_dir.tooltip_text = "Move Selected Folder to Another Parent Folder...";
        btn_move_dir.clicked.connect (() => {
            if (selected_folder != "" && selected_folder != root_folder) folder_move_requested (selected_folder);
        });

        var btn_del_dir = new Button.from_icon_name ("user-trash-symbolic");
        btn_del_dir.add_css_class ("flat");
        btn_del_dir.tooltip_text = "Delete Selected Folder";
        btn_del_dir.clicked.connect (() => {
            if (selected_folder != "" && selected_folder != root_folder) folder_delete_requested (selected_folder);
        });

        hdr_folders.append (lbl_f);
        hdr_folders.append (btn_ref);
        hdr_folders.append (btn_up);
        hdr_folders.append (btn_root);
        hdr_folders.append (btn_new_sub);
        hdr_folders.append (btn_ren_dir);
        hdr_folders.append (btn_copy_dir);
        hdr_folders.append (btn_move_dir);
        hdr_folders.append (btn_del_dir);

        lbl_root_path = new Label ("");
        lbl_root_path.halign = Align.START;
        lbl_root_path.ellipsize = Pango.EllipsizeMode.START;
        lbl_root_path.add_css_class ("dim-label");

        chk_subfolders = new CheckButton.with_label ("Include Subfolders");
        chk_subfolders.margin_top = 2;
        chk_subfolders.margin_bottom = 2;
        chk_subfolders.tooltip_text = "Show and index photos from all subfolders recursively";
        chk_subfolders.toggled.connect (() => {
            var rows = folder_list.get_selected_rows ();
            if (rows.length () >= 2) {
                string[] paths = {};
                foreach (var r in rows) {
                    var fw = r.get_child () as FolderRowWidget;
                    if (fw != null) paths += fw.folder_path;
                }
                if (paths.length >= 2) {
                    folders_multi_selected (paths, chk_subfolders.active);
                    return;
                }
            }
            if (selected_folder != "") {
                folder_selected (selected_folder, chk_subfolders.active);
            }
        });

        folder_list = new ListBox ();
        folder_list.selection_mode = SelectionMode.MULTIPLE;
        folder_list.activate_on_single_click = false;
        folder_list.add_css_class ("navigation-sidebar");
        folder_list.can_focus = false;
        folder_list.focusable = false;

        int last_clicked_idx = -1;
        var click_ctrl = new GestureClick ();
        click_ctrl.set_button (1);
        click_ctrl.set_propagation_phase (PropagationPhase.CAPTURE);
        click_ctrl.pressed.connect ((n_press, x, y) => {
            var row = folder_list.get_row_at_y ((int) y);
            if (row == null) return;
            var w = row.get_child () as FolderRowWidget;
            if (w == null) return;

            var mod = click_ctrl.get_current_event_state ();
            bool ctrl = (mod & Gdk.ModifierType.CONTROL_MASK) != 0;
            bool shift = (mod & Gdk.ModifierType.SHIFT_MASK) != 0;
            int idx = row.get_index ();

            if (shift && last_clicked_idx >= 0) {
                if (!ctrl) folder_list.unselect_all ();
                int a = int.min (last_clicked_idx, idx);
                int b = int.max (last_clicked_idx, idx);
                for (int i = a; i <= b; i++) {
                    var r_i = folder_list.get_row_at_index (i);
                    if (r_i != null) folder_list.select_row (r_i);
                }
            } else if (ctrl) {
                if (row.is_selected ()) folder_list.unselect_row (row);
                else folder_list.select_row (row);
                last_clicked_idx = idx;
            } else {
                folder_list.unselect_all ();
                folder_list.select_row (row);
                last_clicked_idx = idx;
                selected_folder = w.folder_path;
                album_list.unselect_all ();
                if (w.has_children) {
                    bool cur = expanded_dirs.lookup (w.folder_path);
                    expanded_dirs.insert (w.folder_path, !cur);
                    rebuild_folder_tree ();
                }
                folder_selected (w.folder_path, chk_subfolders.active);
                click_ctrl.set_state (EventSequenceState.CLAIMED);
                return;
            }

            album_list.unselect_all ();
            var rows = folder_list.get_selected_rows ();
            if (rows.length () >= 2) {
                string[] paths = {};
                foreach (var r in rows) {
                    var fw = r.get_child () as FolderRowWidget;
                    if (fw != null) paths += fw.folder_path;
                }
                if (paths.length >= 2) folders_multi_selected (paths, chk_subfolders.active);
            } else if (rows.length () == 1) {
                var fw = rows.data.get_child () as FolderRowWidget;
                if (fw != null) {
                    selected_folder = fw.folder_path;
                    folder_selected (fw.folder_path, chk_subfolders.active);
                }
            }
            click_ctrl.set_state (EventSequenceState.CLAIMED);
        });
        folder_list.add_controller (click_ctrl);

        content.append (hdr_folders);
        content.append (lbl_root_path);
        content.append (chk_subfolders);
        content.append (folder_list);
        content.append (new Separator (Orientation.HORIZONTAL));
        // --- 2. SEKCE: VIRTUÁLNÍ ALBA (V SQLITE) ---
        var hdr_albums = new Box (Orientation.HORIZONTAL, 4);
        var lbl_a = new Label ("<b>Albums</b>");
        lbl_a.use_markup = true;
        lbl_a.halign = Align.START;
        lbl_a.hexpand = true;

        var btn_add_album = new Button.from_icon_name ("list-add-symbolic");
        btn_add_album.add_css_class ("flat");
        btn_add_album.tooltip_text = "Create New Album";
        btn_add_album.clicked.connect (() => prompt_new_album ());

        var btn_ren_album = new Button.from_icon_name ("document-edit-symbolic");
        btn_ren_album.add_css_class ("flat");
        btn_ren_album.tooltip_text = "Rename Selected Album";
        btn_ren_album.clicked.connect (() => prompt_rename_selected_album ());

        var btn_del_album = new Button.from_icon_name ("user-trash-symbolic");
        btn_del_album.add_css_class ("flat");
        btn_del_album.tooltip_text = "Delete Selected Album (keeps files on disk)";
        btn_del_album.clicked.connect (() => delete_selected_album ());

        hdr_albums.append (lbl_a);
        hdr_albums.append (btn_add_album);
        hdr_albums.append (btn_ren_album);
        hdr_albums.append (btn_del_album);

        album_list = new ListBox ();
        album_list.selection_mode = SelectionMode.SINGLE;
        album_list.add_css_class ("navigation-sidebar");
        album_list.row_activated.connect ((row) => {
            int64 aid = row.get_data<int64?> ("album_id") ?? 0;
            string aname = row.get_data<string> ("album_name") ?? "Album";
            if (aid > 0) {
                folder_list.unselect_all ();
                album_selected (aid, aname);
            }
        });

        content.append (hdr_albums);
        content.append (album_list);
        content.append (new Separator (Orientation.HORIZONTAL));

        // --- 3. SEKCE: RYCHLÝ FILTR HODNOCENÍ ---
        var lbl_r = new Label ("<b>Rating Filter</b>");
        lbl_r.use_markup = true;
        lbl_r.halign = Align.START;

        string[] ratings = {
            "All Photos",
            "Unrated (0 ★)",
            "1 ★ and higher",
            "2 ★ and higher",
            "3 ★ and higher",
            "4 ★ and higher",
            "5 ★ only"
        };
        drop_rating = new DropDown.from_strings (ratings);
        drop_rating.notify["selected"].connect (() => {
            uint sel = drop_rating.selected;
            bool only_unrated = (sel == 1);
            int min_r = (sel >= 2) ? (int) (sel - 1) : 0;
            filter_changed (min_r, only_unrated);
        });

        content.append (lbl_r);
        content.append (drop_rating);

        scroll.set_child (content);
        this.append (scroll);

        var cfg = AppConfig.get_default ();
        set_root_folder (cfg.library_root);
        refresh_albums ();
        
        // --- 4. SEKCE: FILTR PODLE TAGŮ ---
        var lbl_tf = new Label ("<b>Tag Filter</b>");
        lbl_tf.use_markup = true;
        lbl_tf.halign = Align.START;
        lbl_tf.margin_top = 4;

        drop_tag = new DropDown.from_strings ({ "All Tags" });
        drop_tag.enable_search = true;
        drop_tag.search_match_mode = StringFilterMatchMode.SUBSTRING;
        drop_tag.expression = new PropertyExpression (typeof (StringObject), null, "string");
        attach_dropdown_autofocus (drop_tag);
        drop_tag.notify["selected"].connect (() => {
            if (suppress_tag_notify) return;
            uint idx = drop_tag.selected;
            if (idx == 0 || idx - 1 >= cached_tags.length) {
                active_tag1_id = 0;
                tag_filter_selected (0, "");
            } else {
                var t = cached_tags[idx - 1];
                active_tag1_id = t.id;
                tag_filter_selected (t.id, t.full_path);
            }
        });

        var lbl_tf2 = new Label ("<b>+ AND Tag Filter</b>");
        lbl_tf2.use_markup = true;
        lbl_tf2.halign = Align.START;
        lbl_tf2.margin_top = 4;

        drop_tag2 = new DropDown.from_strings ({ "None (Single Tag)" });
        drop_tag2.enable_search = true;
        drop_tag2.search_match_mode = StringFilterMatchMode.SUBSTRING;
        drop_tag2.expression = new PropertyExpression (typeof (StringObject), null, "string");
        attach_dropdown_autofocus (drop_tag2);
        drop_tag2.notify["selected"].connect (() => {
            if (suppress_tag_notify) return;
            uint idx = drop_tag2.selected;
            if (idx == 0 || idx - 1 >= cached_tags.length) {
                active_tag2_id = 0;
                tag2_filter_selected (0);
            } else {
                active_tag2_id = cached_tags[idx - 1].id;
                tag2_filter_selected (active_tag2_id);
            }
        });

        content.append (lbl_tf);
        content.append (drop_tag);
        content.append (lbl_tf2);
        content.append (drop_tag2);

        var chk_untagged = new CheckButton.with_label ("Only untagged photos (No Tags)");
        var chk_nogps = new CheckButton.with_label ("Only photos without GPS (No GPS)");
        chk_untagged_ref = chk_untagged;
        chk_nogps_ref = chk_nogps;
        chk_untagged.toggled.connect (() => extra_filters_changed (chk_untagged.active, chk_nogps.active));
        chk_nogps.toggled.connect (() => extra_filters_changed (chk_untagged.active, chk_nogps.active));
        content.append (chk_untagged);
        content.append (chk_nogps);

        // --- 5. SEKCE: TEXTOVÉ FILTROVÁNÍ / VYHLEDÁVÁNÍ ---
        var lbl_srch = new Label ("<b>Text Filter</b>");
        lbl_srch.use_markup = true;
        lbl_srch.halign = Align.START;
        lbl_srch.margin_top = 4;

        search_entry = new SearchEntry ();
        search_entry.placeholder_text = "Name, camera, lens... (Ctrl+F)";
        search_entry.search_changed.connect (() => {
            search_changed (search_entry.text);
        });

        content.append (lbl_srch);
        content.append (search_entry);

        // --- 5B. SEKCE: MAP AREA FILTER ---
        var lbl_mf = new Label ("<b>Map Area Filter</b>");
        lbl_mf.use_markup = true;
        lbl_mf.halign = Align.START;
        lbl_mf.margin_top = 4;

        btn_pick_map_area = new Button.with_label ("Select Area on Map...");
        btn_pick_map_area.clicked.connect (() => map_area_pick_requested ());

        map_filter_active_box = new Box (Orientation.HORIZONTAL, 6);
        map_filter_active_box.add_css_class ("card");
        map_filter_active_box.visible = false;

        lbl_map_filter_coords = new Label ("");
        lbl_map_filter_coords.halign = Align.START;
        lbl_map_filter_coords.hexpand = true;
        lbl_map_filter_coords.margin_start = 8;
        lbl_map_filter_coords.margin_top = 4;
        lbl_map_filter_coords.margin_bottom = 4;

        var btn_clear_map = new Button.with_label ("×");
        btn_clear_map.add_css_class ("flat");
        btn_clear_map.tooltip_text = "Clear Map Area Filter";
        btn_clear_map.clicked.connect (() => {
            set_map_area_filter_ui (false);
            map_area_cleared ();
        });

        map_filter_active_box.append (lbl_map_filter_coords);
        map_filter_active_box.append (btn_clear_map);

        content.append (lbl_mf);
        content.append (btn_pick_map_area);
        content.append (map_filter_active_box);

        // --- 6. SEKCE: ŘAZENÍ MINIATUR ---
        lbl_sort = new Label ("<b>Sort By</b>");
        lbl_sort.use_markup = true;
        lbl_sort.halign = Align.START;
        lbl_sort.margin_top = 4;

        string[] sort_modes = {
            "Capture Date (Oldest First)",
            "Capture Date (Newest First)",
            "Filename (A–Z)",
            "Rating (Highest First)",
            "Tags (A–Z)"
        };
        drop_sort = new DropDown.from_strings (sort_modes);
        int saved_sort = AppConfig.get_default ().sort_mode.clamp (0, 4);
        drop_sort.set_selected ((uint) saved_sort);
        drop_sort.notify["selected"].connect (() => {
            var c = AppConfig.get_default ();
            int sel_idx = (int) drop_sort.selected;
            if (c.sort_mode != sel_idx) {
                c.sort_mode = sel_idx;
                c.save ();
            }
            sort_changed ();
        });

        content.append (lbl_sort);
        content.append (drop_sort);

        var btn_reset_filters = new Button.with_label ("Clear All Filters");
        btn_reset_filters.margin_top = 6;
        btn_reset_filters.tooltip_text = "Reset Rating, Tag, Text, No-GPS, and Map Area filters";
        btn_reset_filters.clicked.connect (() => reset_all_filters ());
        content.append (btn_reset_filters);

    }

    public void sync_sort_dropdown () { if (drop_sort != null) drop_sort.selected = (uint) AppConfig.get_default ().sort_mode; }

    public void set_sort_section_visible (bool vis) {
        if (lbl_sort != null) lbl_sort.visible = vis;
        if (drop_sort != null) drop_sort.visible = vis;
    }

    public void focus_search () {
        if (search_entry != null) {
            search_entry.grab_focus ();
        }
    }

    public void clear_search_silently () {
        if (search_entry != null && search_entry.text != "") {
            search_entry.text = "";
        }
    }

    public double get_scroll_pos () {
        return (sidebar_scroll != null) ? sidebar_scroll.vadjustment.value : 0.0;
    }

    public void restore_scroll_pos (double v) {
        if (sidebar_scroll == null || v <= 0.0) return;
        sidebar_scroll.vadjustment.value = v;
        Timeout.add (20, () => {
            if (sidebar_scroll != null) sidebar_scroll.vadjustment.value = v;
            return false;
        });
    }

    public string get_selected_folder () {
        return selected_folder;
    }

    public string[] get_selected_folders () {
        string[] res = {};
        var rows = folder_list.get_selected_rows ();
        foreach (var r in rows) {
            var fw = r.get_child () as FolderRowWidget;
            if (fw != null && fw.folder_path != "") res += fw.folder_path;
        }
        if (res.length == 0 && selected_folder != "") res += selected_folder;
        return res;
    }

    public void set_root_folder (string path) {
        if (!FileUtils.test (path, FileTest.IS_DIR)) return;
        root_folder = path;
        selected_folder = path;
        expanded_dirs.insert (path, true);
        lbl_root_path.set_markup (@"<span size='80%'>$(Markup.escape_text (path))</span>");
        rebuild_folder_tree ();
    }

    public void collapse_all_except (string target_path) {
        expanded_dirs.remove_all ();
        if (root_folder != "") expanded_dirs.insert (root_folder, true);
        if (root_folder != "" && target_path.has_prefix (root_folder + "/")) {
            string cur = Path.get_dirname (target_path);
            while (cur != "" && cur != "/" && cur != root_folder && cur.has_prefix (root_folder)) {
                expanded_dirs.insert (cur, true);
                cur = Path.get_dirname (cur);
            }
        }
        selected_folder = target_path;
        rebuild_folder_tree ();
    }

    public void select_folder (string target_path) {
        if (target_path == "") return;
        bool need_rebuild = false;
        if (root_folder == "" || (target_path != root_folder && !target_path.has_prefix (root_folder + "/"))) {
            string parent_dir = Path.get_dirname (target_path);
            if (parent_dir != "" && FileUtils.test (parent_dir, FileTest.IS_DIR)) {
                root_folder = parent_dir;
                lbl_root_path.set_markup (@"<span size='80%'>$(Markup.escape_text (parent_dir))</span>");
                need_rebuild = true;
            }
        }
        selected_folder = target_path;
        album_list.unselect_all ();
        if (root_folder != "" && target_path.has_prefix (root_folder + "/")) {
            if (!expanded_dirs.lookup (root_folder)) { expanded_dirs.insert (root_folder, true); need_rebuild = true; }
            string cur = Path.get_dirname (target_path);
            while (cur != "" && cur != "/" && cur != root_folder && cur.has_prefix (root_folder)) {
                if (!expanded_dirs.lookup (cur)) { expanded_dirs.insert (cur, true); need_rebuild = true; }
                cur = Path.get_dirname (cur);
            }
        }
        if (need_rebuild) {
            rebuild_folder_tree ();
            return;
        }
        Widget? child = folder_list.get_first_child ();
        while (child != null) {
            var r = child as ListBoxRow;
            var w = (r != null) ? (r.get_child () as FolderRowWidget) : null;
            if (r != null && w != null && w.folder_path == target_path) {
                if (folder_list.get_selected_rows ().length () != 1 || folder_list.get_selected_row () != r) { folder_list.unselect_all (); folder_list.select_row (r); }
                break;
            }
            child = child.get_next_sibling ();
        }
    }

    private void scroll_to_selected_folder () {
        Timeout.add (80, () => {
            var sel_row = folder_list.get_selected_row ();
            var sw = folder_list.get_ancestor (typeof (ScrolledWindow)) as ScrolledWindow;
            if (sel_row != null && sw != null) {
                Graphene.Rect bounds;
                if (sel_row.compute_bounds (folder_list, out bounds)) {
                    double target_y = bounds.origin.y - (sw.get_height () * 0.35);
                    if (target_y < 0.0) target_y = 0.0;
                    sw.vadjustment.value = target_y;
                }
            }
            return false;
        });
    }

    public void rebuild_folder_tree () {
        double saved_v = (sidebar_scroll != null) ? sidebar_scroll.vadjustment.value : 0.0;
        Widget? child = folder_list.get_first_child ();
        while (child != null) {
            var next = child.get_next_sibling ();
            folder_list.remove (child);
            child = next;
        }
        if (root_folder != "" && FileUtils.test (root_folder, FileTest.IS_DIR)) {
            append_dir_recursive (root_folder, 0);
        }
        if (sidebar_scroll != null && saved_v > 0.0) {
            Timeout.add (15, () => {
                if (sidebar_scroll != null) sidebar_scroll.vadjustment.value = saved_v;
                return false;
            });
        }
    }

    private static string format_bytes_human (int64 bytes) {
        if (bytes < 1024) return @"$bytes B";
        double kb = bytes / 1024.0;
        if (kb < 1024.0) return "%.1f KB".printf (kb);
        double mb = kb / 1024.0;
        if (mb < 1024.0) return "%.2f MB".printf (mb);
        double gb = mb / 1024.0;
        return "%.2f GB".printf (gb);
    }

    private void show_folder_info_dialog (string dir_path) {
        if (dir_path == "" || !FileUtils.test (dir_path, FileTest.IS_DIR)) return;
        var dlg = new Adw.AlertDialog (@"Folder Info — $(Path.get_basename (dir_path))", "Calculating folder size and contents...");
        dlg.add_response ("ok", "Close");
        dlg.set_default_response ("ok");
        dlg.set_close_response ("ok");
        dlg.present (this.get_root () as Gtk.Widget);

        new Thread<void> ("folder-info-worker", () => {
            int direct_files = 0, direct_dirs = 0, total_files = 0, total_dirs = 0, photo_files = 0;
            int64 direct_bytes = 0, total_bytes = 0;
            string[] img_exts = { ".jpg", ".jpeg", ".png", ".cr2", ".cr3", ".nef", ".arw", ".orf", ".rw2", ".raf", ".dng", ".pef", ".srw" };

            string[] stack = { dir_path };
            int idx = 0;
            while (idx < stack.length) {
                string cur = stack[idx++];
                bool is_root_dir = (cur == dir_path);
                try {
                    var d = Dir.open (cur, 0);
                    string? name = null;
                    while ((name = d.read_name ()) != null) {
                        string full = Path.build_filename (cur, name);
                        if (FileUtils.test (full, FileTest.IS_SYMLINK)) continue;
                        if (FileUtils.test (full, FileTest.IS_DIR)) {
                            total_dirs++;
                            if (is_root_dir) direct_dirs++;
                            stack += full;
                        } else if (FileUtils.test (full, FileTest.IS_REGULAR)) {
                            total_files++;
                            if (is_root_dir) direct_files++;
                            int dot = name.last_index_of_char ('.');
                            if (dot > 0 && (name.substring (dot).down () in img_exts)) photo_files++;
                            try {
                                var fi = File.new_for_path (full).query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE);
                                int64 sz = fi.get_size ();
                                total_bytes += sz;
                                if (is_root_dir) direct_bytes += sz;
                            } catch (Error e2) {}
                        }
                    }
                } catch (Error e1) {}
            }

            string mtime_str = "-";
            try {
                var di = File.new_for_path (dir_path).query_info (FileAttribute.TIME_MODIFIED, FileQueryInfoFlags.NONE);
                uint64 mt = di.get_attribute_uint64 (FileAttribute.TIME_MODIFIED);
                var dt = new DateTime.from_unix_local ((int64) mt);
                if (dt != null) mtime_str = dt.format ("%Y-%m-%d %H:%M:%S");
            } catch (Error e3) {}

            string body = @"Path: $dir_path\n\n" +
                @"• Direct files: $direct_files ($(format_bytes_human (direct_bytes)))\n" +
                @"• Direct subfolders: $direct_dirs\n\n" +
                @"• Total files (incl. subfolders): $total_files (of which $photo_files photos)\n" +
                @"• Total subfolders (all levels): $total_dirs\n" +
                @"• Total size (incl. subfolders): $(format_bytes_human (total_bytes))\n" +
                @"• Last modified: $mtime_str";

            Idle.add (() => {
                dlg.body = body;
                return false;
            });
        });
    }

    private void show_folder_context_menu (Widget anchor, double x, double y, string dir_path) {
        var ag = new SimpleActionGroup ();

        var act_info = new SimpleAction ("info", null);
        act_info.activate.connect (() => show_folder_info_dialog (dir_path));
        ag.add_action (act_info);

        var act_new = new SimpleAction ("new_sub", null);
        act_new.activate.connect (() => prompt_new_subfolder ());
        ag.add_action (act_new);

        var act_ren = new SimpleAction ("rename", null);
        act_ren.activate.connect (() => prompt_rename_folder ());
        ag.add_action (act_ren);

        var act_cpy = new SimpleAction ("copy", null);
        act_cpy.activate.connect (() => folder_copy_requested (dir_path));
        ag.add_action (act_cpy);

        bool can_move_del = (dir_path != "" && dir_path != root_folder);

        var act_mov = new SimpleAction ("move", null);
        act_mov.set_enabled (can_move_del);
        act_mov.activate.connect (() => folder_move_requested (dir_path));
        ag.add_action (act_mov);

        var act_del = new SimpleAction ("del_folder", null);
        act_del.set_enabled (can_move_del);
        act_del.activate.connect (() => {
            Idle.add (() => {
                folder_delete_requested (dir_path);
                return false;
            });
        });
        ag.add_action (act_del);

        var menu = new Menu ();
        var sec1 = new Menu ();
        sec1.append ("New Subfolder...", "fctx.new_sub");
        sec1.append ("Rename Folder...", "fctx.rename");
        menu.append_section (null, sec1);

        var sec2 = new Menu ();
        sec2.append ("Copy Folder to...", "fctx.copy");
        sec2.append ("Move Folder to...", "fctx.move");
        menu.append_section (null, sec2);

        var sec3 = new Menu ();
        sec3.append ("Folder Info...", "fctx.info");
        sec3.append ("Delete Folder...", "fctx.del_folder");
        menu.append_section (null, sec3);

        var pop = new PopoverMenu.from_model (menu);
        pop.insert_action_group ("fctx", ag);
        pop.set_parent (anchor);
        pop.set_has_arrow (false);
        pop.set_pointing_to ({ (int) x, (int) y, 1, 1 });
        pop.closed.connect (() => {
            Idle.add (() => {
                if (pop.get_parent () != null) pop.unparent ();
                return false;
            });
        });
        pop.popup ();
    }

    private void append_dir_recursive (string dir_path, int depth) {
        string[] subdirs = get_sorted_subdirs (dir_path);
        bool has_sub = subdirs.length > 0;
        bool is_exp = expanded_dirs.lookup (dir_path);

        var row_widget = new FolderRowWidget (dir_path, depth, has_sub, is_exp);
        var row = new ListBoxRow ();
        row.set_child (row_widget);

        var rmb = new GestureClick ();
        rmb.set_button (3);
        string target_dir = dir_path;
        rmb.pressed.connect ((n_press, x, y) => {
            selected_folder = target_dir;
            album_list.unselect_all ();
            if (!row.is_selected ()) {
                folder_list.unselect_all ();
                folder_list.select_row (row);
            }
            show_folder_context_menu (row, x, y, target_dir);
        });
        row.add_controller (rmb);

        folder_list.append (row);

        if (dir_path == selected_folder) {
            folder_list.select_row (row);
        }

        if (has_sub && is_exp) {
            foreach (string sub in subdirs) {
                append_dir_recursive (sub, depth + 1);
            }
        }
    }

    private string[] get_sorted_subdirs (string parent_dir) {
        var ga = new GenericArray<string> ();
        try {
            var dir = Dir.open (parent_dir, 0);
            string? name = null;
            while ((name = dir.read_name ()) != null) {
                if (name.has_prefix (".")) continue;
                string full = Path.build_filename (parent_dir, name);
                if (FileUtils.test (full, FileTest.IS_DIR)) {
                    ga.add (full);
                }
            }
        } catch (Error e) {}
        ga.sort ((a, b) => strcmp (a.collate_key_for_filename (), b.collate_key_for_filename ()));
        string[] list = new string[ga.length];
        for (int i = 0; i < ga.length; i++) list[i] = ga[i];
        return list;
    }

    public void refresh_albums () {
        Widget? child = album_list.get_first_child ();
        while (child != null) {
            var next = child.get_next_sibling ();
            album_list.remove (child);
            child = next;
        }

        var db = PhotoDatabase.get_default ();
        var albums = db.get_all_albums ();
        foreach (var a in albums) {
            var box = new Box (Orientation.HORIZONTAL, 6);
            box.margin_top = 4;
            box.margin_bottom = 4;
            box.margin_start = 8;
            box.margin_end = 8;

            var icon = new Image.from_icon_name ("emblem-photos-symbolic");
            var lbl = new Label (a.name);
            lbl.halign = Align.START;
            lbl.hexpand = true;
            lbl.ellipsize = Pango.EllipsizeMode.END;

            var cnt = new Label (@"$(a.photo_count)");
            cnt.add_css_class ("dim-label");

            box.append (icon);
            box.append (lbl);
            box.append (cnt);

            var row = new ListBoxRow ();
            row.set_data<int64?> ("album_id", a.id);
            row.set_data<string> ("album_name", a.name);
            row.set_child (box);
            album_list.append (row);
        }
    }

    private void choose_root_dialog () {
        var dialog = new FileDialog ();
        dialog.title = "Select Library Root Folder";
        var parent = this.get_root () as Gtk.Window;
        dialog.select_folder.begin (parent, null, (obj, res) => {
            try {
                var folder = dialog.select_folder.end (res);
                string? p = folder.get_path ();
                if (p != null) {
                    var cfg = AppConfig.get_default ();
                    cfg.library_root = p;
                    cfg.last_folder = p;
                    cfg.save ();
                    set_root_folder (p);
                    folder_selected (p, chk_subfolders.active);
                }
            } catch (Error e) {}
        });
    }

    private void prompt_new_subfolder () {
        if (selected_folder == "") return;
        show_text_prompt ("New Subfolder", "Enter name for the new subfolder:", "", (name) => {
            string target = Path.build_filename (selected_folder, name);
            if (DirUtils.create_with_parents (target, 0755) == 0) {
                expanded_dirs.insert (selected_folder, true);
                selected_folder = target;
                rebuild_folder_tree ();
                folder_selected (target, chk_subfolders.active);
            }
        });
    }

    public void trigger_rename_selected_folder () { prompt_rename_folder (); }

    private void prompt_rename_folder () {
        if (selected_folder == "" || selected_folder == root_folder) return;
        string old_name = Path.get_basename (selected_folder);
        string parent_dir = Path.get_dirname (selected_folder);

        show_text_prompt ("Rename Folder", "Enter new folder name:", old_name, (new_name) => {
            string new_path = Path.build_filename (parent_dir, new_name);
            if (new_path == selected_folder || FileUtils.test (new_path, FileTest.EXISTS)) return;
            if (FileUtils.rename (selected_folder, new_path) == 0) {
                string old_p = selected_folder;
                selected_folder = new_path;
                PhotoDatabase.get_default ().update_folder_prefix (old_p, new_path);
                rebuild_folder_tree ();
                folder_renamed (old_p, new_path);
            }
        });
    }

    private void prompt_new_album () {
        show_text_prompt ("New Album", "Enter name for the virtual album:", "", (name) => {
            PhotoDatabase.get_default ().create_album (name);
            refresh_albums ();
        });
    }

    private void prompt_rename_selected_album () {
        var row = album_list.get_selected_row ();
        if (row == null) return;
        int64 aid = row.get_data<int64?> ("album_id") ?? 0;
        string old_name = row.get_data<string?> ("album_name") ?? "";
        if (aid <= 0) return;

        show_text_prompt ("Rename Album", "Enter new name for the virtual album:", old_name, (new_name) => {
            if (new_name == old_name) return;
            PhotoDatabase.get_default ().rename_album (aid, new_name);
            refresh_albums ();
            album_renamed (aid, new_name);
        });
    }

    private void delete_selected_album () {
        var row = album_list.get_selected_row ();
        if (row == null) return;
        int64 aid = row.get_data<int64?> ("album_id") ?? 0;
        if (aid > 0) {
            PhotoDatabase.get_default ().delete_album (aid);
            refresh_albums ();
            if (selected_folder != "") folder_selected (selected_folder, chk_subfolders.active);
        }
    }

    private delegate void TextSubmitCallback (string text);

    private void show_text_prompt (string title, string body, string initial, owned TextSubmitCallback cb) {
        var dialog = new Adw.AlertDialog (title, body);
        var entry = new Entry ();
        entry.text = initial;
        entry.activates_default = true;
        dialog.set_extra_child (entry);

        dialog.add_response ("cancel", "Cancel");
        dialog.add_response ("ok", "Confirm");
        dialog.set_response_appearance ("ok", Adw.ResponseAppearance.SUGGESTED);
        dialog.set_default_response ("ok");

        dialog.response.connect ((resp) => {
            if (resp == "ok") {
                string val = entry.text.strip ();
                if (val != "") cb (val);
            }
        });
        dialog.present (this.get_root () as Gtk.Widget);
        Idle.add (() => { entry.grab_focus (); if (initial != "") entry.select_region (0, -1); return false; });
    }
    
    private string last_tag_model_sig = "";

    private int64 active_tag1_id = 0;
    private int64 active_tag2_id = 0;
    private CheckButton? chk_untagged_ref = null;
    private CheckButton? chk_nogps_ref = null;

    public void reset_all_filters () {
        suppress_tag_notify = true;
        active_tag1_id = 0;
        active_tag2_id = 0;
        if (drop_rating != null) drop_rating.selected = 0;
        if (drop_tag != null) drop_tag.selected = 0;
        if (drop_tag2 != null) drop_tag2.selected = 0;
        if (chk_untagged_ref != null) chk_untagged_ref.active = false;
        if (chk_nogps_ref != null) chk_nogps_ref.active = false;
        if (search_entry != null && search_entry.text != "") search_entry.text = "";
        suppress_tag_notify = false;
        set_map_area_filter_ui (false);
        map_area_cleared ();
        filter_changed (0, false);
        extra_filters_changed (false, false);
        tag2_filter_selected (0);
        tag_filter_selected (0, "");
    }

    public void refresh_tag_filter () {
        if (suppress_tag_notify) return;
        cached_tags = PhotoDatabase.get_default ().get_tag_tree_flat ();
        var sig_sb = new StringBuilder ();
        foreach (var t in cached_tags) {
            sig_sb.append (@"$(t.id):$(t.full_path):$(t.photo_count)|");
        }
        if (sig_sb.str == last_tag_model_sig) return;
        last_tag_model_sig = sig_sb.str;

        suppress_tag_notify = true;
        string[] labels = { "All Tags" };
        string[] labels2 = { "None (Single Tag)" };
        uint restore1 = 0;
        uint restore2 = 0;
        for (int i = 0; i < cached_tags.length; i++) {
            string item_lbl = @"$(cached_tags[i].full_path) ($(cached_tags[i].photo_count))";
            labels += item_lbl;
            labels2 += item_lbl;
            if (cached_tags[i].id == active_tag1_id) restore1 = (uint) (i + 1);
            if (cached_tags[i].id == active_tag2_id) restore2 = (uint) (i + 1);
        }
        drop_tag.model = new StringList (labels);
        drop_tag.selected = restore1;
        if (drop_tag2 != null) {
            drop_tag2.model = new StringList (labels2);
            drop_tag2.selected = restore2;
        }
        Idle.add (() => {
            suppress_tag_notify = false;
            return false;
        });
    }

}

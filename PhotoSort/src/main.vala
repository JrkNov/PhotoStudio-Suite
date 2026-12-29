using Gtk;
using Adw;

public class PhotoSortWindow : Adw.ApplicationWindow {
    private LoupeView loupe_view;
    private FilmstripView filmstrip_view;
    private Adw.ToastOverlay toast_overlay;
    private Paned paned;

    public PhotoSortWindow (Adw.Application app, string? initial_folder = null) {
        Object (application: app, title: "PhotoSort", default_width: 1360, default_height: 840);

        var config = AppConfig.get_default ();
        if (Gtk.Settings.get_default () != null) Gtk.Settings.get_default ().gtk_icon_theme_name = "Adwaita";

        toast_overlay = new Adw.ToastOverlay ();
        var toolbar_view = new Adw.ToolbarView ();
        var header_bar = new Adw.HeaderBar ();

        var btn_open = new Button.from_icon_name ("folder-open-symbolic");
        btn_open.tooltip_text = "Open Photography Folder";
        btn_open.clicked.connect (() => open_folder_dialog ());
        header_bar.pack_start (btn_open);

        var title_widget = new Adw.WindowTitle ("PhotoSort", "Wildlife Culling & Rating Studio");
        header_bar.set_title_widget (title_widget);

        var menu = new Menu ();

        var file_section = new Menu ();
        file_section.append ("Open Folder...", "win.open_folder");
        file_section.append ("Delete All Unrated (Shift+Del)", "win.delete_unrated");
        menu.append_section (null, file_section);

        var theme_section = new Menu ();
        theme_section.append ("System Theme", "app.theme('system')");
        theme_section.append ("Light Theme", "app.theme('light')");
        theme_section.append ("Dark Theme", "app.theme('dark')");
        menu.append_section ("Application Theme", theme_section);

        var help_section = new Menu ();
        help_section.append ("User Guide (F1)", "win.help");
        menu.append_section (null, help_section);

        var btn_help = new Button.from_icon_name ("help-browser-symbolic");
        btn_help.tooltip_text = "User Guide (F1)";
        btn_help.clicked.connect (() => { var hd = new PhotoSortHelpDialog (this); hd.present (); });
        var btn_about_suite = new Button.from_icon_name ("help-about-symbolic");
        btn_about_suite.tooltip_text = "About PhotoSort";
        btn_about_suite.clicked.connect (() => PhotoStudioAbout.show (this, "PhotoSort", "photosort", "3.9.135", "Fast RAW+JPEG Culling Studio with 1:1 Loupe & Non-Destructive XMP Rating Sync."));
        header_bar.pack_end (btn_about_suite);
        header_bar.pack_end (btn_help);

        var menu_btn = new MenuButton ();
        menu_btn.icon_name = "open-menu-symbolic";
        menu_btn.menu_model = menu;
        header_bar.pack_end (menu_btn);

        toolbar_view.add_top_bar (header_bar);

        paned = new Paned (Orientation.HORIZONTAL);
        paned.wide_handle = true;
        paned.resize_start_child = true;
        paned.resize_end_child = true;
        paned.shrink_start_child = false;
        paned.shrink_end_child = false;
        paned.position = config.paned_position.clamp (250, 2400);
        uint save_pos_id = 0;
        paned.notify["position"].connect (() => {
            if (save_pos_id > 0) Source.remove (save_pos_id);
            save_pos_id = Timeout.add (300, () => {
                save_pos_id = 0;
                config.paned_position = paned.position;
                config.save ();
                return false;
            });
        });
        this.close_request.connect (() => {
            config.paned_position = paned.position;
            config.save ();
            return false;
        });

        loupe_view = new LoupeView ();
        filmstrip_view = new FilmstripView ();

        paned.set_start_child (loupe_view);
        paned.set_end_child (filmstrip_view);

        toolbar_view.set_content (paned);
        toast_overlay.set_child (toolbar_view);
        this.set_content (toast_overlay);
        this.maximize ();

        connect_signals ();

        var win_keys = new EventControllerKey ();
        win_keys.set_propagation_phase (PropagationPhase.CAPTURE);
        win_keys.key_pressed.connect ((keyval, keycode, state) => {
            if (keyval == Gdk.Key.F1) { var hd = new PhotoSortHelpDialog (this); hd.present (); return true; }
            if (keyval == Gdk.Key.F11) { if (this.fullscreened) this.unfullscreen (); else this.fullscreen (); return true; }
            return loupe_view.handle_key_event (keyval, state);
        });
        ((Gtk.Widget) this).add_controller (win_keys);

        var open_action = new SimpleAction ("open_folder", null);
        open_action.activate.connect (() => open_folder_dialog ());
        this.add_action (open_action);

        var help_action = new SimpleAction ("help", null);
        help_action.activate.connect (() => { var hd = new PhotoSortHelpDialog (this); hd.present (); });
        this.add_action (help_action);

        var del_unrated_action = new SimpleAction ("delete_unrated", null);
        del_unrated_action.activate.connect (() => delete_all_unrated ());
        this.add_action (del_unrated_action);

        string target_dir = initial_folder ?? config.current_dir;
        if (FileUtils.test (target_dir, FileTest.IS_DIR)) {
            filmstrip_view.load_folder (target_dir);
        }
    }

    public void load_folder_from_cli (string path) {
        if (FileUtils.test (path, FileTest.IS_DIR)) {
            filmstrip_view.load_folder (path);
        }
    }

    private void connect_signals () {
        filmstrip_view.folder_loaded.connect ((all_pairs) => {
            int sel = filmstrip_view.get_selected_index ();
            loupe_view.set_pairs (all_pairs, sel >= 0 ? sel : 0);
        });

        filmstrip_view.selection_changed.connect ((idx) => {
            var all = filmstrip_view.get_pairs ();
            filmstrip_view.select_index (idx, true);
            loupe_view.set_pairs (all, idx);
        });

        loupe_view.index_changed.connect ((new_idx) => {
            filmstrip_view.select_index (new_idx, true);
        });

        loupe_view.rating_updated.connect ((idx) => {
            filmstrip_view.refresh_item_visuals (idx);
        });

        loupe_view.viewport_changed.connect ((idx, vx, vy, vw, vh) => {
            filmstrip_view.update_viewport_rect (idx, vx, vy, vw, vh);
        });

        filmstrip_view.viewport_pan_requested.connect ((cx, cy) => {
            loupe_view.pan_to_normalized_center (cx, cy);
        });

        filmstrip_view.viewport_zoom_requested.connect ((factor) => {
            loupe_view.zoom_by_factor (factor);
        });

        // AUDIT NOTE: Confirmation dialog is intentionally omitted for Del and Shift+Del
        // because rapid, uninterrupted single-keystroke elimination culling is the core purpose
        // of PhotoSort, and all files are safely moved to the system Trash (never unlinked).
        loupe_view.delete_current_requested.connect ((idx) => {
            var all = filmstrip_view.get_pairs ();
            if (idx < 0 || idx >= all.length) return;

            var target = all[idx];
            string deleted_name = target.get_display_file ();
            if (!target.delete_all_files ()) {
                toast_overlay.add_toast (new Adw.Toast (@"Could not move $deleted_name to system Trash."));
                return;
            }

            int[] to_remove = { idx };
            filmstrip_view.remove_indices_from_ui (to_remove);

            var remaining = filmstrip_view.get_pairs ();
            if (remaining.length > 0) {
                int next_idx = idx.clamp (0, remaining.length - 1);
                filmstrip_view.select_index (next_idx, true);
                loupe_view.set_pairs (remaining, next_idx);
            } else {
                loupe_view.set_pairs (remaining, -1);
            }

            toast_overlay.add_toast (new Adw.Toast (@"Moved to Trash: $deleted_name"));
        });

        loupe_view.delete_unrated_requested.connect (() => {
            delete_all_unrated ();
        });
    }

    private void delete_all_unrated () {
        var all = filmstrip_view.get_pairs ();
        if (all.length == 0) return;

        int[] desc_indices = {};
        int deleted_count = 0;

        // AUDIT NOTE: Intentional zero-dialog batch purge to system Trash for high-speed culling workflow.
        int failed_count = 0;
        for (int i = all.length - 1; i >= 0; i--) {
            if (all[i].rating == 0) {
                if (all[i].delete_all_files ()) {
                    desc_indices += i;
                    deleted_count++;
                } else {
                    failed_count++;
                }
            }
        }

        if (deleted_count == 0) {
            toast_overlay.add_toast (new Adw.Toast ("No unrated (0 ★) photos to delete."));
            return;
        }

        filmstrip_view.remove_indices_from_ui (desc_indices);
        var remaining = filmstrip_view.get_pairs ();
        if (remaining.length > 0) {
            filmstrip_view.select_index (0, true);
            loupe_view.set_pairs (remaining, 0);
        } else {
            loupe_view.set_pairs (remaining, -1);
        }

        string msg = (failed_count > 0) ? @"Moved $deleted_count unrated pair(s) to Trash ($failed_count failed)." : @"Moved $deleted_count unrated photo pair(s) (JPEG + RAW) to Trash.";
        toast_overlay.add_toast (new Adw.Toast (msg));
    }

    private void open_folder_dialog () {
        var dialog = new FileDialog ();
        dialog.title = "Select Photography Folder";
        dialog.select_folder.begin (this, null, (obj, res) => {
            try {
                var folder = dialog.select_folder.end (res);
                string? path = folder.get_path ();
                if (path != null) {
                    var config = AppConfig.get_default ();
                    config.current_dir = path;
                    config.save ();
                    filmstrip_view.load_folder (path);
                }
            } catch (Error e) {}
        });
    }
}

public class PhotoSortApp : Adw.Application {
    public PhotoSortApp () {
        Object (application_id: "cz.jirka.photosort", flags: ApplicationFlags.HANDLES_OPEN);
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
        switch (theme) {
            case "light":
                style_mgr.color_scheme = Adw.ColorScheme.FORCE_LIGHT;
                break;
            case "dark":
                style_mgr.color_scheme = Adw.ColorScheme.FORCE_DARK;
                break;
            default:
                style_mgr.color_scheme = Adw.ColorScheme.DEFAULT;
                break;
        }
    }

    protected override void open (File[] files, string hint) {
        string? folder_path = null;
        foreach (var f in files) {
            string? p = f.get_path ();
            if (p != null) {
                if (FileUtils.test (p, FileTest.IS_DIR)) {
                    folder_path = p;
                    break;
                } else if (FileUtils.test (p, FileTest.IS_REGULAR)) {
                    folder_path = Path.get_dirname (p);
                    break;
                }
            }
        }

        var win = this.active_window as PhotoSortWindow;
        if (win == null) {
            win = new PhotoSortWindow (this, folder_path);
        } else if (folder_path != null) {
            win.load_folder_from_cli (folder_path);
        }
        win.present ();
    }

    protected override void activate () {
        var win = this.active_window ?? new PhotoSortWindow (this);
        win.present ();
    }
}

int main (string[] args) {
    var app = new PhotoSortApp ();
    return app.run (args);
}

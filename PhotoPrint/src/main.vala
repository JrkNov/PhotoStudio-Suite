using Gtk;
using Adw;

public class PhotoPrintWindow : Adw.ApplicationWindow {
    private Adw.ViewStack stack;
    private GridViewPage grid_page;
    private DetailViewPage detail_page;
    private PrintViewPage print_page;

    public PhotoPrintWindow (Adw.Application app, string? initial_folder = null) {
        Object (application: app, title: "PhotoPrint", default_width: 1200, default_height: 800);

        var config = AppConfig.get_default ();
        if (Gtk.Settings.get_default () != null) Gtk.Settings.get_default ().gtk_icon_theme_name = "Adwaita";

        var toolbar_view = new Adw.ToolbarView ();
        var header_bar = new Adw.HeaderBar ();

        var btn_open = new Button.from_icon_name ("folder-open-symbolic");
        btn_open.tooltip_text = "Open Photography Folder";
        btn_open.clicked.connect (() => open_folder_dialog ());
        header_bar.pack_start (btn_open);

        stack = new Adw.ViewStack ();
        var switcher = new Adw.ViewSwitcher ();
        switcher.stack = stack;
        switcher.policy = Adw.ViewSwitcherPolicy.WIDE;
        header_bar.set_title_widget (switcher);

        var menu = new Menu ();

        var file_section = new Menu ();
        file_section.append ("Open Folder...", "win.open_folder");
        menu.append_section (null, file_section);

        var date_section = new Menu ();
        date_section.append ("European Date (DD. MM. YYYY)", "app.date_fmt('EU')");
        date_section.append ("American Date (MM/DD/YYYY)", "app.date_fmt('US')");
        date_section.append ("International Date (ISO)", "app.date_fmt('ISO')");
        menu.append_section ("Photo Date Format", date_section);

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
        btn_help.clicked.connect (() => { var hd = new PhotoPrintHelpDialog (this); hd.present (); });
        var btn_about_suite = new Button.from_icon_name ("help-about-symbolic");
        btn_about_suite.tooltip_text = "About PhotoPrint";
        btn_about_suite.clicked.connect (() => PhotoStudioAbout.show (this, "PhotoPrint", "photoprint", "3.9.131", "1:1 Borderless Photo Print & Sheet Layout Studio with EXIF/Date Overlays."));
        header_bar.pack_end (btn_about_suite);
        header_bar.pack_end (btn_help);

        var menu_btn = new MenuButton ();
        menu_btn.icon_name = "open-menu-symbolic";
        menu_btn.menu_model = menu;
        header_bar.pack_end (menu_btn);

        toolbar_view.add_top_bar (header_bar);

        grid_page = new GridViewPage ();
        grid_page.open_detail_requested.connect ((items, idx) => {
            detail_page.show_photos (items, idx);
            Idle.add (() => { stack.visible_child_name = "detail"; return false; });
        });
        grid_page.open_print_requested.connect (() => {
            open_print_preview ();
        });
        stack.add_titled_with_icon (grid_page, "grid", "Select Photos", "view-grid-symbolic");

        detail_page = new DetailViewPage ();
        detail_page.back_requested.connect ((final_idx) => {
            Idle.add (() => { stack.visible_child_name = "grid"; return false; });
            grid_page.focus_photo_at (final_idx);
        });
        stack.add_titled_with_icon (detail_page, "detail", "Detail & Loupe", "zoom-in-symbolic");

        print_page = new PrintViewPage ();
        print_page.back_to_grid_requested.connect (() => {
            stack.visible_child_name = "grid";
            grid_page.focus_photo_at (grid_page.get_selected_index ());
        });
        stack.add_titled_with_icon (print_page, "print", "Print Preview", "printer-symbolic");

        stack.notify["visible-child-name"].connect (() => {
            if (stack.visible_child_name == "detail") {
                var all = grid_page.get_items ();
                int idx = grid_page.get_selected_index ();
                if (all.length > 0 && idx >= 0) {
                    detail_page.show_photos (all, idx);
                }
            } else if (stack.visible_child_name == "print") {
                print_page.load_queue (grid_page.get_marked_items (), grid_page.get_print_settings ());
            }
        });

        toolbar_view.set_content (stack);
        this.set_content (toolbar_view);
        this.maximize ();

        var win_keys = new EventControllerKey ();
        win_keys.set_propagation_phase (PropagationPhase.CAPTURE);
        win_keys.key_pressed.connect ((keyval, keycode, state) => {
            if (keyval == Gdk.Key.F1) { var hd = new PhotoPrintHelpDialog (this); hd.present (); return true; }
            if (keyval == Gdk.Key.F11) { if (this.fullscreened) this.unfullscreen (); else this.fullscreen (); return true; }
            if (stack.visible_child_name == "grid" && !(this.get_focus () is Gtk.Editable)) {
                if (keyval == Gdk.Key.Left || keyval == Gdk.Key.BackSpace) { grid_page.move_selection (-1); return true; }
                if (keyval == Gdk.Key.Right || keyval == Gdk.Key.space) { grid_page.move_selection (1); return true; }
                if (keyval == Gdk.Key.Up) { grid_page.move_selection_row (-1); return true; }
                if (keyval == Gdk.Key.Down) { grid_page.move_selection_row (1); return true; }
                if (keyval == Gdk.Key.Return || keyval == Gdk.Key.KP_Enter) { grid_page.activate_selected (); return true; }
            }
            return false;
        });
        ((Gtk.Widget) this).add_controller (win_keys);

        var open_action = new SimpleAction ("open_folder", null);
        open_action.activate.connect (() => open_folder_dialog ());
        this.add_action (open_action);

        var help_action = new SimpleAction ("help", null);
        help_action.activate.connect (() => { var hd = new PhotoPrintHelpDialog (this); hd.present (); });
        this.add_action (help_action);

        string target_dir = initial_folder ?? config.current_dir;
        if (FileUtils.test (target_dir, FileTest.IS_DIR)) {
            grid_page.load_folder (target_dir);
        }
    }

    public void load_folder_from_cli (string path) {
        if (FileUtils.test (path, FileTest.IS_DIR)) {
            stack.visible_child_name = "grid";
            grid_page.load_folder (path);
        }
    }

    private void open_print_preview () {
        print_page.load_queue (grid_page.get_marked_items (), grid_page.get_print_settings ());
        stack.visible_child_name = "print";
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
                    stack.visible_child_name = "grid";
                    grid_page.load_folder (path);
                }
            } catch (Error e) {}
        });
    }
}

public class PhotoPrintApp : Adw.Application {
    public PhotoPrintApp () {
        Object (application_id: "cz.jirka.photoprint", flags: ApplicationFlags.HANDLES_OPEN);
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

        var date_action = new SimpleAction ("date_fmt", VariantType.STRING);
        date_action.activate.connect ((param) => {
            config.date_format = param.get_string ();
            config.save ();
        });
        this.add_action (date_action);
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

        var win = this.active_window as PhotoPrintWindow;
        if (win == null) {
            win = new PhotoPrintWindow (this, folder_path);
        } else if (folder_path != null) {
            win.load_folder_from_cli (folder_path);
        }
        win.present ();
    }

    protected override void activate () {
        var win = this.active_window ?? new PhotoPrintWindow (this);
        win.present ();
    }
}

int main (string[] args) {
    var app = new PhotoPrintApp ();
    return app.run (args);
}

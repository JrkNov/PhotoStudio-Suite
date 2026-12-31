using Gtk;
using Adw;

public class PhotoLabWindow : Adw.ApplicationWindow {
    private Adw.ViewStack view_stack;
    private LighttableView lighttable;
    private DarkroomView darkroom;
    private Adw.HeaderBar header_bar;

    public PhotoLabWindow (Adw.Application app, string? target_path = null) {
        Object (application: app, title: "PhotoLab", default_width: 1024, default_height: 640);
        this.maximize ();

        if (Gtk.Settings.get_default () != null) {
            Gtk.Settings.get_default ().gtk_icon_theme_name = "Adwaita";
        }

        var css = new Gtk.CssProvider ();
        css.load_from_string (
            "flowboxchild { border-radius: 8px; padding: 2px; margin: 0px; transition: background-color 120ms ease; } " +
            "flowboxchild:focus, flowboxchild:focus-visible, flowboxchild:selected:focus, flowboxchild:selected:focus-visible { outline: none; outline-width: 0; box-shadow: none; border: none; } " +
            "flowboxchild:hover { background-color: rgba(128, 128, 134, 0.16); } " +
            "flowboxchild:selected { background-color: rgba(53, 132, 228, 0.28); outline: none; box-shadow: none; border: none; } " +
            "button.filmstrip-active { border: none; outline: none; box-shadow: none; background-color: rgba(128, 128, 134, 0.30); background-image: none; border-radius: 6px; }"
        );
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);

        var tv = new Adw.ToolbarView ();
        header_bar = new Adw.HeaderBar ();

        var btn_open = new Button.from_icon_name ("folder-open-symbolic");
        btn_open.tooltip_text = "Open Folder (Ctrl+O)";
        btn_open.clicked.connect (() => open_folder_dialog ());
        header_bar.pack_start (btn_open);

        view_stack = new Adw.ViewStack ();
        var switcher = new Adw.ViewSwitcher ();
        switcher.stack = view_stack;
        switcher.policy = Adw.ViewSwitcherPolicy.WIDE;
        header_bar.set_title_widget (switcher);
        string cfg_dir = Path.build_filename (Environment.get_user_config_dir (), "photolab");
        DirUtils.create_with_parents (cfg_dir, 0755);
        string gpu_cfg = Path.build_filename (cfg_dir, "gpu.txt");
        bool gpu_enabled = true;
        try {
            string raw_g = "";
            if (FileUtils.test (gpu_cfg, FileTest.EXISTS) && FileUtils.get_contents (gpu_cfg, out raw_g)) {
                gpu_enabled = (raw_g.strip () != "0");
            }
        } catch (Error e) {}
        PhotoLabEngine.set_gpu_enabled (gpu_enabled);
        var lbl_gpu = new Label (PhotoLabEngine.backend_info ());
        lbl_gpu.add_css_class ("caption");
        lbl_gpu.add_css_class ("dim-label");
        lbl_gpu.margin_end = 8;
        header_bar.pack_end (lbl_gpu);

        var menu = new Menu ();
        var s_app = new Menu ();
        s_app.append ("System Theme", "app.theme('system')");
        s_app.append ("Light Theme", "app.theme('light')");
        s_app.append ("Dark Theme", "app.theme('dark')");
        menu.append_section ("Appearance", s_app);

        var act_gpu = new SimpleAction.stateful ("use-gpu", null, new Variant.boolean (gpu_enabled));
        act_gpu.change_state.connect ((val) => {
            bool en = val.get_boolean ();
            act_gpu.set_state (new Variant.boolean (en));
            PhotoLabEngine.set_gpu_enabled (en);
            lbl_gpu.label = PhotoLabEngine.backend_info ();
            try { FileUtils.set_contents (gpu_cfg, en ? "1\n" : "0\n"); } catch (Error e) {}
        });
        this.add_action (act_gpu);

        string cache_cfg = Path.build_filename (Environment.get_user_config_dir (), "photolab", "cache_mpix.conf");
        int init_mpix = 65;
        try {
            string ctxt = "";
            if (FileUtils.get_contents (cache_cfg, out ctxt)) {
                int v = int.parse (ctxt.strip ());
                if (v >= 8 && v <= 100) init_mpix = v;
            }
        } catch (Error e) {}
        PhotoLabEngine.set_cache_max_mpix (init_mpix);

        var act_cache = new SimpleAction.stateful ("cache-mpix", VariantType.STRING, new Variant.string (init_mpix.to_string ()));
        act_cache.activate.connect ((param) => {
            if (param == null) return;
            int mp = int.parse (param.get_string ());
            act_cache.set_state (param);
            PhotoLabEngine.set_cache_max_mpix (mp);
            try { FileUtils.set_contents (cache_cfg, @"$mp\n"); } catch (Error e) {}
        });
        this.add_action (act_cache);

        string prev_cfg = Path.build_filename (Environment.get_user_config_dir (), "photolab", "preview_res.conf");
        int init_prev = 0;
        try {
            string ptxt = "";
            if (FileUtils.get_contents (prev_cfg, out ptxt)) {
                int pv = int.parse (ptxt.strip ());
                if (pv >= 0 && pv <= 4) init_prev = pv;
            }
        } catch (Error e) {}
        darkroom_preview_mode = init_prev;

        var act_prev = new SimpleAction.stateful ("preview-res", VariantType.STRING, new Variant.string (init_prev.to_string ()));
        act_prev.activate.connect ((param) => {
            if (param == null) return;
            int pm = int.parse (param.get_string ()).clamp (0, 4);
            act_prev.set_state (param);
            darkroom_preview_mode = pm;
            if (darkroom != null) darkroom.refresh_preview_resolution ();
            try { FileUtils.set_contents (prev_cfg, @"$pm
"); } catch (Error e) {}
        });
        this.add_action (act_prev);

        var prev_menu = new Menu ();
        prev_menu.append ("Auto — Match Canvas (4K: 3200 px · FHD: 1600 px · HD: 1200 px)", "win.preview-res::0");
        prev_menu.append ("4K Ultra — 3200 px (Long Edge)", "win.preview-res::1");
        prev_menu.append ("FullHD — 1600 px (Long Edge)", "win.preview-res::2");
        prev_menu.append ("HD Fast — 1200 px (Long Edge)", "win.preview-res::3");
        prev_menu.append ("Low-Spec Laptop — 800 px (On-Demand Full-Res)", "win.preview-res::4");

        var cache_menu = new Menu ();
        cache_menu.append ("Low — 8 GB RAM (≤ 12 Mpx · ~190 MB)", "win.cache-mpix::12");
        cache_menu.append ("Standard — 16 GB RAM (≤ 26 Mpx · ~415 MB)", "win.cache-mpix::26");
        cache_menu.append ("High — 32 GB RAM (≤ 48 Mpx · ~770 MB)", "win.cache-mpix::48");
        cache_menu.append ("Max — 64 GB RAM (≤ 65 Mpx · ~1.05 GB)", "win.cache-mpix::65");

        var s_hw = new Menu ();
        s_hw.append ("OpenCL GPU Acceleration", "win.use-gpu");
        s_hw.append_submenu ("RAW Cache Limit (RAM)", cache_menu);
        s_hw.append_submenu ("Live Preview Resolution", prev_menu);
        menu.append_section ("Hardware", s_hw);

        var s_win = new Menu ();
        s_win.append ("User Guide (F1)", "win.help");
        s_win.append ("Fullscreen (F11)", "win.fullscreen");
        menu.append_section (null, s_win);

        var btn_help = new Button.from_icon_name ("help-browser-symbolic");
        btn_help.tooltip_text = "User Guide (F1)";
        btn_help.clicked.connect (() => { var hd = new PhotoLabHelpDialog (this); hd.present (); });
        var btn_about_suite = new Button.from_icon_name ("help-about-symbolic");
        btn_about_suite.tooltip_text = "About PhotoLab";
        btn_about_suite.clicked.connect (() => PhotoStudioAbout.show (this, "PhotoLab", "photolab", "6.11.1", "32-bit Linear Scene-Referred RAW & JPEG Editor with OpenCL GPU & AI Sensor Denoise."));
        header_bar.pack_end (btn_about_suite);
        header_bar.pack_end (btn_help);

        var menu_btn = new MenuButton ();
        menu_btn.icon_name = "open-menu-symbolic";
        menu_btn.menu_model = menu;
        header_bar.pack_end (menu_btn);

        tv.add_top_bar (header_bar);

        lighttable = new LighttableView ();
        darkroom = new DarkroomView ();

        lighttable.open_in_darkroom.connect ((all_items, idx) => {
            darkroom.open_items (all_items, idx);
            view_stack.visible_child_name = "darkroom";
        });

        bool returning_from_dr = false;
        darkroom.back_to_lighttable.connect (() => {
            string? cur_p = darkroom.get_current_file_path ();
            darkroom.release_heavy_buffers ();
            returning_from_dr = true;
            view_stack.visible_child_name = "lighttable";
            lighttable.focus_and_refresh_from_darkroom (cur_p);
            returning_from_dr = false;
        });

        view_stack.add_titled_with_icon (lighttable, "lighttable", "Lighttable", "view-grid-symbolic");
        view_stack.add_titled_with_icon (darkroom, "darkroom", "Darkroom", "applications-graphics-symbolic");
        view_stack.notify["visible-child-name"].connect (() => {
            if (view_stack.visible_child_name == "lighttable" && !returning_from_dr) {
                string? cur_p = darkroom.get_current_file_path ();
                darkroom.release_heavy_buffers ();
                lighttable.focus_and_refresh_from_darkroom (cur_p);
            }
        });

        tv.set_content (view_stack);
        this.set_content (tv);

        var a_help = new SimpleAction ("help", null);
        a_help.activate.connect (() => { var hd = new PhotoLabHelpDialog (this); hd.present (); });
        this.add_action (a_help);

        var a_fs = new SimpleAction ("fullscreen", null);
        a_fs.activate.connect (() => {
            if (this.fullscreened) { this.unfullscreen (); header_bar.visible = true; }
            else { this.fullscreen (); header_bar.visible = false; }
        });
        this.add_action (a_fs);

        var keys = new EventControllerKey ();
        keys.set_propagation_phase (PropagationPhase.CAPTURE);
        keys.key_pressed.connect ((keyval, keycode, state) => {
            if (keyval == Gdk.Key.F1) { a_help.activate (null); return true; }
            if (keyval == Gdk.Key.F11) { a_fs.activate (null); return true; }
            if ((state & Gdk.ModifierType.CONTROL_MASK) != 0 && (keyval == Gdk.Key.o || keyval == Gdk.Key.O)) {
                open_folder_dialog (); return true;
            }
            if (view_stack.visible_child_name == "darkroom") {
                return darkroom.handle_key_event (keyval, state);
            }
            if (view_stack.visible_child_name == "lighttable") {
                if ((state & Gdk.ModifierType.CONTROL_MASK) != 0 && (keyval == Gdk.Key.a || keyval == Gdk.Key.A)) {
                    lighttable.select_all_items ();
                    return true;
                }
                return lighttable.handle_key_event (keyval);
            }
            return false;
        });
        ((Gtk.Widget) this).add_controller (keys);

        if (target_path != null && target_path != "") {
            open_target (target_path);
        }
    }

    public void open_target (string path) {
        darkroom.clear_session ();
        view_stack.visible_child_name = "lighttable";
        if (FileUtils.test (path, FileTest.IS_DIR)) {
            lighttable.load_folder (path, null);
        } else if (FileUtils.test (path, FileTest.EXISTS)) {
            lighttable.load_folder (Path.get_dirname (path), path);
        }
    }

    private void open_folder_dialog () {
        var dlg = new FileDialog ();
        dlg.title = "Open Folder in PhotoLab";
        if (lighttable.current_folder != "" && FileUtils.test (lighttable.current_folder, FileTest.IS_DIR)) {
            dlg.initial_folder = File.new_for_path (lighttable.current_folder);
        }
        dlg.select_folder.begin (this, null, (obj, res) => {
            try {
                var f = dlg.select_folder.end (res);
                string? p = f.get_path ();
                if (p != null) open_target (p);
            } catch (Error e) {}
        });
    }
}

public class PhotoLabApp : Adw.Application {
    private string cfg_file;

    public PhotoLabApp () {
        Object (application_id: "cz.jirka.photolab", flags: ApplicationFlags.HANDLES_OPEN);
    }

    protected override void startup () {
        base.startup ();
        string cfg_dir = Path.build_filename (Environment.get_user_config_dir (), "photolab");
        DirUtils.create_with_parents (cfg_dir, 0755);
        cfg_file = Path.build_filename (cfg_dir, "theme.txt");

        string saved = "dark";
        try {
            if (FileUtils.test (cfg_file, FileTest.EXISTS)) {
                FileUtils.get_contents (cfg_file, out saved);
                saved = saved.strip ();
            }
        } catch (Error e) {}

        var act_theme = new SimpleAction.stateful ("theme", VariantType.STRING, new Variant.string (saved));
        act_theme.activate.connect ((param) => {
            string val = param.get_string ();
            act_theme.set_state (new Variant.string (val));
            apply_theme (val);
            try { FileUtils.set_contents (cfg_file, val); } catch (Error e) {}
        });
        this.add_action (act_theme);
        apply_theme (saved);
    }

    private void apply_theme (string mode) {
        var sm = Adw.StyleManager.get_default ();
        if (mode == "light") sm.color_scheme = Adw.ColorScheme.FORCE_LIGHT;
        else if (mode == "dark") sm.color_scheme = Adw.ColorScheme.FORCE_DARK;
        else sm.color_scheme = Adw.ColorScheme.DEFAULT;
    }

    protected override void activate () {
        var win = this.active_window as PhotoLabWindow;
        if (win == null) win = new PhotoLabWindow (this, null);
        win.present ();
    }

    protected override void open (File[] files, string hint) {
        string? p = (files.length > 0) ? files[0].get_path () : null;
        var win = this.active_window as PhotoLabWindow;
        if (win == null) win = new PhotoLabWindow (this, p);
        else if (p != null) win.open_target (p);
        win.present ();
    }

    public static int main (string[] args) {
        Intl.setlocale (LocaleCategory.NUMERIC, "C");
        PhotoLabEngine.init_memory_tuning ();
        var app = new PhotoLabApp ();
        return app.run (args);
    }
}

using Gtk;
using Adw;

namespace PhotoDenoise {

    public class MainWindow : Adw.ApplicationWindow {
        public Adw.ViewStack main_stack;
        private Adw.HeaderBar header_bar;
        private Gtk.Button btn_export_dialog;
        private Gtk.Label compute_badge;

        public LighttableView lighttable_view;
        public DetailView detail_view;
        public CalibrateView calibrate_view;

        public GLib.ListStore items_store { get; private set; }
        public string profiles_dir { get; private set; }
        private string config_file;
        public string current_folder { get; set; default = ""; }
        public string theme_mode { get; set; default = "dark"; } // system, light, dark
        public bool use_gpu { get; set; default = false; }

        public MainWindow (Adw.Application app) {
            Object (application: app, title: "PhotoDenoise", icon_name: "cz.jirka.photodenoise", default_width: 1480, default_height: 920);
            this.maximize ();

            // Vynucení systémových ikon (Adwaita) stejně jako v PhotoLab
            var settings = Gtk.Settings.get_default ();
            if (settings != null) {
                settings.gtk_icon_theme_name = "Adwaita";
            }

            string app_cfg_dir = Path.build_filename (Environment.get_user_config_dir (), "photodenoise");
            DirUtils.create_with_parents (app_cfg_dir, 0755);
            config_file = Path.build_filename (app_cfg_dir, "settings.ini");

            profiles_dir = Path.build_filename (Environment.get_user_config_dir (), "photostudio", "sensor_profiles");
            DirUtils.create_with_parents (profiles_dir, 0755);

            items_store = new GLib.ListStore (typeof (DenoiseItem));

            load_settings ();
            apply_theme ();
            apply_compute_backend ();
            load_css ();
            setup_actions ();
            setup_ui ();
            setup_shortcuts ();

            if (current_folder != "" && FileUtils.test (current_folder, FileTest.IS_DIR)) {
                lighttable_view.load_folder (current_folder);
            }
        }

        private void load_settings () {
            var kf = new KeyFile ();
            try {
                kf.load_from_file (config_file, KeyFileFlags.NONE);
                if (kf.has_key ("General", "theme")) theme_mode = kf.get_string ("General", "theme");
                if (kf.has_key ("General", "use_gpu")) use_gpu = kf.get_boolean ("General", "use_gpu");
                if (kf.has_key ("General", "last_folder")) current_folder = kf.get_string ("General", "last_folder");
            } catch (Error e) {
                // První spuštění – použije se výchozí nastavení (dark, CPU/GPU dle detekce)
                use_gpu = (PDEngine.has_gpu_support () == 1);
            }
        }

        public void save_settings () {
            var kf = new KeyFile ();
            kf.set_string ("General", "theme", theme_mode);
            kf.set_boolean ("General", "use_gpu", use_gpu);
            kf.set_string ("General", "last_folder", current_folder);
            try {
                kf.save_to_file (config_file);
            } catch (Error e) {
                warning ("Nelze uložit nastavení: %s", e.message);
            }
        }

        private void apply_theme () {
            var sm = Adw.StyleManager.get_default ();
            if (theme_mode == "light") {
                sm.set_color_scheme (Adw.ColorScheme.FORCE_LIGHT);
            } else if (theme_mode == "system") {
                sm.set_color_scheme (Adw.ColorScheme.DEFAULT);
            } else {
                sm.set_color_scheme (Adw.ColorScheme.FORCE_DARK);
            }
        }

        private uint gpu_mon_id = 0;

        private void start_gpu_monitor () {
            gpu_mon_id = Timeout.add (1500, () => {
                if (!use_gpu || compute_badge == null) return true;
                new Thread<void*> ("gpu-stat", () => {
                    try {
                        string so, se;
                        int st;
                        Process.spawn_command_line_sync ("nvidia-smi --query-gpu=utilization.gpu,memory.used --format=csv,noheader,nounits", out so, out se, out st);
                        if (st == 0 && so.strip () != "") {
                            string[] p = so.strip ().split (",");
                            if (p.length >= 2) {
                                string u = p[0].strip ();
                                string mem = p[1].strip ();
                                Idle.add (() => { if (use_gpu) { uint8[] gb = new uint8[128]; PDEngine.get_gpu_name (gb); compute_badge.label = @"GPU: $(((string) gb).strip ()) ($u% | $(mem) MB)"; } return false; });
                            }
                        }
                    } catch (Error e) {}
                    return null;
                });
                return true;
            });
        }

        private void apply_compute_backend () {
            PDEngine.set_use_gpu (use_gpu ? 1 : 0);
            use_gpu = (PDEngine.get_use_gpu () == 1);
            if (compute_badge != null) {
                if (use_gpu) {
                    uint8[] gpu_buf = new uint8[128];
                    PDEngine.get_gpu_name (gpu_buf);
                    string gname = ((string) gpu_buf).strip ();
                    compute_badge.label = @"GPU: $gname";
                    compute_badge.add_css_class ("badge-calibrated");
                } else {
                    compute_badge.label = "CPU (OpenMP)";
                    compute_badge.remove_css_class ("badge-calibrated");
                }
            }
        }

        private void load_css () {
            var provider = new Gtk.CssProvider ();
            string css = """
                .star-btn { padding: 1px 2px; min-width: 18px; min-height: 18px; }
                .star-active { color: #f6d32d; }
                .reject-active { color: #e01b24; }
                .thumb-card {
                    background-color: alpha(@window_fg_color, 0.06);
                    border-radius: 8px;
                    padding: 8px;
                    border: 2px solid transparent;
                }
                .thumb-card-selected {
                    border-color: @accent_bg_color;
                    background-color: alpha(@accent_bg_color, 0.14);
                }
                .badge-calibrated {
                    background-color: rgba(46, 194, 126, 0.22);
                    color: #2ec27e;
                    border-radius: 4px;
                    padding: 2px 6px;
                    font-size: 11px;
                    font-weight: bold;
                }
                .badge-uncalibrated {
                    background-color: rgba(245, 194, 17, 0.22);
                    color: #e5a50a;
                    border-radius: 4px;
                    padding: 2px 6px;
                    font-size: 11px;
                }
                .badge-exported {
                    background-color: #26a269;
                    color: #ffffff;
                    border-radius: 4px;
                    padding: 2px 6px;
                    font-size: 11px;
                    font-weight: bold;
                }
            """;
            provider.load_from_string (css);
            Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
        }
        private void setup_actions () {
            // Otevřít složku (Ctrl+O)
            var act_open = new SimpleAction ("open-folder", null);
            act_open.activate.connect (() => lighttable_view.choose_folder ());
            this.add_action (act_open);

            // Výběr motivu (system / light / dark)
            var act_theme = new SimpleAction.stateful ("theme", VariantType.STRING, new Variant.string (theme_mode));
            act_theme.activate.connect ((param) => {
                if (param != null) {
                    theme_mode = param.get_string ();
                    act_theme.set_state (new Variant.string (theme_mode));
                    apply_theme ();
                    save_settings ();
                }
            });
            this.add_action (act_theme);

            // Přepínač CPU / GPU
            var act_compute = new SimpleAction.stateful ("compute", VariantType.STRING, new Variant.string (use_gpu ? "gpu" : "cpu"));
            act_compute.activate.connect ((param) => {
                if (param != null) {
                    string mode = param.get_string ();
                    if (mode == "gpu" && PDEngine.has_gpu_support () == 0) {
                        var dlg = new Adw.MessageDialog (this, "GPU (OpenCL) Unavailable",
                            "No active CUDA/OpenCL GPU device found. Processing will run on multi-core CPU.");
                        dlg.add_response ("ok", "OK");
                        dlg.present ();
                        use_gpu = false;
                    } else {
                        use_gpu = (mode == "gpu");
                    }
                    apply_compute_backend ();
                    act_compute.set_state (new Variant.string (use_gpu ? "gpu" : "cpu"));
                    save_settings ();
                }
            });
            this.add_action (act_compute);
        }

        private void setup_ui () {
            var root_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);

            header_bar = new Adw.HeaderBar ();

            // Tlačítko Otevřít složku vlevo
            var btn_open_folder = new Gtk.Button.with_label ("Open Folder");
            btn_open_folder.set_icon_name ("folder-open-symbolic");
            btn_open_folder.tooltip_text = "Open folder with RAW photos (Ctrl+O)";
            btn_open_folder.clicked.connect (() => lighttable_view.choose_folder ());
            header_bar.pack_start (btn_open_folder);

            // Indikátor aktivního výpočetního režimu (CPU / GPU)
            compute_badge = new Gtk.Label ("");
            compute_badge.margin_start = 6;
            header_bar.pack_start (compute_badge);
            apply_compute_backend ();
            start_gpu_monitor ();
            this.close_request.connect (() => {
                if (gpu_mon_id != 0) { Source.remove (gpu_mon_id); gpu_mon_id = 0; }
                return false;
            });

            // 3 hlavní karty uprostřed (Lighttable / Darkroom / Calibrate Sensor)
            main_stack = new Adw.ViewStack ();
            main_stack.vexpand = true;
            main_stack.hexpand = true;

            lighttable_view = new LighttableView (this);
            detail_view = new DetailView (this);
            calibrate_view = new CalibrateView (this);

            var page_lt = main_stack.add_titled (lighttable_view, "lighttable", "Batch Queue");
            page_lt.set_icon_name ("view-grid-symbolic");

            var page_dr = main_stack.add_titled (detail_view, "detail", "Denoise Inspector");
            page_dr.set_icon_name ("image-adjust-color-symbolic");

            var page_cal = main_stack.add_titled (calibrate_view, "calibrate", "Sensor Calibration");
            page_cal.set_icon_name ("camera-photo-symbolic");

            var switcher = new Adw.ViewSwitcher ();
            switcher.set_stack (main_stack);
            switcher.set_policy (Adw.ViewSwitcherPolicy.WIDE);
            header_bar.set_title_widget (switcher);

            main_stack.notify["visible-child-name"].connect (() => {
                if (main_stack.visible_child_name == "lighttable" && detail_view.current_item != null) {
                    lighttable_view.focus_item (detail_view.current_item);
                }
                update_export_counter ();
            });

            var btn_help = new Gtk.Button.from_icon_name ("dialog-question-symbolic");
            btn_help.tooltip_text = "Complete User Guide (F1)";
            btn_help.clicked.connect (() => { new PhotoDenoiseHelpDialog (this).present (); });
            var btn_about_suite = new Button.from_icon_name ("help-about-symbolic");
            btn_about_suite.tooltip_text = "About PhotoDenoise";
            btn_about_suite.clicked.connect (() => PhotoStudioAbout.show (this, "PhotoDenoise", "photodenoise", "3.9.132", "Custom Sensor-Calibrated AI Neural & Mathematical RAW Noise Reduction."));
            header_bar.pack_end (btn_about_suite);
            header_bar.pack_end (btn_help);

            // Hlavní menu vpravo (Motiv, Otevřít složku, CPU/GPU)
            var menu = new GLib.Menu ();
            var file_sec = new GLib.Menu ();
            file_sec.append ("Open Folder…", "win.open-folder");
            menu.append_section (null, file_sec);

            var theme_menu = new GLib.Menu ();
            theme_menu.append ("System", "win.theme::system");
            theme_menu.append ("Light", "win.theme::light");
            theme_menu.append ("Dark", "win.theme::dark");
            menu.append_submenu ("Appearance", theme_menu);

            var compute_menu = new GLib.Menu ();
            compute_menu.append ("CPU (OpenMP – Universal)", "win.compute::cpu");
            compute_menu.append ("GPU (CUDA / Accelerated)", "win.compute::gpu");
            menu.append_submenu ("Compute Backend", compute_menu);

            var menu_btn = new Gtk.MenuButton ();
            menu_btn.set_icon_name ("open-menu-symbolic");
            menu_btn.set_menu_model (menu);
            menu_btn.tooltip_text = "Main Menu";
            header_bar.pack_end (menu_btn);

            // Tlačítko dávkového exportu vpravo
            btn_export_dialog = new Gtk.Button.with_label ("Export to DNG (0)");
            btn_export_dialog.add_css_class ("suggested-action");
            btn_export_dialog.sensitive = false;
            btn_export_dialog.clicked.connect (() => {
                if (main_stack.visible_child_name == "detail" && detail_view.current_item != null) {
                    var dlg = new ExportDialog (this, { detail_view.current_item });
                    dlg.present ();
                } else {
                    lighttable_view.open_export_dialog ();
                }
            });
            header_bar.pack_end (btn_export_dialog);

            root_box.append (header_bar);
            root_box.append (main_stack);
            set_content (root_box);
        }

        public void update_export_counter () {
            if (main_stack != null && main_stack.visible_child_name == "detail") {
                bool has_cur = (detail_view != null && detail_view.current_item != null);
                btn_export_dialog.label = "Export Current DNG";
                btn_export_dialog.sensitive = has_cur;
                return;
            }
            int count = 0;
            uint n = items_store.get_n_items ();
            for (uint i = 0; i < n; i++) {
                var item = (DenoiseItem) items_store.get_item (i);
                if (item.selected_for_export) count++;
            }
            btn_export_dialog.label = @"Export to DNG ($count)";
            btn_export_dialog.sensitive = (count > 0);
        }

        public bool has_onnx_for_camera (string camera_model) {
            string safe = DenoiseItem.sanitize_camera_name (camera_model);
            return FileUtils.test (Path.build_filename (profiles_dir, safe + ".onnx"), FileTest.EXISTS);
        }

        public bool has_profile_for_camera (string camera_model) {
            string safe = DenoiseItem.sanitize_camera_name (camera_model);
            string path = Path.build_filename (profiles_dir, safe + ".pdcal");
            return FileUtils.test (path, FileTest.EXISTS);
        }

        public void refresh_profile_status () {
            uint n = items_store.get_n_items ();
            for (uint i = 0; i < n; i++) {
                var item = (DenoiseItem) items_store.get_item (i);
                item.has_calibration_profile = has_profile_for_camera (item.camera_model);
                item.has_onnx_profile = has_onnx_for_camera (item.camera_model);
            }
            lighttable_view.rebuild_grid ();
        }

        public void open_in_darkroom (DenoiseItem item) {
            detail_view.load_item (item);
            main_stack.set_visible_child_name ("detail");
        }

        private void setup_shortcuts () {
            var key_ctrl = new Gtk.EventControllerKey ();
            key_ctrl.set_propagation_phase (Gtk.PropagationPhase.CAPTURE);
            key_ctrl.key_pressed.connect ((keyval, keycode, state) => {
                if (keyval == Gdk.Key.F1) {
                    new PhotoDenoiseHelpDialog (this).present ();
                    return true;
                }
                if ((state & Gdk.ModifierType.CONTROL_MASK) != 0 && (keyval == Gdk.Key.o || keyval == Gdk.Key.O)) {
                    lighttable_view.choose_folder ();
                    return true;
                }
                if (main_stack.visible_child_name == "lighttable") {
                    return lighttable_view.handle_key (keyval, state);
                } else if (main_stack.visible_child_name == "detail") {
                    return detail_view.handle_key (keyval, state);
                }
                return false;
            });
            ((Gtk.Widget) this).add_controller (key_ctrl);
        }
    }

    public class Application : Adw.Application {
        public Application () {
            Object (application_id: "cz.jirka.photodenoise", flags: ApplicationFlags.HANDLES_OPEN);
        }

        protected override void activate () {
            var win = this.active_window ?? new MainWindow (this);
            win.present ();
        }

        protected override void open (File[] files, string hint) {
            var win = (this.active_window as MainWindow) ?? new MainWindow (this);
            win.present ();
            if (files.length > 0) {
                string? p = files[0].get_path ();
                if (p != null) {
                    string dir = FileUtils.test (p, FileTest.IS_DIR) ? p : Path.get_dirname (p);
                    win.lighttable_view.load_folder (dir);
                }
            }
        }

        public static int main (string[] args) {
            var app = new Application ();
            return app.run (args);
        }
    }
}

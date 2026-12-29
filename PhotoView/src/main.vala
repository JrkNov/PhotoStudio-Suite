using Gtk;
using Adw;

public class ViewClipboardProvider : Gdk.ContentProvider {
    private string[] paths;
    public ViewClipboardProvider (string[] file_paths) { paths = file_paths; }
    public override Gdk.ContentFormats ref_formats () {
        var b = new Gdk.ContentFormatsBuilder ();
        b.add_mime_type ("x-special/gnome-copied-files");
        b.add_mime_type ("text/uri-list");
        b.add_gtype (typeof (Gdk.FileList));
        return b.to_formats ();
    }
    public override Gdk.ContentFormats ref_storable_formats () { return ref_formats (); }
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
            sb.append ("copy");
            foreach (string p in paths) { sb.append_c ('\n'); sb.append (File.new_for_path (p).get_uri ()); }
        } else if (mime_type == "text/uri-list") {
            foreach (string p in paths) { sb.append (File.new_for_path (p).get_uri ()); sb.append_c ('\n'); }
        } else return false;
        size_t written = 0;
        return yield stream.write_all_async (sb.str.data, io_priority, cancellable, out written);
    }
}

public class PhotoViewWindow : Adw.ApplicationWindow {
    private DetailViewPage detail_view;
    private Adw.ToastOverlay toast_overlay;
    private Adw.HeaderBar header_bar;
    private MediaItem[] items = {};
    private string current_folder = "";

    public PhotoViewWindow (Adw.Application app, string? target_path = null) {
        Object (application: app, title: "PhotoView", default_width: 1320, default_height: 840);

        if (Gtk.Settings.get_default () != null) {
            Gtk.Settings.get_default ().gtk_icon_theme_name = "Adwaita";
        }

        toast_overlay = new Adw.ToastOverlay ();
        var tv = new Adw.ToolbarView ();
        header_bar = new Adw.HeaderBar ();

        var btn_open = new Button.from_icon_name ("folder-open-symbolic");
        btn_open.tooltip_text = "Open Photo or Folder (Ctrl+O)";
        btn_open.clicked.connect (() => open_file_dialog ());
        header_bar.pack_start (btn_open);

        var title_w = new Adw.WindowTitle ("PhotoView", "Fast Standalone Image & RAW Viewer");
        header_bar.set_title_widget (title_w);

        var menu = new Menu ();
        var s1 = new Menu ();
        s1.append ("Open Photo... (Ctrl+O)", "win.open_file");
        s1.append ("Open Folder...", "win.open_folder");
        s1.append ("Open With External Application...", "win.open_with_ext");
        s1.append ("Print Image... (Ctrl+P)", "win.print_image");
        menu.append_section (null, s1);

        var s2 = new Menu ();
        s2.append ("Open Folder in PhotoLeader", "win.open_leader");
        s2.append ("Develop in PhotoLab (E)", "win.open_lab");
        s2.append ("Print Folder in PhotoPrint", "win.open_print");
        menu.append_section (null, s2);

        var s_theme = new Menu ();
        s_theme.append ("System Theme", "app.theme('system')");
        s_theme.append ("Light Theme", "app.theme('light')");
        s_theme.append ("Dark Theme", "app.theme('dark')");
        menu.append_section ("Appearance", s_theme);

        var s_view = new Menu ();
        s_view.append ("Toggle Info Bar (I)", "win.toggle_info");
        s_view.append ("Toggle Details Panel (D)", "win.toggle_details");
        s_view.append ("Fullscreen (F11)", "win.fullscreen");
        menu.append_section ("View", s_view);

        var s3 = new Menu ();
        s3.append ("User Guide (F1)", "win.help");
        menu.append_section (null, s3);

        var btn_help = new Button.from_icon_name ("help-browser-symbolic");
        btn_help.tooltip_text = "User Guide (F1)";
        btn_help.clicked.connect (() => { var hd = new PhotoViewHelpDialog (this); hd.present (); });
        var btn_about_suite = new Button.from_icon_name ("help-about-symbolic");
        btn_about_suite.tooltip_text = "About PhotoView";
        btn_about_suite.clicked.connect (() => PhotoStudioAbout.show (this, "PhotoView", "photoview", "3.9.135", "Fast Standalone RAW, SVG & JPEG Image Viewer with Loupe & Slideshow."));
        header_bar.pack_end (btn_about_suite);
        header_bar.pack_end (btn_help);

        var menu_btn = new MenuButton ();
        menu_btn.icon_name = "open-menu-symbolic";
        menu_btn.menu_model = menu;
        header_bar.pack_end (menu_btn);

        tv.add_top_bar (header_bar);

        detail_view = new DetailViewPage ();
        detail_view.fullscreen_toggled.connect (() => toggle_fullscreen ());
        detail_view.back_requested.connect ((idx) => open_file_dialog ());
        detail_view.delete_requested.connect ((idx) => { if (idx >= 0 && idx < items.length) delete_photo_dialog (items[idx]); });
        detail_view.open_with_requested.connect ((idx) => { if (idx >= 0 && idx < items.length) open_with_external (items[idx]); });
        detail_view.print_requested.connect ((idx) => { if (idx >= 0 && idx < items.length) launch_app ("photoprint", items[idx].jpeg_path ?? items[idx].raw_path ?? current_folder); });
        detail_view.copy_to_folder_requested.connect ((idx) => { if (idx >= 0 && idx < items.length) copy_photo_dialog (items[idx]); });

        tv.set_content (detail_view);
        toast_overlay.set_child (tv);
        this.set_content (toast_overlay);

        setup_actions_and_keys ();

        if (target_path != null && target_path != "") {
            open_target (target_path);
        }
    }

    private void toggle_fullscreen () {
        if (this.fullscreened) {
            this.unfullscreen ();
            header_bar.visible = true;
        } else {
            this.fullscreen ();
            header_bar.visible = false;
        }
    }

    private void setup_actions_and_keys () {
        var a_of = new SimpleAction ("open_file", null);
        a_of.activate.connect (() => open_file_dialog ());
        this.add_action (a_of);

        var a_pi = new SimpleAction ("print_image", null);
        a_pi.activate.connect (() => detail_view.print_current_image ());
        this.add_action (a_pi);

        var a_od = new SimpleAction ("open_folder", null);
        a_od.activate.connect (() => open_folder_dialog ());
        this.add_action (a_od);

        var a_ol = new SimpleAction ("open_leader", null);
        a_ol.activate.connect (() => { if (current_folder != "") launch_app ("photoleader", current_folder); });
        this.add_action (a_ol);

        var a_olab = new SimpleAction ("open_lab", null);
        a_olab.activate.connect (() => {
            string target = current_folder;
            int ci = detail_view.get_current_index ();
            if (ci >= 0 && ci < items.length) {
                target = items[ci].raw_path ?? items[ci].jpeg_path;
            }
            if (target != "") launch_app ("photolab", target);
        });
        this.add_action (a_olab);

        var a_owe = new SimpleAction ("open_with_ext", null);
        a_owe.activate.connect (() => {
            int ci = detail_view.get_current_index ();
            if (ci >= 0 && ci < items.length) open_with_external (items[ci]);
        });
        this.add_action (a_owe);

        var a_op = new SimpleAction ("open_print", null);
        a_op.activate.connect (() => { if (current_folder != "") launch_app ("photoprint", current_folder); });
        this.add_action (a_op);

        var a_help = new SimpleAction ("help", null);
        a_help.activate.connect (() => { var hd = new PhotoViewHelpDialog (this); hd.present (); });
        this.add_action (a_help);

        var a_ti = new SimpleAction ("toggle_info", null);
        a_ti.activate.connect (() => detail_view.toggle_info_bar ());
        this.add_action (a_ti);

        var a_td = new SimpleAction ("toggle_details", null);
        a_td.activate.connect (() => detail_view.toggle_details_panel ());
        this.add_action (a_td);

        var a_fs = new SimpleAction ("fullscreen", null);
        a_fs.activate.connect (() => toggle_fullscreen ());
        this.add_action (a_fs);

        var keys = new EventControllerKey ();
        keys.set_propagation_phase (PropagationPhase.CAPTURE);
        keys.key_pressed.connect ((keyval, keycode, state) => {
            if (keyval == Gdk.Key.Escape) {
                detail_view.stop_slideshow ();
                this.close ();
                return true;
            }
            if (keyval == Gdk.Key.F1) { a_help.activate (null); return true; }
            if (keyval == Gdk.Key.F11) { toggle_fullscreen (); return true; }
            if ((state & Gdk.ModifierType.CONTROL_MASK) != 0 && (keyval == Gdk.Key.o || keyval == Gdk.Key.O)) {
                open_file_dialog ();
                return true;
            }
            if ((state & Gdk.ModifierType.CONTROL_MASK) != 0 && (keyval == Gdk.Key.p || keyval == Gdk.Key.P)) {
                detail_view.print_current_image ();
                return true;
            }
            if ((state & Gdk.ModifierType.CONTROL_MASK) != 0 && (keyval == Gdk.Key.c || keyval == Gdk.Key.C)) {
                int ci = detail_view.get_current_index ();
                if (ci >= 0 && ci < items.length) {
                    var disp = Gdk.Display.get_default ();
                    string[] paths = collect_companion_paths (items[ci]);
                    if (disp != null && paths.length > 0) {
                        disp.get_clipboard ().set_content (new ViewClipboardProvider (paths));
                        toast_overlay.add_toast (new Adw.Toast (@"Copied $(paths.length) file(s) to clipboard."));
                    }
                }
                return true;
            }
            if ((state & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.ALT_MASK)) == 0 && (keyval == Gdk.Key.e || keyval == Gdk.Key.E)) {
                this.activate_action ("open_lab", null);
                return true;
            }
            return detail_view.handle_key_event (keyval);
        });

        toast_overlay.add_controller (keys);
    }

    public void open_target (string path) {
        if (FileUtils.test (path, FileTest.IS_DIR)) {
            load_directory (path, null);
        } else if (FileUtils.test (path, FileTest.EXISTS)) {
            load_directory (Path.get_dirname (path), path);
        }
    }

    private void load_directory (string dir_path, string? focus_file) {
        current_folder = dir_path;
        string[] exts = { ".jpg", ".jpeg", ".png", ".svg", ".cr2", ".cr3", ".nef", ".arw", ".orf", ".rw2", ".raf", ".dng", ".pef", ".srw" };
        var map = new HashTable<string, MediaItem> (str_hash, str_equal);
        var keys_list = new GenericArray<string> ();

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
                if (!(ext in exts)) continue;
                string stem = name.substring (0, dot);
                var m = map.lookup (stem);
                if (m == null) {
                    m = new MediaItem (dir_path, stem);
                    map.insert (stem, m);
                    keys_list.add (stem);
                }
                if (ext == ".jpg" || ext == ".jpeg" || ext == ".png" || ext == ".svg") m.jpeg_path = full;
                else m.raw_path = full;
            }
        } catch (Error e) {}

        keys_list.sort ((a, b) => strcmp (a.collate_key_for_filename (), b.collate_key_for_filename ()));
        MediaItem[] loaded = {};
        int start_idx = 0;
        string? focus_stem = null;
        if (focus_file != null) {
            string fb = Path.get_basename (focus_file);
            int fd = fb.last_index_of_char ('.');
            focus_stem = (fd > 0) ? fb.substring (0, fd) : fb;
        }

        for (int i = 0; i < keys_list.length; i++) {
            var m = map.lookup (keys_list[i]);
            populate_item_meta (m);
            loaded += m;
            if (focus_stem != null && keys_list[i] == focus_stem) start_idx = i;
        }
        items = loaded;
        if (items.length > 0) {
            detail_view.show_items (items, start_idx);
        } else {
            toast_overlay.add_toast (new Adw.Toast ("No supported images found in folder."));
        }
    }

    private void populate_item_meta (MediaItem m) {
        string? p = m.jpeg_path ?? m.raw_path;
        if (p == null) return;
        int w = 0, h = 0;
        Gdk.Pixbuf.get_file_info (p, out w, out h);
        m.width = w;
        m.height = h;
        try {
            var meta = new GExiv2.Metadata ();
            meta.open_path (p);
            if (m.width <= 0 || m.height <= 0) { m.width = meta.get_pixel_width (); m.height = meta.get_pixel_height (); }
            if (meta.has_tag ("Xmp.xmp.Rating")) m.rating = (int) meta.get_tag_long ("Xmp.xmp.Rating");
            else if (meta.has_tag ("Exif.Image.Rating")) m.rating = (int) meta.get_tag_long ("Exif.Image.Rating");
            string? dt = meta.try_get_tag_string ("Exif.Photo.DateTimeOriginal");
            if (dt != null) m.capture_date = dt;
            string? fnum = meta.try_get_tag_interpreted_string ("Exif.Photo.FNumber");
            string? exp = meta.try_get_tag_interpreted_string ("Exif.Photo.ExposureTime");
            string? iso = meta.try_get_tag_interpreted_string ("Exif.Photo.ISOSpeedRatings");
            string? foc = meta.try_get_tag_interpreted_string ("Exif.Photo.FocalLength");
            string[] parts = {};
            if (foc != null && foc != "") parts += foc;
            if (exp != null && exp != "") parts += exp;
            if (fnum != null && fnum != "") parts += fnum;
            if (iso != null && iso != "") parts += @"ISO $iso";
            if (parts.length > 0) m.exif_summary = string.joinv (" · ", parts);
        } catch (Error e) {}
    }

    private void set_dialog_initial_dir (FileDialog dlg) {
        if (current_folder.length > 0 && FileUtils.test (current_folder, FileTest.IS_DIR)) {
            dlg.set_initial_folder (File.new_for_path (current_folder));
        }
    }



    private void open_file_dialog () {
        var dlg = new FileDialog ();
        dlg.title = "Open Photo";
        set_dialog_initial_dir (dlg);
        dlg.open.begin (this, null, (obj, res) => {
            try {
                var f = dlg.open.end (res);
                string? p = f.get_path ();
                if (p != null) open_target (p);
            } catch (Error e) {}
        });
    }

    private void open_folder_dialog () {
        var dlg = new FileDialog ();
        dlg.title = "Open Folder";
        set_dialog_initial_dir (dlg);
        dlg.select_folder.begin (this, null, (obj, res) => {
            try {
                var f = dlg.select_folder.end (res);
                string? p = f.get_path ();
                if (p != null) open_target (p);
            } catch (Error e) {}
        });
    }


    private string[] collect_companion_paths (MediaItem m) {
        string[] list = {};
        if (m.jpeg_path != null && FileUtils.test (m.jpeg_path, FileTest.EXISTS)) {
            list += m.jpeg_path;
            if (FileUtils.test (m.jpeg_path + ".photolab.json", FileTest.EXISTS)) list += (m.jpeg_path + ".photolab.json");
        }
        if (m.raw_path != null && FileUtils.test (m.raw_path, FileTest.EXISTS)) {
            list += m.raw_path;
            string sxmp = Path.build_filename (m.folder_path, m.base_name + ".xmp");
            if (FileUtils.test (sxmp, FileTest.EXISTS)) list += sxmp;
            string dxmp = m.raw_path + ".xmp";
            if (dxmp != sxmp && FileUtils.test (dxmp, FileTest.EXISTS)) list += dxmp;
            if (FileUtils.test (m.raw_path + ".photolab.json", FileTest.EXISTS)) list += (m.raw_path + ".photolab.json");
        }
        return list;
    }

    private void copy_photo_dialog (MediaItem m) {
        string? src = m.jpeg_path ?? m.raw_path;
        if (src == null) return;
        var dlg = new FileDialog ();
        dlg.title = "Copy Photo to Folder";
        dlg.select_folder.begin (this, null, (obj, res) => {
            try {
                var f = dlg.select_folder.end (res);
                string? dst_dir = f.get_path ();
                if (dst_dir != null) {
                    string[] paths = collect_companion_paths (m);
                    foreach (string sp in paths) {
                        string dst = Path.build_filename (dst_dir, Path.get_basename (sp));
                        File.new_for_path (sp).copy (File.new_for_path (dst), FileCopyFlags.OVERWRITE);
                    }
                    toast_overlay.add_toast (new Adw.Toast (@"Copied $(paths.length) file(s) to $dst_dir"));
                }
            } catch (Error e) {}
        });
    }

    private void delete_photo_dialog (MediaItem m) {
        var dlg = new Adw.AlertDialog (
            "Move Photo to Trash?",
            @"Move $(m.get_display_filename ()) and any paired RAW/XMP files to the system Trash?"
        );
        dlg.add_response ("cancel", "Cancel");
        dlg.add_response ("trash", "Move to Trash");
        dlg.set_response_appearance ("trash", Adw.ResponseAppearance.DESTRUCTIVE);
        dlg.set_default_response ("cancel");
        dlg.set_close_response ("cancel");
        dlg.response.connect ((resp) => {
            if (resp != "trash") return;
            int keep_idx = detail_view.get_current_index ();
            string[] candidates = {};
            if (m.jpeg_path != null) {
                candidates += m.jpeg_path;
                candidates += (m.jpeg_path + ".photolab.json");
            }
            if (m.raw_path != null) {
                candidates += m.raw_path;
                candidates += Path.build_filename (m.folder_path, m.base_name + ".xmp");
                candidates += (m.raw_path + ".xmp");
                candidates += (m.raw_path + ".photolab.json");
            }
            bool all_ok = true;
            foreach (string fp in candidates) {
                if (!FileUtils.test (fp, FileTest.EXISTS)) continue;
                try {
                    File.new_for_path (fp).trash ();
                } catch (Error e) {
                    all_ok = false;
                }
            }
            if (!all_ok) {
                toast_overlay.add_toast (new Adw.Toast ("Could not move file(s) to system Trash."));
                return;
            }
            open_target (current_folder);
            if (items.length > 0) detail_view.show_items (items, keep_idx.clamp (0, items.length - 1));
            toast_overlay.add_toast (new Adw.Toast ("Moved photo to Trash."));
        });
        dlg.present (this);
    }

    private void open_with_external (MediaItem m) {
        string? p = m.jpeg_path ?? m.raw_path;
        if (p == null) return;
        var launcher = new FileLauncher (File.new_for_path (p));
        launcher.always_ask = true;
        launcher.launch.begin (this, null);
    }

    private void launch_app (string bin, string arg) {
        try {
            Process.spawn_async (null, { bin, arg }, null, SpawnFlags.SEARCH_PATH, null, null);
        } catch (Error e) {}
    }
}

public class PhotoViewApp : Adw.Application {
    private string cfg_file;

    public PhotoViewApp () {
        Object (application_id: "cz.jirka.photoview", flags: ApplicationFlags.HANDLES_OPEN);
    }

    protected override void startup () {
        base.startup ();
        string cfg_dir = Path.build_filename (Environment.get_user_config_dir (), "photoview");
        DirUtils.create_with_parents (cfg_dir, 0755);
        cfg_file = Path.build_filename (cfg_dir, "theme.txt");

        string saved = "system";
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
        var win = this.active_window as PhotoViewWindow;
        if (win == null) win = new PhotoViewWindow (this, null);
        win.present ();
    }

    protected override void open (File[] files, string hint) {
        string? p = (files.length > 0) ? files[0].get_path () : null;
        var win = this.active_window as PhotoViewWindow;
        if (win == null) {
            win = new PhotoViewWindow (this, p);
        } else if (p != null) {
            win.open_target (p);
        }
        win.present ();
    }

    public static int main (string[] args) {
        var app = new PhotoViewApp ();
        return app.run (args);
    }
}

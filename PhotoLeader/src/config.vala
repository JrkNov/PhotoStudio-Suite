using GLib;

public class AppConfig : Object {
    private static AppConfig? _instance = null;

    public string theme { get; set; default = "system"; }
    public string library_root { get; set; default = ""; }
    public string[] favorite_folders { get; set; default = {}; }
    public string last_folder { get; set; default = ""; }
    public string last_import_dest { get; set; default = ""; }
    public string last_import_src { get; set; default = ""; }
    public string last_work_dir { get; set; default = ""; }
    public int sort_mode { get; set; default = 0; }
    public int left_pane_width { get; set; default = 280; }
    public int inner_pane_pos { get; set; default = 1240; }
    public string artist_name { get; set; default = ""; }
    public string copyright_text { get; set; default = ""; }
    public string backup_folder { get; set; default = ""; }
    public string last_auto_backup_date { get; set; default = ""; }
    public bool write_raw_xmp { get; set; default = true; }
    public bool import_embedded_tags { get; set; default = false; }
    public int slideshow_seconds { get; set; default = 3; }
    public string[] rename_presets { get; set; }
    public int[] list_col_widths = { 230, 78, 160, 68, 82, 90, 76, 108, 82, 58, 150, 190, 210 };

    private string config_path;

    private AppConfig () {
        var config_dir = Path.build_filename (Environment.get_user_config_dir (), "photoleader");
        DirUtils.create_with_parents (config_dir, 0755);
        config_path = Path.build_filename (config_dir, "settings.json");

        library_root = Environment.get_user_special_dir (UserDirectory.PICTURES) ?? Environment.get_home_dir ();
        last_folder = library_root;
        last_import_dest = library_root;
        rename_presets = {
            "{YYYY}-{MM}-{DD}_{HH}{mm}{ss}_{SEQ3}",
            "{YYYY}{MM}{DD}_{TEXT}_{SEQ3}",
            "{YYYY}-{MM}-{DD}_{ORIG}",
            "{TEXT}_{YYYY}{MM}{DD}_{SEQ4}"
        };
        load ();
    }

    public static AppConfig get_default () {
        if (_instance == null) {
            _instance = new AppConfig ();
        }
        return _instance;
    }

    public void add_rename_preset (string pattern) {
        string clean = pattern.strip ();
        if (clean == "") return;
        string[] updated = { clean };
        for (int i = 0; i < rename_presets.length && updated.length < 10; i++) {
            if (rename_presets[i] != clean) updated += rename_presets[i];
        }
        rename_presets = updated;
        save ();
    }

    public void remove_rename_preset (string pattern) {
        if (rename_presets.length <= 1) return;
        string[] updated = {};
        foreach (string existing in rename_presets) {
            if (existing != pattern) updated += existing;
        }
        if (updated.length > 0) {
            rename_presets = updated;
            save ();
        }
    }

    public void add_favorite_folder (string folder_path) {
        string clean = folder_path.strip ();
        if (clean == "" || !FileUtils.test (clean, FileTest.IS_DIR)) return;
        string[] updated = { clean };
        for (int i = 0; i < favorite_folders.length && updated.length < 10; i++) {
            if (favorite_folders[i] != clean && FileUtils.test (favorite_folders[i], FileTest.IS_DIR)) updated += favorite_folders[i];
        }
        favorite_folders = updated;
        save ();
    }

    public void move_favorite_folder (int index, int delta) {
        int target = index + delta;
        if (index < 0 || index >= favorite_folders.length || target < 0 || target >= favorite_folders.length) return;
        string tmp = favorite_folders[index];
        favorite_folders[index] = favorite_folders[target];
        favorite_folders[target] = tmp;
        save ();
    }

    public void remove_favorite_folder (string folder_path) {
        string[] updated = {};
        foreach (string f in favorite_folders) if (f != folder_path) updated += f;
        favorite_folders = updated;
        save ();
    }

    public void load () {
        if (!FileUtils.test (config_path, FileTest.EXISTS)) return;
        try {
            var parser = new Json.Parser ();
            parser.load_from_file (config_path);
            var root = parser.get_root ();
            if (root != null && root.get_node_type () == Json.NodeType.OBJECT) {
                var obj = root.get_object ();
                if (obj.has_member ("theme")) theme = obj.get_string_member ("theme");
                if (obj.has_member ("library_root")) library_root = obj.get_string_member ("library_root");
                if (obj.has_member ("favorite_folders")) { var fa = obj.get_array_member ("favorite_folders"); string[] fl = {}; for (uint i = 0; i < fa.get_length () && fl.length < 10; i++) { string fp = fa.get_string_element (i); if (fp != "" && FileUtils.test (fp, FileTest.IS_DIR)) fl += fp; } favorite_folders = fl; }
                if (obj.has_member ("last_folder")) last_folder = obj.get_string_member ("last_folder");
                if (obj.has_member ("last_import_dest")) last_import_dest = obj.get_string_member ("last_import_dest");
                if (obj.has_member ("last_work_dir")) last_work_dir = obj.get_string_member ("last_work_dir");
                if (obj.has_member ("sort_mode")) sort_mode = (int) obj.get_int_member ("sort_mode");
                if (obj.has_member ("left_pane_width")) left_pane_width = (int) obj.get_int_member ("left_pane_width");
                if (obj.has_member ("inner_pane_pos")) inner_pane_pos = (int) obj.get_int_member ("inner_pane_pos");
                if (obj.has_member ("artist_name")) artist_name = obj.get_string_member ("artist_name");
                if (obj.has_member ("copyright_text")) copyright_text = obj.get_string_member ("copyright_text");
                if (obj.has_member ("backup_folder")) backup_folder = obj.get_string_member ("backup_folder");
                if (obj.has_member ("last_auto_backup_date")) last_auto_backup_date = obj.get_string_member ("last_auto_backup_date");
                if (obj.has_member ("write_raw_xmp")) write_raw_xmp = obj.get_boolean_member ("write_raw_xmp");
                if (obj.has_member ("import_embedded_tags")) import_embedded_tags = obj.get_boolean_member ("import_embedded_tags");
                if (obj.has_member ("slideshow_seconds")) slideshow_seconds = ((int) obj.get_int_member ("slideshow_seconds")).clamp (1, 10);
                if (obj.has_member ("list_col_widths")) {
                    var warr = obj.get_array_member ("list_col_widths");
                    for (uint i = 0; i < warr.get_length () && i < list_col_widths.length; i++) {
                        int wv = (int) warr.get_int_element (i);
                        if (wv >= 36 && wv <= 1200) list_col_widths[i] = wv;
                    }
                }
                if (obj.has_member ("rename_presets")) {
                    var arr = obj.get_array_member ("rename_presets");
                    string[] loaded = {};
                    for (uint i = 0; i < arr.get_length () && i < 10; i++) {
                        loaded += arr.get_string_element (i);
                    }
                    if (loaded.length > 0) rename_presets = loaded;
                }
            }
        } catch (Error e) {
            warning ("Config load error: %s", e.message);
        }
    }

    public void save () {
        try {
            var builder = new Json.Builder ();
            builder.begin_object ();
            builder.set_member_name ("theme");
            builder.add_string_value (theme);
            builder.set_member_name ("library_root");
            builder.add_string_value (library_root);
            builder.set_member_name ("favorite_folders");
            builder.begin_array ();
            foreach (string ff in favorite_folders) builder.add_string_value (ff);
            builder.end_array ();
            builder.set_member_name ("last_folder");
            builder.add_string_value (last_folder);
            builder.set_member_name ("last_import_dest");
            builder.add_string_value (last_import_dest);
            builder.set_member_name ("last_work_dir");
            builder.add_string_value (last_work_dir);
            builder.set_member_name ("sort_mode");
            builder.add_int_value (sort_mode);
            builder.set_member_name ("left_pane_width");
            builder.add_int_value (left_pane_width);
            builder.set_member_name ("inner_pane_pos");
            builder.add_int_value (inner_pane_pos);
            builder.set_member_name ("artist_name");
            builder.add_string_value (artist_name);
            builder.set_member_name ("copyright_text");
            builder.add_string_value (copyright_text);
            builder.set_member_name ("backup_folder");
            builder.add_string_value (backup_folder);
            builder.set_member_name ("last_auto_backup_date");
            builder.add_string_value (last_auto_backup_date);
            builder.set_member_name ("write_raw_xmp");
            builder.add_boolean_value (write_raw_xmp);
            builder.set_member_name ("import_embedded_tags");
            builder.add_boolean_value (import_embedded_tags);
            builder.set_member_name ("slideshow_seconds");
            builder.add_int_value (slideshow_seconds);

            builder.set_member_name ("list_col_widths");
            builder.begin_array ();
            foreach (int wv in list_col_widths) builder.add_int_value (wv);
            builder.end_array ();

            builder.set_member_name ("rename_presets");
            builder.begin_array ();
            foreach (string p in rename_presets) builder.add_string_value (p);
            builder.end_array ();
            builder.end_object ();

            var generator = new Json.Generator ();
            generator.pretty = true;
            generator.set_root (builder.get_root ());
            generator.to_file (config_path);
        } catch (Error e) {
            warning ("Config save error: %s", e.message);
        }
    }
}

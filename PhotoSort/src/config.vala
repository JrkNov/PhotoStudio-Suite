using GLib;

public class AppConfig : Object {
    private static AppConfig? _instance = null;

    public string theme { get; set; default = "system"; }
    public string current_dir { get; set; default = ""; }
    public int paned_position { get; set; default = 900; }

    private string config_path;

    private AppConfig () {
        var config_dir = Path.build_filename (Environment.get_user_config_dir (), "photosort");
        DirUtils.create_with_parents (config_dir, 0755);
        config_path = Path.build_filename (config_dir, "settings.json");

        current_dir = Environment.get_user_special_dir (UserDirectory.PICTURES) ?? Environment.get_home_dir ();
        load ();
    }

    public static AppConfig get_default () {
        if (_instance == null) {
            _instance = new AppConfig ();
        }
        return _instance;
    }

    public void load () {
        if (!FileUtils.test (config_path, FileTest.EXISTS)) {
            return;
        }
        try {
            var parser = new Json.Parser ();
            parser.load_from_file (config_path);
            var root = parser.get_root ();
            if (root != null && root.get_node_type () == Json.NodeType.OBJECT) {
                var obj = root.get_object ();
                if (obj.has_member ("theme")) theme = obj.get_string_member ("theme");
                if (obj.has_member ("current_dir")) current_dir = obj.get_string_member ("current_dir");
                if (obj.has_member ("paned_position")) paned_position = (int) obj.get_int_member ("paned_position");
            }
        } catch (Error e) {
            warning ("Failed to load config: %s", e.message);
        }
    }

    public void save () {
        try {
            var builder = new Json.Builder ();
            builder.begin_object ();
            builder.set_member_name ("theme");
            builder.add_string_value (theme);
            builder.set_member_name ("current_dir");
            builder.add_string_value (current_dir);
            builder.set_member_name ("paned_position");
            builder.add_int_value (paned_position);
            builder.end_object ();

            var generator = new Json.Generator ();
            generator.pretty = true;
            generator.set_root (builder.get_root ());
            generator.to_file (config_path);
        } catch (Error e) {
            warning ("Failed to save config: %s", e.message);
        }
    }
}

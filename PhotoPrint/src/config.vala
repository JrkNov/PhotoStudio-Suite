using GLib;

public class AppConfig : Object {
    private static AppConfig? _instance = null;

    public string theme { get; set; default = "system"; }
    public string current_dir { get; set; default = ""; }
    public string printer_brand { get; set; default = "Epson"; }
    public string date_format { get; set; default = "EU"; }
    public int paper_idx { get; set; default = 0; }
    public int layout_idx { get; set; default = 0; }
    public int orient_idx { get; set; default = 0; }

    private string config_path;

    private AppConfig () {
        var config_dir = Path.build_filename (Environment.get_user_config_dir (), "photoprint");
        DirUtils.create_with_parents (config_dir, 0755);
        config_path = Path.build_filename (config_dir, "settings.json");

        // Výchozí složka Obrázky (Pictures), pokud existuje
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
                if (obj.has_member ("printer_brand")) printer_brand = obj.get_string_member ("printer_brand");
                if (obj.has_member ("date_format")) date_format = obj.get_string_member ("date_format");
                if (obj.has_member ("paper_idx")) paper_idx = (int) obj.get_int_member ("paper_idx");
                if (obj.has_member ("layout_idx")) layout_idx = (int) obj.get_int_member ("layout_idx");
                if (obj.has_member ("orient_idx")) orient_idx = (int) obj.get_int_member ("orient_idx");
            }
        } catch (Error e) {
            warning ("Nepodařilo se načíst konfiguraci: %s", e.message);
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
            builder.set_member_name ("printer_brand");
            builder.add_string_value (printer_brand);
            builder.set_member_name ("date_format");
            builder.add_string_value (date_format);
            builder.set_member_name ("paper_idx");
            builder.add_int_value (paper_idx);
            builder.set_member_name ("layout_idx");
            builder.add_int_value (layout_idx);
            builder.set_member_name ("orient_idx");
            builder.add_int_value (orient_idx);
            builder.end_object ();

            var generator = new Json.Generator ();
            generator.pretty = true;
            generator.set_root (builder.get_root ());
            generator.to_file (config_path);
        } catch (Error e) {
            warning ("Nepodařilo se uložit konfiguraci: %s", e.message);
        }
    }
}

using Gtk;
using Adw;

public class UserPresetEntry : Object {
    public string name;
    public string file_path;
    public uint16 module_mask;
    public PhotoLabEngine.Params params;
    public PhotoLabEngine.ExtraLayer[] extra_layers = {};
}

public class UserPresetManager : Object {
    public static string get_presets_dir () {
        string dir = Path.build_filename (Environment.get_user_config_dir (), "photolab", "presets");
        DirUtils.create_with_parents (dir, 0755);
        return dir;
    }

    public static string sanitize_filename (string name) {
        var sb = new StringBuilder ();
        for (int i = 0; i < name.length; i++) {
            char c = name[i];
            if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-' || c == '_') {
                sb.append_c (c);
            } else if (c == ' ') {
                sb.append_c ('_');
            }
        }
        if (sb.len == 0) sb.append ("preset");
        return sb.str;
    }

    public static UserPresetEntry[] load_all () {
        UserPresetEntry[] list = {};
        string dir = get_presets_dir ();
        try {
            var d = Dir.open (dir, 0);
            string? fn;
            while ((fn = d.read_name ()) != null) {
                if (!fn.has_suffix (".json")) continue;
                string full = Path.build_filename (dir, fn);
                var entry = load_one (full);
                if (entry != null) list += entry;
            }
        } catch (Error e) {}

        for (int a = 0; a < list.length - 1; a++) {
            for (int b = a + 1; b < list.length; b++) {
                if (strcmp (list[a].name, list[b].name) > 0) {
                    var tmp = list[a]; list[a] = list[b]; list[b] = tmp;
                }
            }
        }
        return list;
    }

    public static UserPresetEntry? load_one (string json_path) {
        try {
            var parser = new Json.Parser ();
            parser.load_from_file (json_path);
            var root = parser.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return null;
            var obj = root.get_object ();

            var entry = new UserPresetEntry ();
            entry.file_path = json_path;
            entry.name = obj.has_member ("preset_name") ? obj.get_string_member ("preset_name") : Path.get_basename (json_path);
            entry.module_mask = obj.has_member ("module_mask") ? (uint16) obj.get_int_member ("module_mask") : 0x07FF;

            /* docasny sidecar objekt pro znovupouziti JSON parseru z LabItem */
            var tmp_item = new LabItem.from_preset_json (json_path);
            entry.params = tmp_item.params;
            entry.extra_layers = tmp_item.extra_layers;
            return entry;
        } catch (Error e) {
            return null;
        }
    }

    public static bool save_preset (string name, LabItem src, uint16 mod_mask) {
        string clean = sanitize_filename (name);
        string path = Path.build_filename (get_presets_dir (), clean + ".json");
        return src.save_preset_json (path, name, mod_mask);
    }

    public static void apply_preset (UserPresetEntry entry, LabItem dst) {
        var tmp = new LabItem.from_preset_json (entry.file_path);
        if ((entry.module_mask & 0x8000) != 0) {
            dst.reset_to_defaults ();
        }
        bool[] mods = new bool[11];
        for (int i = 0; i < 11; i++) {
            mods[i] = ((entry.module_mask & (1 << i)) != 0);
        }
        StyleClipboard.apply_to_item (tmp, dst, mods, true);
    }
}

public class SavePresetDialog : Adw.Window {
    public signal void saved (string preset_name);
    private Entry name_entry;
    private CheckButton[] mod_checks;
    private CheckButton chk_reset_others;

    public SavePresetDialog (Gtk.Window parent, LabItem src) {
        Object (
            transient_for: parent,
            modal: true,
            title: "Save Custom Preset",
            default_width: 740,
            default_height: 690
        );

        var tv = new Adw.ToolbarView ();
        tv.add_top_bar (new Adw.HeaderBar ());

        var content = new Box (Orientation.VERTICAL, 10);
        content.margin_top = 12;
        content.margin_bottom = 14;
        content.margin_start = 18;
        content.margin_end = 18;

        var grp_n = new Adw.PreferencesGroup ();
        grp_n.title = "Preset Name";
        var row_n = new Adw.ActionRow ();
        row_n.title = "Name";
        name_entry = new Entry ();
        name_entry.placeholder_text = "e.g. Warm Portrait, Moody Film…";
        name_entry.hexpand = true;
        name_entry.valign = Align.CENTER;
        row_n.add_suffix (name_entry);
        grp_n.add (row_n);
        content.append (grp_n);

        int[] mod_order = { 0, 10, 5, 6, 3, 1, 2, 4, 7, 8, 9 };
        string[] names = { "0. AI Sensor Denoise (Sensor Profile)", "1. Lens Correction (Lensfun)", "2. Crop", "3. Rotate &amp; Perspective", "4. White Balance (Temp &amp; Tint)", "5. Exposure &amp; Highlights", "6. AgX Filmic Tone Mapping", "7. Color Balance RGB", "8. Local Contrast", "9. Denoise (Luma &amp; Chroma)", "10. Sharpen" };

        var cols = new Box (Orientation.HORIZONTAL, 16);
        cols.homogeneous = true;
        var grp_l = new Adw.PreferencesGroup ();
        grp_l.title = "Modules Included (0–5)";
        var grp_r = new Adw.PreferencesGroup ();
        grp_r.title = "Modules Included (6–10)";
        mod_checks = new CheckButton[11];
        bool[] def_on = { true, true, true, true, true, false, false, true, true, true, false };
        for (int pos = 0; pos < 11; pos++) {
            int orig_idx = mod_order[pos];
            var row = new Adw.ActionRow ();
            row.title = names[pos];
            var chk = new CheckButton ();
            chk.active = def_on[orig_idx];
            chk.valign = Align.CENTER;
            row.add_suffix (chk);
            row.activatable_widget = chk;
            if (pos < 6) grp_l.add (row); else grp_r.add (row);
            mod_checks[orig_idx] = chk;
        }
        cols.append (grp_l);
        cols.append (grp_r);
        chk_reset_others = new CheckButton.with_label ("Reset unchecked modules to default when applying");
        chk_reset_others.active = true;
        chk_reset_others.tooltip_text = "Recommended for full look presets so previous edits (crop, masks, etc.) do not carry over.";
        content.append (cols);
        content.append (chk_reset_others);

        var btn_box = new Box (Orientation.HORIZONTAL, 8);
        btn_box.halign = Align.END;
        btn_box.margin_top = 6;
        var btn_cancel = new Button.with_label ("Cancel");
        btn_cancel.clicked.connect (() => { this.close (); });
        var btn_save = new Button.with_label ("Save Preset");
        btn_save.add_css_class ("suggested-action");
        btn_save.clicked.connect (() => {
            string pname = name_entry.text.strip ();
            if (pname.length == 0) return;
            uint16 mask = 0;
            for (int i = 0; i < 11; i++) {
                if (mod_checks[i].active) mask |= (uint16)(1 << i);
            }
            if (chk_reset_others.active) mask |= (uint16)0x8000;
            if (UserPresetManager.save_preset (pname, src, mask)) {
                this.saved (pname);
            }
            this.close ();
        });
        btn_box.append (btn_cancel);
        btn_box.append (btn_save);
        content.append (btn_box);

        var scroll = new ScrolledWindow ();
        scroll.set_policy (PolicyType.NEVER, PolicyType.AUTOMATIC);
        scroll.set_child (content);
        tv.set_content (scroll);
        this.set_content (tv);
    }
}

public class ManagePresetsDialog : Adw.Window {
    public signal void presets_changed (string? select_name);
    private LabItem? current_item;
    private Box list_box;

    public ManagePresetsDialog (Gtk.Window? parent, LabItem? cur_item) {
        Object (
            transient_for: parent,
            modal: true,
            title: "Manage User Presets",
            default_width: 540,
            default_height: 480
        );
        this.current_item = cur_item;

        var tv = new Adw.ToolbarView ();
        tv.add_top_bar (new Adw.HeaderBar ());

        var content = new Box (Orientation.VERTICAL, 12);
        content.margin_top = 14;
        content.margin_bottom = 14;
        content.margin_start = 18;
        content.margin_end = 18;

        list_box = new Box (Orientation.VERTICAL, 8);
        list_box.vexpand = true;
        rebuild_list ();

        var scroll = new ScrolledWindow ();
        scroll.set_policy (PolicyType.NEVER, PolicyType.AUTOMATIC);
        scroll.vexpand = true;
        scroll.set_child (list_box);
        content.append (scroll);

        var btn_close = new Button.with_label ("Close");
        btn_close.halign = Align.END;
        btn_close.clicked.connect (() => this.close ());
        content.append (btn_close);

        tv.set_content (content);
        this.set_content (tv);
    }

    private void rebuild_list () {
        Widget? ch = list_box.get_first_child ();
        while (ch != null) {
            var nx = ch.get_next_sibling ();
            list_box.remove (ch);
            ch = nx;
        }

        var entries = UserPresetManager.load_all ();
        if (entries.length == 0) {
            var empty_lbl = new Label ("No custom user presets saved yet.\nClick '+' in Darkroom to save your first preset.");
            empty_lbl.justify = Justification.CENTER;
            empty_lbl.add_css_class ("dim-label");
            empty_lbl.margin_top = 40;
            list_box.append (empty_lbl);
            return;
        }

        var grp = new Adw.PreferencesGroup ();
        grp.title = @"Saved User Presets ($(entries.length))";
        grp.description = "Update overwrites preset values with the currently open photo.";

        foreach (var e in entries) {
            var entry = e;
            int active_mods = 0;
            for (int i = 0; i < 11; i++) {
                if ((entry.module_mask & (1 << i)) != 0) active_mods++;
            }
            bool resets = ((entry.module_mask & 0x8000) != 0);

            var row = new Adw.ActionRow ();
            row.title = Markup.escape_text (entry.name);
            row.subtitle = resets
                ? @"$active_mods module(s) active · Resets unchecked modules"
                : @"$active_mods module(s) active · Partial overlay";

            var actions = new Box (Orientation.HORIZONTAL, 4);
            actions.valign = Align.CENTER;

            var btn_upd = new Button.from_icon_name ("document-save-symbolic");
            btn_upd.add_css_class ("flat");
            btn_upd.tooltip_text = "Update preset values from current photo";
            btn_upd.sensitive = (current_item != null);
            btn_upd.clicked.connect (() => {
                if (current_item != null) {
                    uint16 next_mask = entry.module_mask;
                    if (current_item.params.ai_denoise_mode > 0) next_mask |= (uint16) (1 << 0);
                    if (current_item.params.exp_enabled) next_mask |= (uint16) (1 << 1);
                    if (current_item.params.agx_enabled) next_mask |= (uint16) (1 << 2);
                    if (current_item.params.wb_enabled) next_mask |= (uint16) (1 << 3);
                    if (current_item.params.cb_enabled) next_mask |= (uint16) (1 << 4);
                    if (current_item.params.crop_enabled) next_mask |= (uint16) (1 << 5);
                    if (current_item.params.geom_enabled) next_mask |= (uint16) (1 << 6);
                    if (current_item.params.lc_enabled) next_mask |= (uint16) (1 << 7);
                    if (current_item.params.denoise_enabled) next_mask |= (uint16) (1 << 8);
                    if (current_item.params.sharp_enabled) next_mask |= (uint16) (1 << 9);
                    if (current_item.params.lens_enabled) next_mask |= (uint16) (1 << 10);
                    if (current_item.save_preset_json (entry.file_path, entry.name, next_mask)) {
                        presets_changed (entry.name);
                        rebuild_list ();
                    }
                }
            });

            var btn_ren = new Button.from_icon_name ("document-edit-symbolic");
            btn_ren.add_css_class ("flat");
            btn_ren.tooltip_text = "Rename preset";
            btn_ren.clicked.connect (() => {
                var rdlg = new Adw.Window ();
                rdlg.transient_for = this;
                rdlg.modal = true;
                rdlg.title = "Rename Preset";
                rdlg.default_width = 360;
                var rtv = new Adw.ToolbarView ();
                rtv.add_top_bar (new Adw.HeaderBar ());
                var rbox = new Box (Orientation.VERTICAL, 10);
                rbox.margin_top = 14; rbox.margin_bottom = 14; rbox.margin_start = 16; rbox.margin_end = 16;
                var rent = new Entry ();
                rent.text = entry.name;
                var rsave = new Button.with_label ("Rename");
                rsave.add_css_class ("suggested-action");
                rsave.halign = Align.END;
                rsave.clicked.connect (() => {
                    string nn = rent.text.strip ();
                    if (nn.length > 0 && nn != entry.name) {
                        var tmp = new LabItem.from_preset_json (entry.file_path);
                        if (UserPresetManager.save_preset (nn, tmp, entry.module_mask)) {
                            string new_p = Path.build_filename (UserPresetManager.get_presets_dir (), UserPresetManager.sanitize_filename (nn) + ".json");
                            if (new_p != entry.file_path) FileUtils.unlink (entry.file_path);
                            presets_changed (nn);
                            rebuild_list ();
                        }
                    }
                    rdlg.close ();
                });
                rbox.append (rent);
                rbox.append (rsave);
                rtv.set_content (rbox);
                rdlg.set_content (rtv);
                rdlg.present ();
            });

            var btn_del = new Button.from_icon_name ("user-trash-symbolic");
            btn_del.add_css_class ("flat");
            btn_del.add_css_class ("destructive-action");
            btn_del.tooltip_text = "Delete preset";
            btn_del.clicked.connect (() => {
                FileUtils.unlink (entry.file_path);
                presets_changed (null);
                rebuild_list ();
            });

            actions.append (btn_upd);
            actions.append (btn_ren);
            actions.append (btn_del);
            row.add_suffix (actions);
            grp.add (row);
        }

        list_box.append (grp);
    }
}

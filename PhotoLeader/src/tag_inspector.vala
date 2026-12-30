using Gtk;
using Adw;

public class TagAndMetaPanel : Box {
    public int pending_write_jobs { get; private set; default = 0; }
    public Box assigned_header_box { get; private set; }
    private FlowBox pills_box;
    private Entry entry_new_tag;
    private Entry entry_artist;
    private Entry entry_copyright;
    private string[] all_tag_paths = {};
    private Popover tag_ac_popover;
    private ListBox tag_ac_list;
    private ListBox tag_tree_list;
    private Entry entry_gps;
    private bool has_clipboard_gps = false;
    private double clip_lat = 0.0;
    private double clip_lon = 0.0;
    private SpinButton spin_shift_mins;

    private MediaItem[] current_selection = {};
    private bool suppress_checks = false;

    public signal void metadata_modified ();
    public signal void tags_structure_changed ();
    public signal void batch_progress (int done, int total, string label);
    public signal void author_save_requested (string artist, string copyright);

    private static string strip_accents_lower (string input) {
        string norm = input.normalize (-1, NormalizeMode.NFD);
        var sb = new StringBuilder ();
        unichar c;
        int idx = 0;
        while (norm.get_next_char (ref idx, out c)) {
            if (c.type () != UnicodeType.NON_SPACING_MARK) {
                sb.append_unichar (c.tolower ());
            }
        }
        return sb.str.casefold ();
    }

    public TagAndMetaPanel () {
        Object (orientation: Orientation.VERTICAL, spacing: 8);

        // --- HORNÍ SEKCE: PŘIŘAZENÉ ŠTÍTKY (vkládá se nad mapu) ---
        assigned_header_box = new Box (Orientation.VERTICAL, 6);
        var lbl_assigned = new Label ("<b>Assigned Tags</b>");
        lbl_assigned.use_markup = true;
        lbl_assigned.halign = Align.START;

        pills_box = new FlowBox ();
        pills_box.selection_mode = SelectionMode.NONE;
        pills_box.row_spacing = 4;
        pills_box.column_spacing = 4;
        pills_box.max_children_per_line = 12;
        pills_box.halign = Align.START;

        assigned_header_box.append (lbl_assigned);
        assigned_header_box.append (pills_box);

        // --- DOLNÍ SEKCE: PŘIDÁNÍ TAGU + METADATA + STROM TAGŮ (pod mapou) ---
        var lbl_add = new Label ("<b>Add Tag</b>");
        lbl_add.use_markup = true;
        lbl_add.halign = Align.START;

        entry_new_tag = new Entry ();
        entry_new_tag.placeholder_text = "Add tag (e.g. Birds/Titmouse)...";
        entry_new_tag.tooltip_text = "Type any part of a tag name to autocomplete its full hierarchy, or use / for new nested tags";
        entry_new_tag.activate.connect (() => on_add_tag_entered ());

        tag_ac_popover = new Popover ();
        tag_ac_popover.set_parent (entry_new_tag);
        tag_ac_popover.autohide = false;
        tag_ac_popover.has_arrow = false;
        tag_ac_popover.position = PositionType.BOTTOM;

        var ac_scroll = new ScrolledWindow ();
        ac_scroll.set_policy (PolicyType.NEVER, PolicyType.AUTOMATIC);
        ac_scroll.propagate_natural_height = true;
        ac_scroll.max_content_height = 220;
        ac_scroll.min_content_width = 250;

        tag_ac_list = new ListBox ();
        tag_ac_list.selection_mode = SelectionMode.SINGLE;
        tag_ac_list.activate_on_single_click = true;
        tag_ac_list.add_css_class ("navigation-sidebar");
        tag_ac_list.row_activated.connect ((row) => {
            string? full_p = row.get_data<string?> ("tag_path");
            if (full_p != null && full_p != "") {
                tag_ac_popover.popdown ();
                entry_new_tag.text = full_p;
                on_add_tag_entered ();
            }
        });
        ac_scroll.set_child (tag_ac_list);
        tag_ac_popover.set_child (ac_scroll);

        entry_new_tag.changed.connect (() => {
            string q = entry_new_tag.text.strip ();
            Widget? ch = tag_ac_list.get_first_child ();
            while (ch != null) {
                var nxt = ch.get_next_sibling ();
                tag_ac_list.remove (ch);
                ch = nxt;
            }
            if (q == "") {
                tag_ac_popover.popdown ();
                return;
            }
            string n_key = strip_accents_lower (q);
            int matches = 0;
            foreach (string path_str in all_tag_paths) {
                if (strip_accents_lower (path_str).contains (n_key)) {
                    var r = new ListBoxRow ();
                    r.set_data<string?> ("tag_path", path_str);
                    var lbl = new Label (path_str);
                    lbl.halign = Align.START;
                    lbl.margin_top = 5;
                    lbl.margin_bottom = 5;
                    lbl.margin_start = 8;
                    lbl.margin_end = 8;
                    r.set_child (lbl);
                    tag_ac_list.append (r);
                    matches++;
                    if (matches >= 25) break;
                }
            }
            if (matches > 0) {
                if (!tag_ac_popover.visible) tag_ac_popover.popup ();
            } else {
                tag_ac_popover.popdown ();
            }
        });

        var entry_keys = new EventControllerKey ();
        entry_keys.key_pressed.connect ((keyval, keycode, state) => {
            if (keyval == Gdk.Key.Escape && tag_ac_popover.visible) {
                tag_ac_popover.popdown ();
                return true;
            }
            if (keyval == Gdk.Key.Down && tag_ac_popover.visible) {
                var first_r = tag_ac_list.get_row_at_index (0);
                if (first_r != null) {
                    tag_ac_list.select_row (first_r);
                    first_r.grab_focus ();
                    return true;
                }
            }
            return false;
        });
        entry_new_tag.add_controller (entry_keys);

        var focus_ctrl = new EventControllerFocus ();
        focus_ctrl.leave.connect (() => {
            Timeout.add (150, () => {
                if (!entry_new_tag.has_focus && !tag_ac_list.has_focus) {
                    tag_ac_popover.popdown ();
                }
                return false;
            });
        });
        entry_new_tag.add_controller (focus_ctrl);

        var tree_scroll = new ScrolledWindow ();
        tree_scroll.set_policy (PolicyType.NEVER, PolicyType.AUTOMATIC);
        tree_scroll.height_request = 380;

        tag_tree_list = new ListBox ();
        tag_tree_list.selection_mode = SelectionMode.SINGLE;
        tag_tree_list.add_css_class ("navigation-sidebar");
        tree_scroll.set_child (tag_tree_list);

        var tag_actions = new Box (Orientation.HORIZONTAL, 6);
        var btn_ren_tag = new Button.with_label ("Rename Tag");
        btn_ren_tag.add_css_class ("flat");
        btn_ren_tag.clicked.connect (() => prompt_rename_selected_tag ());

        var btn_move_tag = new Button.with_label ("Move Tag...");
        btn_move_tag.add_css_class ("flat");
        btn_move_tag.tooltip_text = "Move selected tag under another parent tag (or to top level)";
        btn_move_tag.clicked.connect (() => prompt_move_selected_tag ());

        var btn_del_tag = new Button.with_label ("Delete Tag");
        btn_del_tag.add_css_class ("flat");
        btn_del_tag.clicked.connect (() => delete_selected_tag ());

        tag_actions.append (btn_ren_tag);
        tag_actions.append (btn_move_tag);
        tag_actions.append (btn_del_tag);

        this.append (lbl_add);
        this.append (entry_new_tag);
        this.append (new Separator (Orientation.HORIZONTAL));

        // --- 2. SEKCE: EDITACE METADAT (ČAS + GPS) ---
        var lbl_m = new Label ("<b>Metadata Edit (EXIF &amp; XMP)</b>");
        lbl_m.use_markup = true;
        lbl_m.halign = Align.START;

        var time_row = new Box (Orientation.HORIZONTAL, 4);
        var btn_m60 = new Button.with_label ("-1h");
        btn_m60.tooltip_text = "Shift capture time back by 1 hour (DST)";
        btn_m60.clicked.connect (() => apply_time_shift (-60));

        var btn_p60 = new Button.with_label ("+1h");
        btn_p60.tooltip_text = "Shift capture time forward by 1 hour (DST)";
        btn_p60.clicked.connect (() => apply_time_shift (60));

        spin_shift_mins = new SpinButton.with_range (-14400, 14400, 1);
        spin_shift_mins.value = 0;
        spin_shift_mins.width_chars = 5;
        spin_shift_mins.tooltip_text = "Custom time shift in minutes";

        var btn_apply_time = new Button.with_label ("Shift");
        btn_apply_time.clicked.connect (() => apply_time_shift ((int) spin_shift_mins.value));

        time_row.append (btn_m60);
        time_row.append (btn_p60);
        time_row.append (spin_shift_mins);
        time_row.append (btn_apply_time);

        var gps_row = new Box (Orientation.HORIZONTAL, 4);
        entry_gps = new Entry ();
        entry_gps.placeholder_text = "Lat, Lon (e.g. 49.18, 16.68)";
        entry_gps.hexpand = true;

        var btn_set_gps = new Button.with_label ("Set GPS");
        btn_set_gps.clicked.connect (() => apply_gps_from_entry ());

        var btn_copy_gps = new Button.from_icon_name ("edit-copy-symbolic");
        btn_copy_gps.tooltip_text = "Copy GPS coordinates to clipboard (Ctrl+Shift+C) or sync across selection";
        btn_copy_gps.clicked.connect (() => copy_gps_to_clipboard_or_sync ());

        var btn_paste_gps = new Button.from_icon_name ("edit-paste-symbolic");
        btn_paste_gps.tooltip_text = "Paste copied GPS coordinates to selected photo(s) (Ctrl+Shift+V)";
        btn_paste_gps.clicked.connect (() => paste_gps_from_clipboard ());

        gps_row.append (entry_gps);
        gps_row.append (btn_set_gps);
        gps_row.append (btn_copy_gps);
        gps_row.append (btn_paste_gps);

        this.append (lbl_m);
        this.append (time_row);
        this.append (gps_row);
        this.append (new Separator (Orientation.HORIZONTAL));

        var lbl_au = new Label ("<b>Author &amp; Copyright</b>") { use_markup = true, xalign = 0.0f };
        entry_artist = new Entry () { placeholder_text = "Artist / Photographer..." };
        entry_copyright = new Entry () { placeholder_text = "Copyright notice..." };
        var au_row = new Box (Orientation.HORIZONTAL, 6);
        var btn_fm = new Button.with_label ("Fill Mine") { tooltip_text = "Fill from Author & Copyright Settings" };
        btn_fm.clicked.connect (() => {
            var c = AppConfig.get_default ();
            if (c.artist_name.strip () != "") entry_artist.text = c.artist_name.strip ();
            if (c.copyright_text.strip () != "") entry_copyright.text = c.copyright_text.strip ();
        });
        var btn_sa = new Button.with_label ("Save Author") { hexpand = true };
        btn_sa.add_css_class ("suggested-action");
        btn_sa.clicked.connect (() => author_save_requested (entry_artist.text.strip (), entry_copyright.text.strip ()));
        au_row.append (btn_fm);
        au_row.append (btn_sa);
        this.append (lbl_au);
        this.append (entry_artist);
        this.append (entry_copyright);
        this.append (au_row);
        this.append (new Separator (Orientation.HORIZONTAL));

        var lbl_tree = new Label ("<b>Hierarchical Tags Tree</b>");
        lbl_tree.use_markup = true;
        lbl_tree.halign = Align.START;
        this.append (lbl_tree);
        this.append (tree_scroll);
        this.append (tag_actions);

        rebuild_tag_tree ();
    }

    public void set_selection (MediaItem[] items) {
        this.current_selection = items;
        if (items.length == 0) {
            entry_artist.text = ""; entry_copyright.text = "";
        } else if (items.length == 1) {
            string av = "", cv = "";
            string?[] cands = { items[0].jpeg_path, Path.build_filename (items[0].folder_path, items[0].base_name + ".xmp"), items[0].raw_path };
            foreach (string? cp in cands) {
                if (cp == null || cp == "" || !FileUtils.test (cp, FileTest.EXISTS)) continue;
                try {
                    var gm = new GExiv2.Metadata (); gm.open_path (cp);
                    if (av == "") av = PhotoStudioMeta.clean_lang_prefix (gm.try_get_tag_string ("Exif.Image.Artist") ?? gm.try_get_tag_string ("Xmp.dc.creator"));
                    if (cv == "") cv = PhotoStudioMeta.clean_lang_prefix (gm.try_get_tag_string ("Exif.Image.Copyright") ?? gm.try_get_tag_string ("Xmp.dc.rights"));
                } catch (Error e) {}
            }
            entry_artist.text = av; entry_copyright.text = cv;
        }
        MediaItem? gps_donor = null;
        foreach (var it in items) {
            if (it.has_gps) { gps_donor = it; break; }
        }
        if (gps_donor != null) {
            entry_gps.text = "%.5f, %.5f".printf (gps_donor.latitude, gps_donor.longitude).replace (",", ".").replace (". ", ", ");
        } else {
            entry_gps.text = "";
        }
        rebuild_pills ();
        rebuild_tag_tree ();
    }
    private void on_add_tag_entered () {
        string raw = entry_new_tag.text.strip ();
        if (raw == "") return;

        var db = PhotoDatabase.get_default ();
        int64 tag_id = db.ensure_tag_path (raw);
        entry_new_tag.text = "";

        if (tag_id > 0 && current_selection.length > 0) {
            assign_tag_to_current (tag_id);
        } else {
            rebuild_tag_tree ();
            tags_structure_changed ();
        }
    }

    private void assign_tag_to_current (int64 tag_id) {
        if (current_selection.length == 0) return;
        var db = PhotoDatabase.get_default ();

        int64[] ids = {};
        foreach (var m in current_selection) {
            if (m.id > 0) ids += m.id;
        }

        // Automaticky priradime i vsechny nadrazene rodice v hierarchii
        var all_nodes = db.get_tag_tree_flat ();
        int64 cur = tag_id;
        while (cur > 0) {
            db.assign_tag_to_photos (cur, ids);
            int64 next_parent = 0;
            foreach (var n in all_nodes) {
                if (n.id == cur) {
                    next_parent = n.parent_id;
                    break;
                }
            }
            cur = next_parent;
        }

        sync_selection_to_files ();
    }

    private void remove_tag_from_current (int64 tag_id) {
        if (current_selection.length == 0) return;
        var db = PhotoDatabase.get_default ();

        int64[] ids = {};
        foreach (var m in current_selection) {
            if (m.id > 0) ids += m.id;
        }

        // Odebereme zvoleny stitek a pripadne i vsechny jeho podrizene potomky
        var all_nodes = db.get_tag_tree_flat ();
        string target_prefix = "";
        foreach (var n in all_nodes) {
            if (n.id == tag_id) {
                target_prefix = n.full_path + "/";
                break;
            }
        }
        db.remove_tag_from_photos (tag_id, ids);
        if (target_prefix != "") {
            foreach (var n in all_nodes) {
                if (n.full_path.has_prefix (target_prefix)) {
                    db.remove_tag_from_photos (n.id, ids);
                }
            }
        }

        sync_selection_to_files ();
    }

    private void sync_selection_to_files () {
        var db = PhotoDatabase.get_default ();
        var snapshot = new GenericArray<MediaItem> ();
        foreach (var m in current_selection) {
            int64[] tids = db.get_photo_tag_ids (m.id);
            m.tag_count = tids.length;
            if (m.badge_area != null) m.badge_area.queue_draw ();
            snapshot.add (m);
        }
        rebuild_pills ();
        rebuild_tag_tree ();
        tags_structure_changed ();

        int total = snapshot.length;
        if (total == 0) {
            metadata_modified ();
            return;
        }
        if (total <= 3) {
            for (int i = 0; i < total; i++) {
                string[] flat_t; string[] hier_t;
                db.get_xmp_tag_arrays (snapshot[i].id, out flat_t, out hier_t);
                MetadataWriter.write_item_metadata (snapshot[i], flat_t, hier_t);
            }
            metadata_modified ();
            return;
        }

        pending_write_jobs++;
        int idx = 0;
        batch_progress (0, total, "Writing EXIF/XMP metadata");
        Idle.add (() => {
            int step = 0;
            while (idx < total && step < 4) {
                var item = snapshot[idx++];
                string[] flat_t; string[] hier_t;
                db.get_xmp_tag_arrays (item.id, out flat_t, out hier_t);
                MetadataWriter.write_item_metadata (item, flat_t, hier_t);
                step++;
            }
            if (idx < total) {
                batch_progress (idx, total, "Writing EXIF/XMP metadata");
                return true;
            }
            batch_progress (total, total, "Writing EXIF/XMP metadata");
            if (pending_write_jobs > 0) pending_write_jobs--;
            metadata_modified ();
            return false;
        });
    }

    private void rebuild_pills () {
        Widget? child = pills_box.get_first_child ();
        while (child != null) {
            var next = child.get_next_sibling ();
            pills_box.remove (child);
            child = next;
        }
        if (current_selection.length == 0) return;

        var db = PhotoDatabase.get_default ();
        var all_nodes = db.get_tag_tree_flat ();
        var counts = new HashTable<int64?, int> (int64_hash, int64_equal);

        foreach (var m in current_selection) {
            int64[] tids = db.get_photo_tag_ids (m.id);
            foreach (int64 tid in tids) {
                int c = counts.lookup (tid);
                counts.insert (tid, c + 1);
            }
        }

        foreach (var node in all_nodes) {
            int c = counts.lookup (node.id);
            if (c <= 0) continue;

            // Skryjeme nadrazene predky, pokud uz fotka ma prirazeny jejich vnoreny potomek
            bool has_assigned_child = false;
            string prefix = node.full_path + "/";
            foreach (var other in all_nodes) {
                if (other.id != node.id && counts.lookup (other.id) > 0 && other.full_path.has_prefix (prefix)) {
                    has_assigned_child = true;
                    break;
                }
            }
            if (has_assigned_child) continue;

            string text_part = (c < current_selection.length) ? @"$(node.full_path)*" : node.full_path;
            var pill = new Box (Orientation.HORIZONTAL, 4);
            pill.halign = Align.START;
            pill.halign = Align.START;
            pill.add_css_class ("card");

            var lbl_p = new Label (text_part);
            lbl_p.ellipsize = Pango.EllipsizeMode.MIDDLE;
            lbl_p.tooltip_text = node.full_path;
            lbl_p.margin_start = 8;
            lbl_p.margin_top = 3;
            lbl_p.margin_bottom = 3;

            var btn_x = new Button.with_label ("×");
            btn_x.add_css_class ("flat");
            btn_x.add_css_class ("circular");
            btn_x.tooltip_text = @"Remove tag '$(node.full_path)'";
            int64 target_tid = node.id;
            btn_x.clicked.connect (() => remove_tag_from_current (target_tid));

            pill.append (lbl_p);
            pill.append (btn_x);
            pills_box.append (pill);
        }
    }

    public void rebuild_tag_tree () {
        var sw = tag_tree_list.get_ancestor (typeof (ScrolledWindow)) as ScrolledWindow;
        var outer_sw = this.get_ancestor (typeof (ScrolledWindow)) as ScrolledWindow;
        double saved_tree_v = (sw != null) ? sw.vadjustment.value : 0.0;
        double saved_outer_v = (outer_sw != null) ? outer_sw.vadjustment.value : 0.0;

        Widget? child = tag_tree_list.get_first_child ();
        while (child != null) {
            var next = child.get_next_sibling ();
            tag_tree_list.remove (child);
            child = next;
        }

        var db = PhotoDatabase.get_default ();
        var raw_nodes = db.get_tag_tree_flat ();
        bool cleaned_comma = false;
        foreach (var rn in raw_nodes) {
            if (rn.name.contains (",")) {
                db.delete_tag (rn.id);
                cleaned_comma = true;
            }
        }
        var nodes = cleaned_comma ? db.get_tag_tree_flat () : raw_nodes;
        string[] paths_arr = {};
        foreach (var n in nodes) {
            paths_arr += n.full_path;
        }
        all_tag_paths = paths_arr;

        var assigned_counts = new HashTable<int64?, int> (int64_hash, int64_equal);
        foreach (var m in current_selection) {
            foreach (int64 tid in db.get_photo_tag_ids (m.id)) {
                assigned_counts.insert (tid, assigned_counts.lookup (tid) + 1);
            }
        }

        suppress_checks = true;
        foreach (var node in nodes) {
            var row_box = new Box (Orientation.HORIZONTAL, 4);
            row_box.margin_top = 2;
            row_box.margin_bottom = 2;
            row_box.margin_start = 4 + node.depth * 18;
            row_box.margin_end = 6;

            var chk = new CheckButton ();
            int cnt = assigned_counts.lookup (node.id);
            if (current_selection.length > 0 && cnt == current_selection.length) {
                chk.active = true;
            } else if (cnt > 0) {
                chk.inconsistent = true;
            }

            int64 tid = node.id;
            chk.toggled.connect (() => {
                if (suppress_checks) return;
                chk.inconsistent = false;
                if (chk.active) assign_tag_to_current (tid);
                else remove_tag_from_current (tid);
            });

            var lbl = new Label (node.name);
            lbl.halign = Align.START;
            lbl.hexpand = true;
            lbl.ellipsize = Pango.EllipsizeMode.END;

            var lbl_cnt = new Label (@"$(node.photo_count)");
            lbl_cnt.add_css_class ("dim-label");

            row_box.append (chk);
            row_box.append (lbl);
            row_box.append (lbl_cnt);

            var row = new ListBoxRow ();
            row.set_data<int64?> ("tag_id", node.id);
            row.set_data<string> ("tag_name", node.name);
            row.set_child (row_box);
            tag_tree_list.append (row);
        }
        suppress_checks = false;
        if (saved_tree_v > 0.0 || saved_outer_v > 0.0) {
            Idle.add (() => {
                if (sw != null && saved_tree_v > 0.0) sw.vadjustment.value = saved_tree_v;
                if (outer_sw != null && saved_outer_v > 0.0) outer_sw.vadjustment.value = saved_outer_v;
                return false;
            });
        }
    }

    public void focus_tag_entry () {
        entry_new_tag.grab_focus ();
        entry_new_tag.select_region (0, -1);
    }

    private void write_tags_for_items_async (MediaItem[] source_items) {
        if (source_items.length == 0) return;
        var list = new GenericArray<MediaItem> ();
        foreach (var item in source_items) list.add (item);

        int total = list.length;
        pending_write_jobs++;
        int idx = 0;
        batch_progress (0, total, "Updating tag metadata in files");
        Idle.add (() => {
            var db = PhotoDatabase.get_default ();
            int batch = 0;
            while (idx < total && batch < 4) {
                var m = list[idx++];
                string[] flat_t;
                string[] hier_t;
                db.get_xmp_tag_arrays (m.id, out flat_t, out hier_t);
                MetadataWriter.write_item_metadata (m, flat_t, hier_t);
                batch++;
            }
            if (idx < total) {
                batch_progress (idx, total, "Updating tag metadata in files");
                return true;
            }
            batch_progress (total, total, "Updating tag metadata in files");
            if (pending_write_jobs > 0) pending_write_jobs--;
            return false;
        });
    }

    private void prompt_move_selected_tag () {
        var row = tag_tree_list.get_selected_row ();
        if (row == null) return;
        int64 tid = row.get_data<int64?> ("tag_id") ?? 0;
        string tname = row.get_data<string> ("tag_name") ?? "";
        if (tid <= 0) return;

        var db = PhotoDatabase.get_default ();
        var all_nodes = db.get_tag_tree_flat ();

        string src_full_path = tname;
        foreach (var n in all_nodes) {
            if (n.id == tid) { src_full_path = n.full_path; break; }
        }
        string[] labels = { "(Top Level / Root)" };
        int64[] target_ids = { 0 };
        foreach (var n in all_nodes) {
            if (n.id == tid || n.full_path.has_prefix (src_full_path + "/")) continue;
            labels += n.full_path;
            target_ids += n.id;
        }

        var win = this.get_root () as Gtk.Window;
        var dlg = new Adw.AlertDialog (
            @"Move Tag '$tname'",
            "Choose the new parent category in your tag hierarchy:"
        );
        dlg.add_response ("cancel", "Cancel");
        dlg.add_response ("move", "Move Tag");
        dlg.set_response_appearance ("move", Adw.ResponseAppearance.SUGGESTED);
        dlg.set_default_response ("move");

        var drop = new DropDown.from_strings (labels);
        dlg.set_extra_child (drop);

        dlg.response.connect ((resp) => {
            if (resp != "move") return;
            uint sel = drop.selected;
            if (sel < target_ids.length) {
                int64 target_parent = target_ids[sel];
                Idle.add (() => {
                    if (db.move_tag_to_parent (tid, target_parent)) {
                        var affected = db.get_photos_by_tag_subtree (tid);
                        write_tags_for_items_async (affected);
                        rebuild_pills ();
                        rebuild_tag_tree ();
                        tags_structure_changed ();
                        metadata_modified ();
                    }
                    return false;
                });
            }
        });
        dlg.present (win);
    }

    private void prompt_rename_selected_tag () {
        var row = tag_tree_list.get_selected_row ();
        if (row == null) return;
        int64 tid = row.get_data<int64?> ("tag_id") ?? 0;
        string old_name = row.get_data<string> ("tag_name") ?? "";
        if (tid <= 0) return;

        var dialog = new Adw.AlertDialog ("Rename Tag", "Enter new name for the selected tag:");
        var entry = new Entry ();
        entry.text = old_name;
        entry.activates_default = true;
        dialog.set_extra_child (entry);
        dialog.add_response ("cancel", "Cancel");
        dialog.add_response ("ok", "Rename");
        dialog.set_response_appearance ("ok", Adw.ResponseAppearance.SUGGESTED);
        dialog.set_default_response ("ok");

        dialog.response.connect ((resp) => {
            if (resp == "ok" && entry.text.strip () != "") {
                string new_name = entry.text.strip ();
                Idle.add (() => {
                    var db = PhotoDatabase.get_default ();
                    db.rename_tag (tid, new_name);
                    var affected = db.get_photos_by_tag_subtree (tid);
                    write_tags_for_items_async (affected);
                    rebuild_pills ();
                    rebuild_tag_tree ();
                    tags_structure_changed ();
                    metadata_modified ();
                    return false;
                });
            }
        });
        dialog.present (this.get_root () as Gtk.Widget);
        Idle.add (() => { entry.grab_focus (); entry.select_region (0, -1); return false; });
    }

    private void delete_selected_tag () {
        var row = tag_tree_list.get_selected_row ();
        if (row == null) return;
        int64 tid = row.get_data<int64?> ("tag_id") ?? 0;
        if (tid <= 0) return;
        var db = PhotoDatabase.get_default ();
        var affected = db.get_photos_by_tag_subtree (tid);
        db.delete_tag (tid);
        write_tags_for_items_async (affected);
        rebuild_pills ();
        rebuild_tag_tree ();
        tags_structure_changed ();
    }

    private void apply_time_shift (int delta_minutes) {
        if (current_selection.length == 0 || delta_minutes == 0) return;
        var db = PhotoDatabase.get_default ();

        foreach (var m in current_selection) {
            if (m.capture_date.length >= 19) {
                m.capture_date = MetadataWriter.shift_exif_datetime (m.capture_date, delta_minutes);
                db.update_photo_datetime (m.id, m.capture_date);
                string[] flat_t;
                string[] hier_t;
                db.get_xmp_tag_arrays (m.id, out flat_t, out hier_t);
                MetadataWriter.write_item_metadata (m, flat_t, hier_t);
            }
        }
        metadata_modified ();
    }

    private void apply_gps_from_entry () {
        if (current_selection.length == 0) return;
        string raw = entry_gps.text.strip ();
        double lat = 0.0;
        double lon = 0.0;

        string[] parts = raw.split (",");
        if (parts.length == 2) {
            lat = double.parse (parts[0].strip ());
            lon = double.parse (parts[1].strip ());
            if (lat == 0.0 && parts[0].contains (".")) lat = double.parse (parts[0].strip ().replace (".", ","));
            if (lon == 0.0 && parts[1].contains (".")) lon = double.parse (parts[1].strip ().replace (".", ","));
        } else if (parts.length == 4) {
            // Ceske locale formatovalo "49,17849, 16,58339"
            lat = double.parse (parts[0].strip () + "," + parts[1].strip ());
            lon = double.parse (parts[2].strip () + "," + parts[3].strip ());
        } else {
            return;
        }
        if ((lat == 0.0 && lon == 0.0) || lat < -90.0 || lat > 90.0 || lon < -180.0 || lon > 180.0) return;

        var db = PhotoDatabase.get_default ();
        foreach (var m in current_selection) {
            m.has_gps = true;
            m.latitude = lat;
            m.longitude = lon;
            db.update_photo_gps (m.id, lat, lon);

            string[] flat_t;
            string[] hier_t;
            db.get_xmp_tag_arrays (m.id, out flat_t, out hier_t);
            MetadataWriter.write_item_metadata (m, flat_t, hier_t);
            if (m.badge_area != null) m.badge_area.queue_draw ();
        }
        metadata_modified ();
    }

    public bool copy_gps_to_clipboard_or_sync () {
        MediaItem? donor = null;
        foreach (var m in current_selection) {
            if (m.has_gps) { donor = m; break; }
        }
        if (donor == null) return false;
        clip_lat = donor.latitude;
        clip_lon = donor.longitude;
        has_clipboard_gps = true;
        entry_gps.text = "%.5f, %.5f".printf (clip_lat, clip_lon).replace (",", ".").replace (". ", ", ");
        if (current_selection.length >= 2) {
            apply_gps_from_entry ();
        }
        return true;
    }

    public bool paste_gps_from_clipboard () {
        if (!has_clipboard_gps || current_selection.length == 0) return false;
        entry_gps.text = "%.5f, %.5f".printf (clip_lat, clip_lon).replace (",", ".").replace (". ", ", ");
        apply_gps_from_entry ();
        return true;
    }
}

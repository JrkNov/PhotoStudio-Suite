using Gtk;
using Adw;

public class LibraryListView : Box {
    public signal void item_activated (MediaItem item);
    public signal void selection_changed (MediaItem[] selected_items);
    public signal void open_with_requested ();
    public signal void add_to_album_requested ();
    public signal void copy_to_folder_requested ();
    public signal void single_rename_requested ();
    public signal void rename_requested ();
    public signal void move_to_folder_requested ();
    public signal void print_requested ();
    public signal void delete_requested ();
    public signal void files_dropped_on_grid (string[] uris);

    private ColumnView col_view;
    private ScrolledWindow scroll;
    private GLib.ListStore store;
    private MultiSelection selection;
    private SortListModel sort_model;
    private Label lbl_status;
    private bool internal_select = false;
    public int pending_select_index = -1;
    private int col_counter = 0;
    private uint save_widths_tid = 0;
    private ColumnViewColumn[] tracked_cols = {};
    private bool syncing_sort = false;
    public signal void table_sort_changed (int mapped_sort_mode);
    private static bool css_loaded = false;

    public LibraryListView () {
        Object (orientation: Orientation.VERTICAL, spacing: 0);
        this.hexpand = true; this.vexpand = true;
        if (!css_loaded) {
            css_loaded = true;
            var provider = new CssProvider ();
            provider.load_from_string ("columnview.photoleader-table listview > row:selected { background-color: alpha(@accent_bg_color, 0.34); } columnview.photoleader-table listview > row:selected:focus { background-color: alpha(@accent_bg_color, 0.48); }");
            var disp = Gdk.Display.get_default ();
            if (disp != null) Gtk.StyleContext.add_provider_for_display (disp, provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
        }
        store = new GLib.ListStore (typeof (MediaItem));
        sort_model = new SortListModel (store, null);
        selection = new MultiSelection (sort_model);
        selection.selection_changed.connect (on_selection_changed);
        col_view = new ColumnView (selection);
        col_view.add_css_class ("photoleader-table");
        col_view.add_css_class ("data-table");
        col_view.show_row_separators = true; col_view.show_column_separators = true;
        col_view.single_click_activate = false; col_view.reorderable = false;
        col_view.activate.connect ((pos) => { var item = sort_model.get_item (pos) as MediaItem; if (item != null) item_activated (item); });
        sort_model.sorter = col_view.sorter;
        add_text_col ("Filename", 230, true, (m) => m.get_display_filename (), (a, b) => strcmp (a.get_display_filename ().down (), b.get_display_filename ().down ()));
        add_text_col ("Type", 78, false, (m) => ((m.jpeg_path != null && m.raw_path != null) ? "RAW+JPG" : (m.raw_path != null ? "RAW" : "JPG")), (a, b) => { int c = strcmp (((a.jpeg_path != null && a.raw_path != null) ? "RAW+JPG" : (a.raw_path != null ? "RAW" : "JPG")), ((b.jpeg_path != null && b.raw_path != null) ? "RAW+JPG" : (b.raw_path != null ? "RAW" : "JPG"))); return (c != 0) ? c : cmp_tie (a, b); });
        add_text_col ("Captured", 160, false, (m) => m.capture_date, (a, b) => { int c = strcmp (a.capture_date, b.capture_date); return (c != 0) ? c : strcmp (a.get_display_filename ().down (), b.get_display_filename ().down ()); });
        add_num_col ("ISO", 68, (m) => extract_iso_str (m), (a, b) => { int c = extract_iso_num (a) - extract_iso_num (b); return (c != 0) ? c : cmp_tie (a, b); });
        add_num_col ("Aperture", 82, (m) => extract_aperture_str (m), (a, b) => { int c = cmp_double (extract_aperture_num (a), extract_aperture_num (b)); return (c != 0) ? c : cmp_tie (a, b); });
        add_num_col ("Shutter", 90, (m) => extract_shutter_str (m), (a, b) => { int c = cmp_double (extract_shutter_sec (a), extract_shutter_sec (b)); return (c != 0) ? c : cmp_tie (a, b); });
        add_num_col ("Focal", 76, (m) => extract_focal_str (m), (a, b) => { int c = cmp_double (extract_focal_num (a), extract_focal_num (b)); return (c != 0) ? c : cmp_tie (a, b); });
        add_num_col ("Resolution", 108, (m) => (m.width > 0 && m.height > 0) ? @"$(m.width)×$(m.height)" : "—", (a, b) => { int c = ((int64) a.width * a.height) > ((int64) b.width * b.height) ? 1 : (((int64) a.width * a.height) < ((int64) b.width * b.height) ? -1 : 0); return (c != 0) ? c : cmp_tie (a, b); });
        add_num_col ("Size", 82, (m) => format_size (m), (a, b) => { int c = get_total_size (a) > get_total_size (b) ? 1 : (get_total_size (a) < get_total_size (b) ? -1 : 0); return (c != 0) ? c : cmp_tie (a, b); });
        add_num_col ("★", 58, (m) => (m.rating > 0) ? @"$(m.rating)★" : "—", (a, b) => { int c = a.rating - b.rating; return (c != 0) ? c : cmp_tie (a, b); });
        add_text_col ("Camera", 150, false, (m) => m.camera_model, (a, b) => { int c = strcmp (a.camera_model.down (), b.camera_model.down ()); return (c != 0) ? c : cmp_tie (a, b); });
        add_text_col ("Lens", 190, false, (m) => m.lens_model, (a, b) => { int c = strcmp (a.lens_model.down (), b.lens_model.down ()); return (c != 0) ? c : cmp_tie (a, b); });
        add_text_col ("Tags", 210, false, (m) => get_tags_cell (m), (a, b) => { string ta = get_tags_cell (a), tb = get_tags_cell (b); if ((ta == "—") != (tb == "—")) return (ta == "—") ? 1 : -1; int c = ta.collate (tb); return (c != 0) ? c : cmp_tie (a, b); });

        var c_sorter = col_view.sorter as ColumnViewSorter;
        if (c_sorter != null) {
            c_sorter.changed.connect ((change) => {
                if (syncing_sort) return;
                var scol = c_sorter.primary_sort_column;
                if (scol == null) return;
                bool asc = (c_sorter.primary_sort_order == SortType.ASCENDING);
                if (scol == tracked_cols[2]) table_sort_changed (asc ? 0 : 1);
                else if (scol == tracked_cols[0] && asc) table_sort_changed (2);
                else if (scol == tracked_cols[9] && !asc) table_sort_changed (3);
                else if (scol == tracked_cols[12] && asc) table_sort_changed (4);
            });
        }
        sync_sort_from_config ();

        var rmb = new GestureClick ();
        rmb.button = 3;
        rmb.set_propagation_phase (PropagationPhase.CAPTURE);
        rmb.pressed.connect ((n, x, y) => {
            if (sort_model.get_n_items () == 0) return;
            if (selection.get_selection ().is_empty ()) selection.select_item (0, true);
            show_context_menu (x, y);
            rmb.set_state (EventSequenceState.CLAIMED);
        });
        col_view.add_controller (rmb);

        scroll = new ScrolledWindow ();
        scroll.hexpand = true; scroll.vexpand = true; scroll.set_child (col_view);
        this.append (scroll);
        var status_bar = new Box (Orientation.HORIZONTAL, 10);
        status_bar.margin_start = 12; status_bar.margin_end = 12; status_bar.margin_top = 4; status_bar.margin_bottom = 4;
        lbl_status = new Label ("0 items"); lbl_status.xalign = 0.0f; lbl_status.add_css_class ("caption"); lbl_status.add_css_class ("dim-label");
        status_bar.append (lbl_status);
        this.append (new Separator (Orientation.HORIZONTAL)); this.append (status_bar);
    }
    private void schedule_save_col_widths () {
        if (save_widths_tid != 0) Source.remove (save_widths_tid);
        save_widths_tid = Timeout.add (250, () => {
            save_widths_tid = 0;
            var cfg = AppConfig.get_default ();
            for (int i = 0; i < tracked_cols.length && i < cfg.list_col_widths.length; i++) {
                int w = tracked_cols[i].fixed_width;
                if (w >= 36) cfg.list_col_widths[i] = w;
            }
            cfg.save ();
            return false;
        });
    }

    private void show_context_menu (double x, double y) {
        var menu_model = new GLib.Menu ();
        var s1 = new GLib.Menu (); s1.append ("Open in Detail View", "tbl.detail"); s1.append ("Open Selected With...", "tbl.open_with"); menu_model.append_section (null, s1);
        var s2 = new GLib.Menu (); s2.append ("Add Selected to Album...", "tbl.add_album"); s2.append ("Copy Selected to Folder...", "tbl.copy_folder"); s2.append ("Rename File...", "tbl.single_rename"); s2.append ("Batch Rename Selected...", "tbl.rename_sel"); s2.append ("Move Selected to Folder...", "tbl.move_folder"); s2.append ("Print Selected via PhotoPrint", "tbl.print"); menu_model.append_section (null, s2);
        var s3 = new GLib.Menu (); s3.append ("Delete Selected Photos...", "tbl.delete"); menu_model.append_section (null, s3);
        var ag = new SimpleActionGroup ();
        var a1 = new SimpleAction ("detail", null); a1.activate.connect (() => activate_selected ()); ag.add_action (a1);
        var a2 = new SimpleAction ("open_with", null); a2.activate.connect (() => open_with_requested ()); ag.add_action (a2);
        var a3 = new SimpleAction ("add_album", null); a3.activate.connect (() => add_to_album_requested ()); ag.add_action (a3);
        var a4 = new SimpleAction ("copy_folder", null); a4.activate.connect (() => copy_to_folder_requested ()); ag.add_action (a4);
        var a5 = new SimpleAction ("single_rename", null); a5.activate.connect (() => single_rename_requested ()); ag.add_action (a5);
        var a6 = new SimpleAction ("rename_sel", null); a6.activate.connect (() => rename_requested ()); ag.add_action (a6);
        var a7 = new SimpleAction ("move_folder", null); a7.activate.connect (() => move_to_folder_requested ()); ag.add_action (a7);
        var a8 = new SimpleAction ("print", null); a8.activate.connect (() => print_requested ()); ag.add_action (a8);
        var a9 = new SimpleAction ("delete", null); a9.activate.connect (() => delete_requested ()); ag.add_action (a9);
        var pop = new PopoverMenu.from_model (menu_model);
        pop.insert_action_group ("tbl", ag); pop.set_data<SimpleActionGroup> ("ag", ag);
        pop.set_parent (col_view); pop.has_arrow = false;
        Gdk.Rectangle rect = { (int) x, (int) y, 1, 1 }; pop.set_pointing_to (rect);
        pop.closed.connect (() => Idle.add (() => { if (pop.get_parent () != null) pop.unparent (); return false; }));
        pop.popup ();
    }

    private delegate string StrGetter (MediaItem m);
    private delegate int ItemCmp (MediaItem a, MediaItem b);

    private void add_text_col (string title, int width, bool expand, owned StrGetter getter, owned ItemCmp cmp) {
        var f = new SignalListItemFactory ();
        f.setup.connect ((o) => { var li = o as ListItem; var l = new Label (""); l.xalign = 0.0f; l.ellipsize = Pango.EllipsizeMode.END; l.margin_start = 6; l.margin_end = 6; l.margin_top = 4; l.margin_bottom = 4; li.child = l; });
        f.bind.connect ((o) => { var li = o as ListItem; var l = li.child as Label; var m = li.item as MediaItem; if (l != null && m != null) l.label = getter (m); });
        var cfg = AppConfig.get_default ();
        int ci = col_counter++;
        int init_w = (ci < cfg.list_col_widths.length && cfg.list_col_widths[ci] >= 36) ? cfg.list_col_widths[ci] : width;
        var col = new ColumnViewColumn (title, f); col.fixed_width = init_w; col.expand = expand; col.resizable = true;
        col.sorter = new CustomSorter ((pa, pb) => (pa is MediaItem && pb is MediaItem) ? cmp ((MediaItem) pa, (MediaItem) pb) : 0);
        tracked_cols += col;
        col.notify["fixed-width"].connect (() => schedule_save_col_widths ());
        col_view.append_column (col);
    }

    private void add_num_col (string title, int width, owned StrGetter getter, owned ItemCmp cmp) {
        var f = new SignalListItemFactory ();
        f.setup.connect ((o) => { var li = o as ListItem; var l = new Label (""); l.xalign = 1.0f; l.add_css_class ("numeric"); l.margin_start = 6; l.margin_end = 6; l.margin_top = 4; l.margin_bottom = 4; li.child = l; });
        f.bind.connect ((o) => { var li = o as ListItem; var l = li.child as Label; var m = li.item as MediaItem; if (l != null && m != null) l.label = getter (m); });
        var cfg = AppConfig.get_default ();
        int ci = col_counter++;
        int init_w = (ci < cfg.list_col_widths.length && cfg.list_col_widths[ci] >= 36) ? cfg.list_col_widths[ci] : width;
        var col = new ColumnViewColumn (title, f); col.fixed_width = init_w; col.resizable = true;
        col.sorter = new CustomSorter ((pa, pb) => (pa is MediaItem && pb is MediaItem) ? cmp ((MediaItem) pa, (MediaItem) pb) : 0);
        tracked_cols += col;
        col.notify["fixed-width"].connect (() => schedule_save_col_widths ());
        col_view.append_column (col);
    }

    private static int cmp_double (double a, double b) { return (a > b) ? 1 : ((a < b) ? -1 : 0); }
    private static int cmp_tie (MediaItem a, MediaItem b) { int c = strcmp (a.capture_date, b.capture_date); return (c != 0) ? c : strcmp (a.get_display_filename ().down (), b.get_display_filename ().down ()); }
    public void sync_sort_from_config () {
        if (tracked_cols.length < 10) return;
        syncing_sort = true;
        col_view.sort_by_column (null, SortType.ASCENDING);
        int sm = AppConfig.get_default ().sort_mode;
        if (sm == 1) col_view.sort_by_column (tracked_cols[2], SortType.DESCENDING);
        else if (sm == 2) col_view.sort_by_column (tracked_cols[0], SortType.ASCENDING);
        else if (sm == 3) col_view.sort_by_column (tracked_cols[9], SortType.DESCENDING);
        else col_view.sort_by_column (tracked_cols[2], SortType.ASCENDING);
        syncing_sort = false;
    }
    private HashTable<int64?, string> tag_cell_cache = new HashTable<int64?, string> (int64_hash, int64_equal);
    private string get_tags_cell (MediaItem m) {
        if (m.tag_count <= 0) return "—";
        int64? k = m.id;
        string? cached = tag_cell_cache.lookup (k);
        if (cached != null) return cached;
        string tip;
        string res = PhotoDatabase.get_default ().get_photo_leaf_tags_summary (m.id, out tip);
        tag_cell_cache.insert (k, res);
        return res;
    }

    private static string[] split_exif (MediaItem m) { return (m.exif_summary == "") ? new string[0] : m.exif_summary.split ("·"); }
    private static string extract_iso_str (MediaItem m) { foreach (string p in split_exif (m)) { string t = p.strip (); if (t.has_prefix ("ISO")) return t.replace ("ISO", "").strip (); } return "—"; }
    private static int extract_iso_num (MediaItem m) { string s = extract_iso_str (m); return (s == "—") ? 0 : int.parse (s); }
    private static string extract_aperture_str (MediaItem m) { foreach (string p in split_exif (m)) { string t = p.strip (); if (t.has_prefix ("f/")) return t; } return "—"; }
    private static double extract_aperture_num (MediaItem m) { string s = extract_aperture_str (m); return s.has_prefix ("f/") ? double.parse (s.substring (2)) : 0.0; }
    private static string extract_shutter_str (MediaItem m) { foreach (string p in split_exif (m)) { string t = p.strip (); if (t.has_suffix (" s") || t.contains ("/")) return t; } return "—"; }
    private static double extract_shutter_sec (MediaItem m) { string s = extract_shutter_str (m).replace ("s", "").strip (); if (s == "—" || s == "") return 0.0; int sl = s.index_of_char ('/'); if (sl > 0) { double d = double.parse (s.substring (sl + 1)); return (d > 0.0) ? (double.parse (s.substring (0, sl)) / d) : 0.0; } return double.parse (s); }
    private static string extract_focal_str (MediaItem m) { foreach (string p in split_exif (m)) { string t = p.strip (); if (t.has_suffix ("mm")) return t; } return "—"; }
    private static double extract_focal_num (MediaItem m) { string s = extract_focal_str (m).replace ("mm", "").strip (); return (s == "—" || s == "") ? 0.0 : double.parse (s); }
    private static int64 get_total_size (MediaItem m) { int64 sz = 0; try { if (m.jpeg_path != null && FileUtils.test (m.jpeg_path, FileTest.EXISTS)) sz += File.new_for_path (m.jpeg_path).query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE).get_size (); if (m.raw_path != null && FileUtils.test (m.raw_path, FileTest.EXISTS)) sz += File.new_for_path (m.raw_path).query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE).get_size (); } catch (Error e) {} return sz; }
    private static string format_size (MediaItem m) { int64 sz = get_total_size (m); return (sz <= 0) ? "—" : "%.1f MB".printf ((double) sz / (1024.0 * 1024.0)); }

    public void set_items (MediaItem[] items, MediaItem[]? keep_selection = null) {
        double saved_v = (scroll != null) ? scroll.vadjustment.value : 0.0;
        bool restore_v = (pending_select_index >= 0 && saved_v > 0.0);
        tag_cell_cache.remove_all (); internal_select = true; store.remove_all ();
        if (items.length > 0) { Object[] objs = new Object[items.length]; for (int i = 0; i < items.length; i++) objs[i] = items[i]; store.splice (0, 0, objs); }
        uint n = sort_model.get_n_items (); bool any_sel = false;
        if (keep_selection != null && keep_selection.length > 0) {
            for (uint i = 0; i < n; i++) { var it = sort_model.get_item (i) as MediaItem; if (it == null) continue; foreach (var ks in keep_selection) if (it.id == ks.id || it.get_primary_path () == ks.get_primary_path ()) { selection.select_item (i, !any_sel); any_sel = true; break; } }
        }
        if (!any_sel && n > 0) {
            uint target_i = (pending_select_index >= 0) ? (uint) pending_select_index.clamp (0, (int) n - 1) : 0;
            pending_select_index = -1;
            selection.select_item (target_i, true);
        }
        var bs_init = selection.get_selection ();
        if (!bs_init.is_empty ()) {
            uint anc = bs_init.get_minimum ();
            var sflags = (bs_init.get_size () <= 1) ? (ListScrollFlags.FOCUS | ListScrollFlags.SELECT) : ListScrollFlags.FOCUS;
            Idle.add (() => {
                if (restore_v && scroll != null) scroll.vadjustment.value = saved_v;
                if (sort_model.get_n_items () > anc) col_view.scroll_to (anc, null, sflags, null);
                return false;
            });
        }
        internal_select = false; update_status (); selection_changed (get_selected_items ());
    }

    public void move_selection (int delta) {
        uint n = sort_model.get_n_items (); if (n == 0) return;
        var bs = selection.get_selection (); uint cur = bs.is_empty () ? 0 : bs.get_minimum ();
        uint next = (uint) ((int) cur + delta).clamp (0, (int) n - 1);
        selection.select_item (next, true); col_view.scroll_to (next, null, ListScrollFlags.FOCUS | ListScrollFlags.SELECT, null);
    }

    public void activate_selected () { var bs = selection.get_selection (); if (!bs.is_empty ()) { var it = sort_model.get_item (bs.get_minimum ()) as MediaItem; if (it != null) item_activated (it); } }
    public void focus_list () { if (sort_model.get_n_items () > 0) { if (selection.get_selection ().is_empty ()) selection.select_item (0, true); col_view.grab_focus (); } }
    private void on_selection_changed (uint pos, uint n_items) { if (!internal_select) { update_status (); selection_changed (get_selected_items ()); } }
    private void update_status () { uint total = sort_model.get_n_items (); uint64 sel = selection.get_selection ().get_size (); lbl_status.label = (sel > 0) ? @"$total items  ·  Selected: $sel" : @"$total items"; }
    public int get_first_selected_index () { var bs = selection.get_selection (); return bs.is_empty () ? 0 : (int) bs.get_minimum (); }

    public MediaItem[] get_sorted_items () { uint n = sort_model.get_n_items (); MediaItem[] r = new MediaItem[n]; for (uint i = 0; i < n; i++) r[i] = (MediaItem) sort_model.get_item (i); return r; }

    public MediaItem[] get_selected_items () { var bs = selection.get_selection (); MediaItem[] res = {}; if (bs.get_size () == 0) return res; var iter = BitsetIter (); uint pos; if (iter.init_first (bs, out pos)) do { var it = sort_model.get_item (pos) as MediaItem; if (it != null) res += it; } while (iter.next (out pos)); return res; }
    public void select_all () { selection.select_all (); }
    public void clear_selection () { selection.unselect_all (); }
    public void refresh_visible () { tag_cell_cache.remove_all (); uint n = sort_model.get_n_items (); if (n > 0) sort_model.items_changed (0, n, n); update_status (); }
}

using Gtk;
using Adw;

namespace PhotoLeader {

    public class LibraryListView : Box {
        public signal void item_activated (MediaItem item);
        public signal void selection_changed (MediaItem[] selected_items);
        public signal void rating_changed (MediaItem item, int new_rating);
        public signal void context_menu_requested (double x, double y, Widget target);
        public signal void files_dropped_on_grid (string[] uris);

        private ColumnView col_view;
        private GLib.ListStore store;
        private MultiSelection selection;
        private SortListModel sort_model;
        private Label lbl_status;
        private MediaItem[] current_items = {};
        private bool internal_select = false;

        public LibraryListView () {
            Object (orientation: Orientation.VERTICAL, spacing: 0);
            this.hexpand = true;
            this.vexpand = true;

            store = new GLib.ListStore (typeof (MediaItem));
            sort_model = new SortListModel (store, null);
            selection = new MultiSelection (sort_model);
            selection.selection_changed.connect (on_selection_changed);

            col_view = new ColumnView (selection);
            col_view.show_row_separators = true;
            col_view.show_column_separators = true;
            col_view.single_click_activate = false;
            col_view.reorderable = false;
            col_view.activate.connect ((pos) => {
                var item = sort_model.get_item (pos) as MediaItem;
                if (item != null) item_activated (item);
            });
            sort_model.sorter = col_view.sorter;

            add_text_col ("Filename", 230, true, (m) => m.get_display_filename (),
                (a, b) => strcmp (a.get_display_filename ().down (), b.get_display_filename ().down ()));
            add_text_col ("Type", 78, false, (m) => ((m.jpeg_path != null && m.raw_path != null) ? "RAW+JPG" : (m.raw_path != null ? "RAW" : "JPG")),
                (a, b) => strcmp (((a.jpeg_path != null && a.raw_path != null) ? "RAW+JPG" : (a.raw_path != null ? "RAW" : "JPG")), ((b.jpeg_path != null && b.raw_path != null) ? "RAW+JPG" : (b.raw_path != null ? "RAW" : "JPG"))));
            add_text_col ("Captured", 155, false, (m) => m.capture_date,
                (a, b) => strcmp (a.capture_date, b.capture_date));
            add_num_col ("ISO", 68, (m) => extract_iso_str (m), (a, b) => extract_iso_num (a) - extract_iso_num (b));
            add_num_col ("Aperture", 82, (m) => extract_aperture_str (m), (a, b) => cmp_double (extract_aperture_num (a), extract_aperture_num (b)));
            add_num_col ("Shutter", 90, (m) => extract_shutter_str (m), (a, b) => cmp_double (extract_shutter_sec (a), extract_shutter_sec (b)));
            add_num_col ("Focal", 76, (m) => extract_focal_str (m), (a, b) => cmp_double (extract_focal_num (a), extract_focal_num (b)));
            add_num_col ("Resolution", 108, (m) => (m.width > 0 && m.height > 0) ? @"$(m.width)×$(m.height)" : "—",
                (a, b) => ((int64) a.width * a.height) > ((int64) b.width * b.height) ? 1 : (((int64) a.width * a.height) < ((int64) b.width * b.height) ? -1 : 0));
            add_num_col ("Size", 82, (m) => format_size (m), (a, b) => get_total_size (a) > get_total_size (b) ? 1 : (get_total_size (a) < get_total_size (b) ? -1 : 0));
            add_num_col ("★", 58, (m) => (m.rating > 0) ? @"$(m.rating)★" : "—", (a, b) => a.rating - b.rating);
            add_text_col ("Camera", 150, false, (m) => m.camera_model,
                (a, b) => strcmp (a.camera_model.down (), b.camera_model.down ()));
            add_text_col ("Lens", 190, false, (m) => m.lens_model,
                (a, b) => strcmp (a.lens_model.down (), b.lens_model.down ()));

            var rmb = new GestureClick ();
            rmb.button = 3;
            rmb.pressed.connect ((n, x, y) => {
                context_menu_requested (x, y, col_view);
            });
            col_view.add_controller (rmb);

            var drop_target = new DropTarget (typeof (Gdk.FileList), Gdk.DragAction.COPY | Gdk.DragAction.MOVE);
            drop_target.drop.connect ((val, x, y) => {
                unowned Gdk.FileList? fl = (Gdk.FileList?) val.get_boxed ();
                if (fl == null) return false;
                string[] uris = {};
                foreach (var f in fl.get_files ()) {
                    string? u = f.get_uri ();
                    if (u != null) uris += u;
                }
                if (uris.length > 0) files_dropped_on_grid (uris);
                return true;
            });
            col_view.add_controller (drop_target);

            var scroll = new ScrolledWindow ();
            scroll.hexpand = true;
            scroll.vexpand = true;
            scroll.set_child (col_view);
            this.append (scroll);

            var status_bar = new Box (Orientation.HORIZONTAL, 10);
            status_bar.margin_start = 12; status_bar.margin_end = 12;
            status_bar.margin_top = 4; status_bar.margin_bottom = 4;
            lbl_status = new Label ("0 items");
            lbl_status.xalign = 0.0f;
            lbl_status.add_css_class ("caption");
            lbl_status.add_css_class ("dim-label");
            status_bar.append (lbl_status);
            this.append (new Separator (Orientation.HORIZONTAL));
            this.append (status_bar);
        }

        private delegate string StrGetter (MediaItem m);
        private delegate int ItemCmp (MediaItem a, MediaItem b);

        private void add_text_col (string title, int width, bool expand, owned StrGetter getter, owned ItemCmp cmp) {
            var factory = new SignalListItemFactory ();
            factory.setup.connect ((obj) => {
                var li = obj as ListItem;
                var lbl = new Label ("");
                lbl.xalign = 0.0f;
                lbl.ellipsize = Pango.EllipsizeMode.END;
                lbl.margin_start = 6; lbl.margin_end = 6;
                li.child = lbl;
            });
            factory.bind.connect ((obj) => {
                var li = obj as ListItem;
                var lbl = li.child as Label;
                var m = li.item as MediaItem;
                if (lbl != null && m != null) lbl.label = getter (m);
            });
            var sorter = new CustomSorter ((pa, pb) => {
                var a = pa as MediaItem;
                var b = pb as MediaItem;
                if (a == null || b == null) return 0;
                return cmp (a, b);
            });
            var col = new ColumnViewColumn (title, factory);
            col.fixed_width = width;
            col.expand = expand;
            col.resizable = true;
            col.sorter = sorter;
            col_view.append_column (col);
        }

        private void add_num_col (string title, int width, owned StrGetter getter, owned ItemCmp cmp) {
            var factory = new SignalListItemFactory ();
            factory.setup.connect ((obj) => {
                var li = obj as ListItem;
                var lbl = new Label ("");
                lbl.xalign = 1.0f;
                lbl.add_css_class ("numeric");
                lbl.margin_start = 6; lbl.margin_end = 6;
                li.child = lbl;
            });
            factory.bind.connect ((obj) => {
                var li = obj as ListItem;
                var lbl = li.child as Label;
                var m = li.item as MediaItem;
                if (lbl != null && m != null) lbl.label = getter (m);
            });
            var sorter = new CustomSorter ((pa, pb) => {
                var a = pa as MediaItem;
                var b = pb as MediaItem;
                if (a == null || b == null) return 0;
                return cmp (a, b);
            });
            var col = new ColumnViewColumn (title, factory);
            col.fixed_width = width;
            col.resizable = true;
            col.sorter = sorter;
            col_view.append_column (col);
        }

        private static int cmp_double (double a, double b) {
            return (a > b) ? 1 : ((a < b) ? -1 : 0);
        }

        private static string[] split_exif_parts (MediaItem m) {
            if (m.exif_summary == "") return {};
            return m.exif_summary.split ("·");
        }

        private static string extract_iso_str (MediaItem m) {
            foreach (string p in split_exif_parts (m)) {
                string t = p.strip ();
                if (t.has_prefix ("ISO")) return t.replace ("ISO", "").strip ();
            }
            return "—";
        }

        private static int extract_iso_num (MediaItem m) {
            string s = extract_iso_str (m);
            return (s == "—") ? 0 : int.parse (s);
        }

        private static string extract_aperture_str (MediaItem m) {
            foreach (string p in split_exif_parts (m)) {
                string t = p.strip ();
                if (t.has_prefix ("f/")) return t;
            }
            return "—";
        }

        private static double extract_aperture_num (MediaItem m) {
            string s = extract_aperture_str (m);
            if (!s.has_prefix ("f/")) return 0.0;
            return double.parse (s.substring (2));
        }

        private static string extract_shutter_str (MediaItem m) {
            foreach (string p in split_exif_parts (m)) {
                string t = p.strip ();
                if (t.has_suffix (" s") || t.contains ("/")) return t;
            }
            return "—";
        }

        private static double extract_shutter_sec (MediaItem m) {
            string s = extract_shutter_str (m).replace ("s", "").strip ();
            if (s == "—" || s == "") return 0.0;
            int sl = s.index_of_char ('/');
            if (sl > 0) {
                double num = double.parse (s.substring (0, sl));
                double den = double.parse (s.substring (sl + 1));
                return (den > 0.0) ? (num / den) : 0.0;
            }
            return double.parse (s);
        }

        private static string extract_focal_str (MediaItem m) {
            foreach (string p in split_exif_parts (m)) {
                string t = p.strip ();
                if (t.has_suffix ("mm")) return t;
            }
            return "—";
        }

        private static double extract_focal_num (MediaItem m) {
            string s = extract_focal_str (m).replace ("mm", "").strip ();
            return (s == "—" || s == "") ? 0.0 : double.parse (s);
        }

        private static int64 get_total_size (MediaItem m) {
            int64 sz = 0;
            try {
                if (m.jpeg_path != null && FileUtils.test (m.jpeg_path, FileTest.EXISTS))
                    sz += File.new_for_path (m.jpeg_path).query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE).get_size ();
                if (m.raw_path != null && FileUtils.test (m.raw_path, FileTest.EXISTS))
                    sz += File.new_for_path (m.raw_path).query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE).get_size ();
            } catch (Error e) {}
            return sz;
        }

        private static string format_size (MediaItem m) {
            int64 sz = get_total_size (m);
            if (sz <= 0) return "—";
            return "%.1f MB".printf ((double) sz / (1024.0 * 1024.0));
        }

        public void set_items (MediaItem[] items, MediaItem[]? keep_selection = null) {
            internal_select = true;
            current_items = items;
            store.remove_all ();
            if (items.length > 0) {
                Object[] objs = new Object[items.length];
                for (int i = 0; i < items.length; i++) objs[i] = items[i];
                store.splice (0, 0, objs);
            }
            if (keep_selection != null && keep_selection.length > 0) {
                uint n = sort_model.get_n_items ();
                for (uint i = 0; i < n; i++) {
                    var it = sort_model.get_item (i) as MediaItem;
                    if (it == null) continue;
                    foreach (var ks in keep_selection) {
                        if (it.id == ks.id || it.get_primary_path () == ks.get_primary_path ()) {
                            selection.select_item (i, false);
                            break;
                        }
                    }
                }
            }
            internal_select = false;
            update_status ();
            selection_changed (get_selected_items ());
        }

        private void on_selection_changed (uint pos, uint n_items) {
            if (internal_select) return;
            update_status ();
            selection_changed (get_selected_items ());
        }

        private void update_status () {
            uint total = sort_model.get_n_items ();
            uint64 sel = selection.get_selection ().get_size ();
            if (sel > 0) lbl_status.label = @"$total items  ·  Selected: $sel";
            else lbl_status.label = @"$total items";
        }

        public MediaItem[] get_selected_items () {
            var bs = selection.get_selection ();
            uint64 sz = bs.get_size ();
            MediaItem[] res = {};
            if (sz == 0) return res;
            var iter = BitsetIter ();
            uint pos;
            if (iter.init_first (bs, out pos)) {
                do {
                    var it = sort_model.get_item (pos) as MediaItem;
                    if (it != null) res += it;
                } while (iter.next (out pos));
            }
            return res;
        }

        public void select_all () {
            selection.select_all ();
        }

        public void clear_selection () {
            selection.unselect_all ();
        }

        public void refresh_visible () {
            uint n = sort_model.get_n_items ();
            if (n > 0) sort_model.items_changed (0, n, n);
            update_status ();
        }
    }
}

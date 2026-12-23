using Gtk;
using Adw;

namespace PhotoDenoise {

    public class LighttableView : Gtk.Box {
        private unowned MainWindow main_win;
        private Gtk.FlowBox flow_box;
        private Gtk.ScrolledWindow scrolled;
        private Gtk.Label folder_label;
        private Gtk.DropDown filter_profile_dd;
        private Gtk.DropDown filter_rating_dd;

        private ThreadPool<DenoiseItem>? thumb_pool;
        private uint folder_gen = 0;

        private static string[] RAW_EXTENSIONS = {
            ".arw", ".cr2", ".cr3", ".nef", ".raf", ".orf", ".rw2", ".dng", ".pef", ".srw"
        };

        public LighttableView (MainWindow win) {
            Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
            this.main_win = win;

            try {
                thumb_pool = new ThreadPool<DenoiseItem>.with_owned_data ((item) => {
                    decode_thumbnail_worker (item);
                }, 2, false);
            } catch (Error e) {
                warning ("Nelze vytvořit ThreadPool: %s", e.message);
            }

            setup_ui ();
        }

        private void setup_ui () {
            var toolbar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            toolbar.margin_start = 12;
            toolbar.margin_end = 12;
            toolbar.margin_top = 8;
            toolbar.margin_bottom = 8;

            folder_label = new Gtk.Label ("No folder selected");
            folder_label.add_css_class ("heading");
            folder_label.ellipsize = Pango.EllipsizeMode.START;
            folder_label.hexpand = true;
            folder_label.halign = Gtk.Align.START;
            toolbar.append (folder_label);

            filter_profile_dd = new Gtk.DropDown.from_strings ({ "All Photos", "Calibrated", "Uncalibrated" });
            filter_profile_dd.notify["selected"].connect (() => rebuild_grid ());
            toolbar.append (filter_profile_dd);

            filter_rating_dd = new Gtk.DropDown.from_strings ({
                "All Ratings", "Unrated (0)", "1+ ★", "2+ ★", "3+ ★", "4+ ★", "5 ★", "Rejected (✕)"
            });
            filter_rating_dd.notify["selected"].connect (() => rebuild_grid ());
            toolbar.append (filter_rating_dd);

            var btn_sel_all = new Gtk.Button.with_label ("Select All");
            btn_sel_all.add_css_class ("flat");
            btn_sel_all.tooltip_text = "Select all visible images for export (Ctrl+A)";
            btn_sel_all.clicked.connect (() => flow_box.select_all ());
            toolbar.append (btn_sel_all);

            var btn_sel_none = new Gtk.Button.with_label ("Deselect All");
            btn_sel_none.add_css_class ("flat");
            btn_sel_none.clicked.connect (() => flow_box.unselect_all ());
            toolbar.append (btn_sel_none);

            append (toolbar);
            append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));

            scrolled = new Gtk.ScrolledWindow ();
            scrolled.vexpand = true;
            scrolled.hexpand = true;

            flow_box = new Gtk.FlowBox ();
            flow_box.valign = Gtk.Align.START;
            flow_box.halign = Gtk.Align.START;
            flow_box.max_children_per_line = 16;
            flow_box.selection_mode = Gtk.SelectionMode.MULTIPLE;
            flow_box.activate_on_single_click = false;
            flow_box.column_spacing = 6;
            flow_box.row_spacing = 6;
            flow_box.margin_top = 10;
            flow_box.margin_bottom = 10;
            flow_box.margin_start = 12;
            flow_box.margin_end = 12;
            flow_box.homogeneous = true;

            flow_box.selected_children_changed.connect (() => {
                sync_selection_to_items ();
            });

            flow_box.child_activated.connect ((child) => {
                var item = child.get_data<DenoiseItem> ("item");
                if (item != null) {
                    main_win.open_in_darkroom (item);
                }
            });

            scrolled.set_child (flow_box);
            append (scrolled);
        }
        private void sync_selection_to_items () {
            uint n = main_win.items_store.get_n_items ();
            for (uint i = 0; i < n; i++) {
                ((DenoiseItem) main_win.items_store.get_item (i)).selected_for_export = false;
            }
            flow_box.selected_foreach ((fb, child) => {
                var item = child.get_data<DenoiseItem> ("item");
                if (item != null) item.selected_for_export = true;
            });
            main_win.update_export_counter ();
        }

        public void choose_folder () {
            var dialog = new Gtk.FileDialog ();
            dialog.title = "Select Folder with RAW Images";
            dialog.select_folder.begin (main_win, null, (obj, res) => {
                try {
                    var folder = dialog.select_folder.end (res);
                    if (folder != null) {
                        load_folder (folder.get_path ());
                    }
                } catch (Error e) {}
            });
        }

        public void load_folder (string dir_path) {
            if (main_win.main_stack != null) main_win.main_stack.set_visible_child_name ("lighttable");
            if (main_win.detail_view != null) main_win.detail_view.clear ();
            folder_gen++;
            main_win.current_folder = dir_path;
            folder_label.label = dir_path;
            main_win.items_store.remove_all ();
            main_win.save_settings ();

            try {
                var dir = Dir.open (dir_path, 0);
                string? name = null;
                var files = new GenericArray<string> ();
                while ((name = dir.read_name ()) != null) {
                    if (name.has_prefix (".")) continue;
                    string lower = name.down ();
                    foreach (var ext in RAW_EXTENSIONS) {
                        if (lower.has_suffix (ext)) {
                            files.add (Path.build_filename (dir_path, name));
                            break;
                        }
                    }
                }
                files.sort (strcmp);

                for (int i = 0; i < files.length; i++) {
                    var item = new DenoiseItem (files[i]);
                    item.has_calibration_profile = main_win.has_profile_for_camera (item.camera_model);
                    item.has_onnx_profile = main_win.has_onnx_for_camera (item.camera_model);
                    main_win.items_store.append (item);
                }
            } catch (Error e) {
                warning ("Chyba při čtení složky: %s", e.message);
            }

            main_win.update_export_counter ();
            rebuild_grid ();
        }

        private bool passes_filter (DenoiseItem item) {
            uint pf = (filter_profile_dd != null) ? filter_profile_dd.selected : 0;
            if (pf == 1 && !item.has_calibration_profile) return false;
            if (pf == 2 && item.has_calibration_profile) return false;

            uint rf = (filter_rating_dd != null) ? filter_rating_dd.selected : 0;
            if (rf == 1 && item.rating != 0) return false;
            if (rf == 2 && item.rating < 1) return false;
            if (rf == 3 && item.rating < 2) return false;
            if (rf == 4 && item.rating < 3) return false;
            if (rf == 5 && item.rating < 4) return false;
            if (rf == 6 && item.rating < 5) return false;
            if (rf == 7 && item.rating != -1) return false;
            return true;
        }

        public void rebuild_grid () {
            flow_box.unselect_all ();
            flow_box.remove_all ();

            uint n = main_win.items_store.get_n_items ();
            for (uint i = 0; i < n; i++) {
                var item = (DenoiseItem) main_win.items_store.get_item (i);
                if (!passes_filter (item)) continue;

                var fbc = create_card_child (item);
                flow_box.append (fbc);
                if (item.selected_for_export) {
                    flow_box.select_child (fbc);
                }
            }
            sync_selection_to_items ();
        }
        private Gtk.FlowBoxChild create_card_child (DenoiseItem item) {
            var card = new Gtk.Box (Gtk.Orientation.VERTICAL, 3);
            card.width_request = 210;
            card.height_request = 212;
            card.hexpand = false;
            card.vexpand = false;
            card.halign = Gtk.Align.CENTER;
            card.valign = Gtk.Align.START;
            card.margin_top = 6;
            card.margin_bottom = 4;
            card.margin_start = 2;
            card.margin_end = 2;

            // Pevný slot 198x136 px přesně jako v PhotoLabu
            var pic_frame = new Gtk.Overlay ();
            var bg_slot = new Gtk.DrawingArea ();
            bg_slot.set_size_request (198, 136);
            pic_frame.set_child (bg_slot);

            var pic = new Gtk.Picture ();
            pic.set_size_request (198, 136);
            pic.halign = Gtk.Align.CENTER;
            pic.valign = Gtk.Align.CENTER;
            pic.can_shrink = true;
            pic.content_fit = Gtk.ContentFit.CONTAIN;
            pic_frame.add_overlay (pic);

            if (item.cached_thumbnail != null) {
                pic.paintable = item.cached_thumbnail;
            } else {
                item.notify["cached-thumbnail"].connect (() => {
                    if (item.cached_thumbnail != null) {
                        pic.paintable = item.cached_thumbnail;
                    }
                });
                uint cur_g = folder_gen;
                item.set_data<uint> ("fgen", cur_g);
                if (thumb_pool != null) {
                    try { thumb_pool.add (item); } catch (Error e) {}
                }
            }

            // Hvězdičky / Rejected uprostřed
            var rw = new RatingWidget (item.rating);
            rw.halign = Gtk.Align.CENTER;
            rw.rating_changed.connect ((new_r) => {
                item.rating = new_r;
                if (filter_rating_dd.selected != 0) rebuild_grid ();
            });

            // Štítky: ISO + Profil + Exportováno
            var badges = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
            badges.halign = Gtk.Align.CENTER;

            var iso_lbl = new Gtk.Label (@"ISO $(item.iso)");
            iso_lbl.add_css_class ("caption");
            iso_lbl.add_css_class ("dim-label");
            badges.append (iso_lbl);

            var cal_lbl = new Gtk.Label (item.has_onnx_profile ? "AI ONNX" : (item.has_calibration_profile ? "Profile OK" : "No Profile"));
            cal_lbl.add_css_class (item.has_calibration_profile ? "badge-calibrated" : "badge-uncalibrated");
            badges.append (cal_lbl);

            if (item.is_exported) {
                var exp_lbl = new Gtk.Label ("DNG ✓");
                exp_lbl.add_css_class ("badge-exported");
                badges.append (exp_lbl);
            }

            // Název souboru
            var lbl_name = new Gtk.Label (item.filename);
            lbl_name.ellipsize = Pango.EllipsizeMode.MIDDLE;
            lbl_name.add_css_class ("caption");
            lbl_name.max_width_chars = 24;

            card.append (pic_frame);
            card.append (rw);
            card.append (badges);
            card.append (lbl_name);

            var fbc = new Gtk.FlowBoxChild ();
            fbc.set_child (card);
            fbc.set_data<DenoiseItem> ("item", item);
            fbc.set_data<RatingWidget> ("rw", rw);
            return fbc;
        }

        private void decode_thumbnail_worker (DenoiseItem item) {
            if (item.cached_thumbnail != null || item.get_data<uint> ("fgen") != folder_gen) return;
            int len = 0;
            int flip = 0;
            uint8* raw_buf = PDEngine.extract_thumbnail (item.path, out len, out flip);
            if (raw_buf != null && len > 0) {
                uint8[] data = new uint8[len];
                Memory.copy (data, raw_buf, len);
                PDEngine.free_buffer (raw_buf);

                try {
                    var stream = new MemoryInputStream.from_data (data);
                    var pb = new Gdk.Pixbuf.from_stream_at_scale (stream, 280, 280, true);
                    Gdk.Pixbuf rotated = pb;
                    if (flip == 3) rotated = pb.rotate_simple (Gdk.PixbufRotation.UPSIDEDOWN) ?? pb;
                    else if (flip == 5) rotated = pb.rotate_simple (Gdk.PixbufRotation.COUNTERCLOCKWISE) ?? pb;
                    else if (flip == 6) rotated = pb.rotate_simple (Gdk.PixbufRotation.CLOCKWISE) ?? pb;

                    var tex = Gdk.Texture.for_pixbuf (rotated);
                    Idle.add (() => {
                        item.cached_thumbnail = tex;
                        return false;
                    });
                } catch (Error e) {}
            }
        }

        public DenoiseItem[] get_selected_items () {
            DenoiseItem[] res = {};
            flow_box.selected_foreach ((fb, child) => {
                var item = child.get_data<DenoiseItem> ("item");
                if (item != null) res += item;
            });
            return res;
        }

        public bool handle_key (uint keyval, Gdk.ModifierType state) {
            if ((state & Gdk.ModifierType.CONTROL_MASK) != 0 && (keyval == Gdk.Key.a || keyval == Gdk.Key.A)) {
                flow_box.select_all ();
                return true;
            }

            int rnum = -1;
            if (keyval == Gdk.Key.@0 || keyval == Gdk.Key.KP_0) rnum = 0;
            else if (keyval == Gdk.Key.@1 || keyval == Gdk.Key.KP_1) rnum = 1;
            else if (keyval == Gdk.Key.@2 || keyval == Gdk.Key.KP_2) rnum = 2;
            else if (keyval == Gdk.Key.@3 || keyval == Gdk.Key.KP_3) rnum = 3;
            else if (keyval == Gdk.Key.@4 || keyval == Gdk.Key.KP_4) rnum = 4;
            else if (keyval == Gdk.Key.@5 || keyval == Gdk.Key.KP_5) rnum = 5;
            bool is_rej = (keyval == Gdk.Key.r || keyval == Gdk.Key.R);

            if (rnum == -1 && !is_rej) return false;

            var sel_children = flow_box.get_selected_children ();
            if (sel_children == null) return false;

            foreach (var child in sel_children) {
                var item = child.get_data<DenoiseItem> ("item");
                var rw = child.get_data<RatingWidget> ("rw");
                if (item == null) continue;

                if (is_rej) {
                    item.rating = (item.rating == -1) ? 0 : -1;
                } else if (rnum == 0) {
                    item.rating = (item.rating == 0) ? 1 : 0;
                } else {
                    item.rating = rnum;
                }

                if (rw != null) {
                    rw.rating = item.rating;
                }
            }

            if (filter_rating_dd != null && filter_rating_dd.selected != 0) {
                rebuild_grid ();
            }
            return true;
        }

        public void focus_item (DenoiseItem? target) {
            if (target == null) return;
            Gtk.Widget? child = flow_box.get_first_child ();
            while (child != null) {
                var fb_child = child as Gtk.FlowBoxChild;
                if (fb_child != null) {
                    var it = fb_child.get_data<DenoiseItem> ("item");
                    if (it != null && it.path == target.path) {
                        flow_box.unselect_all ();
                        flow_box.select_child (fb_child);
                        fb_child.grab_focus ();
                        Timeout.add (50, () => {
                            Graphene.Rect bounds;
                            if (fb_child.compute_bounds (flow_box, out bounds)) {
                                var vadj = scrolled.get_vadjustment ();
                                double view_h = vadj.get_page_size ();
                                double target_y = bounds.origin.y - (view_h - bounds.size.height) * 0.5;
                                vadj.set_value (target_y.clamp (0.0, double.max (0.0, vadj.upper - view_h)));
                            }
                            return false;
                        });
                        break;
                    }
                }
                child = child.get_next_sibling ();
            }
        }

        public void open_export_dialog () {
            var sel = get_selected_items ();
            if (sel.length == 0) return;
            var dlg = new ExportDialog (main_win, sel);
            dlg.present ();
        }
    }
}

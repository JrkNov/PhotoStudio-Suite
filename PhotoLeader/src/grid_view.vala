using Gtk;
using Adw;

private class ThumbTask {
    public MediaItem item;
    public Gtk.ListItem list_item;
    public Gtk.Image pic;
    public Cancellable cancel;
    public uint bind_gen;
    public string key;
}

public class LibraryGridView : Box {
    private Gtk.GridView grid_view;
    private GLib.ListStore store;
    private Gtk.MultiSelection selection_model;
    private Label lbl_status;
    private ProgressBar progress_bar;

    private MediaItem[] items = {};
    private uint load_generation = 0;
    public bool is_scanning = false;
    public int64 pending_select_photo_id = 0;
    public int pending_select_index = -1;
    private static Mutex exiv_mutex = Mutex ();
    private ThreadPool<ThumbTask> thumb_pool;
    private int active_thumb_jobs = 0;
    private int batch_thumb_total = 0;
    private string cache_base_dir;
    private HashTable<string, Gdk.Texture> mem_thumb_cache;

    public signal void selection_changed (MediaItem[] selected_items);
    public signal void item_rating_clicked (MediaItem item, int new_rating);
    public signal void open_with_requested ();
    public signal void add_to_album_requested ();
    public signal void copy_to_folder_requested ();
    public signal void move_to_folder_requested ();
    public signal void single_rename_requested ();
    public signal void rename_requested ();
    public signal void print_requested ();
    public signal void delete_requested ();
    public signal void item_activated (MediaItem[] all_items, int index);
    public signal void folder_loaded (MediaItem[] all_items);

    public LibraryGridView () {
        Object (orientation: Orientation.VERTICAL, spacing: 0);

        cache_base_dir = Path.build_filename (Environment.get_user_cache_dir (), "photoleader", "thumbs");
        DirUtils.create_with_parents (cache_base_dir, 0755);
        mem_thumb_cache = new HashTable<string, Gdk.Texture> (str_hash, str_equal);
        try {
            thumb_pool = new ThreadPool<ThumbTask>.with_owned_data ((task) => {
                process_thumb_task (task);
            }, 4, false);
        } catch (Error e) {}

        var scroll = new ScrolledWindow ();
        scroll.set_policy (PolicyType.NEVER, PolicyType.AUTOMATIC);
        scroll.hexpand = true;
        scroll.vexpand = true;

        store = new GLib.ListStore (typeof (MediaItem));
        selection_model = new Gtk.MultiSelection (store);

        var factory = new Gtk.SignalListItemFactory ();
        factory.setup.connect ((obj) => {
            var list_item = (Gtk.ListItem) obj;
            var card = new Box (Orientation.VERTICAL, 2);
            card.margin_top = 3;
            card.margin_bottom = 3;
            card.margin_start = 1;
            card.margin_end = 1;

            var overlay = new Overlay ();
            var pic = new Image ();
            pic.pixel_size = 245;
            overlay.set_child (pic);

            var badges = new DrawingArea ();
            badges.can_target = true;
            badges.has_tooltip = true;
            badges.query_tooltip.connect ((x, y, keyboard_mode, tooltip) => {
                var item = list_item.get_item () as MediaItem;
                if (item == null || y > 26) return false;
                int w = badges.get_width ();
                double rx = w - 8.0;
                if (item.has_gps) {
                    if (x >= rx - 16.0 && x <= rx + 4.0) {
                        char[] b1 = new char[double.DTOSTR_BUF_SIZE];
                        char[] b2 = new char[double.DTOSTR_BUF_SIZE];
                        tooltip.set_text (@"GPS: $(item.latitude.format (b1, "%.5f")), $(item.longitude.format (b2, "%.5f"))");
                        return true;
                    }
                    rx -= 19.0;
                }
                if (item.tag_count > 0 && x >= rx - 18.0 && x <= rx + 2.0) {
                    string[] ft; string[] ht;
                    PhotoDatabase.get_default ().get_xmp_tag_arrays (item.id, out ft, out ht);
                    if (ht.length > 0) {
                        string[] lines = {};
                        foreach (string h in ht) lines += h.replace ("|", "/");
                        tooltip.set_text (string.joinv ("\n", lines));
                        return true;
                    }
                }
                return false;
            });
            overlay.add_overlay (badges);

            var lbl_name = new Label (null);
            lbl_name.max_width_chars = 24;
            lbl_name.ellipsize = Pango.EllipsizeMode.END;

            var lbl_sub = new Label (null);

            card.append (overlay);
            card.append (lbl_name);
            card.append (lbl_sub);

            var rmb = new GestureClick ();
            rmb.button = 3;
            rmb.pressed.connect ((n_press, x, y) => {
                uint pos = list_item.position;
                if (pos < items.length) {
                    if (!selection_model.is_selected (pos)) {
                        selection_model.select_item (pos, true);
                    }
                    var menu_model = new GLib.Menu ();
                    var sec_view = new GLib.Menu ();
                    sec_view.append ("Open in Detail View", "card.detail");
                    sec_view.append ("Open Selected With...", "card.open_with");
                    menu_model.append_section (null, sec_view);

                    var sec_out = new GLib.Menu ();
                    sec_out.append ("Add Selected to Album...", "card.add_album");
                    sec_out.append ("Copy Selected to Folder...", "card.copy_folder");
                    sec_out.append ("Rename File...", "card.single_rename");
                    sec_out.append ("Batch Rename Selected...", "card.rename_sel");
                    sec_out.append ("Move Selected to Folder...", "card.move_folder");
                    sec_out.append ("Print Selected via PhotoPrint", "card.print");
                    menu_model.append_section (null, sec_out);

                    var sec_del = new GLib.Menu ();
                    sec_del.append ("Delete Selected Photos...", "card.delete");
                    menu_model.append_section (null, sec_del);

                    var act_group = new SimpleActionGroup ();
                    var act_det = new SimpleAction ("detail", null);
                    act_det.activate.connect (() => { if (pos < items.length) item_activated (items, (int) pos); });
                    act_group.add_action (act_det);

                    var act_ow = new SimpleAction ("open_with", null);
                    act_ow.activate.connect (() => open_with_requested ());
                    act_group.add_action (act_ow);

                    var act_alb = new SimpleAction ("add_album", null);
                    act_alb.activate.connect (() => add_to_album_requested ());
                    act_group.add_action (act_alb);

                    var act_cpy = new SimpleAction ("copy_folder", null);
                    act_cpy.activate.connect (() => copy_to_folder_requested ());
                    act_group.add_action (act_cpy);

                    var act_sren = new SimpleAction ("single_rename", null);
                    act_sren.activate.connect (() => single_rename_requested ());
                    act_group.add_action (act_sren);

                    var act_ren = new SimpleAction ("rename_sel", null);
                    act_ren.activate.connect (() => rename_requested ());
                    act_group.add_action (act_ren);

                    var act_mov = new SimpleAction ("move_folder", null);
                    act_mov.activate.connect (() => move_to_folder_requested ());
                    act_group.add_action (act_mov);

                    var act_prt = new SimpleAction ("print", null);
                    act_prt.activate.connect (() => print_requested ());
                    act_group.add_action (act_prt);

                    var act_del = new SimpleAction ("delete", null);
                    act_del.activate.connect (() => delete_requested ());
                    act_group.add_action (act_del);

                    var pop = new PopoverMenu.from_model (menu_model);
                    pop.insert_action_group ("card", act_group);
                    pop.set_data<SimpleActionGroup> ("ag", act_group);
                    pop.set_parent (card);
                    pop.has_arrow = false;
                    Gdk.Rectangle rect = { (int) x, (int) y, 1, 1 };
                    pop.set_pointing_to (rect);
                    pop.closed.connect (() => {
                        Idle.add (() => {
                            if (pop.get_parent () != null) pop.unparent ();
                            return false;
                        });
                    });
                    pop.popup ();
                }
            });
            card.add_controller (rmb);

            list_item.set_child (card);
        });

        factory.bind.connect ((obj) => {
            var list_item = (Gtk.ListItem) obj;
            var m = (MediaItem) list_item.get_item ();
            var card = (Box) list_item.get_child ();
            var overlay = (Overlay) card.get_first_child ();
            var pic = (Image) overlay.get_first_child ();
            var badges = (DrawingArea) pic.get_next_sibling ();
            var lbl_name = (Label) overlay.get_next_sibling ();
            var lbl_sub = (Label) lbl_name.get_next_sibling ();

            m.card_widget = card;
            m.badge_area = badges;

            badges.set_draw_func ((area, cr, w, h) => {
                draw_card_badges (cr, w, h, m);
            });
            var star_click = badges.get_data<GestureClick?> ("star_click");
            if (star_click == null) {
                star_click = new GestureClick ();
                star_click.set_button (1);
                star_click.set_propagation_phase (PropagationPhase.CAPTURE);
                badges.add_controller (star_click);
                badges.set_data<GestureClick?> ("star_click", star_click);
            }
            badges.set_data<MediaItem?> ("bound_item", m);
            if (!badges.get_data<bool> ("star_wired")) {
                badges.set_data<bool> ("star_wired", true);
                star_click.pressed.connect ((n_press, x, y) => {
                    int w = badges.get_width ();
                    int h = badges.get_height ();
                    if (y < h - 24.0) return;
                    double spacing = 15.0;
                    double total_w = 4.0 * spacing;
                    double start_x = w / 2.0 - total_w / 2.0;
                    if (x < start_x - 10.0 || x > start_x + total_w + 10.0) return;
                    int clicked_star = ((int) Math.round ((x - start_x) / spacing) + 1).clamp (1, 5);
                    var it = badges.get_data<MediaItem?> ("bound_item");
                    if (it != null) {
                        star_click.set_state (EventSequenceState.CLAIMED);
                        int next_r = (it.rating == clicked_star) ? 0 : clicked_star;
                        item_rating_clicked (it, next_r);
                    }
                });
            }
            badges.queue_draw ();

            lbl_name.set_markup (@"<span size='80%' weight='bold'>$(Markup.escape_text (m.get_display_filename ()))</span>");
            if (m.width > 0 && m.height > 0) {
                lbl_sub.set_markup (@"<span size='75%' alpha='70%'>$(m.width)×$(m.height)</span>");
                lbl_sub.visible = true;
            } else {
                lbl_sub.visible = false;
            }

            string key = get_versioned_cache_key (m);
            var cached_tex = (key != "") ? mem_thumb_cache.lookup (key) : null;
            if (cached_tex != null) {
                pic.set_from_paintable (cached_tex);
                list_item.set_data<Cancellable?> ("thumb_cancel", null);
            } else {
                pic.icon_name = "image-missing";
                var cancel = new Cancellable ();
                uint bind_gen = load_generation;
                list_item.set_data<Cancellable?> ("thumb_cancel", cancel);

                Timeout.add (45, () => {
                    if (cancel.is_cancelled () || bind_gen != load_generation) return false;
                    var task = new ThumbTask ();
                    task.item = m;
                    task.list_item = list_item;
                    task.pic = pic;
                    task.cancel = cancel;
                    task.bind_gen = bind_gen;
                    task.key = key;

                    active_thumb_jobs++;
                    if (active_thumb_jobs > batch_thumb_total) batch_thumb_total = active_thumb_jobs;
                    update_thumb_progress_ui ();

                    try {
                        thumb_pool.add (task);
                    } catch (Error e) {
                        active_thumb_jobs = int.max (0, active_thumb_jobs - 1);
                        update_thumb_progress_ui ();
                    }
                    return false;
                });
            }
        });

        factory.unbind.connect ((obj) => {
            var list_item = (Gtk.ListItem) obj;
            var cancel = list_item.get_data<Cancellable?> ("thumb_cancel");
            if (cancel != null) {
                cancel.cancel ();
                list_item.set_data<Cancellable?> ("thumb_cancel", null);
            }
            var m = list_item.get_item () as MediaItem;
            if (m != null) {
                m.badge_area = null;
                m.card_widget = null;
            }
        });

        var gcss = new CssProvider ();
        gcss.load_from_string ("gridview.photoleader-grid > child:focus { outline: none; }");
        var gdisp = Gdk.Display.get_default ();
        if (gdisp != null) Gtk.StyleContext.add_provider_for_display (gdisp, gcss, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
        grid_view = new Gtk.GridView (selection_model, factory);
        grid_view.add_css_class ("photoleader-grid");
        grid_view.min_columns = 2;
        grid_view.max_columns = 25;
        grid_view.single_click_activate = false;
        grid_view.margin_top = 6;
        grid_view.margin_bottom = 6;
        grid_view.margin_start = 6;
        grid_view.margin_end = 6;

        var grid_keys = new EventControllerKey ();
        grid_keys.set_propagation_phase (PropagationPhase.CAPTURE);
        grid_keys.key_pressed.connect ((keyval, keycode, state) => {
            if ((state & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.ALT_MASK)) != 0) return false;
            if (keyval == Gdk.Key.space) {
                move_selection (1);
                return true;
            } else if (keyval == Gdk.Key.BackSpace) {
                move_selection (-1);
                return true;
            }
            return false;
        });
        grid_view.add_controller (grid_keys);

        scroll.set_child (grid_view);
        this.append (scroll);
        this.append (new Separator (Orientation.HORIZONTAL));

        var status_bar = new Box (Orientation.HORIZONTAL, 10);
        status_bar.margin_top = 4;
        status_bar.margin_bottom = 4;
        status_bar.margin_start = 10;
        status_bar.margin_end = 10;

        lbl_status = new Label ("Ready");
        lbl_status.halign = Align.START;
        lbl_status.hexpand = true;
        lbl_status.add_css_class ("dim-label");

        progress_bar = new ProgressBar ();
        progress_bar.width_request = 180;
        progress_bar.valign = Align.CENTER;
        progress_bar.visible = false;

        status_bar.append (lbl_status);
        status_bar.append (progress_bar);
        this.append (status_bar);

        selection_model.selection_changed.connect ((pos, n_items) => {
            update_status_summary ();
            selection_changed (get_selected_items ());
        });

        grid_view.activate.connect ((pos) => {
            if (pos < items.length) {
                item_activated (items, (int) pos);
            }
        });
    }

    public MediaItem[] get_items () { return items; }

    public void move_selection_row (int row_delta) {
        int cols = 1;
        int gw = grid_view.get_width ();
        Widget? first_cell = grid_view.get_first_child ();
        if (first_cell != null && first_cell.get_width () > 20) {
            cols = int.max (1, (int) Math.floor ((double) gw / (double) first_cell.get_width ()));
        } else {
            cols = int.max (1, (gw + 10) / 225);
        }
        move_selection (row_delta * cols);
    }

    public void move_selection (int delta) {
        if (items.length == 0) return;
        uint cur = 0;
        var bitset = selection_model.get_selection ();
        if (!bitset.is_empty ()) cur = bitset.get_minimum ();
        uint next = (uint) ((int) cur + delta).clamp (0, items.length - 1);
        selection_model.select_item (next, true);
        grid_view.scroll_to (next, Gtk.ListScrollFlags.FOCUS, null);
    }

    public void activate_selected () {
        var bitset = selection_model.get_selection ();
        if (!bitset.is_empty ()) {
            uint idx = bitset.get_minimum ();
            if (idx < items.length) item_activated (items, (int) idx);
        }
    }

    public void select_and_scroll_to (int index) {
        if (index < 0 || index >= items.length) return;
        uint u = (uint) index;
        selection_model.select_item (u, true);
        grid_view.scroll_to (u, Gtk.ListScrollFlags.FOCUS | Gtk.ListScrollFlags.SELECT, null);
        grid_view.grab_focus ();
    }

    public void select_by_items (MediaItem[] target_items) {
        if (items.length == 0 || target_items.length == 0) return;
        int first_pos = -1;
        for (int i = 0; i < items.length; i++) {
            string p_i = items[i].get_primary_path ();
            foreach (var t in target_items) {
                if ((items[i].id > 0 && items[i].id == t.id) || (p_i != "" && p_i == t.get_primary_path ())) {
                    selection_model.select_item ((uint) i, first_pos == -1);
                    if (first_pos == -1) first_pos = i;
                    break;
                }
            }
        }
        if (first_pos >= 0) {
            uint u = (uint) first_pos;
            var sflags = (target_items.length <= 1)
                ? (Gtk.ListScrollFlags.FOCUS | Gtk.ListScrollFlags.SELECT)
                : Gtk.ListScrollFlags.FOCUS;
            Idle.add (() => {
                if (u < items.length) {
                    grid_view.scroll_to (u, sflags, null);
                    grid_view.grab_focus ();
                }
                return false;
            });
        }
    }

    public void focus_grid () {
        if (items.length == 0) return;
        if (selection_model.get_selection ().is_empty ()) selection_model.select_item (0, true);
        grid_view.grab_focus ();
    }

    public void select_all () {
        if (items.length == 0) return;
        selection_model.select_all ();
        grid_view.grab_focus ();
    }

    public int get_first_selected_index () {
        var bitset = selection_model.get_selection ();
        if (bitset.get_size () == 0) return 0;
        return (int) bitset.get_nth (0);
    }

    public MediaItem[] get_all_items () { uint n = store.get_n_items (); MediaItem[] r = new MediaItem[n]; for (uint i = 0; i < n; i++) r[i] = (MediaItem) store.get_item (i); return r; }

    public MediaItem[] get_selected_items () {
        MediaItem[] sel = {};
        var bitset = selection_model.get_selection ();
        uint64 size = bitset.get_size ();
        for (uint64 i = 0; i < size; i++) {
            uint idx = bitset.get_nth ((uint) i);
            if (idx < items.length) sel += items[idx];
        }
        return sel;
    }

    private void clear_grid () {
        items = {};
        store.remove_all ();
    }

    public void load_folders_multi (string[] folder_paths, int min_rating = 0, bool only_unrated = false, bool recursive = false) {
        load_generation++;
        uint current_gen = load_generation;
        clear_grid ();
        lbl_status.label = @"Loading $(folder_paths.length) selected folders...";
        progress_bar.visible = true;
        progress_bar.fraction = 0.2;
        string[] copy_paths = {};
        foreach (string p in folder_paths) copy_paths += p;

        new Thread<void> ("multi-folder-scanner", () => {
            var db = PhotoDatabase.get_default ();
            var all = new GenericArray<MediaItem> ();
            var seen = new GenericSet<int64?> (int64_hash, int64_equal);
            foreach (string fp in copy_paths) {
                MediaItem[] part = recursive
                    ? db.get_folder_items_recursive (fp, min_rating, only_unrated)
                    : db.query_folder (fp, min_rating, only_unrated);
                foreach (var it in part) {
                    int64? k = it.id;
                    if (!seen.contains (k)) {
                        seen.add (k);
                        all.add (it);
                    }
                }
            }
            all.sort ((a, b) => {
                int sm = AppConfig.get_default ().sort_mode;
                string na = a.get_display_filename ().down ();
                string nb = b.get_display_filename ().down ();
                if (sm == 2) return strcmp (na, nb);
                if (sm == 3 && a.rating != b.rating) return (b.rating - a.rating);
                if (a.capture_date != b.capture_date) {
                    if (a.capture_date == "") return 1;
                    if (b.capture_date == "") return -1;
                    int cmp_d = strcmp (a.capture_date, b.capture_date);
                    return (sm == 1) ? -cmp_d : cmp_d;
                }
                return (sm == 1) ? strcmp (nb, na) : strcmp (na, nb);
            });
            MediaItem[] combined = new MediaItem[all.length];
            for (int i = 0; i < all.length; i++) combined[i] = all[i];
            feed_items_to_ui (combined, current_gen, "No photos matching filter in selected folders.");
        });
    }

    public void load_folder (string folder_path, int min_rating = 0, bool only_unrated = false, bool recursive = false, bool force_disk_sync = false) {
        load_generation++;
        uint current_gen = load_generation;
        clear_grid ();
        lbl_status.label = "Loading from SSD catalog...";
        progress_bar.visible = true;
        progress_bar.fraction = 0.2;

        is_scanning = true;
        new Thread<void> ("leader-scanner", () => {
            var db = PhotoDatabase.get_default ();
            MediaItem[] cached_items = recursive
                ? db.get_folder_items_recursive (folder_path, min_rating, only_unrated)
                : db.query_folder (folder_path, min_rating, only_unrated);

            // Pokud v DB uz zaznamy jsou (nebo existuji bez ohledu na filtr) a neni vynucen F5 rescan, HDD vubec nebudime!
            MediaItem[] any_in_db = recursive
                ? db.get_folder_items_recursive (folder_path, 0, false)
                : db.query_folder (folder_path, 0, false);

            if (!force_disk_sync && any_in_db.length > 0) {
                feed_items_to_ui (cached_items, current_gen, "No photos matching filter in this folder.");
                if (recursive) {
                    is_scanning = false;
                    return;
                }
                // U konkretni otevrene slozky potichu dosynchronizujeme disk na pozadi (automaticke F5 bez cekani)
                sync_folder_to_db (folder_path, current_gen);
                is_scanning = false;
                if (current_gen != load_generation) return;
                MediaItem[] fresh_items = db.query_folder (folder_path, min_rating, only_unrated);
                bool paths_changed = (fresh_items.length != cached_items.length);
                if (!paths_changed) {
                    for (int i = 0; i < cached_items.length; i++) {
                        if (cached_items[i].has_gps != fresh_items[i].has_gps ||
                            cached_items[i].tag_count != fresh_items[i].tag_count ||
                            cached_items[i].rating != fresh_items[i].rating) {
                            paths_changed = true;
                            break;
                        }
                    }
                }
                if (!paths_changed) {
                    for (int i = 0; i < cached_items.length; i++) {
                        if ((cached_items[i].jpeg_path ?? "") != (fresh_items[i].jpeg_path ?? "") ||
                            (cached_items[i].raw_path ?? "") != (fresh_items[i].raw_path ?? "")) {
                            paths_changed = true;
                            break;
                        }
                    }
                }
                if (paths_changed) {
                    feed_items_to_ui (fresh_items, current_gen, "No photos matching filter in this folder.");
                } else {
                    // Aktualizujeme metadata a rozmery v pameti + prekreslime bunky (zachyti i prepsany export z PhotoLab)
                    for (int i = 0; i < cached_items.length && i < fresh_items.length; i++) {
                        cached_items[i].id = fresh_items[i].id;
                        cached_items[i].width = fresh_items[i].width;
                        cached_items[i].height = fresh_items[i].height;
                        cached_items[i].rating = fresh_items[i].rating;
                        cached_items[i].tag_count = fresh_items[i].tag_count;
                        cached_items[i].has_gps = fresh_items[i].has_gps;
                        cached_items[i].latitude = fresh_items[i].latitude;
                        cached_items[i].longitude = fresh_items[i].longitude;
                        cached_items[i].exif_summary = fresh_items[i].exif_summary;
                        cached_items[i].camera_model = fresh_items[i].camera_model;
                        cached_items[i].lens_model = fresh_items[i].lens_model;
                        cached_items[i].capture_date = fresh_items[i].capture_date;
                    }
                    Idle.add (() => {
                        if (current_gen != load_generation) return false;
                        foreach (var it in cached_items) {
                            if (it.badge_area != null) it.badge_area.queue_draw ();
                            if (it.card_widget != null) it.card_widget.queue_draw ();
                        }
                        var sel = get_selected_items ();
                        if (sel.length > 0) selection_changed (sel);
                        return false;
                    });
                }
                return;
            }

            Idle.add (() => {
                if (current_gen == load_generation) lbl_status.label = recursive ? "Indexing folder & subfolders from disk..." : "Indexing folder from disk...";
                return false;
            });

            if (recursive) {
                string[] dirs = { folder_path };
                int idx = 0;
                while (idx < dirs.length) {
                    if (current_gen != load_generation) return;
                    string cur = dirs[idx++];
                    sync_folder_to_db (cur, current_gen);
                    try {
                        var d = Dir.open (cur, 0);
                        string? name = null;
                        while ((name = d.read_name ()) != null) {
                            if (name.has_prefix (".")) continue;
                            string full = Path.build_filename (cur, name);
                            if (FileUtils.test (full, FileTest.IS_DIR)) dirs += full;
                        }
                    } catch (Error e) {}
                }
            } else {
                sync_folder_to_db (folder_path, current_gen);
            }

            if (current_gen != load_generation) return;
            MediaItem[] fresh_items = recursive
                ? db.get_folder_items_recursive (folder_path, min_rating, only_unrated)
                : db.query_folder (folder_path, min_rating, only_unrated);

            is_scanning = false;
            feed_items_to_ui (fresh_items, current_gen, "No photos matching filter in this folder.");
        });
    }

    public void load_search (string query, int min_rating = 0, bool only_unrated = false, string folder_scope = "", bool recursive = false) {
        load_generation++;
        uint current_gen = load_generation;
        clear_grid ();
        lbl_status.label = @"Searching catalog for '$query'...";
        progress_bar.visible = true;
        progress_bar.fraction = 0.2;

        new Thread<void> ("search-loader", () => {
            var db = PhotoDatabase.get_default ();
            feed_items_to_ui (db.search_catalog (query, min_rating, only_unrated, folder_scope, recursive), current_gen, @"No photos matching '$query'.");
        });
    }

    public void load_album (int64 album_id, string album_name, int min_rating = 0, bool only_unrated = false) {
        load_generation++;
        uint current_gen = load_generation;
        clear_grid ();
        lbl_status.label = @"Loading album: $album_name...";
        progress_bar.visible = true;
        progress_bar.fraction = 0.2;

        new Thread<void> ("album-loader", () => {
            var db = PhotoDatabase.get_default ();
            feed_items_to_ui (db.query_album (album_id, min_rating, only_unrated), current_gen, @"Album '$album_name' has no photos matching filter.");
        });
    }

    public void load_by_tag (int64 tag_id, string tag_path, int min_rating = 0, bool only_unrated = false, int64 second_tag_id = 0, string folder_scope = "", bool recursive = false, int64 album_scope = 0, string text_query = "") {
        load_generation++;
        uint current_gen = load_generation;
        clear_grid ();
        lbl_status.label = @"Filtering by tag: $tag_path...";
        progress_bar.visible = true;
        progress_bar.fraction = 0.2;

        new Thread<void> ("tag-loader", () => {
            var db = PhotoDatabase.get_default ();
            feed_items_to_ui (db.query_by_tag (tag_id, min_rating, only_unrated, second_tag_id, folder_scope, recursive, album_scope, text_query), current_gen, @"No photos tagged with '$tag_path' in current view.");
        });
    }

    public void set_external_progress (int done, int total, string msg) {
        if (total > 0 && done < total) {
            progress_bar.visible = true;
            progress_bar.fraction = ((double) done / (double) total).clamp (0.02, 0.99);
            lbl_status.label = @"$msg: $done / $total ($((int) (progress_bar.fraction * 100))%)";
        } else {
            progress_bar.visible = false;
            update_status_summary ();
        }
    }

    private void update_status_summary () {
        if (items.length == 0) return;
        uint64 sel_cnt = selection_model.get_selection ().get_size ();
        int64 total_cat = PhotoDatabase.get_default ().get_total_photo_count ();
        if (sel_cnt > 0) {
            lbl_status.set_markup (@"Showing: $(items.length) items  ·  <b>Selected: $sel_cnt</b>  ·  Total Catalog: $total_cat photos");
        } else {
            lbl_status.label = @"Showing: $(items.length) items  ·  Total Catalog: $total_cat photos";
        }
    }

    private void feed_items_to_ui (MediaItem[] db_items, uint current_gen, string empty_msg) {
        var safe_list = new GenericArray<MediaItem> ();
        var seen_paths = new GenericSet<string> (str_hash, str_equal);
        foreach (var item in db_items) {
            string pkey = (item.jpeg_path ?? item.raw_path ?? "");
            if (pkey != "" && seen_paths.contains (pkey)) continue;
            if (pkey != "") seen_paths.add (pkey);
            safe_list.add (item);
        }
        Idle.add (() => {
            if (current_gen != load_generation) return false;
            MediaItem[] local_items = new MediaItem[safe_list.length];
            for (int i = 0; i < safe_list.length; i++) {
                local_items[i] = safe_list[i];
            }
            items = local_items;
            store.splice (0, store.get_n_items (), (Object[]) local_items);
            progress_bar.visible = false;

            if (items.length == 0) {
                lbl_status.label = empty_msg;
                selection_changed ({});
            } else {
                update_status_summary ();
                uint target_pos = 0;
                if (pending_select_photo_id > 0) {
                    for (uint i = 0; i < store.get_n_items (); i++) {
                        var it = store.get_item (i) as MediaItem;
                        if (it != null && it.id == pending_select_photo_id) { target_pos = i; break; }
                    }
                    pending_select_photo_id = 0;
                    pending_select_index = -1;
                } else if (pending_select_index >= 0) {
                    target_pos = (uint) pending_select_index.clamp (0, (int) store.get_n_items () - 1);
                    pending_select_index = -1;
                }
                selection_model.select_item (target_pos, true);
                if (target_pos > 0) grid_view.scroll_to (target_pos, Gtk.ListScrollFlags.FOCUS | Gtk.ListScrollFlags.SELECT, null);
                folder_loaded (items);
                var root_win = this.get_root () as Gtk.Window;
                if (root_win == null || !(root_win.get_focus () is Gtk.Editable)) {
                    grid_view.grab_focus ();
                }
            }
            return false;
        });
    }

    private static bool is_editor_exported_image (string path) {
        try {
            var meta = new GExiv2.Metadata ();
            meta.open_path (path);
            string sw = (meta.try_get_tag_string ("Exif.Image.Software") ?? "").down ();
            string ct = (meta.try_get_tag_string ("Xmp.xmp.CreatorTool") ?? "").down ();
            string combined = sw + " " + ct;
            string[] editors = { "darktable", "gimp", "rawtherapee", "photoshop", "lightroom", "affinity", "krita", "digikam", "photoprint" };
            foreach (string ed in editors) {
                if (combined.contains (ed)) return true;
            }
        } catch (Error e) {}
        return false;
    }

    private void sync_folder_to_db (string folder_path, uint gen) {
        var map = new HashTable<string, MediaItem> (str_hash, str_equal);
        string[] keys = {};
        string[] raw_exts = { ".cr2", ".cr3", ".nef", ".arw", ".orf", ".rw2", ".raf", ".dng", ".pef", ".srw" };

        try {
            var dir = Dir.open (folder_path, 0);
            string? name = null;
            while ((name = dir.read_name ()) != null) {
                string lower = name.down ();
                int dot = name.last_index_of_char ('.');
                if (dot <= 0) continue;

                string base_n = name.substring (0, dot);
                string ext = lower.substring (dot);
                bool is_jpg = (ext == ".jpg" || ext == ".jpeg" || ext == ".png");
                bool is_raw = (ext in raw_exts);
                if (!is_jpg && !is_raw) continue;

                string full = Path.build_filename (folder_path, name);
                string pair_key = base_n;
                if (is_jpg) {
                    var existing = map.lookup (base_n);
                    if (existing != null && existing.raw_path != null && is_editor_exported_image (full)) {
                        pair_key = base_n + "#edited";
                    }
                } else if (is_raw) {
                    var existing = map.lookup (base_n);
                    if (existing != null && existing.jpeg_path != null && is_editor_exported_image (existing.jpeg_path)) {
                        map.remove (base_n);
                        string ed_key = base_n + "#edited";
                        existing.base_name = ed_key;
                        map.insert (ed_key, existing);
                        for (int ki = 0; ki < keys.length; ki++) {
                            if (keys[ki] == base_n) { keys[ki] = ed_key; break; }
                        }
                    }
                }

                MediaItem? m = map.lookup (pair_key);
                if (m == null) {
                    m = new MediaItem (folder_path, pair_key);
                    map.insert (pair_key, m);
                    keys += pair_key;
                }
                if (is_jpg) m.jpeg_path = full;
                else if (is_raw) m.raw_path = full;
            }
        } catch (Error e) {
            warning ("Folder scan error: %s", e.message);
            return;
        }

        var db = PhotoDatabase.get_default ();
        db.begin_transaction ();
        db.remove_missing_in_folder (folder_path, map);
        foreach (string k in keys) {
            var m = map.lookup (k);
            if (m == null) continue;
            string[] embedded_tags = {};
            int64 fsize = extract_full_metadata (m, out embedded_tags);
            db.upsert_photo (m, fsize);
            if (m.id > 0 && embedded_tags.length > 0) {
                bool allow_create = AppConfig.get_default ().import_embedded_tags;
                var known_nodes = allow_create ? new PhotoDatabase.TagNode[0] : db.get_tag_tree_flat ();
                int64[] pid_arr = { m.id };
                foreach (string raw_tag in embedded_tags) {
                    string clean_t = raw_tag.replace ("|", "/").strip ();
                    if (clean_t == "") continue;
                    int64 tid = 0;
                    if (allow_create) {
                        tid = db.ensure_tag_path (clean_t);
                    } else {
                        foreach (var kn in known_nodes) {
                            if (kn.full_path == clean_t) { tid = kn.id; break; }
                        }
                        if (tid == 0 && !clean_t.contains ("/")) {
                            int matches = 0; int64 found_id = 0;
                            foreach (var kn in known_nodes) {
                                if (kn.name == clean_t) { found_id = kn.id; matches++; }
                            }
                            if (matches == 1) tid = found_id;
                        }
                    }
                    if (tid > 0) db.assign_tag_to_photos (tid, pid_arr);
                }
            }
        }
        db.commit_transaction ();
    }

    private static double parse_num_invariant (string s) {
        string t = s.strip ();
        bool neg = false;
        if (t.has_prefix ("-")) { neg = true; t = t.substring (1); }
        else if (t.has_prefix ("+")) { t = t.substring (1); }
        int dot = t.index_of_char ('.');
        if (dot < 0) dot = t.index_of_char (',');
        if (dot < 0) return (neg ? -1.0 : 1.0) * (double) int64.parse (t);
        double whole = (double) int64.parse (t.substring (0, dot));
        string frac_s = t.substring (dot + 1);
        double frac = 0.0, div = 10.0;
        for (int i = 0; i < frac_s.length; i++) {
            char c = frac_s[i];
            if (!c.isdigit ()) break;
            frac += (double) (c - '0') / div;
            div *= 10.0;
        }
        return (neg ? -1.0 : 1.0) * (whole + frac);
    }

    private static double parse_xmp_gps_coord (string? raw) {
        if (raw == null) return 0.0;
        string t = raw.strip ();
        if (t.length < 3) return 0.0;
        char hemi = t[t.length - 1];
        double sign = (hemi == 'S' || hemi == 's' || hemi == 'W' || hemi == 'w') ? -1.0 : 1.0;
        if (hemi.isalpha ()) t = t.substring (0, t.length - 1);
        int comma = t.index_of_char (',');
        if (comma > 0) {
            double deg = parse_num_invariant (t.substring (0, comma));
            double min = parse_num_invariant (t.substring (comma + 1));
            return sign * (deg + min / 60.0);
        }
        return sign * parse_num_invariant (t);
    }

    private static void parse_xmp_sidecar_direct (string xmp_path, MediaItem m, ref string[] tags_buf) {
        string xml = "";
        try {
            if (!FileUtils.get_contents (xmp_path, out xml) || xml == "") return;
        } catch (Error e) { return; }

        if (!m.has_gps) {
            string? lat_s = extract_xml_attr_or_tag (xml, "exif:GPSLatitude");
            string? lon_s = extract_xml_attr_or_tag (xml, "exif:GPSLongitude");
            double xlat = parse_xmp_gps_coord (lat_s);
            double xlon = parse_xmp_gps_coord (lon_s);
            if (Math.fabs (xlat) > 1e-6 || Math.fabs (xlon) > 1e-6) {
                m.has_gps = true;
                m.latitude = xlat;
                m.longitude = xlon;
            }
        }
        string? rs = extract_xml_attr_or_tag (xml, "xmp:Rating");
        if (rs != null && rs.strip () != "") {
            int rv = int.parse (rs.strip ());
            if (rv >= -1 && rv <= 5) m.rating = (rv < 0) ? 0 : rv;
        }
        string[] local_tags = tags_buf;
        string[] bag_names = { "lr:hierarchicalSubject", "dc:subject" };
        foreach (string bname in bag_names) {
            int p0 = xml.index_of ("<" + bname);
            int p1 = (p0 >= 0) ? xml.index_of ("</" + bname + ">", p0) : -1;
            if (p0 >= 0 && p1 > p0) {
                string sub = xml.substring (p0, p1 - p0);
                int cur = 0;
                while (true) {
                    int li0 = sub.index_of ("<rdf:li", cur);
                    if (li0 < 0) break;
                    int gt = sub.index_of_char ('>', li0);
                    int li1 = (gt > 0) ? sub.index_of ("</rdf:li>", gt) : -1;
                    if (gt < 0 || li1 < 0) break;
                    string item_txt = sub.substring (gt + 1, li1 - gt - 1).strip ();
                    if (item_txt != "" && !(item_txt in local_tags)) local_tags += item_txt;
                    cur = li1 + 9;
                }
            }
        }
        tags_buf = local_tags;
    }

    private static string? extract_xml_attr_or_tag (string xml, string key) {
        int k0 = xml.index_of (key);
        while (k0 >= 0) {
            int eq = k0 + key.length;
            while (eq < xml.length && xml[eq].isspace ()) eq++;
            if (eq < xml.length && xml[eq] == '=') {
                eq++;
                while (eq < xml.length && xml[eq].isspace ()) eq++;
                if (eq < xml.length && (xml[eq] == '"' || xml[eq] == '\'')) {
                    char q = xml[eq];
                    int v0 = eq + 1;
                    int v1 = xml.index_of_char (q, v0);
                    if (v1 > v0) return xml.substring (v0, v1 - v0);
                }
            }
            k0 = xml.index_of (key, k0 + key.length);
        }
        int t0 = xml.index_of ("<" + key + ">");
        if (t0 >= 0) {
            int v0 = t0 + key.length + 2;
            int v1 = xml.index_of ("</" + key + ">", v0);
            if (v1 > v0) return xml.substring (v0, v1 - v0);
        }
        return null;
    }

    private int64 extract_full_metadata (MediaItem m, out string[] extracted_tags) {
        string[] tags_buf = {};
        string path = m.get_primary_path ();
        if (path == "") return 0;

        int64 fsize = 0;
        try {
            var info = File.new_for_path (path).query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE);
            fsize = info.get_size ();
        } catch (Error e) {}

        int w = 0, h = 0;
        if (m.jpeg_path != null) {
            Gdk.Pixbuf.get_file_info (m.jpeg_path, out w, out h);
        }
        m.width = w;
        m.height = h;

        string clean_b = m.base_name;
        int h_pos = clean_b.index_of_char ('#');
        if (h_pos > 0) clean_b = clean_b.substring (0, h_pos);
        string[] sidecars = { Path.build_filename (m.folder_path, clean_b + ".xmp") };
        if (m.raw_path != null) sidecars += (m.raw_path + ".xmp");
        foreach (string xp in sidecars) {
            if (!FileUtils.test (xp, FileTest.EXISTS)) continue;
            parse_xmp_sidecar_direct (xp, m, ref tags_buf);
        }
        extracted_tags = tags_buf;

        exiv_mutex.lock ();
        try {
            var meta = new GExiv2.Metadata ();
            meta.open_path (path);

            var orient = meta.try_get_orientation ();
            if (orient == GExiv2.Orientation.ROT_90 || orient == GExiv2.Orientation.ROT_270) {
                m.width = h;
                m.height = w;
            }

            if (meta.has_tag ("Xmp.xmp.Rating")) {
                long r = meta.try_get_tag_long ("Xmp.xmp.Rating");
                if (r >= -1 && r <= 5) m.rating = (r < 0) ? 0 : (int) r;
            } else if (meta.has_tag ("Exif.Image.Rating")) {
                long r = meta.try_get_tag_long ("Exif.Image.Rating");
                if (r >= 0 && r <= 5) m.rating = (int) r;
            }

            string? dt = meta.try_get_tag_string ("Exif.Photo.DateTimeOriginal")
                      ?? meta.try_get_tag_string ("Exif.Image.DateTime");
            if (dt != null && dt.strip () != "") m.capture_date = dt.strip ();

            m.camera_model = meta.try_get_tag_string ("Exif.Image.Model") ?? "";
            m.lens_model = meta.try_get_tag_string ("Exif.Photo.LensModel") ?? "";

            string[]? hier_t = meta.try_get_tag_multiple ("Xmp.lr.hierarchicalSubject");
            if (hier_t != null) {
                foreach (string ht in hier_t) {
                    if (ht.strip () != "") tags_buf += ht.strip ();
                }
            }
            string[] flat_items = {};
            string[]? dc_t = meta.try_get_tag_multiple ("Xmp.dc.subject");
            if (dc_t != null) foreach (string s in dc_t) flat_items += s;
            string[]? iptc_t = meta.try_get_tag_multiple ("Iptc.Application2.Keywords");
            if (iptc_t != null) foreach (string s in iptc_t) flat_items += s;
            {
                foreach (string raw_t in flat_items) {
                    foreach (string piece in raw_t.split_set (",;")) {
                        string norm = piece.strip ();
                        if (norm == "") continue;
                        bool already = false;
                        foreach (string ex in tags_buf) {
                            string ex_slash = ex.replace ("|", "/");
                            if (ex_slash == norm || ex_slash.has_prefix (norm + "/") || ex_slash.has_suffix ("/" + norm) || ex_slash.contains ("/" + norm + "/")) {
                                already = true;
                                break;
                            }
                        }
                        if (!already) tags_buf += norm;
                    }
                }
            }

            double lat = 0.0, lon = 0.0, alt = 0.0;
            if (meta.try_get_gps_info (out lon, out lat, out alt) && (Math.fabs (lat) > 1e-6 || Math.fabs (lon) > 1e-6)) {
                m.has_gps = true;
                m.latitude = lat;
                m.longitude = lon;
            }

            double focal = meta.try_get_focal_length ();
            double fnum = meta.try_get_fnumber ();
            int iso = meta.try_get_iso_speed ();
            int exp_n = 0, exp_d = 0;
            meta.try_get_exposure_time (out exp_n, out exp_d);

            string[] parts = {};
            if (focal > 0) parts += @"%.0f mm".printf (focal);
            if (exp_n > 0 && exp_d > 0) parts += @"$exp_n/$exp_d s";
            else {
                string? raw_exp = meta.try_get_tag_string ("Exif.Photo.ExposureTime");
                if (raw_exp != null && raw_exp != "") parts += @"$raw_exp s";
            }
            if (fnum > 0) parts += @"f/%.1f".printf (fnum);
            if (iso > 0) parts += @"ISO $iso";
            if (parts.length > 0) m.exif_summary = string.joinv (" · ", parts);
        } catch (Error e) {
        } finally {
            exiv_mutex.unlock ();
        }

        if (m.capture_date == "" && clean_b.length >= 19 &&
            clean_b[4] == '-' && clean_b[7] == '-' &&
            (clean_b[10] == '_' || clean_b[10] == ' ') &&
            clean_b[13] == '-' && clean_b[16] == '-') {
            m.capture_date = clean_b.substring (0, 4) + ":" + clean_b.substring (5, 2) + ":" + clean_b.substring (8, 2) + " " +
                             clean_b.substring (11, 2) + ":" + clean_b.substring (14, 2) + ":" + clean_b.substring (17, 2);
        }
        extracted_tags = tags_buf;
        return fsize;
    }

    private void update_thumb_progress_ui () {
        if (active_thumb_jobs > 0) {
            progress_bar.visible = true;
            double done = (double) (batch_thumb_total - active_thumb_jobs);
            progress_bar.fraction = (batch_thumb_total > 0) ? (done / (double) batch_thumb_total).clamp (0.05, 0.98) : 0.5;
            lbl_status.label = @"Generating thumbnails from disk: $(active_thumb_jobs) remaining...";
        } else {
            batch_thumb_total = 0;
            progress_bar.visible = false;
            if (items.length > 0) {
                lbl_status.label = @"Showing: $(items.length) items · Total Catalog: $(PhotoDatabase.get_default ().get_total_photo_count ()) photos";
            }
        }
    }

    private void process_thumb_task (ThumbTask task) {
        Gdk.Pixbuf? pb = null;
        if (!task.cancel.is_cancelled () && task.bind_gen == load_generation) {
            pb = load_or_create_thumb (task.item);
        }
        Idle.add (() => {
            active_thumb_jobs = int.max (0, active_thumb_jobs - 1);
            if (pb != null && task.bind_gen == load_generation) {
                var tex = Gdk.Texture.for_pixbuf (pb);
                if (task.key != "") mem_thumb_cache.insert (task.key, tex);
                if (!task.cancel.is_cancelled () && task.list_item.get_item () == task.item) {
                    task.pic.set_from_paintable (tex);
                }
            }
            update_thumb_progress_ui ();
            return false;
        });
    }

    private string get_versioned_cache_key (MediaItem m) {
        string path = m.get_primary_path ();
        if (path == "") return "";
        try {
            var info = File.new_for_path (path).query_info (
                FileAttribute.STANDARD_SIZE + "," + FileAttribute.TIME_MODIFIED + "," + FileAttribute.TIME_MODIFIED_USEC,
                FileQueryInfoFlags.NONE
            );
            int64 sz = info.get_size ();
            uint64 mt = info.get_attribute_uint64 (FileAttribute.TIME_MODIFIED);
            uint32 us = info.get_attribute_uint32 (FileAttribute.TIME_MODIFIED_USEC);
            return @"$(path)|$(sz)|$(mt).$(us)";
        } catch (Error e) {
            return path;
        }
    }

    private Gdk.Pixbuf? load_or_create_thumb (MediaItem m) {
        string path = m.get_primary_path ();
        if (path == "") return null;

        string hash = Checksum.compute_for_string (ChecksumType.MD5, get_versioned_cache_key (m));
        string sub_dir = Path.build_filename (cache_base_dir, hash.substring (0, 2));
        DirUtils.create_with_parents (sub_dir, 0755);
        string cache_file = Path.build_filename (sub_dir, hash + ".jpg");

        try {
            if (FileUtils.test (cache_file, FileTest.EXISTS)) {
                return new Gdk.Pixbuf.from_file (cache_file);
            }

            Gdk.Pixbuf? raw = null;
            string low = path.down ();
            if (low.has_suffix (".mp4") || low.has_suffix (".mov") || low.has_suffix (".mkv") || low.has_suffix (".webm") || low.has_suffix (".avi")) {
                try {
                    string[] a1 = { "ffmpegthumbnailer", "-i", path, "-o", cache_file, "-s", "340" };
                    int s1 = 0;
                    Process.spawn_sync (null, a1, null, SpawnFlags.SEARCH_PATH | SpawnFlags.STDOUT_TO_DEV_NULL | SpawnFlags.STDERR_TO_DEV_NULL, null, null, null, out s1);
                    if (s1 == 0 && FileUtils.test (cache_file, FileTest.EXISTS)) return new Gdk.Pixbuf.from_file (cache_file);
                } catch (Error e) {}
                try {
                    string[] a2 = { "ffmpeg", "-y", "-ss", "00:00:01", "-i", path, "-vframes", "1", "-vf", "scale=340:-1", cache_file };
                    int s2 = 0;
                    Process.spawn_sync (null, a2, null, SpawnFlags.SEARCH_PATH | SpawnFlags.STDOUT_TO_DEV_NULL | SpawnFlags.STDERR_TO_DEV_NULL, null, null, null, out s2);
                    if (s2 == 0 && FileUtils.test (cache_file, FileTest.EXISTS)) return new Gdk.Pixbuf.from_file (cache_file);
                } catch (Error e) {}
                return null;
            }
            if (m.jpeg_path != null) {
                raw = new Gdk.Pixbuf.from_file_at_scale (m.jpeg_path, 340, 340, true);
            } else if (m.raw_path != null) {
                uint8[]? preview_bytes = null;
                exiv_mutex.lock ();
                try {
                    var meta = new GExiv2.Metadata ();
                    meta.open_path (m.raw_path);
                    var previews = meta.get_preview_properties ();
                    if (previews != null && previews.length > 0) {
                        var best = previews[previews.length - 1];
                        var img_data = meta.get_preview_image (best);
                        preview_bytes = img_data.get_data ();
                    }
                } catch (Error e) {
                } finally {
                    exiv_mutex.unlock ();
                }
                if (preview_bytes != null && preview_bytes.length > 0) {
                    var stream = new MemoryInputStream.from_data (preview_bytes);
                    raw = new Gdk.Pixbuf.from_stream_at_scale (stream, 340, 340, true);
                }
            }

            if (raw != null) {
                var oriented = raw.apply_embedded_orientation () ?? raw;
                oriented.save (cache_file, "jpeg", "quality", "84");
                return oriented;
            }
        } catch (Error e) {}

        return null;
    }

    private void draw_card_badges (Cairo.Context cr, int w, int h, MediaItem m) {
        if (m.is_pair () || m.is_raw_only ()) {
            string tag_txt = m.is_pair () ? "RAW+JPG" : m.get_raw_extension ();
            cr.select_font_face ("Sans", Cairo.FontSlant.NORMAL, Cairo.FontWeight.BOLD);
            cr.set_font_size (9.5);
            Cairo.TextExtents ext;
            cr.text_extents (tag_txt, out ext);

            double pad_x = 5.0;
            double box_w = ext.width + pad_x * 2.0;
            double box_h = 16.0;
            if (m.is_pair ()) {
                cr.set_source_rgba (0.11, 0.44, 0.85, 0.90);
            } else {
                cr.set_source_rgba (0.85, 0.38, 0.05, 0.90);
            }
            cr.rectangle (4.0, 4.0, box_w, box_h);
            cr.fill ();

            cr.set_source_rgb (1.0, 1.0, 1.0);
            cr.move_to (4.0 + pad_x, 15.5);
            cr.show_text (tag_txt);
        }

        double rx = w - 8.0;
        if (m.has_gps) {
            // Vektorovy zeleny mapovy spendlik (GPS pin)
            double px = rx - 7.0;
            double py = 10.5;
            double r = 5.4;
            cr.new_path ();
            cr.arc (px, py, r, Math.PI * 0.78, Math.PI * 0.22);
            cr.line_to (px, 21.0);
            cr.close_path ();
            cr.set_source_rgba (0.15, 0.64, 0.41, 0.96);
            cr.fill_preserve ();
            cr.set_source_rgba (1.0, 1.0, 1.0, 0.92);
            cr.set_line_width (1.2);
            cr.stroke ();

            cr.new_path ();
            cr.arc (px, py, 2.0, 0, 2 * Math.PI);
            cr.set_source_rgb (1.0, 1.0, 1.0);
            cr.fill ();
            rx -= 19.0;
        }
        if (m.tag_count > 0) {
            // Vektorova fialova visacka / stitek s ockem
            double tx = rx - 14.0;
            double ty = 5.5;
            cr.new_path ();
            cr.move_to (tx, ty + 5.5);
            cr.line_to (tx + 5.5, ty);
            cr.line_to (tx + 14.0, ty);
            cr.line_to (tx + 14.0, ty + 13.0);
            cr.line_to (tx + 5.5, ty + 13.0);
            cr.line_to (tx, ty + 7.5);
            cr.close_path ();
            cr.set_source_rgba (0.55, 0.24, 0.65, 0.96);
            cr.fill_preserve ();
            cr.set_source_rgba (1.0, 1.0, 1.0, 0.92);
            cr.set_line_width (1.2);
            cr.stroke ();

            cr.new_path ();
            cr.arc (tx + 5.2, ty + 6.5, 1.5, 0, 2 * Math.PI);
            cr.set_source_rgb (1.0, 1.0, 1.0);
            cr.fill ();
        }

        {
            double star_r = 6.2;
            double spacing = 15.0;
            double total_w = 4.0 * spacing;
            double start_x = w / 2.0 - total_w / 2.0;
            double cy = h - 12.0;

            for (int i = 0; i < 5; i++) {
                double cx = start_x + i * spacing;
                bool active = (i < m.rating);
                cr.new_path ();
                for (int k = 0; k < 10; k++) {
                    double angle = -Math.PI / 2.0 + k * (Math.PI / 5.0);
                    double r = (k % 2 == 0) ? star_r : star_r * 0.44;
                    double px = cx + Math.cos (angle) * r;
                    double py = cy + Math.sin (angle) * r;
                    if (k == 0) cr.move_to (px, py);
                    else cr.line_to (px, py);
                }
                cr.close_path ();
                if (active) {
                    cr.set_source_rgba (1.0, 0.84, 0.0, 0.98);
                    cr.fill_preserve ();
                    cr.set_source_rgba (0.0, 0.0, 0.0, 0.90);
                    cr.set_line_width (1.2);
                    cr.stroke ();
                } else {
                    cr.set_source_rgba (0.12, 0.12, 0.14, 0.45);
                    cr.fill_preserve ();
                    cr.set_source_rgba (1.0, 1.0, 1.0, 0.55);
                    cr.set_line_width (1.0);
                    cr.stroke ();
                }
            }
        }
    }
}

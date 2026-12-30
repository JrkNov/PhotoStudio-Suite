using Gtk;
using Adw;

namespace PhotoDenoise {

    public class ExportDialog : Adw.Window {
        private unowned MainWindow main_win;
        private DenoiseItem[] items;
        private string target_dir;

        private Gtk.Label folder_lbl;
        private Gtk.Entry prefix_entry;
        private Gtk.Entry suffix_entry;
        private Gtk.CheckButton chk_seq;
        private Gtk.Label preview_lbl;
        private Gtk.ProgressBar progress_bar;
        private Gtk.Label status_lbl;
        private Gtk.Button btn_export;
        private Gtk.Button btn_cancel;
        private Gtk.Label gpu_lbl;
        private uint gpu_tid = 0;
        private bool export_running = false;
        private bool cancel_requested = false;

        public ExportDialog (MainWindow win, DenoiseItem[] selected_items) {
            Object (
                transient_for: win,
                modal: true,
                title: @"Batch Export to DNG ($(selected_items.length) files)",
                default_width: 520,
                default_height: 440
            );
            this.main_win = win;
            this.items = selected_items;

            // Výchozí cílová složka: podsložka "denoised" ve zdrojové složce
            string base_dir = (selected_items.length > 0) ? Path.get_dirname (selected_items[0].path) : Environment.get_home_dir ();
            this.target_dir = Path.build_filename (base_dir, "denoised");

            setup_ui ();
            update_filename_preview ();
        }

        private void setup_ui () {
            var root = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            var hb = new Adw.HeaderBar ();
            hb.show_end_title_buttons = false;

            btn_cancel = new Gtk.Button.with_label ("Cancel");
            btn_cancel.clicked.connect (() => {
                if (export_running) {
                    cancel_requested = true;
                    btn_cancel.sensitive = false;
                    status_lbl.label = "Cancelling after current DNG file…";
                } else {
                    close ();
                }
            });
            hb.pack_start (btn_cancel);

            btn_export = new Gtk.Button.with_label (@"Export $(items.length) DNG");
            btn_export.add_css_class ("suggested-action");
            btn_export.clicked.connect (() => start_batch_export ());
            hb.pack_end (btn_export);

            root.append (hb);

            var content = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
            content.margin_start = 20; content.margin_end = 20;
            content.margin_top = 18; content.margin_bottom = 18;

            // Výběr cílové složky
            var dir_title = new Gtk.Label ("Destination Folder");
            dir_title.add_css_class ("heading"); dir_title.halign = Gtk.Align.START;
            content.append (dir_title);

            var dir_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            folder_lbl = new Gtk.Label (target_dir);
            folder_lbl.ellipsize = Pango.EllipsizeMode.START;
            folder_lbl.hexpand = true; folder_lbl.halign = Gtk.Align.START;
            folder_lbl.add_css_class ("caption");
            dir_row.append (folder_lbl);

            var btn_browse = new Gtk.Button.with_label ("Choose…");
            btn_browse.clicked.connect (() => choose_target_folder ());
            dir_row.append (btn_browse);
            content.append (dir_row);

            content.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));

            // Jednoduché přejmenování
            var ren_title = new Gtk.Label ("File Naming");
            ren_title.add_css_class ("heading"); ren_title.halign = Gtk.Align.START;
            content.append (ren_title);

            var grid = new Gtk.Grid ();
            grid.row_spacing = 10; grid.column_spacing = 12;

            grid.attach (new Gtk.Label ("Prefix (before name):"), 0, 0, 1, 1);
            prefix_entry = new Gtk.Entry ();
            prefix_entry.placeholder_text = "e.g. DN_";
            prefix_entry.hexpand = true;
            prefix_entry.changed.connect (() => update_filename_preview ());
            grid.attach (prefix_entry, 1, 0, 1, 1);

            grid.attach (new Gtk.Label ("Suffix (after name):"), 0, 1, 1, 1);
            suffix_entry = new Gtk.Entry ();
            suffix_entry.text = "_denoised";
            suffix_entry.hexpand = true;
            suffix_entry.changed.connect (() => update_filename_preview ());
            grid.attach (suffix_entry, 1, 1, 1, 1);

            chk_seq = new Gtk.CheckButton.with_label ("Append sequence number (_001, _002…)");
            chk_seq.toggled.connect (() => update_filename_preview ());
            grid.attach (chk_seq, 0, 2, 2, 1);

            content.append (grid);

            preview_lbl = new Gtk.Label ("");
            preview_lbl.add_css_class ("caption");
            preview_lbl.add_css_class ("dim-label");
            preview_lbl.halign = Gtk.Align.START;
            content.append (preview_lbl);

            content.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));

            progress_bar = new Gtk.ProgressBar ();
            progress_bar.visible = false;
            content.append (progress_bar);

            var st_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            status_lbl = new Gtk.Label ("All EXIF and XMP metadata (ratings, tags, camera data) will be embedded directly into the DNG.");
            status_lbl.wrap = true; status_lbl.halign = Gtk.Align.START; status_lbl.hexpand = true;
            status_lbl.add_css_class ("caption");
            gpu_lbl = new Gtk.Label ("GPU: —");
            gpu_lbl.add_css_class ("caption"); gpu_lbl.add_css_class ("dim-label"); gpu_lbl.add_css_class ("numeric");
            gpu_lbl.halign = Gtk.Align.END;
            st_row.append (status_lbl);
            st_row.append (gpu_lbl);
            content.append (st_row);

            gpu_tid = Timeout.add (900, () => {
                if (gpu_lbl == null) return false;
                new Thread<void*> ("pd-exp-gpu", () => {
                    try {
                        string so, se; int st;
                        if (Process.spawn_command_line_sync ("nvidia-smi --query-gpu=utilization.gpu --format=csv,noheader,nounits", out so, out se, out st) && st == 0) {
                            string u = so.strip ().split ("
")[0].strip ();
                            if (u != "") Idle.add (() => { if (gpu_lbl != null) gpu_lbl.label = @"GPU: $u %"; return false; });
                        }
                    } catch (Error e) {}
                    return null;
                });
                return true;
            });
            this.close_request.connect (() => {
                if (export_running) { cancel_requested = true; btn_cancel.sensitive = false; return true; }
                if (gpu_tid != 0) { Source.remove (gpu_tid); gpu_tid = 0; }
                return false;
            });

            root.append (content);
            set_content (root);
        }

        private string build_output_filename (string orig_name, int index) {
            string stem = orig_name;
            int dot = orig_name.last_index_of_char ('.');
            if (dot > 0) stem = orig_name.substring (0, dot);

            string pref = prefix_entry.text.strip ();
            string suff = suffix_entry.text.strip ();
            string seq = chk_seq.active ? "_%03d".printf (index + 1) : "";
            return @"$(pref)$(stem)$(suff)$(seq).dng";
        }

        private void update_filename_preview () {
            string sample = (items.length > 0) ? items[0].filename : "IMG_1234.CR3";
            string out_name = build_output_filename (sample, 0);
            preview_lbl.label = @"Preview: $sample  →  $out_name";
        }

        private void choose_target_folder () {
            var dlg = new Gtk.FileDialog ();
            dlg.title = "Select Destination Folder for DNG Files";
            dlg.select_folder.begin (this, null, (obj, res) => {
                try {
                    var f = dlg.select_folder.end (res);
                    if (f != null) {
                        target_dir = f.get_path ();
                        folder_lbl.label = target_dir;
                    }
                } catch (Error e) {}
            });
        }

        private void start_batch_export () {
            export_running = true;
            cancel_requested = false;
            btn_export.sensitive = false;
            btn_cancel.label = "Cancel Export";
            btn_cancel.add_css_class ("destructive-action");
            btn_cancel.sensitive = true;
            progress_bar.visible = true;
            progress_bar.fraction = 0.0;

            DirUtils.create_with_parents (target_dir, 0755);

            var list_copy = items;
            string out_dir = target_dir;
            string prof_dir = main_win.profiles_dir;

            string[] out_names = new string[list_copy.length];
            for (int i = 0; i < list_copy.length; i++) {
                out_names[i] = build_output_filename (list_copy[i].filename, i);
            }

            new Thread<void*> ("dng-batch-export", () => {
                int ok_count = 0;
                for (int i = 0; i < list_copy.length; i++) {
                    if (cancel_requested) break;
                    var it = list_copy[i];
                    string out_path = Path.build_filename (out_dir, out_names[i]);
                    string prof_path = Path.build_filename (prof_dir, DenoiseItem.sanitize_camera_name (it.camera_model) + ".pdcal");
                    if (!FileUtils.test (prof_path, FileTest.EXISTS)) prof_path = "";

                    int idx_now = i;
                    Idle.add (() => {
                        progress_bar.fraction = (double)idx_now / list_copy.length;
                        status_lbl.label = @"Exporting ($(idx_now + 1)/$(list_copy.length)): $(out_names[idx_now])…";
                        return false;
                    });

                    PDEngine.set_detail_preservation (it.detail_preservation);
                    int res = PDEngine.export_dng (it.path, prof_path, it.denoise_strength, out_path);
                    if (res == 0) {
                        copy_all_metadata_to_dng (it.path, out_path, it.rating);
                        it.is_exported = true;
                        ok_count++;
                    }
                }

                bool was_can = cancel_requested;
                Idle.add (() => {
                    export_running = false;
                    if (!was_can) progress_bar.fraction = 1.0;
                    main_win.lighttable_view.rebuild_grid ();
                    status_lbl.label = was_can
                        ? @"Export cancelled! Exported $ok_count of $(list_copy.length) DNG files."
                        : @"Done! Exported $ok_count of $(list_copy.length) DNG files.";
                    btn_cancel.remove_css_class ("destructive-action");
                    btn_cancel.label = "Close";
                    btn_cancel.sensitive = true;
                    return false;
                });
                return null;
            });
        }

        private void copy_all_metadata_to_dng (string src_raw, string dst_dng, int current_rating) {
            try {
                GExiv2.Metadata.register_xmp_namespace ("http://ns.adobe.com/lightroom/1.0/", "lr");
            } catch (Error e) {}

            try {
                var src_meta = new GExiv2.Metadata ();
                src_meta.open_path (src_raw);

                var dst_meta = new GExiv2.Metadata ();
                dst_meta.open_path (dst_dng);

                foreach (string tag in src_meta.get_exif_tags ()) {
                    if (tag.has_prefix ("Exif.Thumbnail") ||
                        tag == "Exif.Image.ImageWidth" || tag == "Exif.Image.ImageLength" ||
                        tag == "Exif.Image.BitsPerSample" || tag == "Exif.Image.Compression" ||
                        tag == "Exif.Image.PhotometricInterpretation" || tag == "Exif.Image.StripOffsets" ||
                        tag == "Exif.Image.SamplesPerPixel" || tag == "Exif.Image.RowsPerStrip" ||
                        tag == "Exif.Image.StripByteCounts" || tag == "Exif.Image.Orientation") {
                        continue;
                    }
                    try {
                        string? val = src_meta.get_tag_string (tag);
                        if (val != null) dst_meta.set_tag_string (tag, val);
                    } catch (Error e) {}
                }

                int dot_pos = src_raw.last_index_of_char ('.');
                string stem_path = (dot_pos > 0) ? src_raw.substring (0, dot_pos) : src_raw;
                string[] xmp_sources = { src_raw, src_raw + ".xmp", stem_path + ".xmp", stem_path + ".XMP" };

                foreach (string xsrc in xmp_sources) {
                    if (!FileUtils.test (xsrc, FileTest.EXISTS)) continue;
                    try {
                        var xm = new GExiv2.Metadata ();
                        xm.open_path (xsrc);
                        foreach (string tag in xm.get_xmp_tags ()) {
                            if ((tag.has_prefix ("Xmp.exif.") && !tag.has_prefix ("Xmp.exif.GPS")) || tag.has_prefix ("Xmp.tiff.")) continue;
                            try {
                                string[]? multi = xm.get_tag_multiple (tag);
                                if (multi != null && multi.length > 0) {
                                    dst_meta.set_tag_multiple (tag, multi);
                                } else {
                                    string? val = xm.get_tag_string (tag);
                                    if (val != null) dst_meta.set_tag_string (tag, val);
                                }
                            } catch (Error e) {}
                        }
                    } catch (Error e) {}
                }

                dst_meta.set_tag_string ("Xmp.xmp.Rating", current_rating.to_string ());
                if (current_rating >= 0) {
                    dst_meta.set_tag_string ("Exif.Image.Rating", current_rating.to_string ());
                }

                dst_meta.save_file (dst_dng);
                PhotoStudioMeta.copy_authorship_and_iptc (src_raw, dst_dng);
            } catch (Error e) {
                warning ("Metadata copy warning for %s: %s", dst_dng, e.message);
            }
        }
    }
}

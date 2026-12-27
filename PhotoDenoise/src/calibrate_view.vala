using Gtk;
using Adw;

[CCode (cname = "waitpid", cheader_filename = "sys/wait.h")]
private extern int pd_waitpid (Pid pid, out int status, int options);

namespace PhotoDenoise {

    private class RawCalFile : Object {
        public string path;
        public string filename;
        public string camera;
        public int iso;
        public float shutter;
        public int width;
        public int height;
        public double brightness;
        public float[] thumb = {};
    }

    private class SceneGroup : Object {
        public GenericArray<string> clean_paths = new GenericArray<string> ();
        public GenericArray<string> noisy_paths = new GenericArray<string> ();
        public GenericArray<int> noisy_isos = new GenericArray<int> ();
        public float[] ref_thumb = {};
        public int width = 0;
    }

    public class CalibrateView : Gtk.Box {
        private unowned MainWindow main_win;
        private Gtk.Label status_lbl;
        private Gtk.Label detected_cam_lbl;
        private Gtk.Label dark_count_lbl;
        private Gtk.Label pairs_count_lbl;
        private Gtk.ListBox pairs_list;
        private Gtk.Button btn_start_cal;
        private Gtk.Button btn_setup_env;
        private Gtk.CheckButton chk_ai;
        private Gtk.DropDown profile_dropdown;
        private Gtk.Button btn_del_profile;
        private string[] profile_stems = {};
        private Gtk.ProgressBar progress_bar;
        private Gtk.Label existing_profiles_lbl;

        private string detected_camera = "";
        private GenericArray<string> dark_files;
        private GenericArray<string> clean_files;
        private GenericArray<string> noisy_files;
        private GenericArray<SceneGroup> scene_groups;

        private static string[] RAW_EXTENSIONS = {
            ".arw", ".cr2", ".cr3", ".nef", ".raf", ".orf", ".rw2", ".dng", ".pef", ".srw"
        };

        public CalibrateView (MainWindow win) {
            Object (orientation: Gtk.Orientation.HORIZONTAL, spacing: 0);
            this.main_win = win;
            dark_files = new GenericArray<string> ();
            clean_files = new GenericArray<string> ();
            noisy_files = new GenericArray<string> ();
            setup_ui ();
            refresh_existing_profiles ();
        }

        private void setup_ui () {
            var guide_scroll = new Gtk.ScrolledWindow ();
            guide_scroll.set_size_request (420, -1);
            guide_scroll.vexpand = true;

            var guide_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
            guide_box.margin_start = 20;
            guide_box.margin_end = 20;
            guide_box.margin_top = 20;
            guide_box.margin_bottom = 20;

            var title = new Gtk.Label ("Sensor Calibration Guide");
            title.add_css_class ("title-2");
            title.halign = Gtk.Align.START;
            guide_box.append (title);

            var desc = new Gtk.Label (
                "Calibration is performed once per camera body. The generated profile (.pdcal) is saved to the shared PhotoStudio folder and reused for all future RAW images."
            );
            desc.wrap = true;
            desc.halign = Gtk.Align.START;
            desc.add_css_class ("dim-label");
            guide_box.append (desc);

            guide_box.append (create_step_card (
                "Step 1: Dark Frames (Per-ISO Read & Banding)",
                "• Put the lens cap on in complete darkness.\n• Shoot 5 RAW frames at each target ISO (1600, 3200, 6400, 12800, 25600, 51200).\n• Measures read noise, row/column banding & hot pixels per ISO."
            ));

            guide_box.append (create_step_card (
                "Step 2: Multi-Shot Scene Series (5 Scenes × 5 Shots)",
                "• Mount on a tripod, disable IBIS/OIS, focus manually.\n• Capture 5 diverse scenes (fine texture/feathers, smooth gradients, small text, high contrast, rich colors).\n• For each scene take 5× ISO 100 (burst-stacked into ultra-clean ground truth) + 5× at each high ISO (1600–51200). Exposure drift (±1.5 EV) is auto-corrected."
            ));

            guide_box.append (create_step_card (
                "Step 3: Automatic Grouping & Spectral Training",
                "• Place all RAW files from one camera body into one folder.\n• Engine auto-groups scenes, burst-stacks ISO 100, aligns sub-pixel shifts, and trains a fast 32-channel NAFNet profile used by both PhotoDenoise & PhotoLab (GPU/CPU)."
            ));

            var prof_title = new Gtk.Label ("Saved Sensor Profiles:");
            prof_title.add_css_class ("heading");
            prof_title.halign = Gtk.Align.START;
            prof_title.margin_top = 8;
            guide_box.append (prof_title);

            existing_profiles_lbl = new Gtk.Label ("No profiles yet");
            existing_profiles_lbl.halign = Gtk.Align.START;
            existing_profiles_lbl.wrap = true;
            existing_profiles_lbl.add_css_class ("caption");
            guide_box.append (existing_profiles_lbl);
            var manage_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            manage_row.margin_top = 4;
            profile_dropdown = new Gtk.DropDown.from_strings ({ "No Profiles" });
            profile_dropdown.hexpand = true;
            manage_row.append (profile_dropdown);
            btn_del_profile = new Gtk.Button.with_label ("Delete Profile");
            btn_del_profile.add_css_class ("destructive-action");
            btn_del_profile.sensitive = false;
            btn_del_profile.clicked.connect (() => delete_selected_profile ());
            manage_row.append (btn_del_profile);
            guide_box.append (manage_row);

            guide_scroll.set_child (guide_box);
            append (guide_scroll);
            append (new Gtk.Separator (Gtk.Orientation.VERTICAL));

            var work_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
            work_box.hexpand = true;
            work_box.vexpand = true;
            work_box.margin_start = 24;
            work_box.margin_end = 24;
            work_box.margin_top = 20;
            work_box.margin_bottom = 20;

            var top_actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
            var btn_pick = new Gtk.Button ();
            var pick_content = new Adw.ButtonContent ();
            pick_content.icon_name = "folder-open-symbolic";
            pick_content.label = "Select Calibration Folder…";
            btn_pick.set_child (pick_content);
            btn_pick.clicked.connect (() => choose_calibration_folder ());
            top_actions.append (btn_pick);

            btn_start_cal = new Gtk.Button.with_label ("Start Sensor Calibration");
            btn_start_cal.add_css_class ("suggested-action");
            btn_start_cal.sensitive = false;
            btn_start_cal.clicked.connect (() => run_calibration ());
            top_actions.append (btn_start_cal);
            btn_setup_env = new Gtk.Button.with_label ("Checking AI Env…");
            btn_setup_env.clicked.connect (() => setup_ai_venv ());
            top_actions.append (btn_setup_env);
            check_ai_env_async ();

            chk_ai = new Gtk.CheckButton.with_label ("Train Custom Perceptual AI Profile (.onnx, ~3.5 MB)");
            chk_ai.active = true;
            chk_ai.name = "chk_ai_profile";
            work_box.append (chk_ai);


            work_box.append (top_actions);

            var summary_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 20);
            summary_box.add_css_class ("thumb-card");
            detected_cam_lbl = new Gtk.Label ("Camera: —");
            detected_cam_lbl.add_css_class ("heading");
            summary_box.append (detected_cam_lbl);

            dark_count_lbl = new Gtk.Label ("Dark Frames: 0");
            summary_box.append (dark_count_lbl);

            pairs_count_lbl = new Gtk.Label ("Paired Scenes: 0");
            summary_box.append (pairs_count_lbl);
            work_box.append (summary_box);

            var list_scroll = new Gtk.ScrolledWindow ();
            list_scroll.vexpand = true;
            pairs_list = new Gtk.ListBox ();
            pairs_list.selection_mode = Gtk.SelectionMode.NONE;
            pairs_list.add_css_class ("boxed-list");
            list_scroll.set_child (pairs_list);
            work_box.append (list_scroll);

            progress_bar = new Gtk.ProgressBar ();
            progress_bar.visible = false;
            work_box.append (progress_bar);

            status_lbl = new Gtk.Label ("Select a folder containing calibration RAW files to begin analysis.");
            status_lbl.halign = Gtk.Align.START;
            status_lbl.add_css_class ("dim-label");
            work_box.append (status_lbl);

            append (work_box);
        }

        private Gtk.Widget create_step_card (string heading, string body) {
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            box.add_css_class ("thumb-card");
            var h = new Gtk.Label (heading);
            h.add_css_class ("heading");
            h.halign = Gtk.Align.START;
            var b = new Gtk.Label (body);
            b.wrap = true;
            b.halign = Gtk.Align.START;
            b.add_css_class ("caption");
            box.append (h);
            box.append (b);
            return box;
        }

        public void refresh_existing_profiles () {
            var list = new GenericArray<string> ();
            var stems = new GenericArray<string> ();
            try {
                var dir = Dir.open (main_win.profiles_dir, 0);
                string? name = null;
                while ((name = dir.read_name ()) != null) {
                    if (name.has_suffix (".pdcal") || name.has_suffix (".onnx")) {
                        list.add ("• " + name);
                        int dot = name.last_index_of_char ('.');
                        string st = (dot > 0) ? name.substring (0, dot) : name;
                        bool found = false;
                        for (int k = 0; k < stems.length; k++) if (stems[k] == st) found = true;
                        if (!found) stems.add (st);
                    }
                }
            } catch (Error e) {}

            profile_stems = new string[stems.length];
            for (int i = 0; i < stems.length; i++) profile_stems[i] = stems[i];

            if (list.length == 0) {
                existing_profiles_lbl.label = "No profiles created yet.";
                profile_dropdown.model = new Gtk.StringList ({ "No Profiles" });
                btn_del_profile.sensitive = false;
            } else {
                var sb = new StringBuilder ();
                for (int i = 0; i < list.length; i++) sb.append (list[i] + "\n");
                existing_profiles_lbl.label = sb.str.strip ();
                profile_dropdown.model = new Gtk.StringList (profile_stems);
                btn_del_profile.sensitive = true;
            }
        }

        private void delete_selected_profile () {
            uint idx = profile_dropdown.selected;
            if (idx >= profile_stems.length) return;
            string stem = profile_stems[idx];
            FileUtils.unlink (Path.build_filename (main_win.profiles_dir, stem + ".pdcal"));
            FileUtils.unlink (Path.build_filename (main_win.profiles_dir, stem + ".onnx"));
            FileUtils.unlink (Path.build_filename (main_win.profiles_dir, stem + ".onnx.data"));
            FileUtils.unlink (Path.build_filename (main_win.profiles_dir, stem + ".pdw"));
            status_lbl.label = @"Deleted profile: $stem (.pdcal + .onnx + .pdw)";
            refresh_existing_profiles ();
            main_win.refresh_profile_status ();
        }

        private void choose_calibration_folder () {
            var dialog = new Gtk.FileDialog ();
            dialog.title = "Select Calibration RAW Folder";
            dialog.select_folder.begin (main_win, null, (obj, res) => {
                try {
                    var folder = dialog.select_folder.end (res);
                    if (folder != null) analyze_folder (folder.get_path ());
                } catch (Error e) {}
            });
        }

        private void analyze_folder (string dir_path) {
            dark_files = new GenericArray<string> ();
            clean_files = new GenericArray<string> ();
            noisy_files = new GenericArray<string> ();
            detected_camera = "";

            Gtk.Widget? child = pairs_list.get_first_child ();
            while (child != null) {
                var next = child.get_next_sibling ();
                pairs_list.remove (child);
                child = next;
            }

            var raw_items = new GenericArray<RawCalFile> ();
            try {
                var dir = Dir.open (dir_path, 0);
                string? name = null;
                while ((name = dir.read_name ()) != null) {
                    if (name.has_prefix (".")) continue;
                    string lower = name.down ();
                    bool is_raw = false;
                    foreach (var ext in RAW_EXTENSIONS) {
                        if (lower.has_suffix (ext)) { is_raw = true; break; }
                    }
                    if (!is_raw) continue;

                    string full = Path.build_filename (dir_path, name);
                    uint8[] cam_buf = new uint8[128];
                    int iso = 0, w = 0, h = 0;
                    float shutter = 0.0f;
                    if (PDEngine.read_raw_details (full, cam_buf, out iso, out shutter, out w, out h) == 0) {
                        string cam = ((string) cam_buf).strip ();
                        if (detected_camera == "") detected_camera = cam;
                        if (cam != detected_camera) continue;

                        var rf = new RawCalFile ();
                        rf.path = full; rf.filename = name; rf.camera = cam;
                        rf.iso = iso; rf.shutter = shutter; rf.width = w; rf.height = h;
                        float[] nt; rf.brightness = estimate_thumb_brightness (full, out nt); rf.thumb = nt;
                        raw_items.add (rf);
                    }
                }
            } catch (Error e) {
                status_lbl.label = "Error reading folder: " + e.message;
                return;
            }

            raw_items.sort ((a, b) => strcmp (a.filename, b.filename));

            var scene_items = new GenericArray<RawCalFile> ();
            for (int i = 0; i < raw_items.length; i++) {
                var rf = raw_items[i];
                if (rf.brightness >= 0.0 && rf.brightness < 0.008) {
                    dark_files.add (rf.path);
                    add_list_row (@"Dark Frame: $(rf.filename)", @"ISO $(rf.iso) • Lens cap / black frame");
                } else {
                    scene_items.add (rf);
                }
            }

            scene_groups = new GenericArray<SceneGroup> ();
            for (int i = 0; i < scene_items.length; i++) {
                var f = scene_items[i];
                if (f.iso <= 250) {
                    SceneGroup? tgt = null;
                    double best_c = 0.85;
                    for (int g = 0; g < scene_groups.length; g++) {
                        if (scene_groups[g].width == f.width) {
                            double c = thumb_corr (scene_groups[g].ref_thumb, f.thumb);
                            if (c >= best_c) { best_c = c; tgt = scene_groups[g]; }
                        }
                    }
                    if (tgt == null) { tgt = new SceneGroup (); tgt.width = f.width; tgt.ref_thumb = f.thumb; scene_groups.add (tgt); }
                    tgt.clean_paths.add (f.path);
                }
            }
            for (int i = 0; i < scene_items.length; i++) {
                var f = scene_items[i];
                if (f.iso >= 800 && scene_groups.length > 0) {
                    SceneGroup? best_g = null;
                    double best_c = 0.80;
                    for (int g = 0; g < scene_groups.length; g++) {
                        if (scene_groups[g].width == f.width) {
                            double c = thumb_corr (scene_groups[g].ref_thumb, f.thumb);
                            if (c >= best_c) { best_c = c; best_g = scene_groups[g]; }
                        }
                    }
                    if (best_g == null) best_g = scene_groups[scene_groups.length - 1];
                    best_g.noisy_paths.add (f.path); best_g.noisy_isos.add (f.iso);
                }
            }
            for (int g = 0; g < scene_groups.length; g++) {
                var grp = scene_groups[g];
                if (grp.clean_paths.length == 0 || grp.noisy_paths.length == 0) continue;
                int n_use = int.min (grp.clean_paths.length, grp.noisy_paths.length);
                for (int k = 0; k < n_use; k++) { clean_files.add (grp.clean_paths[k]); noisy_files.add (grp.noisy_paths[k]); }
                string isos = "";
                for (int k = 0; k < grp.noisy_isos.length; k++) {
                    string t = @"$(grp.noisy_isos[k])";
                    if (!isos.contains (t)) isos += (isos == "" ? "" : ", ") + t;
                }
                add_list_row (@"Scene #$(g + 1): $(grp.clean_paths.length)× ISO 100 → $(grp.noisy_paths.length)× High ISO", @"ISOs: $isos • Burst-Stack + Auto EV (±1.5 EV)");
            }

            detected_cam_lbl.label = detected_camera != "" ? @"Camera: $detected_camera" : "Camera: Not detected";
            dark_count_lbl.label = @"Dark Frames: $(dark_files.length)";
            pairs_count_lbl.label = @"Scenes: $(scene_groups.length) ($(noisy_files.length) shots)";

            bool ready = (detected_camera != "" && (dark_files.length > 0 || clean_files.length > 0));
            btn_start_cal.sensitive = ready;
            status_lbl.label = ready
                ? "Data ready. Click 'Start Sensor Calibration' to generate profile."
                : "No valid calibration pairs found (need at least 1 Dark Frame or 1 pair of ISO 100 + ISO 800+).";
        }

        private double thumb_corr (float[] a, float[] b) {
            if (a.length == 0 || a.length != b.length) return 0.0;
            double dot = 0.0;
            for (int i = 0; i < a.length; i++) dot += a[i] * b[i];
            return dot / (double) a.length;
        }

        private double estimate_thumb_brightness (string filepath, out float[] norm_thumb) {
            norm_thumb = {};
            int len = 0, flip = 0;
            uint8* buf = PDEngine.extract_thumbnail (filepath, out len, out flip);
            if (buf == null || len <= 0) return -1.0;

            uint8[] data = new uint8[len];
            Memory.copy (data, buf, len);
            PDEngine.free_buffer (buf);

            try {
                var stream = new MemoryInputStream.from_data (data);
                var pb = new Gdk.Pixbuf.from_stream_at_scale (stream, 32, 32, false);
                unowned uint8[] pixels = pb.get_pixels ();
                int n_channels = pb.get_n_channels (), rowstride = pb.get_rowstride ();
                double sum = 0.0;
                int count = 0;
                for (int y = 0; y < pb.height; y++) {
                    for (int x = 0; x < pb.width; x++) {
                        int idx = y * rowstride + x * n_channels;
                        sum += (pixels[idx] + pixels[idx + 1] + pixels[idx + 2]) / (3.0 * 255.0);
                        count++;
                    }
                }
                if (count <= 0) return -1.0;
                double mean = sum / count;
                float[] v = new float[count];
                double vsum = 0.0;
                int k = 0;
                for (int y = 0; y < pb.height; y++) {
                    for (int x = 0; x < pb.width; x++) {
                        int idx = y * rowstride + x * n_channels;
                        double l = (pixels[idx] + pixels[idx + 1] + pixels[idx + 2]) / (3.0 * 255.0);
                        v[k] = (float) (l - mean);
                        vsum += v[k] * v[k];
                        k++;
                    }
                }
                float std = (float) Math.sqrt (vsum / count + 1e-6);
                for (int i = 0; i < count; i++) v[i] /= std;
                norm_thumb = v;
                return mean;
            } catch (Error e) {
                return -1.0;
            }
        }

        private void add_list_row (string title, string subtitle) {
            var row = new Adw.ActionRow ();
            row.title = title;
            row.subtitle = subtitle;
            pairs_list.append (row);
        }

        private void check_ai_env_async () {
            string py = get_venv_python ();
            bool has_gpu = (PDEngine.has_gpu_support () == 1);
            new Thread<void*> ("check-ai-env", () => {
                string label = "Setup AI Env";
                bool highlight = true;
                if (py != "python3" && FileUtils.test (py, FileTest.EXISTS)) {
                    try {
                        string so, se; int st;
                        Process.spawn_sync (null, { py, "-c", "import torch, rawpy, onnx; print(torch.cuda.is_available())" }, null, SpawnFlags.SEARCH_PATH, null, out so, out se, out st);
                        if (st == 0) {
                            bool cuda_ok = so.strip ().down () == "true";
                            if (has_gpu && !cuda_ok) label = "Upgrade AI Env to GPU (CUDA)";
                            else { label = cuda_ok ? "AI Env Ready (CUDA) ✓" : "AI Env Ready (CPU) ✓"; highlight = false; }
                        }
                    } catch {}
                }
                Idle.add (() => {
                    btn_setup_env.label = label;
                    if (highlight) btn_setup_env.add_css_class ("suggested-action");
                    else btn_setup_env.remove_css_class ("suggested-action");
                    return false;
                });
                return null;
            });
        }

        private void setup_ai_venv () {
            btn_setup_env.sensitive = false;
            btn_start_cal.sensitive = false;
            progress_bar.visible = true;
            progress_bar.fraction = 0.2;
            bool has_gpu = (PDEngine.has_gpu_support () == 1);
            status_lbl.label = has_gpu ? "Installing CUDA GPU AI Environment…" : "Installing CPU AI Environment…";
            string venv_dir = Path.build_filename (Environment.get_user_data_dir (), "photodenoise", "venv");
            DirUtils.create_with_parents (Path.get_dirname (venv_dir), 0755);

            new Thread<void*> ("setup-ai-venv", () => {
                string pip_bin = Path.build_filename (venv_dir, "bin", "pip");
                string so, se; int st = 0;
                try {
                    Process.spawn_sync (null, { "rm", "-rf", venv_dir }, null, SpawnFlags.SEARCH_PATH, null, out so, out se, out st);
                    if (st == 0) Process.spawn_sync (null, { "python3", "-m", "venv", venv_dir }, null, SpawnFlags.SEARCH_PATH, null, out so, out se, out st);
                    if (st == 0) Process.spawn_sync (null, { pip_bin, "install", "-q", "--upgrade", "pip" }, null, SpawnFlags.SEARCH_PATH, null, out so, out se, out st);
                    if (st == 0) {
                        if (has_gpu) {
                            Process.spawn_sync (null, { pip_bin, "install", "-q", "torch", "--index-url", "https://" + "download.pytorch.org" + "/whl/cu124" }, null, SpawnFlags.SEARCH_PATH, null, out so, out se, out st);
                            if (st != 0) Process.spawn_sync (null, { pip_bin, "install", "-q", "torch", "--index-url", "https://" + "download.pytorch.org" + "/whl/cu121" }, null, SpawnFlags.SEARCH_PATH, null, out so, out se, out st);
                            if (st != 0) Process.spawn_sync (null, { pip_bin, "install", "-q", "torch" }, null, SpawnFlags.SEARCH_PATH, null, out so, out se, out st);
                        } else {
                            Process.spawn_sync (null, { pip_bin, "install", "-q", "torch" }, null, SpawnFlags.SEARCH_PATH, null, out so, out se, out st);
                        }
                    }
                    if (st == 0) Process.spawn_sync (null, { pip_bin, "install", "-q", "rawpy", "onnx", "onnxscript", has_gpu ? "onnxruntime-gpu<1.24" : "onnxruntime" }, null, SpawnFlags.SEARCH_PATH, null, out so, out se, out st);
                } catch { st = -1; }

                Idle.add (() => {
                    progress_bar.fraction = 1.0;
                    btn_setup_env.sensitive = true;
                    btn_start_cal.sensitive = (detected_camera != "" && (dark_files.length > 0 || clean_files.length > 0));
                    if (st == 0) {
                        status_lbl.label = "AI Environment ready! You can now train your sensor profile.";
                        check_ai_env_async ();
                    } else {
                        status_lbl.label = "AI Environment setup failed. Check internet connection.";
                    }
                    return false;
                });
                return null;
            });
        }

        private string get_venv_python () {
            string venv_py = Path.build_filename (Environment.get_user_data_dir (), "photodenoise", "venv", "bin", "python3");
            if (FileUtils.test (venv_py, FileTest.EXISTS)) return venv_py;
            return "python3";
        }

        private string find_train_script () {
            string[] cands = {
                Path.build_filename (Environment.get_home_dir (), "Dokumenty", "Debian", "PhotoStudio-Suite", "PhotoDenoise", "tools", "train_sensor_onnx.py"),
                Path.build_filename (Environment.get_current_dir (), "tools", "train_sensor_onnx.py"),
                "/usr/share/photodenoise/train_sensor_onnx.py"
            };
            foreach (string cand in cands) {
                if (FileUtils.test (cand, FileTest.EXISTS)) return cand;
            }
            return cands[0];
        }

        private void run_calibration () {
            btn_start_cal.sensitive = false;
            progress_bar.visible = true;
            progress_bar.fraction = 0.05;

            string safe_name = DenoiseItem.sanitize_camera_name (detected_camera);
            string out_pdcal = Path.build_filename (main_win.profiles_dir, safe_name + ".pdcal");
            string out_onnx = Path.build_filename (main_win.profiles_dir, safe_name + ".onnx");
            bool do_onnx = (chk_ai != null && chk_ai.active && clean_files.length > 0);
            bool force_cpu = !main_win.use_gpu;

            string[] darks = new string[dark_files.length];
            for (int i = 0; i < dark_files.length; i++) darks[i] = dark_files[i];

            string[] cleans = new string[clean_files.length];
            string[] noisys = new string[noisy_files.length];
            for (int i = 0; i < clean_files.length; i++) {
                cleans[i] = clean_files[i];
                noisys[i] = noisy_files[i];
            }
            string cam_copy = detected_camera;

            string train_summary = "";
            string last_py_err = "";
            new Thread<void*> ("sensor-calibrator", () => {
                int res = PDEngine.calibrate_sensor (
                    cam_copy, darks, darks.length, cleans, noisys, cleans.length, out_pdcal,
                    (prog, msg) => {
                        Idle.add (() => {
                            progress_bar.fraction = do_onnx ? (prog * 0.2) : prog;
                            status_lbl.label = msg;
                            return false;
                        });
                    }
                );

                if (res == 0 && do_onnx) {
                    string manifest_path = Path.build_filename (Environment.get_tmp_dir (), "pd_cal_manifest.json");
                    var jb = new Json.Builder ();
                    jb.begin_object ();
                    jb.set_member_name ("darks");
                    jb.begin_array ();
                    for (int i = 0; i < darks.length; i++) jb.add_string_value (darks[i]);
                    jb.end_array ();
                    jb.set_member_name ("scenes");
                    jb.begin_array ();
                    for (int g = 0; g < scene_groups.length; g++) {
                        var sg = scene_groups[g];
                        if (sg.clean_paths.length == 0 || sg.noisy_paths.length == 0) continue;
                        jb.begin_object ();
                        jb.set_member_name ("clean");
                        jb.begin_array ();
                        for (int k = 0; k < sg.clean_paths.length; k++) jb.add_string_value (sg.clean_paths[k]);
                        jb.end_array ();
                        jb.set_member_name ("noisy");
                        jb.begin_array ();
                        for (int k = 0; k < sg.noisy_paths.length; k++) jb.add_string_value (sg.noisy_paths[k]);
                        jb.end_array ();
                        jb.end_object ();
                    }
                    jb.end_array ();
                    jb.end_object ();
                    var jgen = new Json.Generator ();
                    jgen.pretty = true;
                    jgen.set_root (jb.get_root ());
                    try { jgen.to_file (manifest_path); } catch {}

                    string py = get_venv_python ();
                    string script = find_train_script ();
                    string[] argv = { py, script, "--manifest", manifest_path, "--output", out_onnx, "--epochs", "35" };
                    if (force_cpu) argv += "--cpu";

                    try {
                        Pid child_pid;
                        int std_out_fd;
                        int std_err_fd;
                        Process.spawn_async_with_pipes (null, argv, null, SpawnFlags.SEARCH_PATH | SpawnFlags.DO_NOT_REAP_CHILD, null, out child_pid, null, out std_out_fd, out std_err_fd);
                        var err_dis = new DataInputStream (new GLib.UnixInputStream (std_err_fd, true));
                        var err_thr = new Thread<void*> ("pd-cal-stderr", () => {
                            try {
                                string? el = null;
                                while ((el = err_dis.read_line (null)) != null) {
                                    if (el.strip () != "") last_py_err = el.strip ();
                                }
                            } catch (Error e) {}
                            return null;
                        });

                        var dis = new DataInputStream (new GLib.UnixInputStream (std_out_fd, true));
                        string? line = null;
                        while ((line = dis.read_line (null)) != null) {
                            if (line.strip () != "" && !line.has_prefix ("PROGRESS ") && !line.has_prefix ("FINAL_SUMMARY ")) last_py_err = line.strip ();
                            if (line.has_prefix ("FINAL_SUMMARY ")) train_summary = " [" + line.substring (14).strip () + "]";
                            if (line.has_prefix ("PROGRESS ")) {
                                string rest = line.substring (9);
                                int sp = rest.index_of_char (' ');
                                if (sp > 0) {
                                    double p_val = double.parse (rest.substring (0, sp).replace (".", ","));
                                    if (p_val <= 0.0) p_val = double.parse (rest.substring (0, sp));
                                    string st_txt = rest.substring (sp + 1);
                                    Idle.add (() => {
                                        progress_bar.fraction = 0.2 + p_val * 0.8;
                                        status_lbl.label = st_txt;
                                        return false;
                                    });
                                }
                            }
                        }
                        err_thr.join ();
                        int wait_status = 0;
                        pd_waitpid (child_pid, out wait_status, 0);
                        Process.close_pid (child_pid);
                        FileUtils.unlink (manifest_path);
                        if (!FileUtils.test (out_onnx, FileTest.EXISTS)) res = -10;
                    } catch { res = -11; }
                }

                Idle.add (() => {
                    btn_start_cal.sensitive = true;
                    if (res == 0) {
                        status_lbl.label = do_onnx
                            ? @"Done! Custom AI Profile (~5.0 MB)$train_summary saved to: $out_onnx"
                            : @"Done! Sensor profile saved to: $out_pdcal";
                        refresh_existing_profiles ();
                        main_win.refresh_profile_status ();
                    } else if (res == -10 || res == -11) {
                        status_lbl.label = last_py_err != "" ? @"AI Error: $last_py_err" : "Math profile (.pdcal) saved. For AI .onnx training ensure python3-torch & python3-rawpy.";
                        refresh_existing_profiles ();
                        main_win.refresh_profile_status ();
                    } else {
                        status_lbl.label = @"Calibration error (code $res).";
                    }
                    return false;
                });
                return null;
            });
        }
    }
}

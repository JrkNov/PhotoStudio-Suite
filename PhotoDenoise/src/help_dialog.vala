using Gtk;
using Adw;

namespace PhotoDenoise {
    public class PhotoDenoiseHelpDialog : Adw.Window {
        private ListBox topic_list;
        private Label content_label;
        private ScrolledWindow content_scroll;

        private string[] titles = {
            "1. Architecture & GPU/CPU Backends",
            "2. Batch Queue, Selection & Filters",
            "3. Denoise Inspector & Split Loupe",
            "4. Sensor Calibration & AI Training",
            "5. Batch Export to DNG & Shortcuts"
        };

        private string[] bodies;

        public PhotoDenoiseHelpDialog (Gtk.Window parent) {
            Object (transient_for: parent, modal: false, title: "PhotoDenoise — Complete User Guide", default_width: 960, default_height: 680);
            bodies = { build_ch1 (), build_ch2 (), build_ch3 (), build_ch4 (), build_ch5 () };

            var tv = new Adw.ToolbarView ();
            tv.add_top_bar (new Adw.HeaderBar ());

            var paned = new Paned (Orientation.HORIZONTAL);
            paned.position = 300;
            paned.shrink_start_child = false;
            paned.resize_start_child = false;
            paned.resize_end_child = true;

            topic_list = new ListBox ();
            topic_list.add_css_class ("navigation-sidebar");
            foreach (string t in titles) {
                var lbl = new Label (t);
                lbl.xalign = 0.0f; lbl.margin_start = 10; lbl.margin_end = 10; lbl.margin_top = 8; lbl.margin_bottom = 8;
                topic_list.append (lbl);
            }

            content_scroll = new ScrolledWindow ();
            content_scroll.set_policy (PolicyType.NEVER, PolicyType.AUTOMATIC);

            content_label = new Label ("");
            content_label.use_markup = true;
            content_label.wrap = true;
            content_label.xalign = 0.0f;
            content_label.yalign = 0.0f;
            content_label.margin_top = 18;
            content_label.margin_bottom = 24;
            content_label.margin_start = 24;
            content_label.margin_end = 24;

            content_scroll.set_child (content_label);
            paned.set_start_child (topic_list);
            paned.set_end_child (content_scroll);
            tv.set_content (paned);
            this.set_content (tv);

            topic_list.row_selected.connect ((row) => {
                if (row != null) {
                    int idx = row.get_index ();
                    if (idx >= 0 && idx < bodies.length) {
                        content_label.set_markup (bodies[idx]);
                        content_scroll.get_vadjustment ().set_value (0);
                    }
                }
            });

            var first = topic_list.get_row_at_index (0);
            if (first != null) topic_list.select_row (first);
        }

        private string build_ch1 () {
            return """<span size="x-large" weight="bold">1. Architecture &amp; GPU/CPU Acceleration Backends</span>

<b>PhotoDenoise</b> is a dedicated RAW neural denoising studio and sensor calibration trainer built for the <b>PhotoStudio Suite</b>. It removes high-ISO luminance and chroma noise directly in linear RAW space before demosaicing while preserving fine feather, fur, and foliage detail.

<b>Inference Backends:</b>
• <b>NVIDIA CUDA GPU (ONNX Runtime):</b> Hardware-accelerated inference on NVIDIA GPUs (e.g., RTX 3060) via the isolated Python virtual environment (<tt>~/.local/share/photodenoise/venv</tt>), processing 24 MP RAW files in ~1–2 seconds.
• <b>CPU Fallback:</b> Automatic multi-threaded CPU execution when no CUDA GPU is available.
• <b>2-Step AI Environment Setup:</b> Use the <b>Setup AI Env</b> button in the Calibrate tab to install or upgrade PyTorch + ONNX Runtime (CUDA or CPU) with live progress feedback.

<b>Shared Ecosystem Integration:</b>
• Trained neural models (<tt>.onnx</tt>) and camera sensor calibration files (<tt>.pdcal</tt>) are stored in <tt>~/.config/photostudio/sensor_profiles/</tt> and are automatically discovered by <b>PhotoLab</b> (Module <i>0. AI Sensor Denoise</i>).""";
        }

        private string build_ch2 () {
            return """<span size="x-large" weight="bold">2. Lighttable Queue, Filtering &amp; Batch Selection</span>

• <b>Open Folder (<tt>Ctrl+O</tt>):</b> Scans a directory for camera RAW files (<tt>.CR3</tt>, <tt>.CR2</tt>, <tt>.ARW</tt>, <tt>.NEF</tt>, <tt>.RAF</tt>, <tt>.ORF</tt>, <tt>.RW2</tt>, <tt>.DNG</tt>) and displays EXIF ISO, camera model, and rating badges.
• <b>ISO &amp; Rating Filters:</b> Filter your shoot by star rating (<tt>All</tt>, <tt>1★+</tt> … <tt>5★</tt>) or high-ISO threshold (<tt>ISO 800+</tt>, <tt>1600+</tt>, <tt>3200+</tt>, <tt>6400+</tt>) to isolate noisy frames quickly.
• <b>Multi-Selection:</b> Use <tt>Ctrl+Click</tt>, <tt>Shift+Click</tt>, or <tt>Ctrl+A</tt> to select multiple RAW files for batch denoising or parameter synchronization.
• <b>Enter Darkroom Inspector:</b> Double-click any thumbnail (or press <tt>Enter</tt>) to inspect and tune denoising parameters at 100%–400% magnification.""";
        }

        private string build_ch3 () {
            return """<span size="x-large" weight="bold">3. Denoise Inspector &amp; Split-Screen Loupe</span>

• <b>Sensor Profile Selection:</b> Automatically matches your camera body and ISO to the best trained <tt>.onnx</tt> + <tt>.pdcal</tt> sensor profile.
• <b>Strength &amp; Detail Recovery Sliders:</b>
  – <b>Denoise Strength (%):</b> Controls the blend between raw sensor signal and neural clean prediction.
  – <b>Detail &amp; Edge Preservation (%):</b> Restores micro-contrast and fine natural textures so surfaces never look plastic.
• <b>Interactive Before / After Split:</b> Drag the vertical divider directly across the zoomed preview to compare the noisy original RAW (left) against the AI-denoised output (right).
• <b>Navigation:</b> Zoom with the <b>Mouse Wheel</b> or <tt>Z</tt> (<tt>Fit / 100% / 200% / 400%</tt>), pan with <b>Left-Drag</b>, and <b>Double Left-Click</b> on the canvas (or press <tt>Esc</tt>) to return to Lighttable.""";
        }

        private string build_ch4 () {
            return """<span size="x-large" weight="bold">4. Camera Sensor Calibration &amp; Custom AI Model Training</span>

<b>PhotoDenoise</b> includes a built-in calibration and training pipeline so you can train a custom neural network tailored specifically to your own camera sensor:

1. <b>Capture Dark Frames (Step 1):</b> Put the lens cap on in darkness and shoot 5 RAW frames at each target ISO (<tt>1600–51200</tt>) to measure read noise and banding.
2. <b>Capture Scene Series (Step 2):</b> On a tripod with IBIS/OIS disabled, capture 5 diverse scenes with 5× <tt>ISO 100</tt> (burst-stacked into an ultra-clean ground truth) + 5× at each high ISO (<tt>1600–51200</tt>).
3. <b>Automatic Grouping &amp; Training (Step 3):</b> Select the calibration folder and click <b>Start Sensor Calibration</b> to generate both <tt>.pdcal</tt> and <tt>.onnx</tt> profiles shared automatically with <b>PhotoLab</b>.""";
        }

        private string build_ch5 () {
            return """<span size="x-large" weight="bold">5. Batch Export to Linear DNG &amp; Keyboard Shortcuts</span>

<b>Batch Export (<tt>Ctrl+E</tt>):</b>
• Processes all selected RAW files (or the active file) through the GPU/CPU neural denoiser and writes lossless <b>16-bit Linear DNG</b> files (<tt>*_denoised.dng</tt>) with complete EXIF/XMP camera metadata preserved.
• Resulting DNG files can be opened directly in <b>PhotoLab</b>, Darktable, or any standard RAW workflow.

<b>Keyboard Shortcuts:</b>
• <tt>Ctrl+O</tt> — Open RAW Folder  |  <tt>Ctrl+E</tt> — Batch Export to DNG  |  <tt>F1</tt> — User Guide  |  <tt>F11</tt> — Fullscreen
• <tt>Enter</tt> / <tt>Double Left-Click</tt> — Toggle Lighttable ↔ Darkroom Inspector
• <tt>Space</tt> / <tt>Right Arrow</tt> — Next Photo  |  <tt>BackSpace</tt> / <tt>Left Arrow</tt> — Previous Photo
• <tt>1–5</tt> — Set Star Rating  |  <tt>0</tt> / <tt>R</tt> — Clear Rating
• <tt>Z</tt> / <tt>Middle-Click</tt> — Cycle Zoom (<tt>Fit / 100% / 200% / 400%</tt>)  |  <tt>\</tt> — Toggle Before/After Split""";
        }
    }
}

using Gtk;
using Adw;

public class PhotoLabHelpDialog : Adw.Window {
    private ListBox topic_list;
    private Label content_label;
    private ScrolledWindow content_scroll;

    private string[] titles = {
        "1. Architecture & Pipeline",
        "2. Step-by-Step RAW Workflow",
        "3. Lighttable & Custom Presets",
        "4. Darkroom Canvas & Loupe",
        "5. Tone: Exposure, AgX & LC",
        "6. Color: WB & Color Balance",
        "7. Optics, AI Denoise & Crop",
        "8. Local Masks & 360° Hue Ring",
        "9. Export Profiles & Shortcuts"
    };

    private string[] bodies;

    public PhotoLabHelpDialog (Gtk.Window parent) {
        Object (transient_for: parent, modal: false, title: "PhotoLab — Complete User Guide", default_width: 980, default_height: 700);
        bodies = { build_ch1 (), build_ch_wf (), build_ch2 (), build_ch3 (), build_ch4 (), build_ch5 (), build_ch6 (), build_ch7 (), build_ch8 () };

        var tv = new Adw.ToolbarView ();
        tv.add_top_bar (new Adw.HeaderBar ());

        var paned = new Paned (Orientation.HORIZONTAL);
        paned.position = 290;
        paned.shrink_start_child = false;
        paned.resize_start_child = false;
        paned.resize_end_child = true;

        topic_list = new ListBox ();
        topic_list.add_css_class ("navigation-sidebar");
        foreach (string title_item in titles) {
            var lbl = new Label (title_item);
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
        return """<span size="x-large" weight="bold">1. Architecture &amp; Scene-Referred Pipeline</span>

<b>PhotoLab</b> is a non-destructive 32-bit floating-point linear RAW and JPEG processor accelerated by OpenCL GPU and OpenMP multi-threading. All adjustments are saved automatically to sidecar files (<tt>.photolab.json</tt>), keeping your original camera files untouched.

<b>Processing Order (Fixed Color-Science Pipeline):</b>
• <b>0. AI Sensor Denoise:</b> Linear sensor-profiled neural noise reduction (<tt>.onnx</tt> + <tt>.pdcal</tt>) — active on RAW files.
• <b>1. Lens Correction (Lensfun):</b> Chromatic aberration (TCA), vignetting, and geometric distortion correction based on camera/lens EXIF.
• <b>2. Crop &amp; 3. Rotate / Perspective:</b> Non-destructive framing, aspect ratio lock, horizon straightening, and vertical/horizontal keystone tilt.
• <b>4. White Balance:</b> Linear scene-referred Temperature (1400–12000 K) and Tint adjustments.
• <b>5. Exposure &amp; Highlights:</b> Scene-referred EV exposure, highlight recovery, shadow lift, and black point (supports multiple masked instances via <tt>+</tt>).
• <b>6. AgX Filmic Tone Mapping:</b> Smooth scene-to-display dynamic range compression with natural highlight desaturation.
• <b>7. Color Balance:</b> Perceptual vibrance, saturation, and split shadow/highlight color grading (supports multiple masked instances).
• <b>8. Local Contrast:</b> Multi-scale clarity and micro-contrast (positive for crisp detail, negative for dreamy Orton/bokeh softening; supports multiple masked instances).
• <b>9. Denoise (Luma &amp; Chroma) &amp; 10. Sharpen:</b> Post-tone-mapping noise cleanup and edge-aware deconvolution sharpening (supports multiple masked instances).""";
    }

    private string build_ch_wf () {
        return """<span size="x-large" weight="bold">2. Recommended Step-by-Step RAW Workflow</span>

1. <b>Open Folder:</b> Press <tt>Ctrl+O</tt> (or launch directly from <b>PhotoLeader</b> / <b>PhotoSort</b>) to load your shoot into <b>Lighttable</b>.
2. <b>Filter &amp; Rate:</b> Use <tt>1–5</tt> for star ratings, <tt>R</tt> to mark rejected shots (<tt>0★</tt>), and the top filter pills (<tt>All</tt>, <tt>Edited</tt>, <tt>Unedited</tt>, <tt>1★+</tt> … <tt>5★</tt>) to focus on your keepers.
3. <b>Enter Darkroom:</b> Double-click a photo (or press <tt>Enter</tt>) to open the full-resolution editor.
4. <b>Sensor Denoise &amp; Optics:</b> Enable <b>0. AI Sensor Denoise</b> (choose <i>Active in Preview</i> while tuning, or <i>Export Only</i> for maximum speed on low-ISO shots) and verify <b>1. Lens Correction</b>.
5. <b>Framing &amp; White Balance:</b> Set composition in <b>2. Crop</b> / <b>3. Rotate</b>, then balance color temperature in <b>4. White Balance</b>.
6. <b>Global Tone &amp; Contrast:</b> Shape overall brightness in <b>5. Exposure</b> and contrast/roll-off in <b>6. AgX Tone Mapping</b>.
7. <b>Local Adjustments (Layers):</b> Click <tt>+</tt> on <b>Exposure</b>, <b>Color Balance</b>, <b>Local Contrast</b>, or <b>Sharpen</b> to add independent masked layers (Radial, Linear, Brush, Path, or Parametric Jz/hz).
8. <b>Batch Copy or Save Preset:</b> Save your look as a custom user preset (<tt>+</tt> in the top preset bar) or copy styles across a burst in <b>Lighttable</b> (<tt>Ctrl+C</tt> / <tt>Ctrl+V</tt> / <tt>Ctrl+Shift+V</tt>).
9. <b>Export:</b> Press <tt>Ctrl+E</tt> to export color-managed sRGB JPEGs or 16-bit TIFFs with full EXIF/XMP metadata.""";
    }

    private string build_ch2 () {
        return """<span size="x-large" weight="bold">3. Lighttable, Batch Styles &amp; User Preset Manager</span>

<b>Lighttable Grid &amp; Filmstrip:</b>
• Switch between <b>Lighttable</b> and <b>Darkroom</b> anytime via the header switcher or by double-clicking any thumbnail.
• In <b>Darkroom</b>, toggle the bottom <b>Filmstrip</b> with <tt>F</tt> and the right <b>Modules Panel</b> with <tt>D</tt>.
• Use <tt>Space</tt> / <tt>Right Arrow</tt> and <tt>BackSpace</tt> / <tt>Left Arrow</tt> to step through photos rapidly.

<b>Copying &amp; Pasting Styles:</b>
• <tt>Ctrl+C</tt> — Copy all edits from the selected/current photo.
• <tt>Ctrl+V</tt> — Paste full copied edits onto all selected photos in Lighttable.
• <tt>Ctrl+Shift+C</tt> / <tt>Ctrl+Shift+V</tt> — <b>Selective Copy / Paste</b> dialog allowing you to pick individual modules and choose whether to include local masks.

<b>Custom User Presets (<tt>+</tt>, <tt>−</tt>, <tt>⚙</tt>):</b>
• <b>Save Preset (<tt>+</tt>):</b> Choose which of the 11 modules to store and toggle <b>Reset unchecked modules to default when applying</b> (recommended for complete looks so previous crops/masks do not carry over).
• <b>Manage User Presets (<tt>⚙</tt>):</b> Open the Preset Manager to <b>Update</b> a preset from the currently open photo, <b>Rename</b> it, or <b>Delete</b> obsolete presets.""";
    }

    private string build_ch3 () {
        return """<span size="x-large" weight="bold">4. Darkroom Canvas, Zoom &amp; Inspection Tools</span>

• <b>Zoom &amp; Pan:</b> Use the <b>Mouse Wheel</b> to zoom smoothly toward the cursor, or press <tt>Z</tt> / <b>Middle-Click</b> to cycle <i>Fit → 100% → 200% → 400%</i>. Drag with the <b>Left Mouse Button</b> to pan.
• <b>Before / After Split (<tt>\</tt>):</b> Toggle split-screen comparison against the unedited base image; drag the vertical divider line directly on the canvas.
• <b>Clipping Indicator (<tt>O</tt>):</b> Highlight blown highlights in red and crushed blacks in blue.
• <b>Resolution, EXIF &amp; GPU Telemetry:</b> Live RGB histogram in the right panel, image pixel dimensions and EXIF settings in the Darkroom header bar, hover EXIF tooltips on Lighttable thumbnails, and real-time OpenCL GPU load readout.
• <b>Configurable 32-bit RAW RAM Cache (<tt>Menu → Hardware → RAW Cache Limit (RAM)</tt>):</b> Choose between <b>Low (8 GB / ≤12 Mpx)</b>, <b>Standard (16 GB / ≤26 Mpx)</b>, <b>High (32 GB / ≤48 Mpx)</b>, and <b>Max (64 GB / ≤65 Mpx)</b> so the full 32-bit linear buffer stays cached in RAM for instant, flicker-free slider adjustments.
• <b>Scrolling Modules &amp; Sliders:</b> Scroll the mouse wheel over any slider (or the 360° Hue wheel) to adjust values in calibrated steps; scroll over module headers/gaps to scroll the module list smoothly.""";
    }

    private string build_ch4 () {
        return """<span size="x-large" weight="bold">5. Tone Modules: Exposure, AgX &amp; Local Contrast</span>

• <b>5. Exposure &amp; Highlights:</b> Adjusts linear exposure in stops (<tt>EV</tt>), compresses bright highlights, lifts deep shadows, and sets the black point. Supports multiple stacked instances (<tt>+</tt>).
• <b>6. AgX Tone Mapping &amp; Vignette:</b> Filmic S-curve mapper with <i>Contrast</i>, <i>White Relative Exposure</i>, <i>Black Relative Exposure</i>, <i>Punch</i>, <i>Highlight Shoulder</i>, and post-crop creative <i>Vignette</i> (<tt>-1.0</tt> to <tt>+0.5</tt>) to gently darken or brighten image corners.
• <b>8. Local Contrast:</b>
  – <b>Positive values (<tt>+0.10</tt> to <tt>+0.60</tt>):</b> Enhances feathers, fur, foliage, and architectural micro-texture.
  – <b>Negative values (<tt>-0.05</tt> to <tt>-2.50</tt>):</b> Smooth, edge-preserving micro-contrast softening across the entire slider range — ideal for gentle skin/surface smoothing or turning masked backgrounds into creamy bokeh without losing main contours.""";
    }

    private string build_ch5 () {
        return """<span size="x-large" weight="bold">6. Color Modules: White Balance &amp; Color Balance</span>

• <b>4. White Balance:</b> Adjusts color temperature (<tt>1400 K – 12000 K</tt>) and green/magenta tint in linear scene-referred space prior to tone mapping.
• <b>7. Color Balance:</b> Perceptual <i>Vibrance</i> (protects already saturated colors and skin tones), global <i>Saturation</i>, and independent <i>Shadows Warmth</i> / <i>Highlights Warmth</i> split toning. Supports multiple masked instances (<tt>+</tt>).""";
    }

    private string build_ch6 () {
        return """<span size="x-large" weight="bold">7. Optics, AI Sensor Denoise, Crop &amp; Sharpen</span>

• <b>0. AI Sensor Denoise:</b> Neural noise reduction driven by camera sensor profiles (<tt>.onnx</tt> + <tt>.pdcal</tt>) trained in <b>PhotoDenoise</b>.
  – <i>Note:</i> AI Sensor Denoise operates on raw sensor data (<tt>.CR3</tt>, <tt>.ARW</tt>, <tt>.NEF</tt>, <tt>.DNG</tt>, etc.) and is automatically bypassed when editing already-developed JPEG/TIFF files.
  – Choose <b>Off</b>, <b>Export Only</b> (zero preview overhead while editing), or <b>Active in Preview</b> (live neural denoising on canvas).
• <b>1. Lens Correction (Lensfun):</b> Automatic optical profile lookup by camera and lens EXIF with manual TCA, vignetting, and distortion sliders.
• <b>2. Crop &amp; 3. Rotate / Perspective:</b> Interactive on-canvas crop handles with aspect ratio presets (<tt>Free Aspect</tt>, <tt>3:2 (10×15)</tt>, <tt>4:3</tt>, <tt>5:4 (8×10)</tt>, <tt>7:5 (13×18)</tt>, <tt>√2:1 (ISO A4/A5)</tt>, <tt>16:9</tt>, <tt>1:1</tt> plus <b>Flip</b>) plus rotation and vertical/horizontal keystone correction.
• <b>9. Denoise &amp; 10. Sharpen:</b> Secondary luma/chroma smoothing and edge-aware sharpening with threshold protection against amplifying background grain.""";
    }

    private string build_ch7 () {
        return """<span size="x-large" weight="bold">8. Local Masks, 360° Hue Ring &amp; Header Eye Toggle</span>

Modules <b>5, 6, 7, 8, 9, 10</b> and every added layer (<tt>+</tt>) feature an independent masking engine:
• <b>Mask Shapes:</b> <i>None</i>, <i>Radial Gradient (Ellipse)</i>, <i>Linear Gradient</i>, <i>Drawn Brush</i>, <i>Parametric Only (Jz / hz)</i>, and <i>Closed Bezier Path</i>.
• <b>On-Canvas Handles:</b> Drag the center to move, drag perimeter handles to resize/rotate, or use the mouse wheel over an active mask to adjust feathering.
• <b>Parametric Mask (Jz / hz):</b> Combine any drawn shape (or apply globally) with perceptual lightness (<tt>Jz Min / Max / Feather</tt>) and the interactive <b>360° Hue Ring</b> (drag around the ring for Hue Center, scroll wheel for Hue Width).
• <b>Header Eye Toggle (<tt>view-reveal-symbolic</tt>):</b> Whenever a module or layer has an active mask, an <b>eye icon</b> appears directly in its header bar next to the module title. Click it anytime — even when the module is collapsed — to preview the yellow mask overlay and on-canvas handles (exclusive: enabling one eye automatically turns off any other).""";
    }

    private string build_ch8 () {
        return """<span size="x-large" weight="bold">9. Export Profiles &amp; Complete Keyboard Shortcuts</span>

<b>Export Dialog (<tt>Ctrl+E</tt>):</b>
• Export selected photos from Lighttable or the active photo from Darkroom.
• Choose <b>JPEG</b> (1–100% quality) or <b>16-bit TIFF</b>, optional long-edge resizing, output subfolder/directory, and collision policy (<i>Auto-number</i>, <i>Overwrite</i>, or <i>Skip</i>).
• Preserves full EXIF exposure data (<tt>ExposureTime</tt>, <tt>FNumber</tt>, <tt>ISO</tt>, <tt>FocalLength</tt>, camera/lens tags), GPS coordinates, XMP ratings/keywords, and embeds the sRGB IEC61966-2.1 color profile.

<b>Keyboard Shortcuts:</b>
• <tt>Ctrl+O</tt> — Open Folder  |  <tt>Ctrl+Z</tt> (or toolbar <tt>↶</tt>) — Undo (up to 25 steps)  |  <tt>Ctrl+E</tt> — Export  |  <tt>Ctrl+S</tt> — Save Sidecar  |  <tt>F1</tt> — User Guide  |  <tt>F11</tt> — Fullscreen
• <tt>Space</tt> / <tt>Right Arrow</tt> — Next Photo  |  <tt>BackSpace</tt> / <tt>Left Arrow</tt> — Previous Photo
• <tt>1–5</tt> — Set Star Rating  |  <tt>0</tt> / <tt>R</tt> — Clear Rating / Reject
• <tt>Z</tt> / <tt>Middle-Click</tt> — Cycle Zoom (Fit / 100% / 200% / 400%)
• <tt>\</tt> — Before / After Split  |  <tt>O</tt> — Clipping Warning
• <tt>F</tt> — Toggle Bottom Filmstrip  |  <tt>D</tt> — Toggle Right Modules Panel
• <tt>Ctrl+C</tt> / <tt>Ctrl+V</tt> — Copy / Paste Full Style  |  <tt>Ctrl+Shift+C</tt> / <tt>Ctrl+Shift+V</tt> — Selective Copy / Paste""";
    }
}

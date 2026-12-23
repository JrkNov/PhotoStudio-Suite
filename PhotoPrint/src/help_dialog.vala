using Gtk;
using Adw;

public class PhotoPrintHelpDialog : Adw.Window {
    private ListBox topic_list;
    private Label content_label;
    private ScrolledWindow content_scroll;

    private string[] titles = {
        "1. Overview & Workflow",
        "2. Selection Assistant & DPI",
        "3. Detail, Loupe & Clipping",
        "4. Page Layout & Print Preview",
        "5. Practical Printing Examples",
        "6. Shortcuts & Configuration"
    };

    private string[] bodies;

    public PhotoPrintHelpDialog (Gtk.Window parent) {
        Object (transient_for: parent, modal: false, title: "PhotoPrint — Complete User Guide", default_width: 960, default_height: 680);
        bodies = { build_ch1 (), build_ch2 (), build_ch3 (), build_ch4 (), build_ch5 (), build_ch6 () };

        var tv = new Adw.ToolbarView ();
        tv.add_top_bar (new Adw.HeaderBar ());

        var paned = new Paned (Orientation.HORIZONTAL);
        paned.position = 275;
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
        content_label.selectable = true;
        content_label.wrap = true;
        content_label.xalign = 0.0f;
        content_label.yalign = 0.0f;
        content_label.margin_start = 24;
        content_label.margin_end = 24;
        content_label.margin_top = 20;
        content_label.margin_bottom = 24;
        content_scroll.set_child (content_label);

        topic_list.row_selected.connect ((row) => {
            if (row != null) {
                int idx = row.get_index ();
                if (idx >= 0 && idx < bodies.length) {
                    content_label.set_markup (bodies[idx]);
                    content_scroll.vadjustment.value = 0;
                }
            }
        });

        paned.set_start_child (topic_list);
        paned.set_end_child (content_scroll);
        tv.set_content (paned);
        set_content (tv);

        var keys = new EventControllerKey ();
        keys.key_pressed.connect ((keyval, keycode, state) => {
            if (keyval == Gdk.Key.Escape) { this.close (); return true; }
            return false;
        });
        tv.add_controller (keys);

        topic_list.select_row (topic_list.get_row_at_index (0));
    }

    private string build_ch1 () {
        return "<span size='large' weight='bold'>1. Overview &amp; Printing Workflow</span>\n\nPhotoPrint is a dedicated photo printing and sheet preview workspace built for the PhotoStudio Suite (one photo per sheet, supporting <b>JPEG</b> and <b>PNG</b> files).\n\n<b>Three-Stage Printing Workflow</b>\n1. <b>Select Photos</b>: Open any photography folder (or send selected keepers directly from <b>PhotoLeader</b> via <b>Print Selected via PhotoPrint</b>), check the photos you want to print, check <b>Theoretical DPI</b>, and configure paper format, orientation, and overlays.\n2. <b>Detail &amp; Loupe</b>: Inspect critical sharpness at 1:1, check <b>Clipping Alerts (O)</b>, and toggle <b>Marked for Print (M / 0)</b> while browsing.\n3. <b>Print Preview</b>: Click <b>PRINT PREVIEW</b> to inspect each sheet WYSIWYG, exclude unwanted sheets (<b>Del / K</b>), and send the job to your printer or PDF via <b>PRINT NOW (P)</b>.";
    }

    private string build_ch2 () {
        return "<span size='large' weight='bold'>2. Selection Assistant, EXIF &amp; Theoretical DPI</span>\n\n<b>Opening Folders &amp; Selecting Photos</b>\n• Click the top-left folder button (or <i>Menu → Open Folder...</i>) to scan a directory of <i>.jpg, .jpeg, .png</i> images.\n• Navigate thumbnails with <b>Arrow Keys</b> or <b>Space / BackSpace</b> and check the selection box on any card (or press <b>M / 0</b>) to add it to the print queue.\n• Use the <b>Selection Assistant</b> buttons in the left panel for one-click batch selection:\n  – <b>Landscape (+ Square)</b> / <b>Portrait (+ Square)</b>: Automatically selects all matching photos and switches <b>Paper Orientation</b> accordingly.\n  – <b>Select All</b> / <b>Clear Selection</b>: Checks or clears all photos in the folder.\n\n<b>Live Preview Card &amp; Theoretical DPI</b>\n• Selecting any thumbnail displays its large preview, resolution, capture date, EXIF summary, and exact <b>Theoretical DPI</b> calculated dynamically for your chosen paper format and layout style.";
    }

    private string build_ch3 () {
        return "<span size='large' weight='bold'>3. Detail, Wheel Loupe &amp; Clipping Alerts</span>\n\nDouble-click any thumbnail in <b>Select Photos</b> (or press <b>Enter</b>) to inspect full resolution before printing:\n\n<b>Zooming, Panning &amp; Clipping</b>\n• <b>Wheel Loupe (Z) / Middle-Click:</b> When <b>Wheel Loupe (Z)</b> is off, the mouse wheel steps through photos; when enabled, scrolling zooms smoothly from <b>1.0×</b> up to <b>10.0×</b> centered on the cursor (and preserves zoom/pan across consecutive photos for side-by-side sharpness comparison).\n• <b>Drag &amp; Reset View (X):</b> Drag to pan when zoomed in; press <b>X</b> or <b>right double-click</b> to reset zoom and clipping.\n• <b>Clipping Alerts (O) / Single Right-Click:</b> Highlights blown highlights (≥250) in red and crushed blacks (≤5) in blue.\n• <b>Marked for Print (M / 0) &amp; Esc / Double Left-Click:</b> Toggle print selection directly in Detail view and press <b>Esc</b> or <b>double left-click</b> on the canvas to return to <b>Select Photos</b>.";
    }

    private string build_ch4 () {
        return "<span size='large' weight='bold'>4. Page Layout, Overlays &amp; Interactive Print Preview</span>\n\n<b>Paper Format, Orientation &amp; Layout Style</b>\n• <b>Paper Format</b>: Choose <b>10 × 15 cm Paper</b>, <b>13 × 18 cm Paper</b>, or <b>A4 Paper (21 × 29.7 cm)</b>.\n• <b>Paper Orientation</b>: Choose <b>Landscape</b> or <b>Portrait</b> (automatically matched when using the <i>Landscape (+ Square)</i> or <i>Portrait (+ Square)</i> Selection Assistant buttons).\n• <b>Layout Style</b>:\n  – <b>Fill &amp; Crop (Borderless)</b>: Exact <b>100% (1:1) borderless coverage</b> with zero artificial shrinking; Print Preview shades trimmed overhang areas outside the paper edge.\n  – <b>Fit Entire Photo (White Borders)</b>: Scales the entire image inside the sheet without cropping.\n\n<b>Print Overlays &amp; Interactive Print Preview</b>\n• <b>Print Date &amp; Time</b>: Prints the EXIF capture date/time in the corner (select <b>European (DD. MM. YYYY)</b>, <b>American (MM/DD/YYYY)</b>, or <b>International (ISO)</b> in the top-right menu).\n• <b>Print EXIF Metadata</b>: Prints focal length, shutter speed, aperture, and ISO.\n• <b>Custom Watermark</b>: Prints your custom text string (for example <tt>© George 2026</tt>).\n• Click <b>PRINT PREVIEW</b> to inspect every sheet WYSIWYG, browse via <b>mouse wheel</b>, <b>Arrow Keys</b>, or <b>Space / Backspace</b>, remove a sheet with <b>Del / K</b>, and launch printing with <b>PRINT NOW (P)</b>.";
    }

    private string build_ch5 () {
        return "<span size='large' weight='bold'>5. Practical Printing Examples</span>\n\n<b>Example 1 — Borderless 10×15 cm or A4 Landscape Batch</b>\n1. Set <b>Paper Format</b> to <b>10 × 15 cm Paper</b> or <b>A4 Paper (21 × 29.7 cm)</b> and <b>Layout Style</b> to <b>Fill &amp; Crop (Borderless)</b>.\n2. Click <b>Landscape (+ Square)</b> in the Selection Assistant to select all horizontal photos and switch orientation to <b>Landscape</b> automatically.\n3. Click <b>PRINT PREVIEW</b>, verify the shaded crop overhang, press <b>P</b>, and select the matching borderless paper preset in your printer driver.\n\n<b>Example 2 — Full-Frame Prints with Date &amp; EXIF Caption</b>\n1. Set <b>Layout Style</b> to <b>Fit Entire Photo (White Borders)</b> so nothing is cropped.\n2. Check <b>Print Date &amp; Time</b>, <b>Print EXIF Metadata</b>, and/or enter a <b>Custom Watermark</b>, then click <b>PRINT PREVIEW</b> and <b>PRINT NOW (P)</b>.";
    }

    private string build_ch6 () {
        return "<span size='large' weight='bold'>6. Keyboard Shortcuts &amp; Configuration</span>\n\n<b>Navigation &amp; Selection</b>\n• <b>Enter / Double-Click</b>: Open selected photo in <b>Detail &amp; Loupe</b>\n• <b>Arrow Keys / Space / BackSpace</b>: Navigate thumbnails or preview sheets\n• <b>M or 0</b>: Toggle <i>Marked for Print</i> in <b>Select Photos</b> or <b>Detail &amp; Loupe</b>\n• <b>Esc / Double Left-Click</b>: Return from <b>Detail &amp; Loupe</b> to <b>Select Photos</b>\n\n<b>Detail Loupe, Print Preview &amp; General</b>\n• <b>Z or Middle-Click</b>: Toggle <b>Wheel Loupe (Z)</b> (when active, Mouse Wheel zooms <b>1.0×–10.0×</b>; when off, Mouse Wheel steps photos)\n• <b>O or Single Right-Click</b>: Toggle <b>Clipping Alerts (O)</b> · <b>X or Right Double-Click</b>: <b>Reset View (X)</b>\n• <b>Space / Page Down / Wheel Down</b>: Next sheet in Print Preview · <b>Backspace / Page Up / Wheel Up</b>: Previous sheet\n• <b>Del or K</b>: Exclude current sheet from Print Preview · <b>P</b>: Open system Print Dialog (<i>PRINT NOW</i>)\n• <b>F11</b>: Toggle Fullscreen · <b>F1</b>: Open this User Guide\n\n<b>Configuration &amp; Cache</b>\n• Settings (window size, theme, paper format, orientation, layout style, overlay toggles, custom watermark, and date format) are saved to <tt>~/.config/photoprint/settings.json</tt>; thumbnail cache is stored in <tt>~/.cache/photoprint/</tt>.";
    }
}

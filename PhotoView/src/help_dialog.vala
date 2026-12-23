using Gtk;
using Adw;

public class PhotoViewHelpDialog : Adw.Window {
    private ListBox topic_list;
    private Label content_label;
    private ScrolledWindow content_scroll;

    private string[] titles = {
        "1. Overview & RAW Viewing",
        "2. Loupe, Zoom & Clipping",
        "3. EXIF Inspector & Info Bar",
        "4. Slideshow & Ken Burns",
        "5. Suite & File Actions",
        "6. Complete Shortcuts"
    };

    private string[] bodies;

    public PhotoViewHelpDialog (Gtk.Window parent) {
        Object (transient_for: parent, modal: false, title: "PhotoView — Complete User Guide", default_width: 940, default_height: 660);
        bodies = { build_ch1 (), build_ch2 (), build_ch3 (), build_ch4 (), build_ch5 (), build_ch6 () };

        var tv = new Adw.ToolbarView ();
        tv.add_top_bar (new Adw.HeaderBar ());

        var paned = new Paned (Orientation.HORIZONTAL);
        paned.position = 240;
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
    private string build_ch1 () { return "<span size='large' weight='bold'>1. Overview &amp; Fast RAW/JPEG Viewing</span>\n\nPhotoView is a lightweight, high-speed standalone image, SVG, and RAW viewer built for the PhotoStudio Suite.\n\n<b>Instant Browsing &amp; RAW+JPEG Pairing</b>\n• Launch PhotoView directly from your file manager on any photo, or open a photo/folder inside the app via <b>Ctrl+O</b>.\n• Automatically pairs matching RAW and JPEG files in the same directory so you browse cleanly without duplicates.\n• Automatically honors EXIF camera orientation tags and displays crisp previews with zero catalog overhead."; }
    private string build_ch2 () { return "<span size='large' weight='bold'>2. Loupe, Zoom &amp; Clipping Warnings</span>\n\n<b>Loupe &amp; Panning Controls</b>\n• Press <b>Z</b> (or toggle the Loupe button) to inspect critical sharpness at 1:1 / magnified view.\n• Use <b>+ / -</b> or the <b>Mouse Wheel</b> to zoom smoothly in and out.\n• Drag with the left mouse button (or use <b>Arrow Keys</b> while zoomed in) to pan around the image.\n• Press <b>X</b> (or double left/right-click) to reset zoom and pan back to Fit.\n\n<b>Highlight &amp; Shadow Clipping Warnings</b>\n• Press <b>O</b> (or single right-click) to toggle exposure clipping overlays: blown-out pure whites appear in red and crushed pure blacks appear in blue."; }
    private string build_ch3 () { return "<span size='large' weight='bold'>3. EXIF Inspector &amp; Info Bar</span>\n\n<b>Read-Only Safety &amp; Metadata Details</b>\n• PhotoView never modifies your original image files or sidecars while browsing.\n• Press <b>I</b> to toggle the compact bottom info bar (filename, dimensions, camera settings).\n• Press <b>D</b> to toggle the detailed right-hand EXIF inspector panel (camera body, lens model, focal length, aperture, shutter speed, ISO, exposure bias, GPS coordinates, and embedded keywords)."; }
    private string build_ch4 () { return "<span size='large' weight='bold'>4. Slideshow &amp; Ken Burns Presentation</span>\n\n<b>Full-Screen Slideshows</b>\n• Press <b>F11</b> to enter distraction-free Fullscreen mode (hides the window title bar).\n• Press <b>S</b> to start or stop an automatic timed slideshow across the current folder using the toolbar interval selector (<b>1s / 2s / 3s / 5s / 8s</b>). Both <b>Fullscreen (F11)</b> and <b>Slideshow (S)</b> automatically switch the backdrop to pure black (<tt>#000000</tt>).\n• Press <b>B</b> to toggle smooth <b>Ken Burns</b> cinematic pan-and-zoom motion during slideshows."; }
    private string build_ch5 () { return "<span size='large' weight='bold'>5. PhotoStudio Suite &amp; File Actions</span>\n\n<b>Seamless Handoff Across Suite Apps</b>\n• <b>Develop in PhotoLab (E)</b>: Opens the currently viewed RAW or JPEG file directly in <b>PhotoLab</b> for non-destructive development.\n• <b>Open Folder in PhotoLeader</b>: Launches the full catalog manager on the current directory.\n• <b>Print Folder in PhotoPrint</b>: Sends the current photo or folder straight to <b>PhotoPrint</b> for page layout.\n\n<b>File Management</b>\n• Use the detail toolbar buttons to <b>Copy to Folder</b>, <b>Open With...</b> external editors, or safely <b>Delete</b> unwanted files."; }
    private string build_ch6 () { return "<span size='large' weight='bold'>6. Complete Keyboard &amp; Mouse Shortcuts</span>\n\n<b>Navigation &amp; Window</b>\n• <b>Space / PageDown / Right Arrow</b>: Next photo\n• <b>BackSpace / PageUp / Left Arrow</b>: Previous photo\n• <b>Ctrl+O</b>: Open photo or folder  |  <b>Ctrl+C</b>: Copy current file(s) to system clipboard  |  <b>Ctrl+P</b>: Print image  |  <b>F1</b>: User Guide  |  <b>F11</b>: Fullscreen  |  <b>Esc</b>: Exit PhotoView\n\n<b>Inspection, Presentation &amp; Editing</b>\n• <b>Z</b>: Toggle 1:1 Loupe  |  <b>+ / - / Mouse Wheel</b>: Zoom  |  <b>X / 2× Right-Click</b>: Reset View\n• <b>O / 1× Right-Click</b>: Toggle Highlight/Shadow Clipping Warnings\n• <b>I</b>: Toggle Info Bar  |  <b>D</b>: Toggle EXIF Inspector Panel\n• <b>S</b>: Slideshow  |  <b>B</b>: Ken Burns Effect  |  <b>E</b>: Develop in PhotoLab"; }
}

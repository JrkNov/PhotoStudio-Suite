using Gtk;
using Adw;

public class PhotoSortHelpDialog : Adw.Window {
    private ListBox topic_list;
    private Label content_label;
    private ScrolledWindow content_scroll;

    private string[] titles = {
        "1. Overview & RAW+JPEG Pairs",
        "2. Wildlife Culling Workflow",
        "3. Loupe, Zoom & Filmstrip",
        "4. Safe Deletion & Ratings",
        "5. Complete Shortcuts"
    };

    private string[] bodies;

    public PhotoSortHelpDialog (Gtk.Window parent) {
        Object (transient_for: parent, modal: false, title: "PhotoSort — Complete User Guide", default_width: 940, default_height: 660);
        bodies = { build_ch1 (), build_ch2 (), build_ch3 (), build_ch4 (), build_ch5 () };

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
    private string build_ch1 () { return "<span size='large' weight='bold'>1. Overview &amp; RAW+JPEG Pair Architecture</span>\n\nPhotoSort is a high-speed wildlife and burst-shooting culling studio engineered to narrow down thousands of shots to the sharpest keepers in minutes.\n\n<b>Unified RAW+JPEG Pair Handling</b>\n• Matching RAW and JPEG files (e.g. <b>DSC_0001.ARW</b> + <b>DSC_0001.JPG</b>) are automatically grouped as a single logical pair.\n• Every star rating you assign is written immediately into standard XMP/EXIF metadata so it transfers seamlessly to <b>PhotoLeader</b> and <b>PhotoLab</b>.\n• Deleting a single shot (<b>Del</b>) or purging unrated shots (<b>Shift+Del</b>) cleans up both the JPEG and RAW files together so no orphaned files remain."; }
    private string build_ch2 () { return "<span size='large' weight='bold'>2. Wildlife Elimination Culling Workflow</span>\n\nFollow this proven multi-pass elimination workflow (inspired by Jan Wegener's wildlife culling technique) when returning from a shoot with hundreds or thousands of burst frames:\n\n<b>Pass 1 — Rapid First Sweep (Tagging Keepers)</b>\n1. Open your memory card dump folder via the top-left folder button.\n2. Step rapidly through each burst sequence using <b>Space / PageDown</b>. Enable the <b>1:1 Loupe (Z)</b> to verify critical eye sharpness.\n3. Whenever you spot a sharp, well-composed frame, press <b>1</b> (or <b>0</b> on an unrated image) to flag it as a candidate.\n\n<b>Purge Pass 1 Rejects (Shift+Del)</b>\n4. Once you reach the end of the folder, press <b>Shift+Del</b> (or choose <b>Delete All Unrated</b> in the menu). Every unrated (<b>0 ★</b>) RAW+JPEG pair is removed in one instant sweep.\n\n<b>Pass 2 &amp; Pass 3 — Tight Comparison &amp; Final Selection</b>\n5. Now only your top candidates remain. Compare closely similar burst frames side by side at 100% zoom, unrate the slightly softer shots by pressing <b>0</b>, and press <b>Shift+Del</b> again.\n6. Repeat until only your absolute best keepers remain (rate them <b>3★–5★</b>), then import the clean folder into <b>PhotoLeader</b> and develop in <b>PhotoLab</b>."; }
    private string build_ch3 () { return "<span size='large' weight='bold'>3. 1:1 Loupe, Zoom &amp; Filmstrip Navigation</span>\n\n<b>Critical Sharpness Inspection</b>\n• Press <b>Z</b>, <b>Middle-Click</b>, or <b>Double Left-Click</b> to toggle the 1:1 Loupe (and reset view when zoomed). Use <b>+ / -</b> or the <b>Mouse Wheel</b> to adjust magnification.\n• Drag with the left mouse button (or use <b>Arrow Keys</b> while zoomed in) to pan across the frame.\n• Press <b>X</b> to reset zoom back to Fit, and <b>O</b> to toggle highlight/shadow exposure clipping warnings.\n\n<b>Adjustable Filmstrip</b>\n• Drag the vertical divider between the main loupe and the right-hand filmstrip to resize thumbnail size; your preferred layout width is remembered automatically."; }
    private string build_ch4 () { return "<span size='large' weight='bold'>4. Safe Deletion &amp; Star Ratings</span>\n\n<b>Instant Single Delete vs. Batch Unrated Purge</b>\n• <b>Del</b>: Immediately deletes the currently viewed RAW+JPEG pair (with a fast safety confirmation or Trash/delete action) during browsing—ideal for obvious misfires or blurry frames.\n• <b>Shift+Del</b>: Immediately moves all unrated (<b>0 ★</b>) RAW+JPEG pairs in the folder to the system Trash at once without a confirmation dialog (for fast, uninterrupted culling while keeping files recoverable in Trash), leaving only your starred keepers.\n\n<b>Smart Star Rating Keys (0–5)</b>\n• Press <b>1–5</b> to assign 1 to 5 stars.\n• Press <b>0</b> on an unrated photo to quickly mark it as <b>1 ★</b>; press <b>0</b> on an already rated photo to clear its rating back to <b>0 ★</b> (marking it for removal on the next <b>Shift+Del</b> pass)."; }
    private string build_ch5 () { return "<span size='large' weight='bold'>5. Complete Keyboard &amp; Mouse Shortcuts</span>\n\n<b>Culling &amp; Navigation</b>\n• <b>Space / PageDown</b>: Next photo\n• <b>BackSpace / PageUp</b>: Previous photo\n• <b>1–5</b>: Assign 1–5 star rating  |  <b>0</b>: Quick-tag 1★ or unrate to 0★\n• <b>Del</b>: Delete current photo pair  |  <b>Shift+Del</b>: Delete all unrated (0★) pairs\n\n<b>Loupe, Display &amp; Window</b>\n• <b>Z / Middle-Click / Double Left-Click</b>: Toggle 1:1 Loupe / Reset  |  <b>+ / - / Mouse Wheel</b>: Zoom  |  <b>Arrow Keys</b> (when zoomed): Pan  |  <b>X</b>: 1:1 (X) Reset View\n• <b>O</b>: Toggle Highlight/Shadow Clipping Warnings\n• <b>F1</b>: Open this User Guide  |  <b>F11</b>: Toggle Fullscreen"; }
}

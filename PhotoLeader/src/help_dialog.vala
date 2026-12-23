using Gtk;
using Adw;

public class HelpDialog : Adw.Window {
    private ListBox topic_list;
    private Label content_label;
    private ScrolledWindow content_scroll;

    private string[] titles = {
        "1. Architecture & Workflow",
        "2. Import & Rename Masks",
        "3. Library, Albums & Tags",
        "4. OpenStreetMap & GPS",
        "5. Detail, Loupe & Slideshow",
        "6. Shortcuts & Data Storage",
        "7. Catalog Backup & Suite Apps"
    };

    private string[] bodies;

    public HelpDialog (Gtk.Window parent) {
        Object (transient_for: parent, modal: false, title: "PhotoLeader — Complete User Guide", default_width: 980, default_height: 700);
        bodies = { build_ch1 (), build_ch2 (), build_ch3 (), build_ch4 (), build_ch5 (), build_ch6 (), build_ch7 () };

        var tv = new Adw.ToolbarView ();
        tv.add_top_bar (new Adw.HeaderBar ());

        var paned = new Paned (Orientation.HORIZONTAL);
        paned.position = 285;
        paned.shrink_start_child = false;
        paned.resize_start_child = false;
        paned.resize_end_child = true;

        topic_list = new ListBox ();
        topic_list.add_css_class ("navigation-sidebar");
        foreach (string t in titles) {
            var lbl = new Label (t);
            lbl.halign = Align.START;
            lbl.margin_top = 8; lbl.margin_bottom = 8; lbl.margin_start = 10; lbl.margin_end = 10;
            topic_list.append (lbl);
        }

        content_scroll = new ScrolledWindow ();
        content_scroll.set_policy (PolicyType.NEVER, PolicyType.AUTOMATIC);
        content_scroll.hexpand = true; content_scroll.vexpand = true;

        content_label = new Label ("");
        content_label.use_markup = true;
        content_label.wrap = true;
        content_label.selectable = true;
        content_label.xalign = 0.0f; content_label.yalign = 0.0f;
        content_label.margin_top = 18; content_label.margin_bottom = 24;
        content_label.margin_start = 24; content_label.margin_end = 24;
        content_scroll.set_child (content_label);

        topic_list.row_selected.connect ((row) => {
            if (row != null) {
                int idx = row.get_index ();
                if (idx >= 0 && idx < bodies.length) {
                    content_label.set_markup (bodies[idx]);
                    content_scroll.vadjustment.value = 0.0;
                }
            }
        });

        paned.set_start_child (topic_list);
        paned.set_end_child (content_scroll);
        tv.set_content (paned);
        this.set_content (tv);

        var keys = new EventControllerKey ();
        keys.key_pressed.connect ((keyval, keycode, state) => {
            if (keyval == Gdk.Key.Escape) { this.close (); return true; }
            return false;
        });
        tv.add_controller (keys);
        topic_list.select_row (topic_list.get_row_at_index (0));
    }

    private string build_ch1 () {
        return """<span size='140%' weight='bold'>1. Architecture &amp; Photography Workflow</span>

<b>Hybrid Metadata Engine (SQLite + XMP + EXIF)</b>
PhotoLeader stores your catalog index in a fast local SQLite database while simultaneously writing changes directly into image metadata (EXIF/XMP/IPTC inside JPEG files and standard <b>.xmp</b> sidecar files for RAW formats, configurable via <i>Menu → Write XMP Sidecars for RAW</i>). Existing camera EXIF fields, GPS altitude, and modern XMP containers (such as <b>Ultra HDR</b> gain maps or <b>Motion Photos</b>) remain preserved.

<b>Automatic RAW + JPEG Pairing &amp; Deduplication</b>
Files sharing the same base filename in a folder (for example <i>IMG_1024.CR3</i> and <i>IMG_1024.JPG</i>) are automatically grouped into a single card badged <b>RAW+JPG</b> (while editor-exported JPEGs are kept separate). Copying, cutting/pasting, moving, renaming, rating, tagging, or shifting timestamps applies atomically to both files and their <b>.xmp</b> sidecar.

<b>Recommended End-to-End Workflow</b>
1. <b>Import &amp; Rename (PhotoLeader → Import):</b> Copy photos from an SD card into dated folders with standardized filenames and lowercase extensions.
2. <b>Rapid Culling (Cull Folder in PhotoSort):</b> Launch PhotoSort directly on the active folder to rapidly reject blurry or unwanted shots.
3. <b>Organize, Tag &amp; Geotag (PhotoLeader):</b> Assign star ratings (0–5★), build hierarchical keyword trees, correct camera clock offsets (-1h / +1h), and assign GPS locations on OpenStreetMap.
4. <b>RAW Development (Develop Selected in PhotoLab):</b> Click <b>Develop Selected in PhotoLab</b> in the right inspector to edit RAW or JPEG photos non-destructively in <b>PhotoLab</b>.
5. <b>External Editors (Open Selected With...):</b> Use <b>Open Selected With...</b> in the right inspector to launch any installed editor (such as Darktable or GIMP) on your selected files.
6. <b>Layout &amp; Printing (Print Selected via PhotoPrint):</b> Select your final keepers and send them directly to <b>PhotoPrint</b>.""";
    }

    private string build_ch2 () {
        return """<span size='140%' weight='bold'>2. Import Wizard &amp; Rename Masks</span>

<b>Importing from SD Card, Folder, or Specific Files</b>
Click <b>Import</b> in the top-left toolbar (or press <i>Menu → Import from Card / Folder...</i>) to open the Import Wizard:
• <b>Select Folder... / Select Files...:</b> Import an entire SD card/folder recursively or pick specific photos (using <i>Click / Shift+Click / Ctrl+Click</i>)—PhotoLeader automatically includes any matching paired RAW or JPEG file.
• <b>From date (optional):</b> Enter a start date (<tt>YYYY-MM-DD</tt>) to skip older shots already on the card.
• <b>Dated Subfolder &amp; Album Assignment:</b> Optionally enable <i>Create dated subfolder (YYYY-MM-DD_TEXT)</i> and assign imported photos directly into a Virtual Album.
• <b>Catalog-Wide Duplicate Detection:</b> Enable <i>Skip duplicate files already in catalog</i> to skip both existing target files and identical photos already indexed anywhere in your SQLite catalog (verified by file size and EXIF capture timestamp).
• <b>Lowercase Extensions:</b> Converts uppercase camera extensions (<i>.JPG</i>, <i>.CR3</i>, <i>.NEF</i>) into clean lowercase (<i>.jpg</i>, <i>.cr3</i>, <i>.nef</i>).

<b>Rename File (F2) &amp; Batch Rename Tokens (Up to 10 Saved Presets)</b>
Press <b>F2</b> to rename a single item's base filename (including paired JPG/RAW and XMP), or use <b>Batch Rename Selected / Folder...</b> with up to 10 saved presets:
• <tt>{YYYY}</tt>, <tt>{MM}</tt>, <tt>{DD}</tt> — 4-digit year, 2-digit month, and 2-digit day from EXIF capture date.
• <tt>{HH}</tt>, <tt>{mm}</tt>, <tt>{ss}</tt> — 2-digit hour, minute, and second from EXIF capture time.
• <tt>{SEQ2}</tt>, <tt>{SEQ3}</tt>, <tt>{SEQ4}</tt> — Auto-incrementing sequence number (<i>01</i>, <i>001</i>, <i>0001</i>).
• <tt>{TEXT}</tt> — Custom event or species label entered in the text field (spaces become underscores).
• <tt>{ORIG}</tt> — Original base filename from the camera without extension.""";
    }

    private string build_ch3 () {
        return """<span size='140%' weight='bold'>3. Library Grid, Virtual Albums &amp; Hierarchical Tags</span>

<b>Folder Tree, Subfolders &amp; Virtual Albums</b>
• <b>Root Folder:</b> Set your archive root via the folder icon in the left sidebar or <i>Menu → Set Root Photo Folder...</i>. Press <b>F5</b> to rescan the active folder from disk.
• <b>Include Subfolders:</b> Toggle <i>Include Subfolders</i> at the top of the folder tree to view and filter all nested subfolders at once.
• <b>Virtual Albums:</b> Group photos across different folders without duplicating files on disk. Select photos in the grid and click <b>Add Selected to Album...</b> (right-click an album to rename or delete it).

<b>Hierarchical Tag Tree &amp; Smart Autocomplete</b>
• <b>Nested Paths:</b> Create structured hierarchies separated by forward slashes, such as <tt>Fauna/Birds/Titmouse</tt> or <tt>Locations/Czechia/Brno</tt>. Assigning a child tag automatically propagates all parent tags to both SQLite and XMP/IPTC metadata, while comma/semicolon-separated legacy flat keywords are split and cleaned automatically.
• <b>Accent-Insensitive Autocomplete (Ctrl+T):</b> Press <b>Ctrl+T</b> to focus <i>Add Tag</i>, type any substring (for example <tt>syk</tt> matches <tt>Fauna/Ptáci/Sýkora</tt>), and press <i>Enter</i> or click a suggestion.
• <b>Tag Filtering &amp; Management:</b> Check one or more tags in the left <i>Tags</i> tree to filter the grid (use the <b>AND / OR</b> toggle). Right-click any tag in the tree to <b>Rename</b>, <b>Move</b>, <b>Add Child Tag</b>, or <b>Delete</b>.
• <b>Quick Quality Filters &amp; Search (Ctrl+F):</b> Filter by minimum star rating (0★ to 5★), <b>Untagged</b>, <b>No GPS</b>, or search filenames, folders, and tags via <b>Ctrl+F</b>.

<b>Batch Date &amp; Time Shift</b>
Select photos in the grid, enter the offset in minutes (or click <b>-1h</b> / <b>+1h</b>) in the right inspector, and click <b>Shift</b>. Both database timestamps and internal EXIF/XMP capture dates are updated atomically.""";
    }

    private string build_ch4 () {
        return """<span size='140%' weight='bold'>4. OpenStreetMap &amp; Geotagging (libshumate)</span>

PhotoLeader integrates native GTK4 OpenStreetMap views powered by <b>libshumate</b>:
1. <b>Inspector Mini-Map (Right Panel):</b> Centers automatically on the selected photo's GPS coordinates. Pan/zoom the mini-map to your target spot and click <b>Set Map Center</b> to assign those GPS coordinates to all selected photos (including paired RAW+JPEG files).
2. <b>Full-Screen Interactive Map (Top Tab → Map or Key M):</b> Displays markers for all geotagged photos in the active folder, album, or archive, with a live center crosshair showing exact latitude/longitude.

<b>Full Map Tools &amp; Spatial Filtering</b>
• <b>Select Map Area:</b> Click <b>Select Map Area</b> in the top bar of the Map view and drag a selection rectangle over any region. PhotoLeader filters the Library grid to photos captured inside that bounding box (click <b>Clear Map Filter</b> to restore the full view).
• <b>Measure Distance:</b> Click <b>Measure Distance</b> in the Map toolbar and click points along a route to measure real-world distance in meters or kilometers (click <b>Clear</b> to reset).
• <b>Center on Pins &amp; Map Navigation:</b> Click <b>Center on Pins</b> to frame all visible photo markers, or step through geotagged photos on the map using <b>Space / BackSpace</b>.
• <b>Copy / Paste GPS Coordinates:</b> Use <b>Copy GPS (Ctrl+Shift+C)</b> and <b>Paste GPS (Ctrl+Shift+V)</b> to transfer coordinates between photos while preserving original GPS altitude.""";
    }

    private string build_ch5 () {
        return """<span size='140%' weight='bold'>5. Detail View, Loupe &amp; Slideshow</span>

Double-click any photo in the Library grid, double-click the top-right preview image in the inspector, or press <b>Enter</b> to open the full-screen <b>Detail &amp; Loupe</b> view:

<b>Loupe Zoom, Panning &amp; Clipping</b>
• <b>Press Z or Middle-Click:</b> Toggles <b>Loupe (Z)</b> mode (100% pixel-accurate zoom centered on the cursor) or returns to <b>Fit</b>.
• <b>Mouse Wheel &amp; + / - Keys:</b> When Loupe is active, scrolling zooms smoothly from <b>100%</b> up to <b>1000%</b>; when Loupe is off, scrolling steps to the previous or next photo.
• <b>Drag when Zoomed &amp; Right-Click Controls:</b> Drag with the left mouse button to pan; <b>Single Right-Click</b> toggles <b>Clipping (O)</b> (blown highlights in red, crushed blacks in blue); <b>Right Double-Click</b> or <b>X</b> resets zoom to <b>1:1 / Fit</b>.
• <b>Double Left-Click or Escape:</b> Returns immediately to the Library grid while keeping your current photo selected and scrolled into view.

<b>Full-Screen Slideshow &amp; Ken Burns Effect</b>
• Click <b>Slideshow (S)</b> in the Detail toolbar (or press <b>S</b>) to start an automated presentation across the active photo list with selectable slide intervals (<b>1s / 2s / 3s / 5s / 8s</b> directly in the Detail toolbar) and smooth 0.5 s crossfade transitions.
• Toggle <b>Ken Burns (B)</b> for gentle continuous pan-and-zoom motion during playback, and toggle <b>Info (I)</b> or <b>Details (D)</b> to hide toolbars and side panels. In <b>Fullscreen (F11)</b> and <b>Slideshow (S)</b> modes, the canvas backdrop switches automatically to pure black (<tt>#000000</tt>). Press <b>Escape</b> to exit Slideshow.""";
    }

    private string build_ch6 () {
        return """<span size='140%' weight='bold'>6. Complete Keyboard Shortcuts &amp; Data Locations</span>

<b>Library Grid &amp; File Shortcuts (Grid auto-focused on folder load)</b>
• <tt>Ctrl + A</tt> — Select all items in the current folder/view (ignored while typing in text inputs).
• <tt>Space</tt> / <tt>BackSpace</tt> / <tt>Arrow Keys</tt> — Navigate items in the Library grid.
• <tt>Ctrl + C</tt> / <tt>Ctrl + X</tt> — Copy or Cut selected items to the system clipboard (compatible with GNOME Files/Nautilus; automatically includes paired <b>RAW + JPEG + .xmp</b> files).
• <tt>Ctrl + V</tt> — Paste (Copy or Move) clipboard items into the active folder and update the SQLite catalog.
• <tt>Ctrl + M</tt> — Open destination folder picker to move selected items (including paired <b>RAW + JPEG + .xmp</b>).
• <tt>Ctrl + T</tt> — Focus the <i>Add Tag</i> input field · <tt>Ctrl + F</tt> — Focus catalog search box.
• <tt>F2</tt> — Rename selected file (including paired JPG+RAW and .xmp) · <tt>F5</tt> — Rescan folder from disk.
• <tt>0</tt> – <tt>5</tt> — Set star rating (0 clears rating) on all selected photos (including paired RAW+JPEG).
• <tt>Ctrl + Shift + C</tt> / <tt>Ctrl + Shift + V</tt> — Copy / Paste GPS coordinates between photos.
• <tt>Enter</tt> or <tt>Double-Click</tt> — Open selected photo in full-screen Detail &amp; Loupe view.
• <tt>M</tt> — Toggle between Library / Detail view and Full-Screen Interactive Map.
• <tt>F11</tt> — Toggle Fullscreen window · <tt>Delete</tt> — Move selected photos to Trash · <tt>F1</tt> — User Guide.

<b>Detail &amp; Slideshow Shortcuts</b>
• <tt>Left / Right Arrow</tt> or <tt>Space / BackSpace</tt> — Previous / Next photo in the active folder or album.
• <tt>Z</tt> or <tt>Middle-Click</tt> — Toggle 100% Loupe zoom at cursor (Mouse Wheel zooms 100%–1000% in Loupe).
• <tt>X</tt> or <tt>Right Double-Click</tt> — Reset zoom to Fit · <tt>O</tt> or <tt>Single Right-Click</tt> — Toggle Clipping overlay.
• <tt>S</tt> — Start / Stop automated Slideshow · <tt>B</tt> — Toggle Ken Burns motion.
• <tt>I</tt> — Toggle top Info bar · <tt>D</tt> — Toggle right Details &amp; EXIF panel.
• <tt>Double Left-Click</tt> or <tt>Escape</tt> — Exit Slideshow or return to Library Grid.

<b>Where PhotoLeader Stores Its Files</b>
• <b>SQLite Catalog Database:</b> <tt>~/.local/share/photoleader/library.db</tt>
• <b>Application Configuration &amp; Presets:</b> <tt>~/.config/photoleader/settings.json</tt>
• <b>Thumbnail Cache:</b> <tt>~/.cache/photoleader/thumbs/</tt>""";
    }

    private string build_ch7 () {
        return """<span size='140%' weight='bold'>7. Catalog Backup, Maintenance &amp; PhotoStudio Suite</span>

<b>Safe Backup &amp; Restore</b>
• <b>Backup Catalog Now (Menu → Backup Catalog Now):</b> Creates a consistent online SQLite snapshot of your entire database (including all tags, hierarchies, ratings, virtual albums, and folder paths) into a timestamped <tt>.db</tt> backup file without interrupting active work.
• <b>Set Backup Folder... &amp; Automatic Daily Backup:</b> Choose your backup directory (for example on an external drive); PhotoLeader automatically maintains up to 7 rolling daily backups.
• <b>Restore Catalog from Backup...:</b> Restores a previously saved catalog backup file and immediately reloads your folder tree, albums, and tags.
• <b>Clean Missing Files from Catalog:</b> Removes stale database entries for photos that were deleted or moved outside PhotoLeader.

<b>Integrated PhotoStudio Suite Applications</b>
• <b>PhotoLeader:</b> Fast DAM catalog, RAW+JPEG organizer, hierarchical tagger, libshumate GPS mapper, and batch renamer.
• <b>PhotoSort:</b> Ultra-fast keyboard-driven culling tool for rapid post-shoot selection and rejection.
• <b>PhotoDenoise:</b> Dedicated GPU-accelerated neural RAW Bayer noise reduction and custom camera sensor profile trainer.
• <b>PhotoLab:</b> Non-destructive RAW developer with AgX tone mapping, 3-way color wheels, stacked layers, and interactive 360° Hue Ring parametric masks.
• <b>PhotoPrint:</b> Precision print layout studio with exact 1:1 borderless scaling, multi-photo preview, and ICC color management.""";
    }
}

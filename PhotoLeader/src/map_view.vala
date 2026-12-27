using Gtk;
using Adw;
using Shumate;

public class MiniMapPanel : Box {
    private Shumate.SimpleMap simple_map;
    private Shumate.MarkerLayer marker_layer;
    private Label lbl_coords;
    private int last_map_w = 0;

    private GenericArray<MediaItem> current_items = new GenericArray<MediaItem> ();

    public signal void gps_assigned_from_map (double lat, double lon);
    public signal void open_full_map_requested ();

    public MiniMapPanel () {
        Object (orientation: Orientation.VERTICAL, spacing: 6);

        var hdr = new Box (Orientation.HORIZONTAL, 4);
        var lbl_t = new Label ("<b>Location (OpenStreetMap)</b>");
        lbl_t.use_markup = true;
        lbl_t.halign = Align.START;
        lbl_t.hexpand = true;

        var btn_assign = new Button.with_label ("Assign Center GPS");
        btn_assign.add_css_class ("flat");
        btn_assign.tooltip_text = "Assign map center coordinates to selected photos";
        btn_assign.clicked.connect (() => assign_center_to_selection ());

        hdr.append (lbl_t);
        hdr.append (btn_assign);

        var registry = new Shumate.MapSourceRegistry.with_defaults ();
        var source = registry.get_by_id (Shumate.MAP_SOURCE_OSM_MAPNIK);

        simple_map = new Shumate.SimpleMap ();
        simple_map.map_source = source;
        simple_map.map.go_to_duration = 320;
        simple_map.hexpand = true;
        simple_map.halign = Align.FILL;
        simple_map.height_request = 220;

        this.notify["width-request"].connect (() => sync_width_aspect (this.get_width ()));
        simple_map.show_zoom_buttons = false;
        simple_map.get_scale ().visible = false;
        simple_map.get_license ().visible = false;

        var viewport = simple_map.get_viewport ();
        viewport.min_zoom_level = 4;
        viewport.notify["latitude"].connect (() => {
            if (viewport.latitude > 78.0) viewport.latitude = 78.0;
            else if (viewport.latitude < -72.0) viewport.latitude = -72.0;
        });
        viewport.set_location (49.1951, 16.6068);
        viewport.zoom_level = 11.0;

        marker_layer = new Shumate.MarkerLayer (viewport);
        simple_map.add_overlay_layer (marker_layer);

        var dbl_map = new GestureClick ();
        dbl_map.set_button (1);
        dbl_map.set_propagation_phase (PropagationPhase.CAPTURE);
        dbl_map.pressed.connect ((n_press, x, y) => {
            if (n_press == 2) {
                dbl_map.set_state (EventSequenceState.CLAIMED);
                open_full_map_requested ();
            }
        });
        simple_map.add_controller (dbl_map);
        simple_map.tooltip_text = "Double-click to open Full Map Explorer";

        lbl_coords = new Label ("No GPS selected");
        lbl_coords.halign = Align.START;
        lbl_coords.add_css_class ("dim-label");

        this.append (hdr);
        this.append (simple_map);
        this.append (lbl_coords);
    }

    public void sync_width_aspect (int avail_w) {
        int mw = (avail_w > 100) ? avail_w : this.get_width ();
        if (mw > 100 && mw != last_map_w) {
            last_map_w = mw;
            int th = ((int) Math.round ((double) mw * 9.0 / 16.0)).clamp (160, 1200);
            if (simple_map.height_request != th) simple_map.height_request = th;
        }
    }

    public void update_selection (MediaItem[] items) {
        current_items.remove_range (0, current_items.length);
        foreach (var it in items) {
            if (it != null) current_items.add (it);
        }
        marker_layer.remove_all ();

        double sum_lat = 0.0;
        double sum_lon = 0.0;
        int gps_count = 0;

        foreach (var m in items) {
            if (!m.has_gps) continue;
            sum_lat += m.latitude;
            sum_lon += m.longitude;
            gps_count++;

            var marker = new Shumate.Marker ();
            marker.set_location (m.latitude, m.longitude);
            var pin = new Image.from_icon_name ("mark-location-symbolic");
            pin.pixel_size = 28;
            pin.add_css_class ("error");
            marker.set_child (pin);
            marker_layer.add_marker (marker);
        }

        if (gps_count > 0) {
            double avg_lat = sum_lat / gps_count;
            double avg_lon = sum_lon / gps_count;
            var vp = simple_map.get_viewport ();
            vp.set_location (avg_lat, avg_lon);
            if (vp.zoom_level < 12.0) vp.zoom_level = 13.0;
            char[] b_lat = new char[double.DTOSTR_BUF_SIZE]; char[] b_lon = new char[double.DTOSTR_BUF_SIZE];
            lbl_coords.set_markup (@"<span size='80%'>$(avg_lat.format (b_lat, "%.5f")), $(avg_lon.format (b_lon, "%.5f")) ($gps_count geotagged)</span>");
        } else {
            lbl_coords.set_markup ("<span size='80%'>No GPS in selection (pan map &amp; click Assign Center GPS)</span>");
        }
    }

    private void assign_center_to_selection () {
        if (current_items.length == 0) return;
        var vp = simple_map.get_viewport ();
        double lat = vp.latitude;
        double lon = vp.longitude;

        var db = PhotoDatabase.get_default ();
        var batch = new GenericArray<MediaItem> ();
        foreach (var m in current_items) {
            m.has_gps = true;
            m.latitude = lat;
            m.longitude = lon;
            db.update_photo_gps (m.id, lat, lon);
            if (m.badge_area != null) m.badge_area.queue_draw ();
            batch.add (m);
        }

        new Thread<void*> ("gps-meta-write", () => {
            var bg_db = PhotoDatabase.get_default ();
            for (int i = 0; i < batch.length; i++) {
                var bm = batch[i];
                string[] flat_t;
                string[] hier_t;
                bg_db.get_xmp_tag_arrays (bm.id, out flat_t, out hier_t);
                MetadataWriter.write_item_metadata (bm, flat_t, hier_t);
            }
            return null;
        });

        update_selection (current_items.data);
        gps_assigned_from_map (lat, lon);
    }
}
private class MapCluster : Object {
    public double lat;
    public double lon;
    public int[] indices = {};
}

public class FullMapView : Box {
    public signal void return_to_grid_requested ();
    private Shumate.SimpleMap simple_map;
    private Shumate.MarkerLayer marker_layer;
    private Label lbl_summary;
    private string cache_base_dir;

    private GenericArray<MediaItem> displayed_items = new GenericArray<MediaItem> ();
    private int focused_geo_idx = -1;
    private uint pan_anim_id = 0;
    private int last_zoom_bucket = -1;
    private uint zoom_rebuild_tid = 0;
    private Box focus_hud_box;
    private Image focus_hud_img;
    private Label focus_hud_title;
    private Label focus_hud_sub;
    private Box crosshair_box;
    private class GeoPoint : Object {
        public double lat;
        public double lon;
        public GeoPoint (double lat, double lon) { this.lat = lat; this.lon = lon; }
    }

    private ToggleButton btn_select_area;
    private DrawingArea area_select_overlay;
    private ToggleButton btn_measure;
    private DrawingArea measure_overlay;
    private GenericArray<GeoPoint> measure_points;
    private bool has_hover_pt = false;
    private double hover_lat = 0.0;
    private double hover_lon = 0.0;

    private static double haversine_meters (double lat1, double lon1, double lat2, double lon2) {
        double r = 6371000.0;
        double dlat = (lat2 - lat1) * Math.PI / 180.0;
        double dlon = (lon2 - lon1) * Math.PI / 180.0;
        double a = Math.sin (dlat / 2.0) * Math.sin (dlat / 2.0) +
                   Math.cos (lat1 * Math.PI / 180.0) * Math.cos (lat2 * Math.PI / 180.0) *
                   Math.sin (dlon / 2.0) * Math.sin (dlon / 2.0);
        return r * 2.0 * Math.atan2 (Math.sqrt (a), Math.sqrt (1.0 - a));
    }

    private static string format_dist (double meters) {
        if (meters < 1000.0) return @"%.0f m".printf (meters);
        return @"%.2f km".printf (meters / 1000.0);
    }

    private void update_measure_summary () {
        if (btn_measure == null || !btn_measure.active) return;
        if (measure_points.length == 0) {
            lbl_summary.set_markup ("<b>Measure Distance:</b> Left-click points on map · Right-click = undo · Double-click / Esc = finish");
            return;
        }
        double total_m = 0.0;
        for (int i = 1; i < measure_points.length; i++) {
            total_m += haversine_meters (measure_points[i - 1].lat, measure_points[i - 1].lon, measure_points[i].lat, measure_points[i].lon);
        }
        double seg_m = 0.0;
        if (has_hover_pt) {
            var last = measure_points[measure_points.length - 1];
            seg_m = haversine_meters (last.lat, last.lon, hover_lat, hover_lon);
        }
        string seg_info = (has_hover_pt && seg_m > 1.0) ? @" (+$(format_dist (seg_m)))" : "";
        lbl_summary.set_markup (@"<b>Distance:</b> $(format_dist (total_m + seg_m))$seg_info · $(measure_points.length) pt(s) · Right-click = undo · Double-click = clear");
    }
    private bool is_dragging_rect = false;
    private double drag_start_x = 0.0;
    private double drag_start_y = 0.0;
    private double drag_cur_x = 0.0;
    private double drag_cur_y = 0.0;

    public signal void open_photo_detail (MediaItem[] all_items, int index);
    public signal void area_filter_selected (double min_lat, double max_lat, double min_lon, double max_lon);

    public void start_area_selection () {
        if (btn_select_area != null) btn_select_area.active = true;
    }

    public FullMapView () {
        Object (orientation: Orientation.VERTICAL, spacing: 0);
        cache_base_dir = Path.build_filename (Environment.get_user_cache_dir (), "photoleader", "thumbs");

        var top_bar = new Box (Orientation.HORIZONTAL, 10);
        top_bar.margin_top = 6;
        top_bar.margin_bottom = 6;
        top_bar.margin_start = 12;
        top_bar.margin_end = 12;

        lbl_summary = new Label ("<b>OpenStreetMap Explorer</b>");
        lbl_summary.use_markup = true;
        lbl_summary.halign = Align.START;
        lbl_summary.hexpand = true;

        measure_points = new GenericArray<GeoPoint> ();

        btn_measure = new ToggleButton.with_label ("Measure Distance");
        btn_measure.tooltip_text = "Click points on the map to measure route distance";

        btn_select_area = new ToggleButton.with_label ("Select Map Area");
        btn_select_area.tooltip_text = "Drag a rectangle on the map to filter photos from that area";

        var btn_fit = new Button.with_label ("Center on Pins");
        btn_fit.clicked.connect (() => center_on_pins ());

        top_bar.append (lbl_summary);
        top_bar.append (btn_measure);
        top_bar.append (btn_select_area);
        top_bar.append (btn_fit);
        this.append (top_bar);

        var registry = new Shumate.MapSourceRegistry.with_defaults ();
        var source = registry.get_by_id (Shumate.MAP_SOURCE_OSM_MAPNIK);

        simple_map = new Shumate.SimpleMap ();

        var dbl_back = new GestureClick ();
        dbl_back.set_button (1);
        dbl_back.set_propagation_phase (PropagationPhase.CAPTURE);
        dbl_back.pressed.connect ((n_press, x, y) => {
            if (n_press == 2) {
                dbl_back.set_state (EventSequenceState.CLAIMED);
                return_to_grid_requested ();
            }
        });
        simple_map.add_controller (dbl_back);
        simple_map.map_source = source;
        simple_map.hexpand = true;
        simple_map.vexpand = true;
        simple_map.show_zoom_buttons = true;

        var viewport = simple_map.get_viewport ();
        viewport.min_zoom_level = 4;
        viewport.notify["latitude"].connect (() => {
            if (viewport.latitude > 78.0) viewport.latitude = 78.0;
            else if (viewport.latitude < -72.0) viewport.latitude = -72.0;
        });
        viewport.set_location (49.1951, 16.6068);
        viewport.zoom_level = 9.0;

        viewport.notify["zoom-level"].connect (() => {
            int z_bucket = (int) Math.round (viewport.zoom_level);
            if (z_bucket != last_zoom_bucket && displayed_items.length > 0) {
                last_zoom_bucket = z_bucket;
                if (zoom_rebuild_tid != 0) { Source.remove (zoom_rebuild_tid); zoom_rebuild_tid = 0; }
                zoom_rebuild_tid = Timeout.add (160, () => {
                    zoom_rebuild_tid = 0;
                    if (displayed_items.length > 0) rebuild_markers ();
                    return false;
                });
            }
        });

        marker_layer = new Shumate.MarkerLayer (viewport);
        simple_map.add_overlay_layer (marker_layer);

        var map_overlay = new Overlay ();
        map_overlay.hexpand = true;
        map_overlay.vexpand = true;
        map_overlay.set_child (simple_map);

        // Stredovy uhlazeny zamerovac v barvach Adwaita
        crosshair_box = new Box (Orientation.VERTICAL, 0);
        crosshair_box.halign = Align.CENTER;
        crosshair_box.valign = Align.CENTER;
        crosshair_box.can_target = false;
        crosshair_box.visible = false;

        var cross_draw = new DrawingArea ();
        cross_draw.set_size_request (38, 38);
        cross_draw.set_size_request (42, 42);
        cross_draw.set_draw_func ((area, cr, w, h) => {
            double cx = w / 2.0;
            double cy = h / 2.0;
            // Tmavý vnější stín pro maximální kontrast i přes modré bubliny
            cr.set_source_rgba (0.08, 0.08, 0.10, 0.72);
            cr.set_line_width (4.0);
            cr.arc (cx, cy, 14.0, 0, 2 * Math.PI);
            cr.stroke ();
            // Čistý bílý prstenec
            cr.set_source_rgba (1.0, 1.0, 1.0, 0.96);
            cr.set_line_width (1.8);
            cr.arc (cx, cy, 14.0, 0, 2 * Math.PI);
            cr.stroke ();
            // Středový terčík v teplé jantarově-zlaté (#ff9f0a) s tmavým lemem
            cr.set_source_rgba (0.08, 0.08, 0.10, 0.80);
            cr.arc (cx, cy, 5.5, 0, 2 * Math.PI);
            cr.fill ();
            cr.set_source_rgba (1.0, 0.62, 0.04, 0.98);
            cr.arc (cx, cy, 4.0, 0, 2 * Math.PI);
            cr.fill ();
        });
        crosshair_box.append (cross_draw);
        map_overlay.add_overlay (crosshair_box);

        area_select_overlay = new DrawingArea ();
        area_select_overlay.hexpand = true;
        area_select_overlay.vexpand = true;
        area_select_overlay.visible = false;
        area_select_overlay.set_cursor_from_name ("crosshair");

        area_select_overlay.set_draw_func ((area, cr, w, h) => {
            cr.set_source_rgba (0.05, 0.08, 0.14, 0.14);
            cr.rectangle (0, 0, w, h);
            cr.fill ();

            if (is_dragging_rect) {
                double rx = double.min (drag_start_x, drag_cur_x);
                double ry = double.min (drag_start_y, drag_cur_y);
                double rw = Math.fabs (drag_cur_x - drag_start_x);
                double rh = Math.fabs (drag_cur_y - drag_start_y);

                cr.set_source_rgba (0.11, 0.44, 0.85, 0.25);
                cr.rectangle (rx, ry, rw, rh);
                cr.fill ();

                cr.set_source_rgba (0.21, 0.52, 0.89, 0.95);
                cr.set_line_width (2.2);
                cr.rectangle (rx, ry, rw, rh);
                cr.stroke ();
            }
        });

        var rect_drag = new GestureDrag ();
        rect_drag.drag_begin.connect ((sx, sy) => {
            is_dragging_rect = true;
            drag_start_x = sx;
            drag_start_y = sy;
            drag_cur_x = sx;
            drag_cur_y = sy;
            area_select_overlay.queue_draw ();
        });
        rect_drag.drag_update.connect ((ox, oy) => {
            drag_cur_x = drag_start_x + ox;
            drag_cur_y = drag_start_y + oy;
            area_select_overlay.queue_draw ();
        });
        rect_drag.drag_end.connect ((ox, oy) => {
            drag_cur_x = drag_start_x + ox;
            drag_cur_y = drag_start_y + oy;
            is_dragging_rect = false;
            area_select_overlay.queue_draw ();

            if (Math.fabs (ox) > 8.0 && Math.fabs (oy) > 8.0) {
                double x1 = double.min (drag_start_x, drag_cur_x);
                double y1 = double.min (drag_start_y, drag_cur_y);
                double x2 = double.max (drag_start_x, drag_cur_x);
                double y2 = double.max (drag_start_y, drag_cur_y);

                double lat1 = 0.0, lon1 = 0.0, lat2 = 0.0, lon2 = 0.0;
                viewport.widget_coords_to_location (simple_map, x1, y1, out lat1, out lon1);
                viewport.widget_coords_to_location (simple_map, x2, y2, out lat2, out lon2);

                double min_lat = double.min (lat1, lat2);
                double max_lat = double.max (lat1, lat2);
                double min_lon = double.min (lon1, lon2);
                double max_lon = double.max (lon1, lon2);

                btn_select_area.active = false;
                area_filter_selected (min_lat, max_lat, min_lon, max_lon);
            }
        });
        area_select_overlay.add_controller (rect_drag);

        btn_select_area.toggled.connect (() => {
            is_dragging_rect = false;
            area_select_overlay.visible = btn_select_area.active;
            if (btn_select_area.active) {
                lbl_summary.set_markup ("<b>Select Map Area:</b> Drag a rectangle from top-left to bottom-right corner");
            } else {
                lbl_summary.set_markup (@"<b>OpenStreetMap Explorer</b> · $(displayed_items.length) geotagged photo(s)");
            }
        });

        map_overlay.add_overlay (area_select_overlay);

        measure_overlay = new DrawingArea ();
        measure_overlay.hexpand = true;
        measure_overlay.vexpand = true;
        measure_overlay.visible = false;
        measure_overlay.set_cursor_from_name ("crosshair");

        measure_overlay.set_draw_func ((area, cr, w, h) => {
            if (measure_points.length == 0) return;

            double[] xs = new double[measure_points.length];
            double[] ys = new double[measure_points.length];
            for (int i = 0; i < measure_points.length; i++) {
                viewport.location_to_widget_coords (simple_map, measure_points[i].lat, measure_points[i].lon, out xs[i], out ys[i]);
            }

            cr.set_source_rgba (0.90, 0.25, 0.08, 0.95);
            cr.set_line_width (3.0);
            cr.move_to (xs[0], ys[0]);
            for (int i = 1; i < measure_points.length; i++) {
                cr.line_to (xs[i], ys[i]);
            }
            cr.stroke ();

            cr.select_font_face ("Sans", Cairo.FontSlant.NORMAL, Cairo.FontWeight.BOLD);
            cr.set_font_size (11.0);
            for (int i = 1; i < measure_points.length; i++) {
                double d_seg = haversine_meters (measure_points[i - 1].lat, measure_points[i - 1].lon, measure_points[i].lat, measure_points[i].lon);
                string lbl_seg = format_dist (d_seg);
                double mx = (xs[i - 1] + xs[i]) / 2.0;
                double my = (ys[i - 1] + ys[i]) / 2.0;
                Cairo.TextExtents ext;
                cr.text_extents (lbl_seg, out ext);
                cr.set_source_rgba (0.08, 0.09, 0.12, 0.82);
                cr.rectangle (mx - ext.width / 2.0 - 4.0, my - ext.height - 3.0, ext.width + 8.0, ext.height + 6.0);
                cr.fill ();
                cr.set_source_rgb (1.0, 1.0, 1.0);
                cr.move_to (mx - ext.width / 2.0, my);
                cr.show_text (lbl_seg);
            }

            if (has_hover_pt) {
                double hx = 0.0, hy = 0.0;
                viewport.location_to_widget_coords (simple_map, hover_lat, hover_lon, out hx, out hy);
                int last_i = measure_points.length - 1;
                cr.save ();
                cr.set_dash ({ 6.0, 5.0 }, 0.0);
                cr.set_source_rgba (0.98, 0.55, 0.10, 0.90);
                cr.set_line_width (2.2);
                cr.move_to (xs[last_i], ys[last_i]);
                cr.line_to (hx, hy);
                cr.stroke ();
                cr.restore ();
            }

            for (int i = 0; i < measure_points.length; i++) {
                cr.set_source_rgb (1.0, 1.0, 1.0);
                cr.arc (xs[i], ys[i], 5.0, 0, 2 * Math.PI);
                cr.fill ();
                cr.set_source_rgba (0.90, 0.25, 0.08, 1.0);
                cr.set_line_width (2.0);
                cr.arc (xs[i], ys[i], 5.0, 0, 2 * Math.PI);
                cr.stroke ();
            }
        });

        var m_left = new GestureClick ();
        m_left.button = 1;
        m_left.pressed.connect ((n_press, x, y) => {
            if (n_press >= 2) {
                btn_measure.active = false;
                return;
            }
            double lat = 0.0, lon = 0.0;
            viewport.widget_coords_to_location (simple_map, x, y, out lat, out lon);
            measure_points.add (new GeoPoint (lat, lon));
            measure_overlay.queue_draw ();
            update_measure_summary ();
        });
        measure_overlay.add_controller (m_left);

        var m_right = new GestureClick ();
        m_right.button = 3;
        m_right.pressed.connect ((n_press, x, y) => {
            if (measure_points.length > 0) {
                measure_points.remove_index (measure_points.length - 1);
                measure_overlay.queue_draw ();
                update_measure_summary ();
            } else {
                btn_measure.active = false;
            }
        });
        measure_overlay.add_controller (m_right);

        var m_motion = new EventControllerMotion ();
        m_motion.motion.connect ((x, y) => {
            if (!btn_measure.active) return;
            has_hover_pt = true;
            viewport.widget_coords_to_location (simple_map, x, y, out hover_lat, out hover_lon);
            measure_overlay.queue_draw ();
            update_measure_summary ();
        });
        m_motion.leave.connect (() => {
            has_hover_pt = false;
            measure_overlay.queue_draw ();
            update_measure_summary ();
        });
        measure_overlay.add_controller (m_motion);

        btn_measure.toggled.connect (() => {
            if (btn_measure.active && btn_select_area.active) btn_select_area.active = false;
            measure_points.remove_range (0, measure_points.length);
            has_hover_pt = false;
            measure_overlay.visible = btn_measure.active;
            measure_overlay.queue_draw ();
            if (btn_measure.active) {
                update_measure_summary ();
            } else {
                lbl_summary.set_markup (@"<b>OpenStreetMap Explorer</b> · $(displayed_items.length) geotagged photo(s)");
            }
        });

        btn_select_area.toggled.connect (() => {
            if (btn_select_area.active && btn_measure.active) btn_measure.active = false;
        });

        map_overlay.add_overlay (measure_overlay);

        // Plovouci karta vybrane fotky vlevo dole nad mapou
        focus_hud_box = new Box (Orientation.HORIZONTAL, 10);
        focus_hud_box.halign = Align.START;
        focus_hud_box.valign = Align.END;
        focus_hud_box.margin_start = 16;
        focus_hud_box.margin_bottom = 68;
        focus_hud_box.add_css_class ("osd");
        focus_hud_box.visible = false;

        focus_hud_img = new Image ();
        focus_hud_img.pixel_size = 150;
        focus_hud_img.margin_top = 8;
        focus_hud_img.margin_bottom = 8;
        focus_hud_img.margin_start = 8;

        var hud_text = new Box (Orientation.VERTICAL, 4);
        hud_text.valign = Align.CENTER;
        hud_text.margin_end = 12;
        hud_text.margin_top = 8;
        hud_text.margin_bottom = 8;

        focus_hud_title = new Label ("");
        focus_hud_title.halign = Align.START;
        focus_hud_title.use_markup = true;

        focus_hud_sub = new Label ("");
        focus_hud_sub.halign = Align.START;
        focus_hud_sub.use_markup = true;

        hud_text.append (focus_hud_title);
        hud_text.append (focus_hud_sub);
        focus_hud_box.append (focus_hud_img);
        focus_hud_box.append (hud_text);
        map_overlay.add_overlay (focus_hud_box);

        this.append (map_overlay);
    }

    private string last_items_signature = "";

    private static string compute_items_signature (MediaItem[] items) {
        var sb = new StringBuilder ();
        sb.append (@"$(items.length)|");
        foreach (var it in items) {
            sb.append (it.get_primary_path ());
            sb.append_c (';');
        }
        return sb.str;
    }

    public void load_items (MediaItem[] items, MediaItem[] selected_items = {}) {
        string sig = compute_items_signature (items) + "|" + compute_items_signature (selected_items);
        bool items_changed = (sig != last_items_signature);
        last_items_signature = sig;

        displayed_items.remove_range (0, displayed_items.length);
        foreach (var it in items) {
            if (it != null) displayed_items.add (it);
        }
        focused_geo_idx = -1;
        if (focus_hud_box != null) focus_hud_box.visible = false;
        if (crosshair_box != null) crosshair_box.visible = false;
        if (items_changed) {
            center_on_pins (selected_items);
        }
        last_zoom_bucket = (int) Math.round (simple_map.get_viewport ().zoom_level);
        rebuild_markers ();

        // Plynule dokresleni dlazdic po prepnuti karty bez skoku zoomu
        Timeout.add (90, () => {
            simple_map.map.queue_allocate ();
            simple_map.queue_draw ();
            return false;
        });
    }

    private uint pan_rebuild_tid = 0;

    private void schedule_pan_rebuild () {
        if (displayed_items.length == 0) return;
        if (pan_rebuild_tid != 0) { Source.remove (pan_rebuild_tid); pan_rebuild_tid = 0; }
        pan_rebuild_tid = Timeout.add (150, () => {
            pan_rebuild_tid = 0;
            if (displayed_items.length > 0 && simple_map.get_viewport ().zoom_level >= 13.5) {
                rebuild_markers ();
            }
            return false;
        });
    }

    private void rebuild_markers () {
        marker_layer.remove_all ();
        var vp = simple_map.get_viewport ();
        double z = vp.zoom_level;
        bool zoomed_out = (z < 13.5);

        // Dynamicka mrizka shlukovani O(N) - bleskova i pro 10 000+ fotek
        double lat_step = 0.00055 * Math.pow (2.0, double.max (0.0, 15.5 - z));
        double lon_step = 0.00085 * Math.pow (2.0, double.max (0.0, 15.5 - z));

        // Viditelny vyrez mapy s rezervou (Viewport Culling)
        double min_vlat = -90.0, max_vlat = 90.0, min_vlon = -180.0, max_vlon = 180.0;
        int mw = simple_map.get_width ();
        int mh = simple_map.get_height ();
        if (mw > 32 && mh > 32) {
            double la1 = 0, lo1 = 0, la2 = 0, lo2 = 0;
            vp.widget_coords_to_location (simple_map, -mw * 0.35, -mh * 0.35, out la1, out lo1);
            vp.widget_coords_to_location (simple_map, mw * 1.35, mh * 1.35, out la2, out lo2);
            min_vlat = double.min (la1, la2);
            max_vlat = double.max (la1, la2);
            min_vlon = double.min (lo1, lo2);
            max_vlon = double.max (lo1, lo2);
        }

        var grid_map = new HashTable<string, MapCluster> (str_hash, str_equal);
        var clusters = new GenericArray<MapCluster> ();
        var cluster_lists = new GenericArray<GenericArray<int>> ();
        int pinned = 0;

        for (int i = 0; i < displayed_items.length; i++) {
            var m = displayed_items[i];
            if (!m.has_gps) continue;
            pinned++;

            if (m.latitude < min_vlat || m.latitude > max_vlat || m.longitude < min_vlon || m.longitude > max_vlon) {
                continue;
            }

            int gx = (int) Math.floor (m.longitude / lon_step);
            int gy = (int) Math.floor (m.latitude / lat_step);
            string key = @"$(gx):$(gy)";

            var matched = grid_map.lookup (key);
            if (matched == null) {
                matched = new MapCluster ();
                matched.lat = m.latitude;
                matched.lon = m.longitude;
                int c_idx = clusters.length;
                matched.indices = { c_idx };
                grid_map.insert (key, matched);
                clusters.add (matched);
                var arr = new GenericArray<int> ();
                arr.add (i);
                cluster_lists.add (arr);
            } else {
                int c_idx = matched.indices[0];
                var arr = cluster_lists[c_idx];
                int n = arr.length;
                matched.lat = (matched.lat * n + m.latitude) / (n + 1);
                matched.lon = (matched.lon * n + m.longitude) / (n + 1);
                arr.add (i);
            }
        }

        for (int c_idx = 0; c_idx < clusters.length; c_idx++) {
            var c = clusters[c_idx];
            var arr = cluster_lists[c_idx];
            int[] idx_arr = new int[arr.length];
            for (int k = 0; k < arr.length; k++) idx_arr[k] = arr[k];
            c.indices = idx_arr;
        }

        foreach (var c in clusters) {
            var marker = new Shumate.Marker ();
            marker.set_location (c.lat, c.lon);

            if (zoomed_out) {
                // Kompaktní kruhový modrý bod s počtem při oddálení
                var dot_btn = new Button.with_label (@"$(c.indices.length)");
                dot_btn.add_css_class ("circular");
                dot_btn.add_css_class ("suggested-action");
                dot_btn.tooltip_text = @"$(c.indices.length) photos in this area (click to zoom in)";
                double clat = c.lat;
                double clon = c.lon;
                dot_btn.clicked.connect (() => {
                    vp.set_location (clat, clon);
                    vp.zoom_level = double.min (15.0, vp.zoom_level + 2.5);
                });
                marker.set_child (dot_btn);
            } else {
                int first_idx = c.indices[0];
                var first_item = displayed_items[first_idx];
                var pin_box = new Box (Orientation.HORIZONTAL, 6);
                pin_box.append (load_cached_thumb_image (first_item, 76));

                string title_txt = (c.indices.length > 1) ? @"$(c.indices.length) photos" : first_item.base_name;
                var lbl = new Label (title_txt);
                lbl.max_width_chars = 16;
                lbl.ellipsize = Pango.EllipsizeMode.END;
                pin_box.append (lbl);

                if (c.indices.length == 1) {
                    var btn = new Button ();
                    btn.add_css_class ("pill");
                    btn.add_css_class ("suggested-action");
                    btn.set_child (pin_box);
                    int target_idx = first_idx;
                    btn.clicked.connect (() => open_photo_detail (displayed_items.data, target_idx));
                    marker.set_child (btn);
                }
                else {
                    var menu_btn = new MenuButton ();
                    menu_btn.add_css_class ("pill");
                    menu_btn.add_css_class ("suggested-action");
                    menu_btn.set_child (pin_box);
                    menu_btn.popover = build_cluster_popover (c.indices);
                    marker.set_child (menu_btn);
                }
            }
            var hover_top = new EventControllerMotion ();
            hover_top.enter.connect ((x, y) => bring_marker_to_front (marker));
            marker.add_controller (hover_top);
            marker_layer.add_marker (marker);
        }

        lbl_summary.set_markup (@"<b>OpenStreetMap Explorer</b>  ·  Showing $pinned geotagged photo(s) in $(clusters.length) cluster(s)");
    }

    private void bring_marker_to_front (Shumate.Marker marker) {
        var parent = marker.get_parent ();
        if (parent != null && parent.get_last_child () != marker) {
            marker.insert_before (parent, null);
        }
    }

    private Popover build_cluster_popover (int[] indices) {
        var pop = new Popover ();
        var scroll = new ScrolledWindow ();
        scroll.set_policy (PolicyType.NEVER, PolicyType.AUTOMATIC);
        scroll.height_request = int.min (420, indices.length * 92 + 16);
        scroll.width_request = 340;

        var list = new Box (Orientation.VERTICAL, 4);
        list.margin_top = 6;
        list.margin_bottom = 6;
        list.margin_start = 6;
        list.margin_end = 6;

        foreach (int idx in indices) {
            var m = displayed_items[idx];
            var row_btn = new Button ();
            row_btn.add_css_class ("flat");

            var rbox = new Box (Orientation.HORIZONTAL, 8);
            rbox.append (load_cached_thumb_image (m, 80));

            var vbox = new Box (Orientation.VERTICAL, 1);
            var l1 = new Label (m.get_display_filename ());
            l1.halign = Align.START;
            l1.ellipsize = Pango.EllipsizeMode.END;
            var l2 = new Label (@"<span size='80%'>$(m.capture_date)</span>");
            l2.use_markup = true;
            l2.halign = Align.START;
            l2.add_css_class ("dim-label");

            vbox.append (l1);
            vbox.append (l2);
            rbox.append (vbox);
            row_btn.set_child (rbox);

            int target = idx;
            row_btn.clicked.connect (() => {
                pop.popdown ();
                open_photo_detail (displayed_items.data, target);
            });
            list.append (row_btn);
        }

        scroll.set_child (list);
        pop.set_child (scroll);
        return pop;
    }

    private static string get_map_cache_key (MediaItem m) {
        string path = m.get_primary_path ();
        if (path == "") return "";
        try {
            var info = File.new_for_path (path).query_info (
                FileAttribute.STANDARD_SIZE + "," + FileAttribute.TIME_MODIFIED + "," + FileAttribute.TIME_MODIFIED_USEC,
                FileQueryInfoFlags.NONE
            );
            return @"$(path)|$(info.get_size ())|$(info.get_attribute_uint64 (FileAttribute.TIME_MODIFIED)).$(info.get_attribute_uint32 (FileAttribute.TIME_MODIFIED_USEC))";
        } catch (Error e) {
            return path;
        }
    }

    private Image load_cached_thumb_image (MediaItem m, int size) {
        var img = new Image ();
        img.pixel_size = size;
        string path = m.get_primary_path ();
        if (path != "") {
            string hash = Checksum.compute_for_string (ChecksumType.MD5, get_map_cache_key (m));
            string sub_dir = Path.build_filename (cache_base_dir, hash.substring (0, 2));
            string cache_file = Path.build_filename (sub_dir, hash + ".jpg");
            try {
                if (FileUtils.test (cache_file, FileTest.EXISTS)) {
                    var pb = new Gdk.Pixbuf.from_file_at_scale (cache_file, size, size, true);
                    img.set_from_paintable (Gdk.Texture.for_pixbuf (pb));
                    return img;
                }
                Gdk.Pixbuf? raw = null;
                if (m.jpeg_path != null && FileUtils.test (m.jpeg_path, FileTest.EXISTS)) {
                    raw = new Gdk.Pixbuf.from_file_at_scale (m.jpeg_path, 340, 340, true);
                } else if (m.raw_path != null && FileUtils.test (m.raw_path, FileTest.EXISTS)) {
                    var meta = new GExiv2.Metadata ();
                    meta.open_path (m.raw_path);
                    var prevs = meta.get_preview_properties ();
                    if (prevs != null && prevs.length > 0) {
                        var img_d = meta.get_preview_image (prevs[prevs.length - 1]);
                        raw = new Gdk.Pixbuf.from_stream_at_scale (new MemoryInputStream.from_data (img_d.get_data ()), 340, 340, true);
                    }
                }
                if (raw != null) {
                    var ori = raw.apply_embedded_orientation () ?? raw;
                    DirUtils.create_with_parents (sub_dir, 0755);
                    ori.save (cache_file, "jpeg", "quality", "84");
                    var sc = (ori.width > size || ori.height > size) ? ori.scale_simple (
                        int.max (1, (int) Math.round ((double) ori.width * size / int.max (ori.width, ori.height))),
                        int.max (1, (int) Math.round ((double) ori.height * size / int.max (ori.width, ori.height))),
                        Gdk.InterpType.BILINEAR) ?? ori : ori;
                    img.set_from_paintable (Gdk.Texture.for_pixbuf (sc));
                    return img;
                }
            } catch (Error e) {}
        }
        img.icon_name = "image-x-generic-symbolic";
        return img;
    }

    public bool handle_key_event (uint keyval) {
        if (keyval == Gdk.Key.Escape && btn_measure != null && btn_measure.active) {
            btn_measure.active = false;
            return true;
        }
        if (keyval == Gdk.Key.Escape && btn_select_area != null && btn_select_area.active) {
            btn_select_area.active = false;
            return true;
        }
        var vp = simple_map.get_viewport ();
        double step = 35.0 / Math.pow (2.0, vp.zoom_level);

        if (keyval == Gdk.Key.plus || keyval == Gdk.Key.KP_Add || keyval == Gdk.Key.equal) {
            vp.zoom_level = double.min (18.0, vp.zoom_level + 1.0);
            return true;
        }
        if (keyval == Gdk.Key.minus || keyval == Gdk.Key.KP_Subtract) {
            vp.zoom_level = double.max (3.0, vp.zoom_level - 1.0);
            return true;
        }
        if (keyval == Gdk.Key.Left) { vp.longitude = (vp.longitude - step).clamp (-180.0, 180.0); return true; }
        if (keyval == Gdk.Key.Right) { vp.longitude = (vp.longitude + step).clamp (-180.0, 180.0); return true; }
        if (keyval == Gdk.Key.Up) { vp.latitude = (vp.latitude + step * 0.7).clamp (-72.0, 78.0); return true; }
        if (keyval == Gdk.Key.Down) { vp.latitude = (vp.latitude - step * 0.7).clamp (-72.0, 78.0); return true; }
        if (keyval == Gdk.Key.c || keyval == Gdk.Key.C) { center_on_pins (); return true; }

        int[] geo_indices = {};
        for (int i = 0; i < displayed_items.length; i++) {
            if (displayed_items[i].has_gps) geo_indices += i;
        }
        if (geo_indices.length == 0) return false;

        if (keyval == Gdk.Key.space || keyval == Gdk.Key.Page_Down || keyval == Gdk.Key.Tab) {
            focused_geo_idx = (focused_geo_idx + 1) % geo_indices.length;
            focus_geo_item (geo_indices[focused_geo_idx], focused_geo_idx + 1, geo_indices.length);
            return true;
        }
        if (keyval == Gdk.Key.BackSpace || keyval == Gdk.Key.Page_Up || keyval == Gdk.Key.ISO_Left_Tab) {
            focused_geo_idx = (focused_geo_idx <= 0) ? (geo_indices.length - 1) : (focused_geo_idx - 1);
            focus_geo_item (geo_indices[focused_geo_idx], focused_geo_idx + 1, geo_indices.length);
            return true;
        }
        if (keyval == Gdk.Key.Return || keyval == Gdk.Key.KP_Enter) {
            int target = (focused_geo_idx >= 0 && focused_geo_idx < geo_indices.length) ? geo_indices[focused_geo_idx] : geo_indices[0];
            open_photo_detail (displayed_items.data, target);
            return true;
        }
        return false;
    }

    private void smooth_fly_to (double target_lat, double target_lon, double target_zoom) {
        if (pan_anim_id != 0) {
            Source.remove (pan_anim_id);
            pan_anim_id = 0;
        }
        var vp = simple_map.get_viewport ();
        double start_lat = vp.latitude;
        double start_lon = vp.longitude;
        double start_z = vp.zoom_level;

        int steps = 22; // ~350 ms pri 60 FPS
        int step = 0;
        pan_anim_id = Timeout.add (16, () => {
            step++;
            double t = (double) step / (double) steps;
            double ease = 1.0 - Math.pow (1.0 - t, 3.0); // plynuly dojezd (ease-out)
            vp.set_location (
                start_lat + (target_lat - start_lat) * ease,
                start_lon + (target_lon - start_lon) * ease
            );
            vp.zoom_level = start_z + (target_zoom - start_z) * ease;
            if (step >= steps) {
                pan_anim_id = 0;
                simple_map.map.queue_allocate ();
                simple_map.queue_draw ();
                return false;
            }
            return true;
        });
    }

    private void focus_geo_item (int idx, int pos_num, int total_geo) {
        var m = displayed_items[idx];
        var vp = simple_map.get_viewport ();
        double target_z = (vp.zoom_level < 14.5) ? 14.5 : vp.zoom_level;
        smooth_fly_to (m.latitude, m.longitude, target_z);

        var thumb = load_cached_thumb_image (m, 150);
        if (thumb.paintable != null) focus_hud_img.set_from_paintable (thumb.paintable);
        else focus_hud_img.icon_name = "image-x-generic-symbolic";

        string stars = (m.rating > 0) ? ("  " + @"$(m.rating)★") : "";
        focus_hud_title.set_markup (@"<b>[$pos_num / $total_geo]  $(Markup.escape_text (m.get_display_filename ()))$stars</b>");
        focus_hud_sub.set_markup (@"<span size='85%'>$(Markup.escape_text (m.capture_date)) · GPS: %.5f, %.5f</span>
<span size='80%' alpha='80%'>Space / BackSpace = Next / Prev · Enter = Open Detail · + / - = Zoom</span>".printf (m.latitude, m.longitude));

        focus_hud_box.visible = true;
        crosshair_box.visible = true;
        lbl_summary.set_markup (@"<b>OpenStreetMap Explorer</b>  ·  Focused [$pos_num / $total_geo]: <b>$(Markup.escape_text (m.get_display_filename ()))</b>");

        Timeout.add (60, () => {
            simple_map.map.queue_allocate ();
            simple_map.queue_draw ();
            return false;
        });
    }

    private void center_on_pins (MediaItem[] focus_items = {}) {
        var target_list = new GenericArray<MediaItem> ();
        if (focus_items.length > 0) {
            foreach (var sm in focus_items) {
                if (sm != null && sm.has_gps && (Math.fabs (sm.latitude) >= 0.001 || Math.fabs (sm.longitude) >= 0.001)) {
                    target_list.add (sm);
                }
            }
        }
        if (target_list.length == 0) {
            foreach (var dm in displayed_items) {
                if (dm != null) target_list.add (dm);
            }
        }
        var lats = new GenericArray<double?> ();
        var lons = new GenericArray<double?> ();
        foreach (var m in target_list) {
            if (!m.has_gps) continue;
            if (Math.fabs (m.latitude) < 0.001 && Math.fabs (m.longitude) < 0.001) continue;
            if (m.latitude < -85.0 || m.latitude > 85.0 || m.longitude < -180.0 || m.longitude > 180.0) continue;
            lats.add (m.latitude);
            lons.add (m.longitude);
        }
        if (lats.length == 0) return;

        lats.sort ((a, b) => (a < b) ? -1 : ((a > b) ? 1 : 0));
        lons.sort ((a, b) => (a < b) ? -1 : ((a > b) ? 1 : 0));

        // Pri vetsim poctu fotek orizneme 2% nejextremnejsich ustrelu (vadne GPS)
        int lo = (lats.length >= 25) ? (int) (lats.length * 0.02) : 0;
        int hi = (lats.length >= 25) ? (int) (lats.length * 0.98) : (lats.length - 1);
        if (hi < lo) hi = lo;

        double min_lat = lats[lo];
        double max_lat = lats[hi];
        double min_lon = lons[lo];
        double max_lon = lons[hi];

        double center_lat = (min_lat + max_lat) / 2.0;
        double center_lon = (min_lon + max_lon) / 2.0;

        double span_lat = double.max (0.004, (max_lat - min_lat) * 1.25);
        double span_lon = double.max (0.004, (max_lon - min_lon) * 1.25);
        double max_span = double.max (span_lat, span_lon * 0.65);

        // Vypocet priblizeni podle skutecneho rozpeti bodu (360 deg / 2^zoom)
        double target_z = Math.log2 (320.0 / max_span);
        target_z = target_z.clamp (4.5, 15.5);

        smooth_fly_to (center_lat, center_lon, target_z);
    }
}

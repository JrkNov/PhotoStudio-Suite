using GLib;

public class MediaItem : Object {
    public int64 id { get; set; default = 0; }
    public string folder_path { get; set; default = ""; }
    public string base_name { get; set; default = ""; }
    public string? jpeg_path { get; set; default = null; }
    public string? raw_path { get; set; default = null; }

    public int rating { get; set; default = 0; }
    public int width { get; set; default = 0; }
    public int height { get; set; default = 0; }
    public string capture_date { get; set; default = ""; }

    public string get_formatted_capture_date () {
        if (capture_date.length >= 10 && capture_date[4] == ':' && capture_date[7] == ':') {
            return capture_date.substring (0, 4) + "-" + capture_date.substring (5, 2) + "-" + capture_date.substring (8);
        }
        return capture_date;
    }
    public string exif_summary { get; set; default = "-"; }
    public string camera_model { get; set; default = ""; }
    public string lens_model { get; set; default = ""; }

    public bool has_gps { get; set; default = false; }
    public double latitude { get; set; default = 0.0; }
    public double longitude { get; set; default = 0.0; }
    public int tag_count { get; set; default = 0; }

    public bool selected { get; set; default = false; }
    public Gtk.Box? card_widget { get; set; default = null; }
    public Gtk.DrawingArea? badge_area { get; set; default = null; }

    public MediaItem (string folder_path, string base_name) {
        this.folder_path = folder_path;
        this.base_name = base_name;
    }

    public string get_primary_path () {
        return jpeg_path ?? raw_path ?? "";
    }

    public string get_display_filename () {
        string p = get_primary_path ();
        return (p != "") ? Path.get_basename (p) : base_name;
    }

    public bool is_pair () {
        return (jpeg_path != null && raw_path != null);
    }

    public bool is_raw_only () {
        return (jpeg_path == null && raw_path != null);
    }

    public string get_raw_extension () {
        if (raw_path == null) return "";
        string b = Path.get_basename (raw_path);
        int dot = b.last_index_of_char ('.');
        return (dot >= 0) ? b.substring (dot + 1).up () : "RAW";
    }
}

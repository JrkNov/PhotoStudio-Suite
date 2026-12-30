using Gtk;
using Adw;

public class PrintJobSettings : Object {
    public string paper_format { get; set; default = "10x15"; }
    public string layout_style { get; set; default = "Fill"; }
    public string orientation { get; set; default = "Landscape"; }
    public bool print_date { get; set; default = false; }
    public bool print_exif { get; set; default = false; }
    public string watermark_text { get; set; default = ""; }
}

public class PrintViewPage : Box {
    private DrawingArea drawing_area;
    private Label lbl_hud;
    private Button btn_print;
    private Button btn_exclude;
    private ProgressBar print_progress;

    private PhotoItem[] queue_items = {};
    private PrintJobSettings job = new PrintJobSettings ();
    private int current_index = 0;
    private Gdk.Pixbuf? current_pixbuf = null;
    private PrintOperation? active_print_op = null;

    public signal void back_to_grid_requested ();

    public PrintViewPage () {
        Object (orientation: Orientation.VERTICAL, spacing: 0);

        var toolbar = new Box (Orientation.HORIZONTAL, 12);
        toolbar.margin_top = 8;
        toolbar.margin_bottom = 8;
        toolbar.margin_start = 12;
        toolbar.margin_end = 12;

        var btn_back = new Button.from_icon_name ("go-previous-symbolic");
        btn_back.label = "Back to Selection (Esc)";
        btn_back.focusable = false;
        btn_back.clicked.connect (() => back_to_grid_requested ());

        btn_print = new Button.with_label ("PRINT NOW (P)");
        btn_print.add_css_class ("suggested-action");
        btn_print.focusable = false;
        btn_print.clicked.connect (() => execute_print ());

        btn_exclude = new Button.with_label ("Exclude Photo (Del / K)");
        btn_exclude.add_css_class ("destructive-action");
        btn_exclude.focusable = false;
        btn_exclude.clicked.connect (() => exclude_current ());

        print_progress = new ProgressBar ();
        print_progress.visible = false;
        print_progress.show_text = true;
        print_progress.width_request = 280;
        print_progress.valign = Align.CENTER;

        lbl_hud = new Label ("");
        lbl_hud.use_markup = true;
        lbl_hud.halign = Align.END;
        lbl_hud.hexpand = true;

        toolbar.append (btn_back);
        toolbar.append (new Separator (Orientation.VERTICAL));
        toolbar.append (btn_print);
        toolbar.append (btn_exclude);
        toolbar.append (print_progress);
        toolbar.append (lbl_hud);

        this.append (toolbar);
        this.append (new Separator (Orientation.HORIZONTAL));

        drawing_area = new DrawingArea ();
        drawing_area.hexpand = true;
        drawing_area.vexpand = true;
        drawing_area.focusable = true;
        drawing_area.set_draw_func (on_draw);
        this.append (drawing_area);

        setup_controllers ();
    }

    public void load_queue (PhotoItem[] selected_items, PrintJobSettings settings) {
        this.queue_items = selected_items;
        this.job = settings;
        this.current_index = 0;

        bool has_items = queue_items.length > 0;
        btn_print.sensitive = has_items;
        btn_exclude.sensitive = has_items;

        if (has_items) {
            load_current_photo ();
        } else {
            current_pixbuf = null;
            lbl_hud.set_markup ("<b>No photos marked for printing</b>");
            drawing_area.queue_draw ();
        }
        drawing_area.grab_focus ();
    }

    private void load_current_photo () {
        if (current_index < 0 || current_index >= queue_items.length) return;
        var item = queue_items[current_index];
        try {
            var raw = new Gdk.Pixbuf.from_file (item.file_path);
            current_pixbuf = raw.apply_embedded_orientation () ?? raw;
        } catch (Error e) {
            current_pixbuf = null;
        }

        string fmt_label = job.paper_format == "A4" ? "A4" : (job.paper_format == "13x18" ? "13×18 cm" : "10×15 cm");
        string lay_label = job.layout_style == "Fill" ? "Fill (Borderless)" : "Fit (Borders)";
        lbl_hud.set_markup (
            @"Sheets: <b>$(queue_items.length)</b> · Format: <b>$fmt_label</b> · Layout: <b>$lay_label</b> · " +
			@"Photo: <b>$(current_index + 1) / $(queue_items.length)</b> · " +
            @"<b>$(Markup.escape_text (item.file_name))</b>"
        );
        drawing_area.queue_draw ();
    }

    private void exclude_current () {
        if (queue_items.length == 0) return;

        PhotoItem[] next_arr = {};
        for (int i = 0; i < queue_items.length; i++) {
            if (i != current_index) {
                next_arr += queue_items[i];
            } else {
                queue_items[i].checkbox.active = false;
            }
        }
        queue_items = next_arr;

        if (queue_items.length == 0) {
            back_to_grid_requested ();
            return;
        }
        if (current_index >= queue_items.length) {
            current_index = queue_items.length - 1;
        }
        load_current_photo ();
    }
    private double get_paper_ratio () {
        double r = 150.0 / 100.0;
        if (job.paper_format == "13x18") r = 180.0 / 130.0;
        else if (job.paper_format == "A4") r = 297.0 / 210.0;

        if (job.orientation == "Portrait") r = 1.0 / r;
        return r;
    }

    private void on_draw (DrawingArea area, Cairo.Context cr, int width, int height) {
        double area_w = (double) width;
        double area_h = (double) height;
        if (area_w < 10.0 || area_h < 10.0) return;

        cr.set_source_rgb (0.18, 0.19, 0.20);
        cr.paint ();

        if (current_pixbuf == null || queue_items.length == 0) return;

        double paper_ratio = get_paper_ratio ();
        double paper_w = area_w * 0.78;
        double paper_h = paper_w / paper_ratio;
        if (paper_h > area_h * 0.78) {
            paper_h = area_h * 0.78;
            paper_w = paper_h * paper_ratio;
        }

        cr.save ();
        cr.translate (area_w / 2.0, area_h / 2.0);

                // 1. Měkký vícevrstvý prostorový stín pod fotopapírem
        for (int s = 6; s >= 1; s--) {
            double spread = s * 3.0;
            double offset_y = s * 1.8;
            cr.set_source_rgba (0.0, 0.0, 0.0, 0.075);
            cr.rectangle (
                -paper_w / 2.0 - spread / 2.0,
                -paper_h / 2.0 - spread / 2.0 + offset_y,
                paper_w + spread,
                paper_h + spread
            );
            cr.fill ();
        }

        cr.set_source_rgb (1.0, 1.0, 1.0);
        cr.rectangle (-paper_w / 2.0, -paper_h / 2.0, paper_w, paper_h);
        cr.fill ();

        double img_w = (double) current_pixbuf.width;
        double img_h = (double) current_pixbuf.height;
        double img_ratio = img_w / img_h;
        bool is_fill = (job.layout_style == "Fill");

        double draw_w = paper_w;
        double draw_h = paper_h;
        if (is_fill) {
            if (img_ratio > paper_ratio) draw_w = paper_h * img_ratio;
            else draw_h = paper_w / img_ratio;
        } else {
            if (img_ratio > paper_ratio) draw_h = paper_w / img_ratio;
            else draw_w = paper_h * img_ratio;
        }

        double target_x = -draw_w / 2.0;
        double target_y = -draw_h / 2.0;

        // 2. Vykreslení fotky
        cr.save ();
        if (!is_fill) {
            cr.rectangle (-paper_w / 2.0, -paper_h / 2.0, paper_w, paper_h);
            cr.clip ();
        }
        cr.translate (target_x, target_y);
        cr.scale (draw_w / img_w, draw_h / img_h);
        Gdk.cairo_set_source_pixbuf (cr, current_pixbuf, 0.0, 0.0);
        cr.get_source ().set_filter (Cairo.Filter.BILINEAR);
        cr.paint ();
        cr.restore ();

        // 3. Výrazný poloprůhledný závoj přes ořezávané okraje v režimu FILL
        if (is_fill) {
            cr.save ();
            cr.set_source_rgba (0.0, 0.0, 0.0, 0.78);
            cr.rectangle (target_x, target_y, draw_w, draw_h);
            cr.rectangle (-paper_w / 2.0, -paper_h / 2.0, paper_w, paper_h);
            cr.set_fill_rule (Cairo.FillRule.EVEN_ODD);
            cr.fill ();
            cr.restore ();
        }

        // 4. Ostrý kontrastní rámeček označující přesnou hranu fotopapíru
        cr.save ();
        cr.set_source_rgba (1.0, 1.0, 1.0, 0.85);
        cr.set_line_width (1.5);
        cr.rectangle (-paper_w / 2.0, -paper_h / 2.0, paper_w, paper_h);
        cr.stroke ();
        cr.restore ();

        // 4b. Zretelna dvouvrstva bezpecnostni zona (~3.5 mm od okraje papiru) v nahledu tisku
        {
            double paper_long_mm = (job.paper_format == "A4") ? 297.0 : ((job.paper_format == "13x18") ? 180.0 : 150.0);
            double long_px = double.max (paper_w, paper_h);
            double inset = long_px * (3.5 / paper_long_mm);
            if (paper_w > inset * 4.0 && paper_h > inset * 4.0) {
                cr.save ();
                cr.set_dash ({ 9.0, 6.0 }, 0.0);
                cr.set_source_rgba (0.0, 0.0, 0.0, 0.85);
                cr.set_line_width (3.2);
                cr.rectangle (-paper_w / 2.0 + inset, -paper_h / 2.0 + inset, paper_w - 2.0 * inset, paper_h - 2.0 * inset);
                cr.stroke ();
                cr.set_source_rgba (1.0, 0.88, 0.15, 1.0);
                cr.set_line_width (1.6);
                cr.rectangle (-paper_w / 2.0 + inset, -paper_h / 2.0 + inset, paper_w - 2.0 * inset, paper_h - 2.0 * inset);
                cr.stroke ();
                cr.set_dash ({}, 0.0);
                cr.select_font_face ("Sans", Cairo.FontSlant.NORMAL, Cairo.FontWeight.BOLD);
                cr.set_font_size (11.5);
                string sz_lbl = is_fill ? "Safe Zone (3.5 mm bleed)" : "Printer Margin Guide (3.5 mm)";
                Cairo.TextExtents sz_ext;
                cr.text_extents (sz_lbl, out sz_ext);
                double tx = -sz_ext.width / 2.0;
                double ty = -paper_h / 2.0 + inset + 15.0;
                cr.set_source_rgba (0.0, 0.0, 0.0, 0.88);
                cr.move_to (tx + 1.0, ty + 1.0);
                cr.show_text (sz_lbl);
                cr.set_source_rgba (1.0, 0.88, 0.15, 1.0);
                cr.move_to (tx, ty);
                cr.show_text (sz_lbl);
                cr.restore ();
            }
        }

        // 5. Vodoznak / datum / EXIF v bezpečné zóně
        double safe_w = is_fill ? paper_w : draw_w;
        double safe_h = is_fill ? paper_h : draw_h;
        draw_overlay_text (cr, queue_items[current_index], -safe_w / 2.0, -safe_h / 2.0, safe_w, safe_h);

        cr.restore ();
    }

    private string format_capture_date (string raw_date) {
        if (raw_date == "-" || raw_date.length < 10) return "";
        string year = raw_date.substring (0, 4);
        string month = raw_date.substring (5, 2);
        string day = raw_date.substring (8, 2);
        string time_part = raw_date.length >= 16 ? "  " + raw_date.substring (11, 5) : "";

        var cfg = AppConfig.get_default ();
        if (cfg.date_format == "US") return @"$month/$day/$year$time_part";
        if (cfg.date_format == "ISO") return @"$year-$month-$day$time_part";
        return @"$day. $month. $year$time_part";
    }

    private void draw_overlay_text (Cairo.Context cr, PhotoItem item, double box_x, double box_y, double box_w, double box_h) {
        string date_str = job.print_date ? format_capture_date (item.capture_date) : "";
        string line_one = "";
        if (job.watermark_text.strip () != "") {
            line_one = (date_str != "") ? @"$(job.watermark_text.strip ())   $date_str" : job.watermark_text.strip ();
        } else {
            line_one = date_str;
        }

        string line_two = (job.print_exif && item.exif_summary != "-") ? item.exif_summary : "";

        string[] lines = {};
        if (line_one != "") lines += line_one;
        if (line_two != "") lines += line_two;
        if (lines.length == 0) return;

        cr.save ();
        cr.rectangle (box_x, box_y, box_w, box_h);
        cr.clip ();

        double max_dim = double.max (box_w, box_h);
        double font_size = double.max (8.5, max_dim * 0.020);
        cr.select_font_face ("Sans", Cairo.FontSlant.NORMAL, Cairo.FontWeight.BOLD);
        cr.set_font_size (font_size);

        double line_h = font_size * 1.4;
        // Posun textu o 5 mm vlevo (8.8 % delší strany papíru) + 5.5 % od spodního okraje
        double margin_x = max_dim * 0.088;
        double margin_y = max_dim * 0.042;
        double cur_y = box_y + box_h - margin_y - (lines.length * line_h) + (font_size * 0.5);
        double sh = double.max (0.8, font_size / 16.0);

        double[] ox = { -sh, sh, -sh, sh, 0.0, 0.0, -sh, sh };
        double[] oy = { -sh, -sh, sh, sh, -sh, sh, 0.0, 0.0 };

        foreach (string line in lines) {
            Cairo.TextExtents ext;
            cr.text_extents (line, out ext);
            double start_x = box_x + box_w - margin_x - ext.width;

            cr.set_source_rgb (0.0, 0.0, 0.0);
            for (int k = 0; k < 8; k++) {
                cr.move_to (start_x + ox[k], cur_y + oy[k]);
                cr.show_text (line);
            }

            cr.set_source_rgb (1.0, 1.0, 1.0);
            cr.move_to (start_x, cur_y);
            cr.show_text (line);
            cur_y += line_h;
        }
        cr.restore ();
    }
    private void execute_print () {
        if (queue_items.length == 0 || active_print_op != null) return;

        var op = new PrintOperation ();
        op.set_allow_async (true);
        op.job_name = "PhotoPrint - Photo Print Job";
        op.use_full_page = (job.layout_style == "Fill");
        op.n_pages = queue_items.length;

        var page_setup = new PageSetup ();
        page_setup.set_orientation (job.orientation == "Portrait" ? PageOrientation.PORTRAIT : PageOrientation.LANDSCAPE);

        if (job.paper_format == "A4") {
            page_setup.set_paper_size (new PaperSize (PAPER_NAME_A4));
        } else if (job.paper_format == "13x18") {
            page_setup.set_paper_size (new PaperSize.custom ("13x18", "Photo Paper 13x18 cm", 130.0, 180.0, Unit.MM));
        } else {
            page_setup.set_paper_size (new PaperSize.custom ("10x15", "Photo Paper 10x15 cm", 100.0, 150.0, Unit.MM));
        }
        op.default_page_setup = page_setup;

        op.begin_print.connect ((context) => {
            btn_print.sensitive = false;
            btn_exclude.sensitive = false;
            print_progress.visible = true;
            print_progress.fraction = 0.0;
            print_progress.text = @"Preparing print job (0 / $(queue_items.length))...";
        });

        op.done.connect ((res) => {
            active_print_op = null;
            btn_print.sensitive = (queue_items.length > 0);
            btn_exclude.sensitive = (queue_items.length > 0);
            print_progress.fraction = 1.0;
            print_progress.text = (res == PrintOperationResult.APPLY)
                ? @"Sent $(queue_items.length) page(s) to printer"
                : "Print canceled";
            Timeout.add_seconds (4, () => {
                print_progress.visible = false;
                return false;
            });
        });

        op.draw_page.connect ((context, page_nr) => {
            if (page_nr < 0 || page_nr >= queue_items.length) return;
            var item = queue_items[page_nr];
            double frac = (double) (page_nr + 1) / (double) queue_items.length;
            print_progress.fraction = frac;
            print_progress.text = @"Sending page $(page_nr + 1) / $(queue_items.length): $(item.file_name)";
            var cr = context.get_cairo_context ();

            double p_w = context.get_width ();
            double p_h = context.get_height ();

            try {
                var raw = new Gdk.Pixbuf.from_file (item.file_path);
                var pixbuf = raw.apply_embedded_orientation () ?? raw;
                if (pixbuf.has_alpha) {
                    var flat = pixbuf.composite_color_simple (pixbuf.width, pixbuf.height, Gdk.InterpType.BILINEAR, 255, 16, 0xffffffffU, 0xffffffffU);
                    if (flat != null) pixbuf = flat;
                }

                double img_w = (double) pixbuf.width;
                double img_h = (double) pixbuf.height;
                double img_ratio = img_w / img_h;
                double page_ratio = p_w / p_h;
                bool is_fill = (job.layout_style == "Fill");

                double draw_w = p_w;
                double draw_h = p_h;
                if (is_fill) {
                    if (img_ratio > page_ratio) draw_w = p_h * img_ratio;
                    else draw_h = p_w / img_ratio;
                    // Presny pomer 100 % (0 % zvetseni/zmenseni) - presah ridi primo ovladac tiskarny
                } else {
                    if (img_ratio > page_ratio) draw_h = p_w / img_ratio;
                    else draw_w = p_h * img_ratio;
                }

                double target_x = (p_w - draw_w) / 2.0;
                double target_y = (p_h - draw_h) / 2.0;

                cr.save ();
                cr.rectangle (0.0, 0.0, p_w, p_h);
                cr.clip ();
                cr.translate (target_x, target_y);
                cr.scale (draw_w / img_w, draw_h / img_h);
                Gdk.cairo_set_source_pixbuf (cr, pixbuf, 0.0, 0.0);
                cr.get_source ().set_filter (Cairo.Filter.BILINEAR);
                cr.paint ();
                cr.restore ();

                double safe_x = is_fill ? 0.0 : target_x;
                double safe_y = is_fill ? 0.0 : target_y;
                double safe_w = is_fill ? p_w : draw_w;
                double safe_h = is_fill ? p_h : draw_h;
                draw_overlay_text (cr, item, safe_x, safe_y, safe_w, safe_h);
            } catch (Error e) {
                warning ("Chyba tisku stránky %d: %s", page_nr + 1, e.message);
            }
        });

        try {
            var parent = this.get_root () as Gtk.Window;
            active_print_op = op;
            op.run (PrintOperationAction.PRINT_DIALOG, parent);
        } catch (Error e) {
            active_print_op = null;
            btn_print.sensitive = (queue_items.length > 0);
            btn_exclude.sensitive = (queue_items.length > 0);
            warning ("Chyba spuštění tiskového dialogu: %s", e.message);
        }
    }

    private void setup_controllers () {
        var scroll = new EventControllerScroll (EventControllerScrollFlags.VERTICAL);
        scroll.scroll.connect ((dx, dy) => {
            if (dy > 0 && current_index + 1 < queue_items.length) {
                current_index++;
                load_current_photo ();
            } else if (dy < 0 && current_index > 0) {
                current_index--;
                load_current_photo ();
            }
            return true;
        });
        drawing_area.add_controller (scroll);

        var keys = new EventControllerKey ();
        keys.set_propagation_phase (PropagationPhase.CAPTURE);
        keys.key_pressed.connect ((keyval, keycode, state) => {
            if (!this.get_mapped ()) return false;
            if (keyval == Gdk.Key.Escape) {
                back_to_grid_requested ();
                return true;
            } else if (keyval == Gdk.Key.space || keyval == Gdk.Key.Page_Down || keyval == Gdk.Key.Right) {
                if (current_index + 1 < queue_items.length) {
                    current_index++;
                    load_current_photo ();
                }
                return true;
            } else if (keyval == Gdk.Key.BackSpace || keyval == Gdk.Key.Page_Up || keyval == Gdk.Key.Left) {
                if (current_index > 0) {
                    current_index--;
                    load_current_photo ();
                }
                return true;
            } else if (keyval == Gdk.Key.Delete || keyval == Gdk.Key.k || keyval == Gdk.Key.K) {
                exclude_current ();
                return true;
            } else if (keyval == Gdk.Key.p || keyval == Gdk.Key.P) {
                execute_print ();
                return true;
            }
            return false;
        });
        this.add_controller (keys);
    }
}

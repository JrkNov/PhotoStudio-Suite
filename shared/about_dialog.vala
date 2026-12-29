namespace PhotoStudioAbout {
    public static void show (Gtk.Widget parent, string app_name, string icon_name, string version, string description) {
        var settings = Gtk.Settings.get_default ();
        if (settings != null && settings.gtk_icon_theme_name == "Adwaita") {
            settings.reset_property ("gtk-icon-theme-name");
        }
        var disp = Gdk.Display.get_default ();
        if (disp != null) {
            var theme = Gtk.IconTheme.get_for_display (disp);
            theme.add_search_path ("/usr/share/icons/hicolor");
            theme.add_search_path ("/usr/share/icons/hicolor/scalable/apps");
            theme.add_search_path ("/usr/share/pixmaps");
        }
        var repo_url = "https://github.com" + "/JrkNov/PhotoStudio-Suite";
        var dlg = new Adw.AboutDialog () {
            application_name = app_name,
            application_icon = icon_name,
            version = version,
            developer_name = "Jiří Novotný",
            website = repo_url,
            issue_url = repo_url + "/issues",
            comments = description + "\n\nPart of PhotoStudio Suite — Native Linux Photography Workflow.",
            copyright = "© 2025–2026 Jiří Novotný",
            license_type = Gtk.License.GPL_3_0,
            developers = new string[] {
                "Jiří Novotný (Creator, Architecture & Testing)",
                "Google Gemini (AI Code Co-Author)"
            }
        };
        dlg.present (parent);
    }
}

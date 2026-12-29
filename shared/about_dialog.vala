namespace PhotoStudioAbout {
    public static void show (Gtk.Widget parent, string app_name, string icon_name, string version, string description) {
        var disp = Gdk.Display.get_default ();
        string resolved_icon = icon_name.has_prefix ("cz.jirka.") ? icon_name : ("cz.jirka." + icon_name);
        if (disp != null) {
            var theme = Gtk.IconTheme.get_for_display (disp);
            theme.add_search_path ("/usr/share/icons/hicolor");
            if (!theme.has_icon (resolved_icon) && theme.has_icon (icon_name)) {
                resolved_icon = icon_name;
            }
        }
        var repo_url = "https://github.com" + "/JrkNov/PhotoStudio-Suite";
        var dlg = new Adw.AboutDialog () {
            application_name = app_name,
            application_icon = resolved_icon,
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

using GLib;
using Sqlite;

public class PhotoDatabase : Object {
    private static PhotoDatabase? _instance = null;
    private Database db;
    private string db_path;

    public bool geo_filter_active = false;
    public double geo_min_lat = 0.0;
    public double geo_max_lat = 0.0;
    public double geo_min_lon = 0.0;
    public double geo_max_lon = 0.0;

    public string active_scope_folder = "";
    public bool active_scope_recursive = false;
    public int64 active_scope_album_id = 0;

    private static string escape_like (string raw) {
        return raw.replace ("\\", "\\\\").replace ("%", "\\%").replace ("_", "\\_");
    }

    private string get_scoped_tag_count_sql () {
        if (active_scope_album_id > 0) {
            return "SELECT COUNT(*) FROM photo_tags pt INNER JOIN album_photos ap ON pt.photo_id = ap.photo_id WHERE pt.tag_id = t.id AND ap.album_id = ?2";
        }
        if (active_scope_folder != "") {
            if (active_scope_recursive) {
                return "SELECT COUNT(*) FROM photo_tags pt INNER JOIN photos p ON pt.photo_id = p.id WHERE pt.tag_id = t.id AND (p.folder_path = ?2 OR p.folder_path LIKE ?3 ESCAPE '\\')";
            } else {
                return "SELECT COUNT(*) FROM photo_tags pt INNER JOIN photos p ON pt.photo_id = p.id WHERE pt.tag_id = t.id AND p.folder_path = ?2";
            }
        }
        return "SELECT COUNT(*) FROM photo_tags pt WHERE pt.tag_id = t.id";
    }

    public bool filter_untagged_only = false;
    public bool filter_no_gps_only = false;

    public string get_geo_where_sql () {
        var sb = new StringBuilder ();
        if (geo_filter_active) {
            string s_min_lat = "%.7f".printf (geo_min_lat).replace (",", ".");
            string s_max_lat = "%.7f".printf (geo_max_lat).replace (",", ".");
            string s_min_lon = "%.7f".printf (geo_min_lon).replace (",", ".");
            string s_max_lon = "%.7f".printf (geo_max_lon).replace (",", ".");
            sb.append (@" AND p.has_gps = 1 AND p.latitude >= $s_min_lat AND p.latitude <= $s_max_lat AND p.longitude >= $s_min_lon AND p.longitude <= $s_max_lon");
        }
        if (filter_untagged_only) {
            sb.append (" AND NOT EXISTS (SELECT 1 FROM photo_tags pt_u WHERE pt_u.photo_id = p.id)");
        }
        if (filter_no_gps_only) {
            sb.append (" AND p.has_gps = 0");
        }
        return sb.str;
    }

    private PhotoDatabase () {
        string data_dir = Path.build_filename (Environment.get_user_data_dir (), "photoleader");
        DirUtils.create_with_parents (data_dir, 0755);
        db_path = Path.build_filename (data_dir, "library.db");

        int rc = Database.open_v2 (db_path, out db, Sqlite.OPEN_READWRITE | Sqlite.OPEN_CREATE | Sqlite.OPEN_FULLMUTEX);
        if (rc != Sqlite.OK) {
            error ("Cannot open SQLite database at %s: %s", db_path, db.errmsg ());
        }

        // Optimalizace pro vysoký výkon při 250 000+ snímcích
        db.exec ("PRAGMA journal_mode = WAL;");
        db.exec ("PRAGMA synchronous = NORMAL;");
        db.exec ("PRAGMA temp_store = MEMORY;");
        db.exec ("PRAGMA cache_size = -32000;");
        db.exec ("PRAGMA busy_timeout = 5000;"); // 32 MB RAM cache pro indexy

        init_schema ();
        // Deduplikace stejnych souboru (folder_path + base_name) v katalogu + prevence budoucich duplicit
        db.exec ("INSERT OR IGNORE INTO photo_tags (photo_id, tag_id) SELECT keep.id, pt.tag_id FROM photos dup JOIN photos keep ON dup.folder_path = keep.folder_path AND dup.base_name = keep.base_name AND keep.id < dup.id JOIN photo_tags pt ON pt.photo_id = dup.id;");
        db.exec ("INSERT OR IGNORE INTO album_photos (album_id, photo_id) SELECT ap.album_id, keep.id FROM photos dup JOIN photos keep ON dup.folder_path = keep.folder_path AND dup.base_name = keep.base_name AND keep.id < dup.id JOIN album_photos ap ON ap.photo_id = dup.id;");
        db.exec ("DELETE FROM photos WHERE id NOT IN (SELECT MIN(id) FROM photos GROUP BY folder_path, base_name);");
        db.exec ("CREATE UNIQUE INDEX IF NOT EXISTS idx_photos_folder_base ON photos(folder_path, base_name);");
        db.exec ("DELETE FROM photos WHERE jpeg_path IS NOT NULL AND jpeg_path != '' AND id NOT IN (SELECT MIN(id) FROM photos WHERE jpeg_path IS NOT NULL AND jpeg_path != '' GROUP BY jpeg_path);");
        db.exec ("DELETE FROM photo_tags WHERE photo_id NOT IN (SELECT id FROM photos) OR tag_id NOT IN (SELECT id FROM tags);");
        for (int lvl = 0; lvl < 6; lvl++) {
            db.exec ("INSERT OR IGNORE INTO photo_tags (photo_id, tag_id) SELECT pt.photo_id, t.parent_id FROM photo_tags pt JOIN tags t ON pt.tag_id = t.id WHERE t.parent_id > 0;");
        }
    }

    public static PhotoDatabase get_default () {
        if (_instance == null) {
            _instance = new PhotoDatabase ();
        }
        return _instance;
    }

    private void init_schema () {
        string sql = """
            CREATE TABLE IF NOT EXISTS photos (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                folder_path TEXT NOT NULL,
                base_name TEXT NOT NULL,
                jpeg_path TEXT,
                raw_path TEXT,
                rating INTEGER DEFAULT 0,
                width INTEGER DEFAULT 0,
                height INTEGER DEFAULT 0,
                capture_date TEXT DEFAULT '',
                exif_summary TEXT DEFAULT '-',
                camera_model TEXT DEFAULT '',
                lens_model TEXT DEFAULT '',
                has_gps INTEGER DEFAULT 0,
                latitude REAL DEFAULT 0.0,
                longitude REAL DEFAULT 0.0,
                file_size INTEGER DEFAULT 0,
                UNIQUE(folder_path, base_name)
            );

            CREATE INDEX IF NOT EXISTS idx_photos_folder ON photos(folder_path);
            CREATE INDEX IF NOT EXISTS idx_photos_rating ON photos(rating);
            CREATE INDEX IF NOT EXISTS idx_photos_date ON photos(capture_date);
            CREATE INDEX IF NOT EXISTS idx_photos_gps ON photos(has_gps);
            CREATE INDEX IF NOT EXISTS idx_photos_dup ON photos(capture_date, base_name, file_size);

            CREATE TABLE IF NOT EXISTS albums (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL UNIQUE
            );

            CREATE TABLE IF NOT EXISTS album_photos (
                album_id INTEGER NOT NULL,
                photo_id INTEGER NOT NULL,
                PRIMARY KEY (album_id, photo_id)
            );

            CREATE TABLE IF NOT EXISTS tags (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                parent_id INTEGER DEFAULT NULL,
                name TEXT NOT NULL,
                UNIQUE(parent_id, name)
            );

            CREATE TABLE IF NOT EXISTS photo_tags (
                photo_id INTEGER NOT NULL,
                tag_id INTEGER NOT NULL,
                PRIMARY KEY (photo_id, tag_id)
            );

            CREATE INDEX IF NOT EXISTS idx_photo_tags_tag ON photo_tags(tag_id);
        """;

        string errmsg;
        int rc = db.exec (sql, null, out errmsg);
        if (rc != Sqlite.OK) {
            warning ("Schema init warning: %s", errmsg);
        }
    }

    public void begin_transaction () {
        db.exec ("BEGIN TRANSACTION;");
    }

    public void commit_transaction () {
        db.exec ("COMMIT;");
    }
    public int64 upsert_photo (MediaItem item, int64 file_size = 0) {
        string sql = """
            INSERT INTO photos (
                folder_path, base_name, jpeg_path, raw_path, rating,
                width, height, capture_date, exif_summary, camera_model,
                lens_model, has_gps, latitude, longitude, file_size
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(folder_path, base_name) DO UPDATE SET
                jpeg_path = excluded.jpeg_path,
                raw_path = excluded.raw_path,
                rating = excluded.rating,
                width = excluded.width,
                height = excluded.height,
                capture_date = excluded.capture_date,
                exif_summary = excluded.exif_summary,
                camera_model = excluded.camera_model,
                lens_model = excluded.lens_model,
                has_gps = excluded.has_gps,
                latitude = excluded.latitude,
                longitude = excluded.longitude,
                file_size = excluded.file_size
            RETURNING id;
        """;

        Statement stmt;
        if (db.prepare_v2 (sql, -1, out stmt) != Sqlite.OK) return 0;

        stmt.bind_text (1, item.folder_path);
        stmt.bind_text (2, item.base_name);
        if (item.jpeg_path != null) stmt.bind_text (3, item.jpeg_path); else stmt.bind_null (3);
        if (item.raw_path != null) stmt.bind_text (4, item.raw_path); else stmt.bind_null (4);
        stmt.bind_int (5, item.rating);
        stmt.bind_int (6, item.width);
        stmt.bind_int (7, item.height);
        stmt.bind_text (8, item.capture_date);
        stmt.bind_text (9, item.exif_summary);
        stmt.bind_text (10, item.camera_model);
        stmt.bind_text (11, item.lens_model);
        stmt.bind_int (12, item.has_gps ? 1 : 0);
        stmt.bind_double (13, item.latitude);
        stmt.bind_double (14, item.longitude);
        stmt.bind_int64 (15, file_size);

        if (stmt.step () == Sqlite.ROW) {
            item.id = stmt.column_int64 (0);
        }
        return item.id;
    }

    public MediaItem[] get_folder_items_recursive (string root_path, int min_rating = 0, bool only_unrated = false) {
        string where_extra = "";
        if (only_unrated) {
            where_extra = " AND p.rating = 0";
        } else if (min_rating > 0) {
            where_extra = " AND p.rating >= ?3";
        }

        string sql = @"
            SELECT p.id, p.folder_path, p.base_name, p.jpeg_path, p.raw_path,
                   p.rating, p.width, p.height, p.capture_date, p.exif_summary,
                   p.camera_model, p.lens_model, p.has_gps, p.latitude, p.longitude,
                   (SELECT COUNT(*) FROM photo_tags pt WHERE pt.photo_id = p.id) AS tag_cnt
            FROM photos p
            WHERE (p.folder_path = ?1 OR p.folder_path LIKE ?2 ESCAPE '\\')$where_extra$(get_geo_where_sql ())
            ORDER BY $(get_order_by_sql ());
        ";

        Statement stmt;
        MediaItem[] results = {};
        if (db.prepare_v2 (sql, -1, out stmt) != Sqlite.OK) return results;

        stmt.bind_text (1, root_path);
        stmt.bind_text (2, escape_like (root_path) + "/%");
        if (!only_unrated && min_rating > 0) stmt.bind_int (3, min_rating);
        while (stmt.step () == Sqlite.ROW) {
            var m = new MediaItem (stmt.column_text (1), stmt.column_text (2));
            m.id = stmt.column_int64 (0);
            m.jpeg_path = stmt.column_text (3);
            m.raw_path = stmt.column_text (4);
            m.rating = stmt.column_int (5);
            m.width = stmt.column_int (6);
            m.height = stmt.column_int (7);
            m.capture_date = stmt.column_text (8) ?? "";
            m.exif_summary = stmt.column_text (9) ?? "-";
            m.camera_model = stmt.column_text (10) ?? "";
            m.lens_model = stmt.column_text (11) ?? "";
            m.has_gps = stmt.column_int (12) != 0;
            m.latitude = stmt.column_double (13);
            m.longitude = stmt.column_double (14);
            m.tag_count = stmt.column_int (15);
            results += m;
        }
        if (AppConfig.get_default ().sort_mode == 4) sort_items_by_leaf_tags (ref results);
        return results;
    }

    private string get_order_by_sql () {
        string clean_name = "REPLACE(p.base_name, '#edited', '') COLLATE NOCASE";
        switch (AppConfig.get_default ().sort_mode) {
            case 1: return @"CASE WHEN p.capture_date = '' THEN 1 ELSE 0 END ASC, p.capture_date DESC, $clean_name DESC";
            case 2: return @"$clean_name ASC";
            case 3: return @"p.rating DESC, CASE WHEN p.capture_date = '' THEN 1 ELSE 0 END ASC, p.capture_date ASC, $clean_name ASC";
            default: return @"CASE WHEN p.capture_date = '' THEN 1 ELSE 0 END ASC, p.capture_date ASC, $clean_name ASC";
        }
    }

    public MediaItem[] search_catalog (string query, int min_rating = 0, bool only_unrated = false, string folder_scope = "", bool recursive = false) {
        string where_extra = "";
        if (only_unrated) {
            where_extra = " AND p.rating = 0";
        } else if (min_rating > 0) {
            where_extra = " AND p.rating >= ?7";
        }
        where_extra += get_geo_where_sql ();
        if (folder_scope != "") {
            if (recursive) {
                where_extra += " AND (p.folder_path = ?5 OR p.folder_path LIKE ?6 ESCAPE '\\')";
            } else {
                where_extra += " AND p.folder_path = ?5";
            }
        }

        string pat = "%" + escape_like (query.strip ()) + "%";
        string sql = @"
            SELECT p.id, p.folder_path, p.base_name, p.jpeg_path, p.raw_path,
                   p.rating, p.width, p.height, p.capture_date, p.exif_summary,
                   p.camera_model, p.lens_model, p.has_gps, p.latitude, p.longitude,
                   (SELECT COUNT(*) FROM photo_tags pt WHERE pt.photo_id = p.id) AS tag_cnt
            FROM photos p
            WHERE (p.base_name LIKE ? ESCAPE '\\' OR p.folder_path LIKE ? ESCAPE '\\' OR p.camera_model LIKE ? ESCAPE '\\' OR p.lens_model LIKE ? ESCAPE '\\')$where_extra
            ORDER BY $(get_order_by_sql ());
        ";

        Statement stmt;
        MediaItem[] results = {};
        if (db.prepare_v2 (sql, -1, out stmt) != Sqlite.OK) return results;

        stmt.bind_text (1, pat);
        stmt.bind_text (2, pat);
        stmt.bind_text (3, pat);
        stmt.bind_text (4, pat);
        if (folder_scope != "") {
            stmt.bind_text (5, folder_scope);
            if (recursive) stmt.bind_text (6, escape_like (folder_scope) + "/%");
        }
        if (!only_unrated && min_rating > 0) stmt.bind_int (7, min_rating);
        while (stmt.step () == Sqlite.ROW) {
            var m = new MediaItem (stmt.column_text (1), stmt.column_text (2));
            m.id = stmt.column_int64 (0);
            m.jpeg_path = stmt.column_text (3);
            m.raw_path = stmt.column_text (4);
            m.rating = stmt.column_int (5);
            m.width = stmt.column_int (6);
            m.height = stmt.column_int (7);
            m.capture_date = stmt.column_text (8) ?? "";
            m.exif_summary = stmt.column_text (9) ?? "-";
            m.camera_model = stmt.column_text (10) ?? "";
            m.lens_model = stmt.column_text (11) ?? "";
            m.has_gps = stmt.column_int (12) != 0;
            m.latitude = stmt.column_double (13);
            m.longitude = stmt.column_double (14);
            m.tag_count = stmt.column_int (15);
            results += m;
        }
        if (AppConfig.get_default ().sort_mode == 4) sort_items_by_leaf_tags (ref results);
        return results;
    }

    public void delete_photo_by_id (int64 photo_id) {
        if (photo_id <= 0) return;
        string[] sqls = {
            "DELETE FROM album_photos WHERE photo_id = ?1;",
            "DELETE FROM photo_tags WHERE photo_id = ?1;",
            "DELETE FROM photos WHERE id = ?1;"
        };
        foreach (string q in sqls) {
            Statement st;
            if (db.prepare_v2 (q, -1, out st) == Sqlite.OK) {
                st.bind_int64 (1, photo_id);
                st.step ();
            }
        }
    }

    public void delete_folder_records (string root_path) {
        string pat = escape_like (root_path) + "/%";
        string[] sqls = {
            "DELETE FROM album_photos WHERE photo_id IN (SELECT id FROM photos WHERE folder_path = ?1 OR folder_path LIKE ?2 ESCAPE '\\');",
            "DELETE FROM photo_tags WHERE photo_id IN (SELECT id FROM photos WHERE folder_path = ?1 OR folder_path LIKE ?2 ESCAPE '\\');",
            "DELETE FROM photos WHERE folder_path = ?1 OR folder_path LIKE ?2 ESCAPE '\\';"
        };
        begin_transaction ();
        foreach (string q in sqls) {
            Statement stmt;
            if (db.prepare_v2 (q, -1, out stmt) == Sqlite.OK) {
                stmt.bind_text (1, root_path);
                stmt.bind_text (2, pat);
                stmt.step ();
            }
        }
        commit_transaction ();
    }

    public bool is_duplicate_in_catalog (int64 file_size, string capture_date, string orig_stem = "") {
        if (capture_date == "") return false;
        if (file_size > 0) {
            Statement stmt;
            string sql = "SELECT 1 FROM photos WHERE file_size = ? AND capture_date = ? LIMIT 1;";
            if (db.prepare_v2 (sql, -1, out stmt) == Sqlite.OK) {
                stmt.bind_int64 (1, file_size);
                stmt.bind_text (2, capture_date);
                if (stmt.step () == Sqlite.ROW) return true;
            }
        }
        // Pokud se po zapisu XMP/IPTC stitku zmenila velikost JPG o par KB, overime shodu podle presneho casu + 4mistneho cisla snimku z fotaku
        if (orig_stem.length >= 4) {
            string tail4 = orig_stem.substring (orig_stem.length - 4);
            bool all_digits = true;
            for (int i = 0; i < 4; i++) if (!tail4[i].isdigit ()) { all_digits = false; break; }
            if (all_digits) {
                Statement stmt2;
                string sql2 = "SELECT 1 FROM photos WHERE capture_date = ? AND (base_name LIKE ? OR raw_path LIKE ? OR jpeg_path LIKE ?) LIMIT 1;";
                if (db.prepare_v2 (sql2, -1, out stmt2) == Sqlite.OK) {
                    stmt2.bind_text (1, capture_date);
                    stmt2.bind_text (2, "%_" + tail4 + "%");
                    stmt2.bind_text (3, "%_" + tail4 + ".%");
                    stmt2.bind_text (4, "%_" + tail4 + ".%");
                    if (stmt2.step () == Sqlite.ROW) return true;
                }
            }
        }
        return false;
    }

    public int remove_missing_in_folder (string folder_path, HashTable<string, MediaItem> present_map) {
        var existing = query_folder (folder_path, 0, false);
        int removed = 0;
        foreach (var item in existing) {
            bool still_here = present_map.contains (item.base_name);
            if (!still_here) {
                if (item.jpeg_path != null && FileUtils.test (item.jpeg_path, FileTest.EXISTS)) still_here = true;
                if (item.raw_path != null && FileUtils.test (item.raw_path, FileTest.EXISTS)) still_here = true;
            }
            if (!still_here && item.id > 0) {
                delete_photo_by_id (item.id);
                removed++;
            }
        }
        return removed;
    }

    public MediaItem[] query_folder (string folder_path, int min_rating = 0, bool only_unrated = false) {
        string where_extra = "";
        if (only_unrated) {
            where_extra = " AND p.rating = 0";
        } else if (min_rating > 0) {
            where_extra = " AND p.rating >= ?2";
        }

        string sql = @"
            SELECT p.id, p.folder_path, p.base_name, p.jpeg_path, p.raw_path,
                   p.rating, p.width, p.height, p.capture_date, p.exif_summary,
                   p.camera_model, p.lens_model, p.has_gps, p.latitude, p.longitude,
                   (SELECT COUNT(*) FROM photo_tags pt WHERE pt.photo_id = p.id) AS tag_cnt
            FROM photos p
            WHERE p.folder_path = ?1$where_extra$(get_geo_where_sql ())
            ORDER BY $(get_order_by_sql ());
        ";

        Statement stmt;
        MediaItem[] results = {};
        if (db.prepare_v2 (sql, -1, out stmt) != Sqlite.OK) return results;

        stmt.bind_text (1, folder_path);
        if (!only_unrated && min_rating > 0) stmt.bind_int (2, min_rating);
        while (stmt.step () == Sqlite.ROW) {
            var m = new MediaItem (stmt.column_text (1), stmt.column_text (2));
            m.id = stmt.column_int64 (0);
            m.jpeg_path = stmt.column_type (3) != Sqlite.NULL ? stmt.column_text (3) : null;
            m.raw_path = stmt.column_type (4) != Sqlite.NULL ? stmt.column_text (4) : null;
            m.rating = stmt.column_int (5);
            m.width = stmt.column_int (6);
            m.height = stmt.column_int (7);
            m.capture_date = stmt.column_text (8) ?? "";
            m.exif_summary = stmt.column_text (9) ?? "-";
            m.camera_model = stmt.column_text (10) ?? "";
            m.lens_model = stmt.column_text (11) ?? "";
            m.has_gps = stmt.column_int (12) == 1;
            m.latitude = stmt.column_double (13);
            m.longitude = stmt.column_double (14);
            m.tag_count = stmt.column_int (15);
            results += m;
        }
        if (AppConfig.get_default ().sort_mode == 4) sort_items_by_leaf_tags (ref results);
        return results;
    }

    public void update_rating (int64 photo_id, int rating) {
        Statement stmt;
        if (db.prepare_v2 ("UPDATE photos SET rating = ? WHERE id = ?;", -1, out stmt) == Sqlite.OK) {
            stmt.bind_int (1, rating.clamp (0, 5));
            stmt.bind_int64 (2, photo_id);
            stmt.step ();
        }
    }

    public string? backup_database_to_folder (string folder_path, int keep_max = 7) {
        if (folder_path.strip () == "") return null;
        DirUtils.create_with_parents (folder_path, 0755);
        string today = new DateTime.now_local ().format ("%Y-%m-%d");
        string dest = Path.build_filename (folder_path, @"photoleader_backup_$today.db");
        if (FileUtils.test (dest, FileTest.EXISTS)) {
            FileUtils.unlink (dest);
        }
        Statement vstmt;
        if (db.prepare_v2 ("VACUUM INTO ?1;", -1, out vstmt) != Sqlite.OK) return null;
        vstmt.bind_text (1, dest);
        if (vstmt.step () != Sqlite.DONE) return null;
        // Rotace poslednich N zaloh (keep_max)
        try {
            var dir = Dir.open (folder_path, 0);
            string[] backups = {};
            string? name = null;
            while ((name = dir.read_name ()) != null) {
                if (name.has_prefix ("photoleader_backup_") && name.has_suffix (".db")) {
                    backups += name;
                }
            }
            if (backups.length > keep_max) {
                for (int i = 0; i < backups.length - 1; i++) {
                    for (int j = i + 1; j < backups.length; j++) {
                        if (strcmp (backups[i], backups[j]) > 0) {
                            string tmp = backups[i];
                            backups[i] = backups[j];
                            backups[j] = tmp;
                        }
                    }
                }
                int to_remove = backups.length - keep_max;
                for (int i = 0; i < to_remove; i++) {
                    FileUtils.unlink (Path.build_filename (folder_path, backups[i]));
                }
            }
        } catch (Error e) {}
        return dest;
    }

    public bool restore_database_from_file (string backup_file_path) {
        if (!FileUtils.test (backup_file_path, FileTest.EXISTS)) return false;
        lock (db) {
            try {
                if (db != null) {
                    db.exec ("PRAGMA busy_timeout = 5000;");
                    db.exec ("PRAGMA wal_checkpoint(TRUNCATE);");
                }
                db = null;
                if (FileUtils.test (db_path + "-wal", FileTest.EXISTS)) FileUtils.unlink (db_path + "-wal");
                if (FileUtils.test (db_path + "-shm", FileTest.EXISTS)) FileUtils.unlink (db_path + "-shm");
                var src = File.new_for_path (backup_file_path);
                var dst = File.new_for_path (db_path);
                src.copy (dst, FileCopyFlags.OVERWRITE);
                int rc = Database.open_v2 (db_path, out db, Sqlite.OPEN_READWRITE | Sqlite.OPEN_CREATE | Sqlite.OPEN_FULLMUTEX);
                if (rc == Sqlite.OK) {
                    db.exec ("PRAGMA journal_mode=WAL;");
                    db.exec ("PRAGMA synchronous=NORMAL;");
                    db.exec ("PRAGMA foreign_keys=ON;");
                    db.exec ("PRAGMA busy_timeout=5000;");
                    return true;
                }
            } catch (Error e) {
                warning ("Restore DB error: %s", e.message);
            }
        }
        return false;
    }

    public int64 get_total_photo_count () {
        Statement stmt;
        if (db.prepare_v2 ("SELECT COUNT(*) FROM photos;", -1, out stmt) == Sqlite.OK) {
            if (stmt.step () == Sqlite.ROW) return stmt.column_int64 (0);
        }
        return 0;
    }
    public class AlbumInfo : Object {
        public int64 id;
        public string name;
        public int photo_count;
    }

    public int64 create_album (string name) {
        Statement stmt;
        if (db.prepare_v2 ("INSERT OR IGNORE INTO albums (name) VALUES (?);", -1, out stmt) == Sqlite.OK) {
            stmt.bind_text (1, name.strip ());
            stmt.step ();
        }
        if (db.prepare_v2 ("SELECT id FROM albums WHERE name = ?;", -1, out stmt) == Sqlite.OK) {
            stmt.bind_text (1, name.strip ());
            if (stmt.step () == Sqlite.ROW) return stmt.column_int64 (0);
        }
        return 0;
    }

    public void rename_album (int64 album_id, string new_name) {
        string clean = new_name.strip ();
        if (album_id <= 0 || clean == "") return;
        Statement stmt;
        if (db.prepare_v2 ("UPDATE OR IGNORE albums SET name = ? WHERE id = ?;", -1, out stmt) == Sqlite.OK) {
            stmt.bind_text (1, clean);
            stmt.bind_int64 (2, album_id);
            stmt.step ();
        }
    }

    public void delete_album (int64 album_id) {
        Statement stmt;
        if (db.prepare_v2 ("DELETE FROM album_photos WHERE album_id = ?;", -1, out stmt) == Sqlite.OK) {
            stmt.bind_int64 (1, album_id);
            stmt.step ();
        }
        if (db.prepare_v2 ("DELETE FROM albums WHERE id = ?;", -1, out stmt) == Sqlite.OK) {
            stmt.bind_int64 (1, album_id);
            stmt.step ();
        }
    }

    public AlbumInfo[] get_all_albums () {
        AlbumInfo[] list = {};
        string sql = """
            SELECT a.id, a.name, COUNT(ap.photo_id)
            FROM albums a
            LEFT JOIN album_photos ap ON a.id = ap.album_id
            GROUP BY a.id
            ORDER BY a.name ASC;
        """;
        Statement stmt;
        if (db.prepare_v2 (sql, -1, out stmt) == Sqlite.OK) {
            while (stmt.step () == Sqlite.ROW) {
                var a = new AlbumInfo ();
                a.id = stmt.column_int64 (0);
                a.name = stmt.column_text (1);
                a.photo_count = stmt.column_int (2);
                list += a;
            }
        }
        return list;
    }

    public void add_photos_to_album (int64 album_id, int64[] photo_ids) {
        begin_transaction ();
        Statement stmt;
        if (db.prepare_v2 ("INSERT OR IGNORE INTO album_photos (album_id, photo_id) VALUES (?, ?);", -1, out stmt) == Sqlite.OK) {
            foreach (int64 pid in photo_ids) {
                stmt.reset ();
                stmt.bind_int64 (1, album_id);
                stmt.bind_int64 (2, pid);
                stmt.step ();
            }
        }
        commit_transaction ();
    }

    public void remove_photos_from_album (int64 album_id, int64[] photo_ids) {
        begin_transaction ();
        Statement stmt;
        if (db.prepare_v2 ("DELETE FROM album_photos WHERE album_id = ? AND photo_id = ?;", -1, out stmt) == Sqlite.OK) {
            foreach (int64 pid in photo_ids) {
                stmt.reset ();
                stmt.bind_int64 (1, album_id);
                stmt.bind_int64 (2, pid);
                stmt.step ();
            }
        }
        commit_transaction ();
    }

    public MediaItem[] query_album (int64 album_id, int min_rating = 0, bool only_unrated = false) {
        string where_extra = "";
        if (only_unrated) where_extra = " AND p.rating = 0";
        else if (min_rating > 0) where_extra = " AND p.rating >= ?2";

        string sql = @"
            SELECT p.id, p.folder_path, p.base_name, p.jpeg_path, p.raw_path,
                   p.rating, p.width, p.height, p.capture_date, p.exif_summary,
                   p.camera_model, p.lens_model, p.has_gps, p.latitude, p.longitude,
                   (SELECT COUNT(*) FROM photo_tags pt WHERE pt.photo_id = p.id) AS tag_cnt
            FROM photos p
            INNER JOIN album_photos ap ON p.id = ap.photo_id
            WHERE ap.album_id = ?1$where_extra$(get_geo_where_sql ())
            ORDER BY $(get_order_by_sql ());
        ";

        Statement stmt;
        MediaItem[] results = {};
        if (db.prepare_v2 (sql, -1, out stmt) != Sqlite.OK) return results;

        stmt.bind_int64 (1, album_id);
        if (!only_unrated && min_rating > 0) stmt.bind_int (2, min_rating);
        while (stmt.step () == Sqlite.ROW) {
            var m = new MediaItem (stmt.column_text (1), stmt.column_text (2));
            m.id = stmt.column_int64 (0);
            m.jpeg_path = stmt.column_type (3) != Sqlite.NULL ? stmt.column_text (3) : null;
            m.raw_path = stmt.column_type (4) != Sqlite.NULL ? stmt.column_text (4) : null;
            m.rating = stmt.column_int (5);
            m.width = stmt.column_int (6);
            m.height = stmt.column_int (7);
            m.capture_date = stmt.column_text (8) ?? "";
            m.exif_summary = stmt.column_text (9) ?? "-";
            m.camera_model = stmt.column_text (10) ?? "";
            m.lens_model = stmt.column_text (11) ?? "";
            m.has_gps = stmt.column_int (12) == 1;
            m.latitude = stmt.column_double (13);
            m.longitude = stmt.column_double (14);
            m.tag_count = stmt.column_int (15);
            results += m;
        }
        if (AppConfig.get_default ().sort_mode == 4) sort_items_by_leaf_tags (ref results);
        return results;
    }

    public void update_photo_paths (int64 photo_id, string new_folder, string? new_jpeg, string? new_raw, string? new_base_name = null) {
        Statement stmt;
        if (new_base_name != null && new_base_name != "") {
            string sql = "UPDATE photos SET folder_path = ?, base_name = ?, jpeg_path = ?, raw_path = ? WHERE id = ?;";
            if (db.prepare_v2 (sql, -1, out stmt) == Sqlite.OK) {
                stmt.bind_text (1, new_folder);
                stmt.bind_text (2, new_base_name);
                if (new_jpeg != null) stmt.bind_text (3, new_jpeg); else stmt.bind_null (3);
                if (new_raw != null) stmt.bind_text (4, new_raw); else stmt.bind_null (4);
                stmt.bind_int64 (5, photo_id);
                stmt.step ();
            }
        } else {
            string sql = "UPDATE photos SET folder_path = ?, jpeg_path = ?, raw_path = ? WHERE id = ?;";
            if (db.prepare_v2 (sql, -1, out stmt) == Sqlite.OK) {
                stmt.bind_text (1, new_folder);
                if (new_jpeg != null) stmt.bind_text (2, new_jpeg); else stmt.bind_null (2);
                if (new_raw != null) stmt.bind_text (3, new_raw); else stmt.bind_null (3);
                stmt.bind_int64 (4, photo_id);
                stmt.step ();
            }
        }
    }

    public void update_folder_prefix (string old_prefix, string new_prefix) {
        Statement stmt;
        string sql = """
            UPDATE photos SET
                folder_path = ? || substr(folder_path, length(?) + 1),
                jpeg_path = CASE WHEN jpeg_path IS NOT NULL THEN ? || substr(jpeg_path, length(?) + 1) ELSE NULL END,
                raw_path = CASE WHEN raw_path IS NOT NULL THEN ? || substr(raw_path, length(?) + 1) ELSE NULL END
            WHERE folder_path = ? OR folder_path LIKE ? || '/%';
        """;
        if (db.prepare_v2 (sql, -1, out stmt) == Sqlite.OK) {
            stmt.bind_text (1, new_prefix);
            stmt.bind_text (2, old_prefix);
            stmt.bind_text (3, new_prefix);
            stmt.bind_text (4, old_prefix);
            stmt.bind_text (5, new_prefix);
            stmt.bind_text (6, old_prefix);
            stmt.bind_text (7, old_prefix);
            stmt.bind_text (8, old_prefix);
            stmt.step ();
        }
    }
    public class TagNode : Object {
        public int64 id;
        public int64 parent_id;
        public string name;
        public string full_path;
        public int depth;
        public int photo_count;
    }

    public MediaItem[] get_photos_by_tag_subtree (int64 tag_id) {
        MediaItem[] results = {};
        if (tag_id <= 0) return results;

        // Zjistime vsechna ID v podstromu stitku (vcetne potomku)
        int64[] tag_ids = { tag_id };
        int idx = 0;
        while (idx < tag_ids.length) {
            int64 cur = tag_ids[idx++];
            Statement st_c;
            if (db.prepare_v2 ("SELECT id FROM tags WHERE parent_id = ?;", -1, out st_c) == Sqlite.OK) {
                st_c.bind_int64 (1, cur);
                while (st_c.step () == Sqlite.ROW) {
                    tag_ids += st_c.column_int64 (0);
                }
            }
        }

        string[] id_strs = {};
        foreach (int64 id in tag_ids) id_strs += id.to_string ();
        string in_clause = string.joinv (",", id_strs);

        string sql = @"
            SELECT DISTINCT p.id, p.folder_path, p.base_name, p.jpeg_path, p.raw_path,
                   p.rating, p.width, p.height, p.capture_date, p.exif_summary,
                   p.camera_model, p.lens_model, p.has_gps, p.latitude, p.longitude
            FROM photos p
            INNER JOIN photo_tags pt ON p.id = pt.photo_id
            WHERE pt.tag_id IN ($in_clause);
        ";

        Statement stmt;
        if (db.prepare_v2 (sql, -1, out stmt) != Sqlite.OK) return results;
        while (stmt.step () == Sqlite.ROW) {
            var m = new MediaItem (stmt.column_text (1), stmt.column_text (2));
            m.id = stmt.column_int64 (0);
            m.jpeg_path = stmt.column_type (3) != Sqlite.NULL ? stmt.column_text (3) : null;
            m.raw_path = stmt.column_type (4) != Sqlite.NULL ? stmt.column_text (4) : null;
            m.rating = stmt.column_int (5);
            m.width = stmt.column_int (6);
            m.height = stmt.column_int (7);
            m.capture_date = stmt.column_text (8) ?? "";
            m.exif_summary = stmt.column_text (9) ?? "-";
            m.camera_model = stmt.column_text (10) ?? "";
            m.lens_model = stmt.column_text (11) ?? "";
            m.has_gps = stmt.column_int (12) != 0;
            m.latitude = stmt.column_double (13);
            m.longitude = stmt.column_double (14);
            results += m;
        }
        return results;
    }

    public bool move_tag_to_parent (int64 tag_id, int64 new_parent_id) {
        if (tag_id <= 0 || tag_id == new_parent_id) return false;
        // Ochrana proti zacykleni (nelze presunout rodice pod sveho potomka)
        int64 check = new_parent_id;
        while (check > 0) {
            if (check == tag_id) return false;
            Statement st;
            if (db.prepare_v2 ("SELECT COALESCE(parent_id, 0) FROM tags WHERE id = ?;", -1, out st) == Sqlite.OK) {
                st.bind_int64 (1, check);
                check = (st.step () == Sqlite.ROW) ? st.column_int64 (0) : 0;
            } else {
                check = 0;
            }
        }
        if (new_parent_id > 0) {
            Statement st_m;
            if (db.prepare_v2 ("UPDATE tags SET parent_id = ?1 WHERE id = ?2;", -1, out st_m) == Sqlite.OK) {
                st_m.bind_int64 (1, new_parent_id);
                st_m.bind_int64 (2, tag_id);
                st_m.step ();
            }
            for (int lvl = 0; lvl < 6; lvl++) {
                db.exec ("INSERT OR IGNORE INTO photo_tags (photo_id, tag_id) SELECT pt.photo_id, t.parent_id FROM photo_tags pt JOIN tags t ON pt.tag_id = t.id WHERE t.parent_id > 0;");
            }
        } else {
            Statement st_m0;
            if (db.prepare_v2 ("UPDATE tags SET parent_id = NULL WHERE id = ?1;", -1, out st_m0) == Sqlite.OK) {
                st_m0.bind_int64 (1, tag_id);
                st_m0.step ();
            }
        }
        return true;
    }

    public int64 ensure_tag_path (string raw_path) {
        string cleaned = raw_path.replace ("|", "/").strip ();
        string[] parts = cleaned.split ("/");
        int64 parent_id = 0;

        foreach (string part in parts) {
            string name = part.strip ();
            if (name == "") continue;

            int64 found_id = find_tag_id (parent_id, name);
            if (found_id == 0) {
                Statement stmt;
                string sql = (parent_id > 0)
                    ? "INSERT INTO tags (parent_id, name) VALUES (?, ?);"
                    : "INSERT INTO tags (parent_id, name) VALUES (NULL, ?);";
                if (db.prepare_v2 (sql, -1, out stmt) == Sqlite.OK) {
                    if (parent_id > 0) {
                        stmt.bind_int64 (1, parent_id);
                        stmt.bind_text (2, name);
                    } else {
                        stmt.bind_text (1, name);
                    }
                    stmt.step ();
                }
                found_id = find_tag_id (parent_id, name);
            }
            parent_id = found_id;
        }
        return parent_id;
    }

    private int64 find_tag_id (int64 parent_id, string name) {
        Statement stmt;
        string sql = (parent_id > 0)
            ? "SELECT id FROM tags WHERE parent_id = ? AND name = ?;"
            : "SELECT id FROM tags WHERE parent_id IS NULL AND name = ?;";
        if (db.prepare_v2 (sql, -1, out stmt) == Sqlite.OK) {
            if (parent_id > 0) {
                stmt.bind_int64 (1, parent_id);
                stmt.bind_text (2, name);
            } else {
                stmt.bind_text (1, name);
            }
            if (stmt.step () == Sqlite.ROW) return stmt.column_int64 (0);
        }
        return 0;
    }

    public TagNode[] get_tag_tree_flat () {
        TagNode[] result = {};
        append_tag_children (0, "", 0, ref result);
        if (result.length == 0) return result;

        var parent_map = new HashTable<int64?, int64?> (int64_hash, int64_equal);
        foreach (var n in result) {
            int64? k = n.id;
            int64? v = n.parent_id;
            parent_map.insert (k, v);
        }

        var sets = new HashTable<int64?, GenericSet<int64?>> (int64_hash, int64_equal);
        foreach (var n in result) {
            int64? k = n.id;
            sets.insert (k, new GenericSet<int64?> (int64_hash, int64_equal));
        }

        string q = "SELECT pt.tag_id, pt.photo_id FROM photo_tags pt";
        if (active_scope_album_id > 0) {
            q += " INNER JOIN album_photos ap ON pt.photo_id = ap.photo_id WHERE ap.album_id = ?1";
        } else if (active_scope_folder != "") {
            if (active_scope_recursive) {
                q += " INNER JOIN photos p ON pt.photo_id = p.id WHERE (p.folder_path = ?1 OR p.folder_path LIKE ?2 ESCAPE '\\')";
            } else {
                q += " INNER JOIN photos p ON pt.photo_id = p.id WHERE p.folder_path = ?1";
            }
        }

        Statement st;
        if (db.prepare_v2 (q, -1, out st) == Sqlite.OK) {
            if (active_scope_album_id > 0) st.bind_int64 (1, active_scope_album_id);
            else if (active_scope_folder != "") {
                st.bind_text (1, active_scope_folder);
                if (active_scope_recursive) st.bind_text (2, escape_like (active_scope_folder) + "/%");
            }
            while (st.step () == Sqlite.ROW) {
                int64 tid = st.column_int64 (0);
                int64 pid = st.column_int64 (1);
                int64 cur = tid;
                int guard = 0;
                while (cur > 0 && guard++ < 32) {
                    int64? ck = cur;
                    var s = sets.lookup (ck);
                    if (s != null) {
                        int64? pk = pid;
                        s.add (pk);
                    }
                    int64? p_next = parent_map.lookup (ck);
                    cur = (p_next != null) ? p_next : 0;
                }
            }
        }

        foreach (var n in result) {
            int64? ck = n.id;
            var s = sets.lookup (ck);
            if (s != null) n.photo_count = (int) s.length;
        }
        return result;
    }

    private void append_tag_children (int64 parent_id, string prefix, int depth, ref TagNode[] out_list) {
        string cnt_sub = get_scoped_tag_count_sql ();
        string sql = (parent_id > 0)
            ? @"SELECT t.id, t.name, ($cnt_sub) FROM tags t WHERE t.parent_id = ?1 ORDER BY t.name ASC;"
            : @"SELECT t.id, t.name, ($cnt_sub) FROM tags t WHERE t.parent_id IS NULL ORDER BY t.name ASC;";
        Statement stmt;
        if (db.prepare_v2 (sql, -1, out stmt) != Sqlite.OK) return;
        if (parent_id > 0) stmt.bind_int64 (1, parent_id);
        if (active_scope_album_id > 0) stmt.bind_int64 (2, active_scope_album_id);
        else if (active_scope_folder != "") {
            stmt.bind_text (2, active_scope_folder);
            if (active_scope_recursive) stmt.bind_text (3, escape_like (active_scope_folder) + "/%");
        }

        TagNode[] level_nodes = {};
        while (stmt.step () == Sqlite.ROW) {
            var n = new TagNode ();
            n.id = stmt.column_int64 (0);
            n.parent_id = parent_id;
            n.name = stmt.column_text (1);
            n.full_path = (prefix == "") ? n.name : @"$prefix/$(n.name)";
            n.depth = depth;
            n.photo_count = stmt.column_int (2);
            level_nodes += n;
        }

        TagNode[] local_list = out_list;
        foreach (var node in level_nodes) {
            local_list += node;
            append_tag_children (node.id, node.full_path, depth + 1, ref local_list);
        }
        out_list = local_list;
    }

    public void assign_tag_to_photos (int64 tag_id, int64[] photo_ids) {
        begin_transaction ();
        Statement stmt;
        if (db.prepare_v2 ("INSERT OR IGNORE INTO photo_tags (photo_id, tag_id) VALUES (?, ?);", -1, out stmt) == Sqlite.OK) {
            foreach (int64 pid in photo_ids) {
                stmt.reset ();
                stmt.bind_int64 (1, pid);
                stmt.bind_int64 (2, tag_id);
                stmt.step ();
            }
        }
        commit_transaction ();
    }

    public void remove_tag_from_photos (int64 tag_id, int64[] photo_ids) {
        begin_transaction ();
        Statement stmt;
        if (db.prepare_v2 ("DELETE FROM photo_tags WHERE photo_id = ? AND tag_id = ?;", -1, out stmt) == Sqlite.OK) {
            foreach (int64 pid in photo_ids) {
                stmt.reset ();
                stmt.bind_int64 (1, pid);
                stmt.bind_int64 (2, tag_id);
                stmt.step ();
            }
        }
        commit_transaction ();
    }

    public void rename_tag (int64 tag_id, string new_name) {
        Statement stmt;
        if (db.prepare_v2 ("UPDATE tags SET name = ? WHERE id = ?;", -1, out stmt) == Sqlite.OK) {
            stmt.bind_text (1, new_name.strip ());
            stmt.bind_int64 (2, tag_id);
            stmt.step ();
        }
    }

    public void delete_tag (int64 tag_id) {
        Statement stmt;
        if (db.prepare_v2 ("DELETE FROM photo_tags WHERE tag_id = ?;", -1, out stmt) == Sqlite.OK) {
            stmt.bind_int64 (1, tag_id);
            stmt.step ();
        }
        if (db.prepare_v2 ("DELETE FROM tags WHERE id = ?;", -1, out stmt) == Sqlite.OK) {
            stmt.bind_int64 (1, tag_id);
            stmt.step ();
        }
    }

    public int64[] get_photo_tag_ids (int64 photo_id) {
        int64[] ids = {};
        Statement stmt;
        if (db.prepare_v2 ("SELECT tag_id FROM photo_tags WHERE photo_id = ?;", -1, out stmt) == Sqlite.OK) {
            stmt.bind_int64 (1, photo_id);
            while (stmt.step () == Sqlite.ROW) {
                ids += stmt.column_int64 (0);
            }
        }
        return ids;
    }

    public void sort_items_by_leaf_tags (ref MediaItem[] items) {
        if (items.length <= 1) return;
        var map = new HashTable<int64?, string> (int64_hash, int64_equal);
        foreach (var m in items) {
            if (m.tag_count > 0) {
                string tip;
                string s = get_photo_leaf_tags_summary (m.id, out tip);
                int64? k = m.id;
                map.insert (k, (s == "—") ? "" : s.down ());
            }
        }
        var ga = new GenericArray<MediaItem> ();
        foreach (var m in items) ga.add (m);
        ga.sort_with_data ((a, b) => {
            int64? ka = a.id; int64? kb = b.id;
            string ta = map.lookup (ka) ?? "";
            string tb = map.lookup (kb) ?? "";
            if ((ta == "") != (tb == "")) return (ta == "") ? 1 : -1;
            int c = ta.collate (tb);
            if (c != 0) return c;
            if (a.capture_date != b.capture_date) {
                if (a.capture_date == "") return 1;
                if (b.capture_date == "") return -1;
                return strcmp (a.capture_date, b.capture_date);
            }
            return strcmp (a.base_name.down (), b.base_name.down ());
        });
        MediaItem[] out_arr = new MediaItem[ga.length];
        for (int i = 0; i < ga.length; i++) out_arr[i] = ga[i];
        items = out_arr;
    }

    public string get_photo_leaf_tags_summary (int64 photo_id, out string full_tooltip) {
        full_tooltip = "";
        int64[] assigned = get_photo_tag_ids (photo_id);
        if (assigned.length == 0) return "—";
        var all_nodes = get_tag_tree_flat ();
        PhotoDatabase.TagNode[] matched = {};
        foreach (var node in all_nodes) {
            if (node.id in assigned) matched += node;
        }
        if (matched.length == 0) return "—";
        string[] leaves = {};
        string[] fulls = {};
        foreach (var node in matched) {
            bool has_child = false;
            string pref = node.full_path + "/";
            foreach (var other in matched) {
                if (other.id != node.id && other.full_path.has_prefix (pref)) { has_child = true; break; }
            }
            if (!has_child) {
                leaves += node.name;
                fulls += node.full_path.replace ("/", " / ");
            }
        }
        full_tooltip = string.joinv ("\n", fulls);
        return (leaves.length > 0) ? string.joinv (", ", leaves) : "—";
    }

    public void get_xmp_tag_arrays (int64 photo_id, out string[] flat_tags, out string[] hier_tags) {
        string[] local_flat = {};
        string[] local_hier = {};
        int64[] assigned = get_photo_tag_ids (photo_id);

        if (assigned.length > 0) {
            var all_nodes = get_tag_tree_flat ();
            foreach (var node in all_nodes) {
                if (node.id in assigned) {
                    local_flat += node.name;
                    local_hier += node.full_path.replace ("/", "|");
                }
            }
        }
        flat_tags = local_flat;
        hier_tags = local_hier;
    }

    public void update_photo_datetime (int64 photo_id, string new_dt) {
        Statement stmt;
        if (db.prepare_v2 ("UPDATE photos SET capture_date = ? WHERE id = ?;", -1, out stmt) == Sqlite.OK) {
            stmt.bind_text (1, new_dt);
            stmt.bind_int64 (2, photo_id);
            stmt.step ();
        }
    }

    public void update_photo_gps (int64 photo_id, double lat, double lon) {
        Statement stmt;
        if (db.prepare_v2 ("UPDATE photos SET has_gps = 1, latitude = ?, longitude = ? WHERE id = ?;", -1, out stmt) == Sqlite.OK) {
            stmt.bind_double (1, lat);
            stmt.bind_double (2, lon);
            stmt.bind_int64 (3, photo_id);
            stmt.step ();
        }
    }

    private string get_subtree_in_clause (int64 root_tag_id) {
        int64[] ids = { root_tag_id };
        int idx = 0;
        while (idx < ids.length) {
            int64 cur = ids[idx++];
            Statement st_c;
            if (db.prepare_v2 ("SELECT id FROM tags WHERE parent_id = ?;", -1, out st_c) == Sqlite.OK) {
                st_c.bind_int64 (1, cur);
                while (st_c.step () == Sqlite.ROW) {
                    ids += st_c.column_int64 (0);
                }
            }
        }
        string[] parts = {};
        foreach (int64 id in ids) parts += id.to_string ();
        return string.joinv (",", parts);
    }

    public MediaItem[] query_by_tag (int64 tag_id, int min_rating = 0, bool only_unrated = false, int64 second_tag_id = 0, string folder_scope = "", bool recursive = false, int64 album_scope = 0, string text_query = "") {
        string in_clause1 = get_subtree_in_clause (tag_id);
        string where_extra = "";
        if (only_unrated) where_extra = " AND p.rating = 0";
        else if (min_rating > 0) where_extra = " AND p.rating >= ?4";
        if (second_tag_id > 0) {
            string in_clause2 = get_subtree_in_clause (second_tag_id);
            where_extra += @" AND EXISTS (SELECT 1 FROM photo_tags pt_and WHERE pt_and.photo_id = p.id AND pt_and.tag_id IN ($in_clause2))";
        }
        if (album_scope > 0) {
            where_extra += " AND EXISTS (SELECT 1 FROM album_photos ap WHERE ap.photo_id = p.id AND ap.album_id = ?5)";
        } else if (folder_scope != "") {
            if (recursive) {
                where_extra += " AND (p.folder_path = ?1 OR p.folder_path LIKE ?2 ESCAPE '\\')";
            } else {
                where_extra += " AND p.folder_path = ?1";
            }
        }
        if (text_query.strip () != "") {
            where_extra += " AND (p.base_name LIKE ?3 ESCAPE '\\' OR p.camera_model LIKE ?3 ESCAPE '\\' OR p.lens_model LIKE ?3 ESCAPE '\\' OR p.exif_summary LIKE ?3 ESCAPE '\\')";
        }

        string sql = @"
            SELECT DISTINCT p.id, p.folder_path, p.base_name, p.jpeg_path, p.raw_path,
                   p.rating, p.width, p.height, p.capture_date, p.exif_summary,
                   p.camera_model, p.lens_model, p.has_gps, p.latitude, p.longitude,
                   (SELECT COUNT(*) FROM photo_tags pt2 WHERE pt2.photo_id = p.id) AS tag_cnt
            FROM photos p
            INNER JOIN photo_tags pt ON p.id = pt.photo_id
            WHERE pt.tag_id IN ($in_clause1)$where_extra$(get_geo_where_sql ())
            ORDER BY $(get_order_by_sql ());
        ";

        Statement stmt;
        MediaItem[] results = {};
        if (db.prepare_v2 (sql, -1, out stmt) != Sqlite.OK) return results;
        if (album_scope == 0 && folder_scope != "") {
            stmt.bind_text (1, folder_scope);
            if (recursive) stmt.bind_text (2, escape_like (folder_scope) + "/%");
        }
        if (text_query.strip () != "") {
            stmt.bind_text (3, "%" + escape_like (text_query.strip ()) + "%");
        }
        if (!only_unrated && min_rating > 0) stmt.bind_int (4, min_rating);
        if (album_scope > 0) stmt.bind_int64 (5, album_scope);
        while (stmt.step () == Sqlite.ROW) {
            var m = new MediaItem (stmt.column_text (1), stmt.column_text (2));
            m.id = stmt.column_int64 (0);
            m.jpeg_path = stmt.column_type (3) != Sqlite.NULL ? stmt.column_text (3) : null;
            m.raw_path = stmt.column_type (4) != Sqlite.NULL ? stmt.column_text (4) : null;
            m.rating = stmt.column_int (5);
            m.width = stmt.column_int (6);
            m.height = stmt.column_int (7);
            m.capture_date = stmt.column_text (8) ?? "";
            m.exif_summary = stmt.column_text (9) ?? "-";
            m.camera_model = stmt.column_text (10) ?? "";
            m.lens_model = stmt.column_text (11) ?? "";
            m.has_gps = stmt.column_int (12) == 1;
            m.latitude = stmt.column_double (13);
            m.longitude = stmt.column_double (14);
            m.tag_count = stmt.column_int (15);
            results += m;
        }
        if (AppConfig.get_default ().sort_mode == 4) sort_items_by_leaf_tags (ref results);
        return results;
    }

    public int clean_missing_files () {
        int cleaned = 0;
        Statement stmt;
        if (db.prepare_v2 ("SELECT id, jpeg_path, raw_path FROM photos;", -1, out stmt) != Sqlite.OK) return 0;

        int64[] to_delete = {};
        int64[] clear_jpg = {};
        int64[] clear_raw = {};

        while (stmt.step () == Sqlite.ROW) {
            int64 id = stmt.column_int64 (0);
            string? jp = stmt.column_type (1) != Sqlite.NULL ? stmt.column_text (1) : null;
            string? rp = stmt.column_type (2) != Sqlite.NULL ? stmt.column_text (2) : null;

            bool jpg_ok = (jp != null && jp != "" && FileUtils.test (jp, FileTest.EXISTS));
            bool raw_ok = (rp != null && rp != "" && FileUtils.test (rp, FileTest.EXISTS));

            if (!jpg_ok && !raw_ok) {
                to_delete += id;
            } else {
                if (jp != null && jp != "" && !jpg_ok) clear_jpg += id;
                if (rp != null && rp != "" && !raw_ok) clear_raw += id;
            }
        }

        if (to_delete.length > 0 || clear_jpg.length > 0 || clear_raw.length > 0) {
            db.exec ("BEGIN TRANSACTION;");
            foreach (int64 id in to_delete) {
                delete_photo_by_id (id);
                cleaned++;
            }
            Statement st_j, st_r;
            if (db.prepare_v2 ("UPDATE photos SET jpeg_path = NULL WHERE id = ?1;", -1, out st_j) == Sqlite.OK) {
                foreach (int64 id in clear_jpg) { st_j.reset (); st_j.bind_int64 (1, id); st_j.step (); }
            }
            if (db.prepare_v2 ("UPDATE photos SET raw_path = NULL WHERE id = ?1;", -1, out st_r) == Sqlite.OK) {
                foreach (int64 id in clear_raw) { st_r.reset (); st_r.bind_int64 (1, id); st_r.step (); }
            }
            db.exec ("COMMIT;");
        }
        return cleaned;
    }

}

# PhotoStudio Suite — Přehled projektu a architektury

**Kořenový adresář:** `~/Dokumenty/Debian/vala/`  
**Aktuální verze systémového balíčku:** `photostudio-suite 3.3.77` (`photostudio-suite_3.3.77_amd64.deb`)  
**Technologie:** Vala, C11, GTK4, Libadwaita, OpenCL (GPU) + OpenMP (CPU fallback), GExiv2, LibRaw, Lensfun, JSON-GLib, SQLite3, libshumate  

---

## 1. Aplikace v sadě (Git repozitáře)

1. **`PhotoLab/`** (`cz.jirka.photolab`, verze `0.9.255+`) — Nedestruktivní vyvolání RAWů a editor fotografií
   * `src/main.vala` — Hlavní okno (`PhotoLabWindow`), přepínání Lighttable / Darkroom, podpora otevření složky i jednotlivého souboru.
   * `src/models.vala` — `LabItem`, ukládání/načítání `.xmp` sidecarů, správa více instancí vrstev (`extra_layers`), `resolve_effective_orientation ()` (sjednocení EXIF + XMP orientace a zrcadlení).
   * `src/lighttable_view.vala` — Mřížka miniatur, asynchronní worker vlákno pro skenování složek a generování miniatur s živým ukazatelem průběhu v horní liště (`Scanning` / `Thumbnails`), Copy/Paste Style, Selective Paste, filtry.
   * `src/darkroom_view.vala` — Náhled na plátně, lupa (100% / 200%) se zachováním úrovně přiblížení a pozice výřezu při listování mezi snímky, porovnání Před/Po, kapátko White Balance s podporou kliknutí i tažení žlutého výběrového obdélníku (`7×7` průměrování), sjednocené pořadí modulů (`1. Exposure`, `2. AgX Tone Mapping`, `3. White Balance`, `4. Color Balance`, `5. Lens Corrections`, `6. Local Contrast`, `7. Denoise`, `8. Sharpening`), extra vrstvy s lokálními maskami (`Gradient`, `Circle / Ellipse`, `Brush` se skrytím žlutého ukazatele štětce při zoomu, `Closed Path`, `Parametric Jz/hz`), ořez, rotace a perspektiva.
   * `src/copy_modules_dialog.vala` — Dialog pro výběrové kopírování modulů a masek (`CopyModulesDialog` a `StyleClipboard`) včetně korektního přenosu `extra_layers`.
   * `src/user_presets.vala` — Správa uživatelských presetů a ukládání/aplikace vybraných modulů.
   * `src/export_dialog.vala` — Dávkový i jednotlivý export (`JPEG`, `PNG`, `TIFF`, `WebP`), přenos všech EXIF/XMP/IPTC metadat a `Keywords` (`Xmp.dc.subject`, `Xmp.lr.hierarchicalSubject`, `Iptc.Application2.Keywords`) včetně sRGB ICC profilu.
   * `src/engine/photolab_engine.h` & `photolab_engine.c` — C jádro zpracování obrazu: WB, O(N) perceptuální gama Y'CbCr Guided Filter s předvyhlazeným vodítkem hran (Luma, Chroma, Shadow Blotches), Lensfun korekce objektivu, Exposure, AgX tone mapping, Local Contrast, Color Balance, Sharpen, geometrie a ořez.
   * `src/engine/pl_masks.c` — Výpočet kreslených, parametrických (Jz/hz) a kombinovaných masek včetně rozostření.
   * `src/engine/pl_opencl.c` — GPU akcelerace přes OpenCL (s automatickým bezpečným přepnutím na CPU OpenMP, pokud GPU není dostupná).
   * `tests/stress_engine.c` — Automatický zátěžový a vícevláknový test C/OpenCL enginu.

2. **`PhotoLeader/`** (`cz.jirka.photoleader`, verze `3.2.5+`) — Katalog fotografií, alba, klíčová slova, import, dávkové přejmenování, mapa GPS, přímé tlačítko **`Develop Selected in PhotoLab`**, vlastní Libadwaita dialog **`Open Selected Photo(s) With...`**, ovládání v detailním zobrazení pravým tlačítkem myši (`1x RMB` = Clipping `O`, `2x RMB` = Reset zobrazení `X`).
3. **`PhotoSort/`** (`cz.jirka.photosort`, verze `2.9.0`) — Rychlé třídění, porovnávání a hodnocení RAW+JPEG párů.
4. **`PhotoView/`** (`cz.jirka.photoview`, verze `3.1.5+`) — Rychlý prohlížeč obrázků a RAWů s EXIF panelem (`D`), klávesové zkratky (`Esc` ukončí aplikaci, `E` otevře aktuální fotku v PhotoLabu), dialogy pro otevření souboru/složky startují v aktuální složce.
5. **`PhotoPrint/`** (`cz.jirka.photoprint`, verze `2.9.0`) — Tiskový modul s rozvržením stránek a náhledem tisku (sjednocený název `PhotoPrint` i sjednocené plnoformátové ikony ve stylu Oxylite / Oxygen 3D všech 5 aplikací sady).

---

## 2. Verzování, sestavení, Git a záloha

* **Pravidlo verzování (SemVer `MAJOR.MINOR.PATCH`):**
  * `MAJOR` (`3`.x.x) — zásadní přestavba sady nebo nová generace knihoven.
  * `MINOR` (3.`3`.x) — výraznější nová funkce nebo modul.
  * `PATCH` (3.3.`14`) — dílčí vylepšení, opravy chyb a ladění ergonomie (každé nové číslo zaručí čistou aktualizaci přes `apt install`).
* **Sestavovací skript:** `~/Dokumenty/Debian/vala/build-suite.sh` (`-Dc_args="-O3"`).
* **Poznámka k Gitu:** Složky jednotlivých aplikací (`PhotoLab`, `PhotoLeader`, `PhotoView`…) mají vlastní `.git` repozitáře — při ukládání změn je nutné nejdříve provést `git -C <Aplikace> add/commit` a následně aktualizovat hlavní repozitář v `~/Dokumenty/Debian/vala/`.

---

## 3. Doporučený úvod do nového chatovacího vlákna

> Pokračujeme ve vývoji a ladění sady **PhotoStudio Suite** (`~/Dokumenty/Debian/vala/`, podrobnosti viz `PROJECT_CONTEXT.md`), kde je uloženo pět nativních GTK4 / Libadwaita / C + OpenCL aplikací (`PhotoLab`, `PhotoLeader`, `PhotoPrint`, `PhotoSort`, `PhotoView`) a sestavovací skript `build-suite.sh` (aktuálně verze `3.3.77`). Mám dotaz nebo postřeh z testování, který chci doladit.

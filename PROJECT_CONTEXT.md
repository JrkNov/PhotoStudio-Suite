# PhotoStudio Suite — Přehled projektu a architektury

**Kořenový adresář:** `~/Dokumenty/Debian/vala/`  
**Aktuální verze systémového balíčku:** `photostudio-suite 3.3.3` (`photostudio-suite_3.3.3_amd64.deb`)  
**Technologie:** Vala, C11, GTK4, Libadwaita, OpenCL (GPU) + OpenMP (CPU fallback), GExiv2, LibRaw, Lensfun, JSON-GLib, SQLite3, libshumate  

---

## 1. Aplikace v sadě (samostatné Git repozitáře)

1. **`PhotoLab/`** (`cz.jirka.photolab`, verze `0.9.244`) — Nedestruktivní vyvolání RAWů a editor fotografií
   * `src/main.vala` — Hlavní okno (`PhotoLabWindow`), přepínání Lighttable / Darkroom, podpora otevření složky i jednotlivého souboru.
   * `src/models.vala` — `LabItem`, ukládání/načítání `.xmp` sidecarů, správa více instancí vrstev (`extra_layers`), `resolve_effective_orientation ()` (sjednocení EXIF + XMP orientace a zrcadlení).
   * `src/lighttable_view.vala` — Mřížka miniatur, asynchronní worker vlákno pro skenování složek a generování miniatur s živým ukazatelem průběhu v horní liště (`Scanning` / `Thumbnails`), Copy/Paste Style, Selective Paste, filtry.
   * `src/darkroom_view.vala` — Náhled na plátně, lupa (100% / 200%), porovnání Před/Po, interaktivní masky (`Gradient`, `Circle / Ellipse` se zachováním kruhu při stejné šířce/výšce, `Brush`, `Closed Path` s Catmull-Rom křivkou, `Parametric Jz/hz`), ořez, rotace a perspektiva.
   * `src/export_dialog.vala` — Dávkový i jednotlivý export (`JPEG`, `PNG`, `TIFF`, `WebP`), přenos všech EXIF/XMP/IPTC metadat a `Keywords` (`Xmp.dc.subject`, `Xmp.lr.hierarchicalSubject`, `Iptc.Application2.Keywords`) včetně sRGB ICC profilu.
   * `src/engine/photolab_engine.h` & `photolab_engine.c` — C jádro zpracování obrazu (WB, YCbCr wavelet denoise stínů, Lensfun korekce objektivu, Exposure, AgX tone mapping, Local Contrast, Sharpen, Color Balance, geometrie, ořez).
   * `src/engine/pl_masks.c` — Výpočet kreslených, parametrických (Jz/hz) a kombinovaných masek včetně rozostření.
   * `src/engine/pl_opencl.c` — GPU akcelerace přes OpenCL (s automatickým bezpečným přepnutím na CPU OpenMP, pokud GPU není dostupná).
   * `tests/stress_engine.c` — Automatický zátěžový a vícevláknový test C/OpenCL enginu.

2. **`PhotoLeader/`** (`cz.jirka.photoleader`, verze `3.2.2+`) — Katalog fotografií, alba, klíčová slova, import, dávkové přejmenování, mapa GPS, přímé tlačítko **`Develop Selected in PhotoLab`**.
3. **`PhotoSort/`** (`cz.jirka.photosort`, verze `2.9.0`) — Rychlé třídění, porovnávání a hodnocení RAW+JPEG párů.
4. **`PhotoView/`** (`cz.jirka.photoview`, verze `3.1.2+`) — Rychlý prohlížeč obrázků a RAWů s EXIF panelem (`D`), položka **`Develop in PhotoLab`** v hlavním menu.
5. **`PhotoPrint/`** (`cz.jirka.photoprint`, verze `2.9.0`) — Tiskové studio s rozvržením stránek a náhledem tisku.

---

## 2. Sestavení a instalace celé sady

* **Sjednocený sestavovací skript:** `~/Dokumenty/Debian/vala/build-suite.sh`
* Kompiluje všechny aplikace s přenositelnou optimalizací `-Dc_args="-O3"` (běží na jakémkoli `x86-64` PC s GPU i bez GPU).
* **Příkaz pro sestavení nové verze (např. `3.3.4`):**
  ```bash
  cd ~/Dokumenty/Debian/vala && ./build-suite.sh 3.3.4 && sudo apt install -y ./photostudio-suite_3.3.4_amd64.deb
  ```

---

## 3. Doporučený úvod do nového chatovacího vlákna

> Pokračujeme ve vývoji a ladění sady **PhotoStudio Suite** (`~/Dokumenty/Debian/vala/`, podrobnosti viz `PROJECT_CONTEXT.md`), kde je v Gitu uloženo pět nativních GTK4 / Libadwaita / C + OpenCL aplikací (`PhotoLab`, `PhotoLeader`, `PhotoPrint`, `PhotoSort`, `PhotoView`) a sestavovací skript `build-suite.sh` (aktuálně verze `3.3.3`). Mám postřehy z testování, které chci doladit.

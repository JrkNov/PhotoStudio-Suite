# PhotoStudio Suite — Přehled projektu a architektury

**Kořenový adresář:** `~/Dokumenty/Debian/vala/`  
**Aktuální verze systémového balíčku:** `photostudio-suite 3.3.11` (`photostudio-suite_3.3.11_amd64.deb`)  
**Technologie:** Vala, C11, GTK4, Libadwaita, OpenCL (GPU) + OpenMP (CPU fallback), GExiv2, LibRaw, Lensfun, JSON-GLib, SQLite3, libshumate  

---

## 1. Aplikace v sadě (Git repozitáře)

1. **`PhotoLab/`** (`cz.jirka.photolab`, verze `0.9.250+`) — Nedestruktivní vyvolání RAWů a editor fotografií
   * `src/main.vala` — Hlavní okno (`PhotoLabWindow`), přepínání Lighttable / Darkroom, podpora otevření složky i jednotlivého souboru.
   * `src/models.vala` — `LabItem`, ukládání/načítání `.xmp` sidecarů, správa více instancí vrstev (`extra_layers`), `resolve_effective_orientation ()` (sjednocení EXIF + XMP orientace a zrcadlení).
   * `src/lighttable_view.vala` — Mřížka miniatur, asynchronní worker vlákno pro skenování složek a generování miniatur s živým ukazatelem průběhu v horní liště (`Scanning` / `Thumbnails`), Copy/Paste Style, Selective Paste, filtry.
   * `src/darkroom_view.vala` — Náhled na plátně, lupa (100% / 200%) se zachováním úrovně přiblížení a pozice výřezu při listování mezi snímky, porovnání Před/Po, sjednocené pořadí modulů (`1. Exposure`, `2. AgX Tone Mapping`, `3. White Balance`, `4. Color Balance`, `5. Lens Corrections`, `6. Local Contrast`, `7. Denoise`, `8. Sharpening`), extra vrstvy s lokálními maskami (`Gradient`, `Circle / Ellipse`, `Brush` se skrytím žlutého ukazatele štětce při zoomu, `Closed Path`, `Parametric Jz/hz`), ořez, rotace a perspektiva.
   * `src/copy_modules_dialog.vala` — Dialog pro výběrové kopírování modulů a masek (`CopyModulesDialog` a `StyleClipboard`) včetně korektního přenosu `extra_layers` (Denoise, Color Balance aj.).
   * `src/user_presets.vala` — Správa uživatelských presetů a ukládání/aplikace vybraných modulů.
   * `src/export_dialog.vala` — Dávkový i jednotlivý export (`JPEG`, `PNG`, `TIFF`, `WebP`), přenos všech EXIF/XMP/IPTC metadat a `Keywords` (`Xmp.dc.subject`, `Xmp.lr.hierarchicalSubject`, `Iptc.Application2.Keywords`) včetně sRGB ICC profilu.
   * `src/engine/photolab_engine.h` & `photolab_engine.c` — C jádro zpracování obrazu (WB, YCbCr wavelet denoise stínů, Lensfun korekce objektivu, Exposure, AgX tone mapping, Local Contrast, Sharpen, Color Balance, geometrie, ořez).
   * `src/engine/pl_masks.c` — Výpočet kreslených, parametrických (Jz/hz) a kombinovaných masek včetně rozostření.
   * `src/engine/pl_opencl.c` — GPU akcelerace přes OpenCL (s automatickým bezpečným přepnutím na CPU OpenMP, pokud GPU není dostupná).
   * `tests/stress_engine.c` — Automatický zátěžový a vícevláknový test C/OpenCL enginu.

2. **`PhotoLeader/`** (`cz.jirka.photoleader`, verze `3.2.5+`) — Katalog fotografií, alba, klíčová slova, import, dávkové přejmenování, mapa GPS, přímé tlačítko **`Develop Selected in PhotoLab`**, vlastní Libadwaita dialog **`Open Selected Photo(s) With...`**, ovládání v detailním zobrazení pravým tlačítkem myši (`1x RMB` = Clipping `O`, `2x RMB` = Reset zobrazení `X`).
3. **`PhotoSort/`** (`cz.jirka.photosort`, verze `2.9.0`) — Rychlé třídění, porovnávání a hodnocení RAW+JPEG párů.
4. **`PhotoView/`** (`cz.jirka.photoview`, verze `3.1.5+`) — Rychlý prohlížeč obrázků a RAWů s EXIF panelem (`D`), klávesové zkratky (`Esc` ukončí aplikaci, `E` otevře aktuální fotku v PhotoLabu), dialogy pro otevření souboru/složky startují v aktuální složce.
5. **`PhotoPrint/`** (`cz.jirka.photoprint`, verze `2.9.0`) — Tiskové studio s rozvržením stránek a náhledem tisku.

---

## 2. Sestavení, Git, záloha a instalace celé sady

* **Sjednocený sestavovací skript:** `~/Dokumenty/Debian/vala/build-suite.sh`
* Kompiluje všechny aplikace s přenositelnou optimalizací `-Dc_args="-O3"` (běží na jakémkoli `x86-64` PC s GPU i bez GPU).
* **Poznámka k Gitu:** Složky `PhotoLab` a `PhotoLeader` (příp. další aplikace) mají vlastní lokální `.git` repozitáře — při ukládání změn je nutné nejdříve provést `git -C <Aplikace> add/commit` a následně aktualizovat hlavní repozitář v `~/Dokumenty/Debian/vala/`.
* **Příkaz pro uložení do Gitu, zálohu, sestavení nové verze (např. `3.3.12`) a instalaci:**
  ```bash
  cd ~/Dokumenty/Debian/vala && \
  git add . && git commit -m "Update suite to 3.3.12" || true && \
  tar --exclude='*/build*' --exclude='*.deb' --exclude='./Záloha' --exclude='*/.git' --exclude='./.git' \
      -czf "Záloha/PhotoStudio-Suite-3.3.12-src-\$(date +%Y-%m-%d).tar.gz" \
      PhotoLab PhotoLeader PhotoPrint PhotoSort PhotoView build-suite.sh PROJECT_CONTEXT.md && \
  ./build-suite.sh 3.3.12 && \
  sudo apt install -y ./photostudio-suite_3.3.12_amd64.deb
  ```

---

## 3. Doporučený úvod do nového chatovacího vlákna

> Pokračujeme ve vývoji a ladění sady **PhotoStudio Suite** (`~/Dokumenty/Debian/vala/`, podrobnosti viz `PROJECT_CONTEXT.md`), kde je uloženo pět nativních GTK4 / Libadwaita / C + OpenCL aplikací (`PhotoLab`, `PhotoLeader`, `PhotoPrint`, `PhotoSort`, `PhotoView`) a sestavovací skript `build-suite.sh` (aktuálně verze `3.3.11`). Mám dotaz nebo postřeh z testování, který chci doladit.


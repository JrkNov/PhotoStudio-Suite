# PhotoStudio Suite — Projektový kontext a pravidla spolupráce (v3.5.0)

## 1. Prostředí a adresářová struktura
- **OS:** Debian GNU/Linux (x86_64), GTK4 + Libadwaita, Vala + C/OpenCL, SQLite3, GExiv2, exiv2, LibRaw, LittleCMS2, LibShumate, ONNX Runtime.
- **Kořenový pracovní adresář:** `~/Dokumenty/Debian/vala/`
  - `PhotoLab/` — nedestruktivní RAW/JPEG editor (Vala + C/OpenCL engine `src/engine/`, modul `0. AI Sensor Denoise` s posuvníky `Strength (%)` a `Detail & Edges (%)`, AgX, Guided Filter denoise, Tone Curve, Channel Mixer, Local Contrast, Color Balance, drawn/parametric masks, `.photolab.json` + `.xmp` sidecar sync).
  - `PhotoLab_orig/` — původní referenční záloha PhotoLab.
  - `PhotoLeader/` — hlavní správce archivu a katalog (SQLite `library.db` + EXIF/XMP/IPTC zápis, párování RAW+JPG+XMP, multi-výběr složek, kombinovaný `+ AND` filtr štítků, OpenStreetMap, Detail & Loupe + `Details (D)`, denní rotující zálohy DB).
  - `PhotoSort/` — rychlé třídění RAW+JPEG (`0–5★`, Loupe `Z`, Clipping `O`).
  - `PhotoPrint/` — tiskové rozvržení více fotografií na stránku s živým výpočtem DPI.
  - `PhotoDenoise/` — AI kalibrátor snímačů (`.pdcal` + 5-kanálový Bayer `.onnx` model s `Upsample+Conv2d` bez `ConvTranspose2d`, sub-pixelové zarovnání kalibračních párů s ochranou proti odlišným scénám `NCC >= 0.88`) a dávkový RAW → 16-bit Bayer DNG odšumovač (Vala + C/ONNX Runtime).
  - `PhotoView/` — rychlý prohlížeč obrázků a RAWů s postranním panelem `Details (D)`, `Z` lupou, `O` přepaly a Slideshow / Ken Burns.
  - `build-suite.sh` — skript sestavující release verze všech 6 aplikací a finální Debian balíček `photostudio-suite_<VERZE>_amd64.deb`.
  - `Záloha/` — archivní `.tar.gz` balíčky zdrojových kódů (`PhotoStudio-Suite-<VERZE>-src-YYYY-MM-DD.tar.gz`).
  - Externí záloha: `/backup4tb/PhotoStudio-Suite_backup/` (`source/`, `packages/`, `sensor_profiles/`).

## 2. Aktuální verze a nedávné klíčové úpravy (do 3.5.0)
- **Aktuální nainstalovaná verze:** `3.5.0` (`photostudio-suite_3.5.0_amd64.deb`).
- **Sdílené profily snímačů:** `~/.config/photostudio/sensor_profiles/` (`<Kamera>.pdcal` + `<Kamera>.onnx`, čtou oba programy `PhotoDenoise` i `PhotoLab`).
- **PhotoDenoise & PhotoLab (AI Bayer Denoise v2):**
  - 5-kanálový Bayer ONNX model (`R, G1, G2, B` + 2D `sigma_map` podle ISO a kalibrace snímače), inference přes `ONNX Runtime` (`ORT_ENABLE_BASIC`).
  - Trenér `PhotoDenoise/tools/train_sensor_onnx.py` (instaluje se i do `/usr/share/photodenoise/train_sensor_onnx.py`, Python venv `~/.local/share/photodenoise/venv/bin/python3`): automatické expoziční vyrovnání a FFT zarovnání párů + ochrana proti odlišným scénám, `BayerSensorUNet` s `Upsample(bilinear)+Conv2d`, víceúrovňová Sobelova ochrana hran `FullRangeBayerLoss`.
  - Dva posuvníky v `PhotoDenoise` i `PhotoLab`: `Denoise Strength (%)` (výchozí `55 %`) a `Detail & Edge Preservation (%)` (výchozí `65 %`, uloženo na `DenoiseItem` pro náhled i dávkový export).
  - Oddělené zpracování luminance a chrominance, sub-pixelová 1×1 RAW bilineární interpolace bez 2×2 kostičkování na hranách.
  - Neutrální šedý rámeček výběru ve filmstripu, čistý životní cyklus časovačů a odpojování signálů karet.
  - Bezpečné XMP chování: `PhotoDenoise` zdrojové `.xmp` nemění ani nevytváří (pouze čte `Rating`), při exportu DNG přenáší kompletní EXIF (včetně `Exif.GPSInfo.*`) a XMP ze zdrojového RAWu i `.xmp` sidecarů (včetně `Xmp.exif.GPS*`).

## 3. Povinný pracovní postup (Workflow) při každé změně
1. **Délka příkazů:** Kvůli vkládání do terminálu ve Firefoxu držet příkazy krátké a kompaktní (delší úpravy rozdělit na 2–3 krátké kroky). Nikdy nespojovat `sudo` s `&` na jednom řádku.
2. **Git:** Každý upravený podprojekt má vlastní git repozitář (`git -C PhotoDenoise add -A && git -C PhotoDenoise commit -m "..."`) a následně se aktualizuje i hlavní repozitář v `~/Dokumenty/Debian/vala` (`git add ... PROJECT_CONTEXT.md && git commit -m "..."`).
3. **Záloha zdrojáků před buildem:**
   ```bash
   tar --exclude='*/build*' --exclude='*.deb' --exclude='./Záloha' --exclude='*/.git' --exclude='./.git' \
       -czf "Záloha/PhotoStudio-Suite-<VERZE>-src-\$(date +%Y-%m-%d).tar.gz" \
       PhotoLab PhotoLeader PhotoPrint PhotoSort PhotoView PhotoDenoise build-suite.sh PROJECT_CONTEXT.md
   ```
4. **Sestavení a instalace `.deb` balíčku:**
   ```bash
   ./build-suite.sh <VERZE> && sudo apt install --reinstall ./photostudio-suite_<VERZE>_amd64.deb
   ```
5. **Komunikace:** Odpovídat česky, věcně, bez zbytečné omáčky, vždy ověřit přesné řádky v kódu před úpravou a chránit stávající data uživatele.

# PhotoStudio Suite — Projektový kontext a pravidla spolupráce (v3.4.1)

## 1. Prostředí a adresářová struktura
- **OS:** Debian GNU/Linux (x86_64), GTK4 + Libadwaita, Vala + C/OpenCL, SQLite3, GExiv2, exiv2, LibRaw, LittleCMS2, LibShumate.
- **Kořenový pracovní adresář:** `~/Dokumenty/Debian/vala/`
  - `PhotoLab/` (v3.4.1: obsahuje nový modul `0. AI Sensor Denoise` sdílející OpenCL/ONNX profily z `PhotoDenoise`)
  - `PhotoLab_orig/` — nedestruktivní RAW/JPEG editor (Vala + C/OpenCL engine `src/engine/`, AgX, Y'CbCr Guided Filter denoise, Tone Curve, Channel Mixer, Local Contrast, Color Balance, drawn/parametric masks, `.photolab.json` + `.xmp` sidecar sync).
  - `PhotoLeader/` — hlavní správce archivu a katalog (SQLite `library.db` + EXIF/XMP/IPTC zápis, párování RAW+JPG+XMP, multi-výběr složek Ctrl/Shift+Klik, kombinovaný `+ AND` filtr štítků, OpenStreetMap s HUD náhledem a výběrem oblasti, Detail & Loupe + `Details (D)`, denní rotující zálohy DB).
  - `PhotoSort/` — rychlé třídění RAW+JPEG (`0–5★`, Loupe `Z`, Clipping `O`).
  - `PhotoPrint/` — tiskové rozvržení více fotografií na stránku s živým výpočtem DPI.
  - `PhotoDenoise/` — AI kalibrátor snímačů (`.pdcal` + kompaktní percepční `.onnx` se Scharr detekcí hran) a dávkový RAW → 16-bit Bayer DNG odšumovač (Vala + C/ONNX Runtime).
  - `PhotoView/` — rychlý prohlížeč obrázků a RAWů s postranním panelem `Details (D)`, `Z` lupou, `O` přepaly a Slideshow / Ken Burns.
  - `build-suite.sh` — skript sestavující release verze všech 5 aplikací a finální Debian balíček `photostudio-suite_<VERZE>_amd64.deb`.
  - `Záloha/` — archivní `.tar.gz` balíčky zdrojových kódů (`PhotoStudio-Suite-<VERZE>-src-YYYY-MM-DD.tar.gz`).

## 2. Aktuální verze a nedávné klíčové úpravy (do 3.4.1)
- **Aktuální nainstalovaná verze:** `3.4.1` (`photostudio-suite_3.4.1_amd64.deb`).
- **PhotoLeader:**
  - Rekurzivní počty fotek v dropdownu `Tag Filter` (`DISTINCT photo_id` přes celý podstrom štítků) a `sync_tag_scope_counts ()`.
  - Systémové bubliny (`tooltip`) při najetí myší na odznaky štítku nebo GPS pinu na kartách v mřížce.
  - Výběr více složek v levém panelu pomocí `Ctrl+Klik` a `Shift+Klik`.
  - Vysouvací pravý panel `Details (D)` v `DetailViewPage` (EXIF, GPS, nadmořská výška `Altitude: ... m a.s.l.` na novém řádku pod GPS, přiřazené štítky) + mazání snímku tlačítkem koše / `Delete`.
  - Nadmořská výška `Altitude: ... m a.s.l.` na novém řádku pod GPS také v pravém inspektoru `Grid View` i v `PhotoView`.
  - Neblokující dávkový zápis štítků (`Idle.add`) s živým progress barem ve spodní stavové liště (při štítkování, přejmenování, přesunu i mazání štítků).
  - Bezpečný zápis XMP metadat: cílené mazání jen `Xmp.dc.subject`, `Xmp.lr.hierarchicalSubject`, `Xmp.xmp.Rating` (zachovává Ultra HDR, Motion Photos i historii jiných editorů) a zachování původní nadmořské výšky GPS (`try_get_gps_altitude`).
  - Kontextové menu na miniatuře i sekce `File Operations`: `Rename File... (F2)`, `Batch Rename Selected...`, `Move Selected to Folder...` (s ochranou proti přepsání kolizních souborů: `Auto-Rename (_2, _3...)` / `Skip` / `Overwrite`).
  - Zachování výběru a odrolování na přejmenovaný snímek (`pending_select_photo_id`) nebo následující snímek po `Delete` (`pending_select_index`), plus ochrana `FileMonitoru` proti dvojímu přenačtení po vlastním zápisu.
  - Kompletně aktualizovaná vestavěná nápověda (`F1` / `help_dialog.vala`).
- **PhotoLab:**
  - Reset výběru profilu (`Preset: Custom / Current`) při přechodu na jiný snímek v `Darkroom`.

## 3. Povinný pracovní postup (Workflow) při každé změně
1. **Délka příkazů:** Kvůli vkládání do terminálu ve Firefoxu držet příkazy krátké a kompaktní (delší úpravy rozdělit na 2–3 krátké kroky).
2. **Git:** Každý upravený podprojekt má vlastní git repozitář (`git -C PhotoLeader add ... && git -C PhotoLeader commit -m "..."`) a následně se aktualizuje i hlavní repozitář v `~/Dokumenty/Debian/vala` (`git add ... PROJECT_CONTEXT.md && git commit -m "..."`).
3. **Záloha zdrojáků před buildem:**
   ```bash
   tar --exclude='*/build*' --exclude='*.deb' --exclude='./Záloha' --exclude='*/.git' --exclude='./.git' \
       -czf "Záloha/PhotoStudio-Suite-<VERZE>-src-\$(date +%Y-%m-%d).tar.gz" \
       PhotoLab PhotoLeader PhotoPrint PhotoSort PhotoView PhotoDenoise build-suite.sh PROJECT_CONTEXT.md
   ```
4. **Sestavení a instalace `.deb` balíčku:**
   ```bash
   ./build-suite.sh <VERZE> && sudo apt install -y ./photostudio-suite_<VERZE>_amd64.deb
   ```
5. **Komunikace:** Odpovídat česky, věcně, bez zbytečné omáčky, vždy ověřit přesné řádky v kódu před úpravou a chránit stávající data uživatele.

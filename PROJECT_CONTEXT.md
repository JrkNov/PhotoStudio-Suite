# PhotoStudio Suite — Projektový kontext a pravidla spolupráce (v3.8.15)

## 1. Prostředí a adresářová struktura
- **OS:** Debian GNU/Linux (x86_64), GTK4 + Libadwaita, Vala + C/OpenCL, SQLite3, GExiv2, exiv2, LibRaw, LittleCMS2, LibShumate, ONNX Runtime.
- **Kořenový pracovní adresář:** `~/Dokumenty/Debian/vala/`
  - `PhotoLeader/` — hlavní správce archivu a katalog (SQLite `library.db` + EXIF/XMP/IPTC zápis, párování RAW+JPG+XMP, virtuální alba, hierarchické štítky bez diakritiky `Ctrl+T`, OpenStreetMap + `Select Map Area` + `Measure Distance`, minimální šířka levého panelu 330px, Detail & Loupe `Z`, Slideshow `S`, denní rotující zálohy DB).
  - `PhotoSort/` — rychlé třídění (culling) a hodnocení RAW i JPEG snímků ve složce (hvězdičky, výběr/vyřazení, lupa).
  - `PhotoPrint/` — příprava a tisk fotografií (10×15, 13×18, A4, `Fill & Crop (Borderless)` / `Fit Entire Photo`, živý výpočet `Theoretical DPI`, `Selection Assistant`, `Wheel Loupe (Z)`, `Clipping Alerts (O)`, interaktivní `Print Preview`).
  - `PhotoView/` — rychlý prohlížeč fotografií (RAW i JPEG, lupa, EXIF, celá obrazovka).
  - `PhotoLab/` — nedestruktivní RAW/JPEG editor (Vala + C/OpenCL engine `src/engine/`, modul `0. AI Sensor Denoise` sdílející jádro s `PhotoDenoise`, `1. Exposure`, `2. AgX Tone Mapping`, `3. White Balance`, `4. Color Balance`, `5. Crop`, `6. Rotate & Perspective`, `7. Local Contrast`, `8. Denoise` wavelet Y'CbCr, `9. Sharpen`, `10. Lens Correction` Lensfun, až 8 přidaných vrstev `+`, tvarové i parametrické masky `Jz` a 360° `hz` kruh, vestavěné i uživatelské presety včetně `Canon Portrait Skin` a `Soft Print AgX`, `.photolab.json` sidecary, MMB / `Z` 4-krokový zoom `Fit -> 100% -> 200% -> 400% -> Fit`).
  - `PhotoDenoise/` — AI kalibrátor snímačů (`.pdcal` + 6-kanálový Bayer `.onnx` model, `onnx_gpu_worker.py` na CUDA / OpenMP CPU) a dávkový RAW → 16-bit lineární Bayer DNG odšumovač (`Strength %` a `Detail & Edges %`).
  - `build-suite.sh` — skript sestavující release verze všech 6 aplikací (`PhotoLeader`, `PhotoSort`, `PhotoPrint`, `PhotoView`, `PhotoLab`, `PhotoDenoise`) a finální Debian balíček `photostudio-suite_<VERZE>_amd64.deb`.
  - Česká uživatelská příručka: `~/Dokumenty/Debian/vala/PhotoStudio-Suite_help_CZ.txt` (kopie v `~/Stažené/` a `/backup4tb/PhotoStudio-Suite/`).
  - Sdílené profily snímačů: `~/.config/photostudio/sensor_profiles/` (`<Kamera>.pdcal` + `<Kamera>.onnx`).
  - Externí záloha: `/backup4tb/PhotoStudio-Suite/` (`PhotoStudio-Suite_<VERZE>_src.tar.gz`, `photostudio-suite_<VERZE>_amd64.deb`, `sensor_profiles/`).

## 2. Aktuální verze a stav
- **Aktuální nainstalovaná a zálohovaná verze:** `3.8.15` (`photostudio-suite_3.8.15_amd64.deb`).
- **Jádra AI Denoise:** `PhotoLab/src/engine/pl_onnx.c` a `PhotoDenoise/src/engine/pd_onnx.c` jsou ve verzi `3.8.15` matematicky i výpočetně 100% shodné.

## 3. Povinný pracovní postup (Workflow) při každé změně
1. **Délka příkazů:** Kvůli vkládání do terminálu ve Firefoxu držet příkazy krátké a kompaktní (delší úpravy rozdělit na 2–3 krátké bloky do ~30 řádků). Nikdy nespojovat `sudo` s `&&` na jednom řádku (příkaz se `sudo` posílat vždy samostatně kvůli zadání hesla).
2. **Ověření kódu před úpravou:** Vždy si nejdříve vypsat přesné řádky ze zdrojového souboru (`grep` / `sed`), nikdy nehádat názvy proměnných nebo JSON klíčů.
3. **Rychlé testování před releasem:** Nejprve přeložit změněnou aplikaci (`ninja -C ~/Dokumenty/Debian/vala/<App>/build`) a otestovat binárku z `build/`.
4. **Release, instalace `.deb`, Git a záloha na `/backup4tb`:**
   - Sestavení balíku:
     ```bash
     rm -rf ~/Dokumenty/Debian/vala/*/build-release && ~/Dokumenty/Debian/vala/build-suite.sh <VERZE>
     ```
   - Instalace balíku (samostatný příkaz):
     ```bash
     sudo dpkg -i ~/Dokumenty/Debian/vala/photostudio-suite_<VERZE>_amd64.deb
     ```
   - Git commit ve všech 6 podrepozitářích i kořeni + záloha na `/backup4tb/PhotoStudio-Suite/`:
     ```bash
     for d in PhotoLeader PhotoSort PhotoPrint PhotoView PhotoLab PhotoDenoise .; do (cd ~/Dokumenty/Debian/vala/\$d && git add -A && git commit -m "Release <VERZE>: ..." || true); done && mkdir -p /backup4tb/PhotoStudio-Suite/sensor_profiles && tar --exclude='build*' --exclude='suite-pkg' --exclude='*.deb' -czf /backup4tb/PhotoStudio-Suite/PhotoStudio-Suite_<VERZE>_src.tar.gz -C ~/Dokumenty/Debian/vala . && cp ~/Dokumenty/Debian/vala/photostudio-suite_<VERZE>_amd64.deb /backup4tb/PhotoStudio-Suite/ && cp -f ~/.config/photostudio/sensor_profiles/* /backup4tb/PhotoStudio-Suite/sensor_profiles/ 2>/dev/null || true
     ```
5. **Komunikace:** Odpovídat česky, věcně, prakticky a bez zbytečné omáčky.

## Release v3.8.15 (2026-12-17)
- **PhotoLab AI Denoise sjednocení s PhotoDenoise:** Odstraněn chaotický progress bar a nahrazen čistým otáčejícím se spinnerem v horní liště.
- **Okamžité posuvníky Strength (%) a Detail & Edges (%):** Strength prolíná originál (`rgba_orig`) a 100% AI odšuměný buffer v reálném čase; Detail & Edges přepočítává Bayer AI detail se znovupoužitím `rgba_orig` (2x rychlejší).
- **Oprava Before (\) a stabilní horní lišta:** `Before (\)` nyní zobrazuje skutečný 1:1 neodšuměný originál (`rgba_orig`); indikace `GPU: %` přesunuta vlevo s pevnou šířkou, aby neposkakovaly hvězdičky hodnocení.
- **Oprava `onnx_gpu_worker.py`:** Bezpečné čtení celých dávek tenzorů z POSIX roury (`read_exact`).

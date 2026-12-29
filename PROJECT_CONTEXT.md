# PhotoStudio Suite — Projektový kontext a pravidla spolupráce (v3.9.119)

## 1. Prostředí a adresářová struktura
- **OS:** Debian GNU/Linux (x86_64), GTK4 + Libadwaita, Vala + C/OpenCL, SQLite3, GExiv2, exiv2, LibRaw, LittleCMS2, LibShumate, ONNX Runtime.
- **Kořenový pracovní adresář:** `~/Dokumenty/Debian/PhotoStudio-Suite/`
  - `PhotoLeader/` — hlavní správce archivu a katalog (SQLite `library.db` + EXIF/XMP/IPTC zápis, párování RAW+JPG+XMP, virtuální alba, hierarchické štítky bez diakritiky `Ctrl+T`, OpenStreetMap + `Select Map Area` + `Measure Distance`, minimální šířka levého panelu 330px, Detail & Loupe `Z`, Slideshow `S`, denní rotující zálohy DB).
  - `PhotoSort/` — rychlé třídění (culling) a hodnocení RAW i JPEG snímků ve složce (hvězdičky, výběr/vyřazení, lupa).
  - `PhotoPrint/` — příprava a tisk fotografií (10×15, 13×18, A4, `Fill & Crop (Borderless)` / `Fit Entire Photo`, živý výpočet `Theoretical DPI`, `Selection Assistant`, `Wheel Loupe (Z)`, `Clipping Alerts (O)`, interaktivní `Print Preview`).
  - `PhotoView/` — rychlý prohlížeč fotografií (RAW i JPEG, lupa, EXIF, celá obrazovka).
  - `PhotoLab/` — nedestruktivní RAW/JPEG editor (Vala + C/OpenCL engine `src/engine/`, modul `0. AI Sensor Denoise` sdílející jádro s `PhotoDenoise`, `1. Exposure`, `2. AgX Tone Mapping`, `3. White Balance`, `4. Color Balance`, `5. Crop`, `6. Rotate & Perspective`, `7. Local Contrast`, `8. Denoise` wavelet Y'CbCr, `9. Sharpen`, `10. Lens Correction` Lensfun, až 8 přidaných vrstev `+`, tvarové i parametrické masky `Jz` a 360° `hz` kruh, vestavěné i uživatelské presety včetně `Canon Portrait Skin` a `Soft Print AgX`, `.photolab.json` sidecary, MMB / `Z` 4-krokový zoom `Fit -> 100% -> 200% -> 400% -> Fit`).
  - `PhotoDenoise/` — AI kalibrátor snímačů (`.pdcal` + 6-kanálový Bayer `.onnx` model, `onnx_gpu_worker.py` na CUDA / OpenMP CPU) a dávkový RAW → 16-bit lineární Bayer DNG odšumovač (`Strength %` a `Detail & Edges %`).
  - `build-suite.sh` — skript sestavující release verze všech 6 aplikací (`PhotoLeader`, `PhotoSort`, `PhotoPrint`, `PhotoView`, `PhotoLab`, `PhotoDenoise`) a finální Debian balíček `photostudio-suite_<VERZE>_amd64.deb`.
  - Česká uživatelská příručka: `~/Dokumenty/Debian/PhotoStudio-Suite/PhotoStudio-Suite_help_CZ.txt` (kopie v `~/Stažené/` a `/backup4tb/PhotoStudio-Suite/`).
  - Sdílené profily snímačů: `~/.config/photostudio/sensor_profiles/` (`<Kamera>.pdcal` + `<Kamera>.onnx`).
  - Externí záloha: `/backup4tb/PhotoStudio-Suite/` (`PhotoStudio-Suite_<VERZE>_src.tar.gz`, `photostudio-suite_<VERZE>_amd64.deb`, `sensor_profiles/`).

## 2. Aktuální verze a stav
- **Aktuální nainstalovaná a zálohovaná verze:** `3.9.119` (`photostudio-suite_3.9.119_amd64.deb`).
- **Jádra AI Denoise:** `PhotoLab/src/engine/pl_onnx.c` a `PhotoDenoise/src/engine/pd_onnx.c` jsou ve verzi `3.9.119` matematicky i výpočetně 100% shodné.

## 3. Povinný pracovní postup (Workflow) při každé změně
1. **Délka příkazů:** Kvůli vkládání do terminálu ve Firefoxu držet příkazy krátké a kompaktní (delší úpravy rozdělit na 2–3 krátké bloky do ~30 řádků). Nikdy nespojovat `sudo` s `&&` na jednom řádku (příkaz se `sudo` posílat vždy samostatně kvůli zadání hesla).
2. **Ověření kódu před úpravou:** Vždy si nejdříve vypsat přesné řádky ze zdrojového souboru (`grep` / `sed`), nikdy nehádat názvy proměnných nebo JSON klíčů.
3. **Rychlé testování před releasem:** Nejprve přeložit změněnou aplikaci (`ninja -C ~/Dokumenty/Debian/PhotoStudio-Suite/<App>/build`) a otestovat binárku z `build/`.
4. **Release, instalace `.deb`, Git a záloha na `/backup4tb`:**
   - Sestavení balíku:
     ```bash
     rm -rf ~/Dokumenty/Debian/PhotoStudio-Suite/*/build-release && ~/Dokumenty/Debian/PhotoStudio-Suite/build-suite.sh <VERZE>
     ```
   - Instalace balíku (samostatný příkaz):
     ```bash
     sudo dpkg -i ~/Dokumenty/Debian/PhotoStudio-Suite/photostudio-suite_<VERZE>_amd64.deb
     ```
   - Git commit ve všech 6 podrepozitářích i kořeni + záloha na `/backup4tb/PhotoStudio-Suite/`:
     ```bash
     for d in PhotoLeader PhotoSort PhotoPrint PhotoView PhotoLab PhotoDenoise .; do (cd ~/Dokumenty/Debian/PhotoStudio-Suite/\$d && git add -A && git commit -m "Release <VERZE>: ..." || true); done && mkdir -p /backup4tb/PhotoStudio-Suite/sensor_profiles && tar --exclude='build*' --exclude='suite-pkg' --exclude='*.deb' -czf /backup4tb/PhotoStudio-Suite/PhotoStudio-Suite_<VERZE>_src.tar.gz -C ~/Dokumenty/Debian/PhotoStudio-Suite . && cp ~/Dokumenty/Debian/PhotoStudio-Suite/photostudio-suite_<VERZE>_amd64.deb /backup4tb/PhotoStudio-Suite/ && cp -f ~/.config/photostudio/sensor_profiles/* /backup4tb/PhotoStudio-Suite/sensor_profiles/ 2>/dev/null || true
     ```
5. **Komunikace:** Odpovídat česky, věcně, prakticky a bez zbytečné omáčky.

## Release v3.9.119 (2026-12-17)
- **PhotoLab AI Denoise sjednocení s PhotoDenoise:** Odstraněn chaotický progress bar a nahrazen čistým otáčejícím se spinnerem v horní liště.
- **Okamžité posuvníky Strength (%) a Detail & Edges (%):** Strength prolíná originál (`rgba_orig`) a 100% AI odšuměný buffer v reálném čase; Detail & Edges přepočítává Bayer AI detail se znovupoužitím `rgba_orig` (2x rychlejší).
- **Oprava Before (\) a stabilní horní lišta:** `Before (\)` nyní zobrazuje skutečný 1:1 neodšuměný originál (`rgba_orig`); indikace `GPU: %` přesunuta vlevo s pevnou šířkou, aby neposkakovaly hvězdičky hodnocení.
- **Oprava `onnx_gpu_worker.py`:** Bezpečné čtení celých dávek tenzorů z POSIX roury (`read_exact`).

### Architektura AI Sensor Denoise & Detail Reconstruction (`pd_onnx.c`, `pl_onnx.c`, `onnx_gpu_worker.py`)
Obě aplikace (`PhotoDenoise` i `PhotoLab`) sdílejí totožný C/Python engine pracující přímo nad surovými 16-bitovými daty snímače (Bayer RGGB) ještě před demosaickingem:
1. **Perzistentní CUDA GPU Worker (`onnx_gpu_worker.py`):**
   - Spouštěný přes POSIX roury (`fork` + `execl`), komunikuje binárním protokolem s bezpečným čtením celých tenzorů (`read_exact`).
   - Využívá úspornou alokaci VRAM (`arena_extend_strategy: kSameAsRequested`, `cudnn_conv_algo_search: HEURISTIC`, dávka `max_batch = 6` dlaždic 256×256) a automatické dělení dávky při nedostatku VRAM (`run_safe`), aby nedocházelo k pádu na CPU.
   - Při ukončení aplikace destruktor (`cleanup_gpu_worker`) korektně ukončí worker (`cmd = 0`) a okamžitě uvolní VRAM.
2. **Skládání dlaždic a barevný zámek:**
   - 256×256 dlaždice s krokem `192 px` se prolínají pomocí Hann okna (plynulé doznění `0.001f` na okrajích) a každý sousední pixel je normalizován vlastní váhou `wsum`, což zcela eliminuje viditelný rastr dlaždic i na extrémním ISO (20000+).
   - Lineární barevný zámek (`offs` ±4 px včetně diagonál) a vyrovnání sudých/lichých zelených řádků (`G1/G2 Green-Equilibration`) zabraňují barevným posunům ve stínech.
3. **Víceúrovňová Green-Guided obnova detailů (`Detail & Edges (%)`):**
   - Počítá se v logaritmickém prostoru (`log1p`) výhradně nad vyčištěným výstupem sítě (`ai_clean`), nikdy nad původním zašuměným signálem (`y_orig`).
   - Kombinuje jemnou škálu (`d_fine`, krok ±2 px) a střední škálu (`d_med`, krok ±4 px); u červeného a modrého kanálu přimíchává 45 % vysokých frekvencí ze zeleného kanálu (`G` má dvojnásobné rozlišení a nižší šum).
   - **ISO-adaptivní práh (`.pdcal`):** Využívá kalibrační parametry snímače (`read_noise_base`, `read_noise_iso_slope`, `shot_noise_slope`) a lokální kontrast (`l_max - l_min`) — v hladkém pozadí zůstává zesílení nulové, na skutečných hranách propustí jemnou strukturu.
   - **De-ringing omezení:** Výsledný jas pixelu je ohraničen lokálním okolím (`l_min - margin` až `l_max + margin`), což zabraňuje vzniku bílých/tmavých lemů (halo) na kontrastních hranách.

### Hardwarové požadavky a doporučení pro provoz
| Aplikace | Kritická komponenta | Doporučené minimum | Ideální pro plynulou práci (24–45 Mpx RAW) | Technický důvod |
| :--- | :--- | :--- | :--- | :--- |
| **PhotoDenoise** | **NVIDIA GPU (VRAM)** | 4 GB VRAM (CUDA) | **8 GB+ VRAM** + 16 GB RAM | ONNX U-Net běží přes `CUDAExecutionProvider` (`max_batch = 6`); bez CUDA spadne na CPU, kde výpočet trvá minuty místo sekund. |
| **PhotoLab** | **RAM + CPU (OpenMP) + GPU** | 16 GB RAM, 6 jader | **32 GB RAM**, 8+ jader, GPU 6+ GB VRAM | Drží v paměti 32-bit float buffery (`full_buf`, `rgba_orig`, `hq_buf`, `screen_buf` – cca 1,2–1,8 GB na snímek) a paralelně počítá OpenMP pipeline. |
| **PhotoLeader** | **NVMe SSD + RAM** | SSD, 8 GB RAM | **NVMe SSD**, 16+ GB RAM | SQLite databáze katalogu, generování miniatur a hromadné čtení RAW/EXIF hlaviček. |
| **PhotoSort / PhotoView / PhotoPrint** | **CPU + základní GPU** | 4 jádra, 8 GB RAM | 6+ jader, 16 GB RAM | Pracují primárně s vloženými JPEG/SVG náhledy a standardním GTK4/Cairo vykreslováním. |

**Provozní doporučení:**
- Při hromadném zpracování je vhodné mít spuštěný vždy buď `PhotoLab`, nebo `PhotoDenoise`, protože každý udržuje vlastní perzistentní `onnx_gpu_worker.py` se zavedeným modelem ve VRAM.

## Infrastruktura projektu a příkaz `PA` (2026-12-21)
- **Cesta repozitáře:** `~/Dokumenty/Debian/PhotoStudio-Suite`
- **Auditní export (`PA`):** Systémový příkaz `/usr/local/bin/PA` jedním spuštěním vygeneruje do `~/Dokumenty/Debian/PhotoStudio-Suite/Audit/` kompletní sloučené zdrojové soubory `audit_PhotoLab.txt`, `audit_PhotoDenoise.txt`, `audit_PhotoView.txt`, `audit_PhotoPrint.txt`, `audit_PhotoLeader.txt` a `audit_PhotoSort.txt`.

## GitHub & Backup Release Workflow
- Po kazde overene uprave a instalaci `.deb` balicku (`sudo dpkg -i ...`) obsahuje zaverecny zálohovaci krok automaticky:
  1. `git add -A && git commit` + `git tag -f vX.Y.Z`
  2. `git push origin main --tags`
  3. `gh release create vX.Y.Z photostudio-suite_X.Y.Z_amd64.deb` (pro funkcni vydani)
  4. Kopii `.deb`, dokumentace a zdrojoveho archivu na `/backup4tb/PhotoStudio-Suite/vX.Y.Z/`

## Milestone Release v3.9.119 (2026-12-26)
- **Milník celé sady PhotoStudio Suite v3.9.119:** Shrnuje nový tabulkový pohled `List View (G)` v `PhotoLeaderu` se 12 řaditelnými expozičními sloupci a trvalým ukládáním šířek sloupců, párovou detekci duplicit `RAW+JPG` při importu, kompletní životní cyklus sidecarů `*.photolab.json`, skládací levý panel `Navigator (L)` + `Edit History` v `PhotoLabu`, plnou OpenCL GPU akceleraci `Exposure` (včetně `Highlights`/`Shadows`) a sjednocené chování masek ve všech úrovních zoomu.

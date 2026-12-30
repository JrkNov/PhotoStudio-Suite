# PhotoStudio Suite (v6.4.0)

**A fast, native Linux photography workflow suite built with Vala, GTK4, libadwaita, C/OpenMP, OpenCL, and ONNX Runtime.**

*Complete end-to-end workflow from camera SD card import and culling to neural RAW denoising, scene-referred color grading, asset management, fullscreen presentation, and borderless/bordered photo printing.*

---

## Included Applications (6 Integrated Tools)

| Application | Binary | Purpose & Key Capabilities |
| :--- | :--- | :--- |
| **PhotoSort** | `photosort` | **Fast RAW+JPEG Culling Studio** — Automatically pairs matching RAW + JPEG files in a folder, displays instant previews, provides a 1:1 Loupe (`Z` / double-click), star ratings (`1–5★` / `0`), and instant single-pair (`Del`) or batch unrated (`Shift+Del`) cleanup. |
| **PhotoLeader** | `photoleader` | **DAM Photo Catalog, Importer & Metadata Manager** — SD card / folder Import Wizard with EXIF rename presets, SQLite catalog, hierarchical keyword tags, EXIF/XMP/IPTC sync, interactive OpenStreetMap GPS map (`libshumate`), slideshow (`1s–8s`) with pure-black (`#000000`) fullscreen mode, and handoff to PhotoLab / PhotoDenoise / PhotoPrint. |
| **PhotoLab** | `photolab` | **32-bit Linear Scene-Referred RAW & JPEG Editor** — OpenCL GPU + OpenMP pipeline with **AI Sensor Denoise**, **Lensfun** optics, **AgX Filmic Tone Mapping**, multi-instance layers (`Exposure`, `Color Balance`, `Local Contrast`, `Denoise`, `Sharpen`), Radial/Linear/Brush/Path/Parametric (`Jz` + 360° `hz` ring) masks with exclusive header eye toggles, and custom user presets with Preset Manager. |
| **PhotoDenoise** | `photodenoise` | **Neural RAW Denoiser & Sensor Calibration Trainer** — NVIDIA CUDA / CPU ONNX Runtime denoising in linear RAW space, split-screen loupe, batch 16-bit Linear DNG export, and built-in camera sensor calibration (`.pdcal`) + `.onnx` model trainer shared with PhotoLab. |
| **PhotoPrint** | `photoprint` | **Calibrated Photo Print & Sheet Preview Studio** — Prints one photo per sheet (`10×15 cm`, `13×18 cm`, `A4`) with Landscape/Portrait selection assistant, live Theoretical DPI readout, Fill & Crop (Borderless 1:1) or Fit Entire Photo, optional Date/EXIF/Watermark overlays, and WYSIWYG Print Preview. |
| **PhotoView** | `photoview` | **Ultra-Fast Lightweight Image Viewer** — Instant folder/file viewer with RAW/SVG support, `1s–8s` timed slideshow with Ken Burns motion, pure-black (`#000000`) fullscreen mode, system clipboard copy (`Ctrl+C`), and direct printing (`Ctrl+P`). |

---

## Screenshots

### PhotoLab — Darkroom (32-bit Linear RAW Editor & Local Masks)
![PhotoLab Darkroom](screenshots/PhotoLab-Darkroom.png)

### PhotoLab — Lighttable & EXIF Inspector
![PhotoLab Lighttable](screenshots/PhotoLab-Lightroom.png)

### PhotoLeader — Catalog, Tags, GPS Map & Import Wizard
![PhotoLeader](screenshots/PhotoLeader.png)

### PhotoDenoise — Neural RAW Denoising (Split-Screen Loupe)
![PhotoDenoise](screenshots/PhotoDenoise.png)

### PhotoSort — Fast RAW+JPEG Culling & 1:1 Loupe
![PhotoSort](screenshots/PhotoSort.png)

### PhotoPrint — Calibrated Photo Print & WYSIWYG Preview
![PhotoPrint](screenshots/PhotoPrint.png)

---

## Hardware Requirements

| Application | Critical Resource | Recommended Minimum | Ideal for 24–45 MP RAW Workflows | Technical Notes |
| :--- | :--- | :--- | :--- | :--- |
| **PhotoDenoise** | **NVIDIA GPU (VRAM)** | 4 GB VRAM (CUDA) | **8 GB+ VRAM**, 16 GB RAM | Runs U-Net inference via `CUDAExecutionProvider` (`max_batch = 6`). Without CUDA, falls back to multi-core CPU inference. |
| **PhotoLab** | **System RAM + Multi-core CPU + GPU** | 16 GB RAM, 6 CPU cores | **32 GB RAM**, 8+ cores, 6+ GB VRAM | Keeps 32-bit float working buffers (`full_buf`, `rgba_orig`, `hq_buf`, `screen_buf` — ~1.2–1.8 GB per image) in memory for instant slider feedback. |
| **PhotoLeader** | **NVMe SSD + RAM** | SSD, 8 GB RAM | **NVMe SSD**, 16+ GB RAM | Fast thumbnail generation, SQLite catalog indexing, and parallel RAW/EXIF metadata scanning. |
| **PhotoSort / PhotoView / PhotoPrint** | **CPU + Standard GPU** | 4 CPU cores, 8 GB RAM | 6+ cores, 16 GB RAM | Operates primarily on embedded JPEG previews and hardware-accelerated GTK4/Cairo rendering. |

---

## Documentation / Dokumentace

- **[English Complete User Guide](USER_GUIDE_EN.md)** — Detailed manual covering every module, workflow step, mask engine, AI training, and keyboard shortcut.
- **[Česká uživatelská příručka](USER_GUIDE_CZ.md)** — Kompletní český návod pro celou sadu od importu z karty a třídění až po AI odšumění, vyvolání RAWu a tisk.

---

## Versioning Policy (`MAJOR.MINOR.PATCH`)

- **MAJOR (`6`)**: Represents the **6 integrated applications** in PhotoStudio Suite. Incremented only when a new standalone application is added to the suite.
- **MINOR**: Incremented when user-facing features, UI controls, or workflow enhancements are added (resets `PATCH` to `0`).
- **PATCH**: Incremented for internal bug fixes, thread-safety hardening, and performance optimizations without UI changes.

## Build & Debian Package Installation

### Dependencies (Debian 12 / Ubuntu 24.04+)
```bash
sudo apt install build-essential meson ninja-build valac pkg-config libgtk-4-dev libadwaita-1-dev libgexiv2-dev libjson-glib-dev libraw-dev liblensfun-dev libsqlite3-dev libshumate-dev liblcms2-dev libtiff-dev libjpeg-dev ocl-icd-opencl-dev opencl-headers python3 python3-venv python3-pip exiv2
```

### Build .deb Package & Install
```bash
./build-suite.sh 6.4.0
sudo dpkg -i photostudio-suite_6.4.0_amd64.deb
```

---

## Český přehled (Czech Overview)

**PhotoStudio Suite** je rychlá nativní fotografická sada pro Linux (GTK4 + libadwaita + OpenCL + ONNX):

1. **PhotoSort:** Rychlé třídění pořízených sérií — automaticky páruje `RAW + JPEG`, nabízí 1:1 lupu (`Z`), hodnocení hvězdičkami (`1–5★` / `0`) a okamžité mazání aktuálního páru (`Del`) nebo všech nehodnocených (`Shift+Del`).
2. **PhotoLeader:** Import z SD karty nebo složky s přejmenováním podle EXIF šablon, SQLite katalog, hierarchická klíčová slova, zápis hodnocení a GPS do XMP/EXIF, mapa OpenStreetMap, prezentace (`1s–8s` s čistě černým pozadím ve fullscreenu `F11`) a odeslání do editorů.
3. **PhotoLab:** 32-bitový lineární RAW a JPEG editor (OpenCL GPU) — neuronové odšumění (**AI Sensor Denoise**), korekce objektivů (**Lensfun**), mapování tónů (**AgX**), vícevrstvé úpravy s maskami (`Jz / hz`) a správce presetů.
4. **PhotoDenoise:** Samostatné studio pro dávkové AI odšumění RAW snímků do 16-bitového DNG a trénování vlastních profilů snímače (`.pdcal` + `.onnx`).
5. **PhotoPrint:** Tiskové studio pro tisk fotografií na arch (`10×15 cm`, `13×18 cm`, `A4`) s výpočtem teoretického DPI, režimy Fill & Crop (vyplnit arch s ořezem) i Fit Entire Photo (vejít celý snímek), volitelným datem/EXIF/vodoznakem a náhledem tisku.
6. **PhotoView:** Bleskový prohlížeč fotek s podporou RAW/SVG náhledů, prezentace a tisku.

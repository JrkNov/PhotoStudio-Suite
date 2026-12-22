# PhotoStudio Suite (v3.8.66)

**A fast, native Linux photography workflow suite built with Vala, GTK4, libadwaita, C/OpenMP, OpenCL, and ONNX Runtime.**

*Complete end-to-end workflow from camera SD card import and culling to neural RAW denoising, scene-referred color grading, asset management, fullscreen presentation, and calibrated multi-photo printing.*

---

## Included Applications (6 Integrated Tools)

| Application | Binary | Purpose & Key Capabilities |
| :--- | :--- | :--- |
| **PhotoSort** | `photosort` | **Fast SD Card Import & RAW+JPEG Culling** — Pairs RAW + JPEG files automatically, extracts instant embedded previews, supports 1–5★ / Reject (`X`) triage, 1:1 Loupe (`Z` / double-click), and batch rename/copy/move (`YYYY-MM-DD_HH-MM-SS`). |
| **PhotoLeader** | `photoleader` | **DAM Photo Catalog & Metadata Manager** — SQLite-indexed library with hierarchical keyword tags, star ratings, EXIF/XMP/IPTC sidecar sync, interactive OpenStreetMap GPS map (`libshumate`), slideshow (`1s–8s`) with pure-black (`#000000`) fullscreen mode, and seamless handoff to PhotoLab / PhotoDenoise / PhotoPrint. |
| **PhotoLab** | `photolab` | **32-bit Linear Scene-Referred RAW & JPEG Editor** — OpenCL GPU + OpenMP pipeline with **AI Sensor Denoise**, **Lensfun** optics, **AgX Filmic Tone Mapping**, multi-instance layers (`Exposure`, `Color Balance`, `Local Contrast`, `Denoise`, `Sharpen`), Radial/Linear/Brush/Path/Parametric (`Jz` + 360° `hz` ring) masks with exclusive header eye toggles, and custom user presets with Preset Manager. |
| **PhotoDenoise** | `photodenoise` | **Neural RAW Denoiser & Sensor Calibration Trainer** — NVIDIA CUDA / CPU ONNX Runtime denoising in linear RAW space, split-screen loupe, batch 16-bit Linear DNG export, and built-in camera sensor calibration (`.pdcal`) + `.onnx` model trainer shared with PhotoLab. |
| **PhotoPrint** | `photoprint` | **Calibrated Multi-Photo Layout & Print Studio** — Drag-and-drop multi-photo sheet composer, exact millimeter/inch paper sizing, margins, orientation, ICC/print rendering, and bilateral double-click detail loupe. |
| **PhotoView** | `photoview` | **Ultra-Fast Lightweight Image Viewer** — Instant folder/file viewer with RAW/SVG support, `1s–8s` timed slideshow with Ken Burns motion, pure-black (`#000000`) fullscreen mode, system clipboard copy (`Ctrl+C`), and direct printing (`Ctrl+P`). |

---

## Hardware Requirements

| Application | Critical Resource | Recommended Minimum | Ideal for 24–45 MP RAW Workflows | Technical Notes |
| :--- | :--- | :--- | :--- | :--- |
| **PhotoDenoise** | **NVIDIA GPU (VRAM)** | 4 GB VRAM (CUDA) | **8 GB+ VRAM**, 16 GB RAM | Runs U-Net inference via `CUDAExecutionProvider` (`max_batch = 6`). Without CUDA, falls back to multi-core CPU inference. |
| **PhotoLab** | **System RAM + Multi-core CPU + GPU** | 16 GB RAM, 6 CPU cores | **32 GB RAM**, 8+ cores, 6+ GB VRAM | Keeps 32-bit float working buffers (`full_buf`, `rgba_orig`, `hq_buf`, `screen_buf` — ~1.2–1.8 GB per image) in memory for instant slider feedback. |
| **PhotoLeader** | **NVMe SSD + RAM** | SSD, 8 GB RAM | **NVMe SSD**, 16+ GB RAM | Fast thumbnail generation, SQLite catalog indexing, and parallel RAW/EXIF metadata scanning. |
| **PhotoSort / PhotoView / PhotoPrint** | **CPU + Standard GPU** | 4 CPU cores, 8 GB RAM | 6+ cores, 16 GB RAM | Operates primarily on embedded JPEG previews and hardware-accelerated GTK4/Cairo rendering. |

> **Tip:** Both `PhotoLab` and `PhotoDenoise` keep a persistent CUDA worker (`onnx_gpu_worker.py`) in VRAM. On 6–8 GB GPUs, avoid running AI denoising in both apps at the same time.

---

## Documentation / Dokumentace

- **[English Complete User Guide](USER_GUIDE_EN.md)** — Detailed manual covering every module, workflow step, mask engine, AI training, and keyboard shortcut.
- **[Česká uživatelská příručka](USER_GUIDE_CZ.md)** — Kompletní český návod pro celou sadu od importu z karty až po AI odšumění, vyvolání RAWu a tisk.

---

## Build & Debian Package Installation

### Dependencies (Debian 12 / Ubuntu 24.04+)
```bash
sudo apt install build-essential meson ninja-build valac pkg-config libgtk-4-dev libadwaita-1-dev libgexiv2-dev libjson-glib-dev libraw-dev liblensfun-dev libsqlite3-dev libshumate-dev liblcms2-dev libtiff-dev libjpeg-dev ocl-icd-opencl-dev opencl-headers python3 python3-venv python3-pip exiv2
```

### Build .deb Package & Install
```bash
./build-suite.sh 3.8.66
sudo dpkg -i photostudio-suite_3.8.66_amd64.deb
```

---

## Český přehled (Czech Overview)

**PhotoStudio Suite** je rychlá nativní fotografická sada pro Linux (GTK4 + libadwaita + OpenCL + ONNX):

1. **PhotoSort:** Rychlý import z SD karty, párování RAW + JPEG, bleskové třídění (1–5★, X vyřadit) a hromadné přejmenování podle EXIF data pořízení.
2. **PhotoLeader:** Katalogizace, hierarchická klíčová slova, zápis hodnocení a GPS souřadnic do XMP/EXIF, interaktivní mapa, prezentace (Slideshow s čistě černým pozadím ve fullscreenu F11) a přímé odeslání snímků do editoru.
3. **PhotoLab:** 32-bitový lineární RAW a JPEG editor (OpenCL GPU) — neuronové odšumění (AI Sensor Denoise), korekce objektivů (Lensfun), mapování tónů (AgX), vícevrstvé úpravy s maskami (Jz / hz) a správce presetů.
4. **PhotoDenoise:** Samostatné studio pro dávkové AI odšumění RAW snímků do 16-bitového DNG a trénování vlastních profilů snímače (.pdcal + .onnx).
5. **PhotoPrint:** Tiskové studio pro skládání více fotografií na arch s přesným nastavením rozměrů, okrajů a ořezu.
6. **PhotoView:** Bleskový prohlížeč fotek s podporou RAW/SVG náhledů, prezentace a tisku.

# PhotoStudio Suite (v3.8.50)

A native Linux photography suite built with **GTK4**, **Libadwaita**, **Vala**, and **C (OpenMP / LibRaw / ONNX Runtime)**, designed for fast end-to-end RAW and JPEG workflows on Debian/Ubuntu systems.

## Included Applications

* **PhotoLeader** — Catalog and digital asset manager (SQLite database, ratings, color labels, map view via Libshumate, batch operations, and seamless handoff to other suite tools).
* **PhotoSort** — High-speed culling tool for rapid RAW + JPEG selection and sidecar synchronization.
* **PhotoLab** — Non-destructive GPU/OpenMP RAW darkroom editor (AgX tone mapping, local masks, lens correction via Lensfun, capture sharpening, and integrated Bayer AI Sensor Denoise).
* **PhotoDenoise** — Dedicated AI RAW noise reduction and camera sensor calibration studio (`.pdcal` + custom U-Net `.onnx` models running on NVIDIA CUDA with Green-Guided Multi-Scale + De-ringing detail recovery).
* **PhotoView** — Lightweight standalone viewer for JPEG, PNG, WebP, TIFF, RAW, and high-resolution vector SVG images with loupe zoom, EXIF overlay, slideshow, and native system printing (`Ctrl+P`).
* **PhotoPrint** — Multi-photo layout and print studio for sheet arrangements and borderless photo printing.

## Hardware Requirements

| Application | Critical Resource | Recommended Minimum | Ideal for 24–45 MP RAW Workflows | Technical Notes |
| :--- | :--- | :--- | :--- | :--- |
| **PhotoDenoise** | **NVIDIA GPU (VRAM)** | 4 GB VRAM (CUDA) | **8 GB+ VRAM**, 16 GB RAM | Runs U-Net inference via `CUDAExecutionProvider` (`max_batch = 6`). Without CUDA, falls back to multi-core CPU inference. |
| **PhotoLab** | **System RAM + Multi-core CPU + GPU** | 16 GB RAM, 6 CPU cores | **32 GB RAM**, 8+ cores, 6+ GB VRAM | Keeps 32-bit float working buffers (`full_buf`, `rgba_orig`, `hq_buf`, `screen_buf` — ~1.2–1.8 GB per image) in memory for instant slider feedback. |
| **PhotoLeader** | **NVMe SSD + RAM** | SSD, 8 GB RAM | **NVMe SSD**, 16+ GB RAM | Fast thumbnail generation, SQLite catalog indexing, and parallel RAW/EXIF metadata scanning. |
| **PhotoSort / PhotoView / PhotoPrint** | **CPU + Standard GPU** | 4 CPU cores, 8 GB RAM | 6+ cores, 16 GB RAM | Operates primarily on embedded JPEG previews and hardware-accelerated GTK4/Cairo rendering. |

> **Tip:** Both `PhotoLab` and `PhotoDenoise` keep a persistent CUDA worker (`onnx_gpu_worker.py`) in VRAM. On 6–8 GB GPUs, avoid running AI denoising in both apps at the same time.

## Building & Packaging (.deb)

```bash
./build-suite.sh 3.8.50
sudo dpkg -i photostudio-suite_3.8.50_amd64.deb
```

### Core System Dependencies
`libgtk-4-1`, `libadwaita-1-0`, `libgexiv2-2`, `libjson-glib-1.0-0`, `libsqlite3-0`, `libshumate-1.0-1`, `libraw23t64`, `liblensfun1`, `libtiff6`, `ocl-icd-libopencl1`, Python 3 (`onnxruntime-gpu`, `numpy`).

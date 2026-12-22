# PhotoStudio Suite — Complete User Guide (v3.8.61)

## Table of Contents
1. [End-to-End Photography Workflow](#1-end-to-end-photography-workflow)
2. [PhotoSort — Import & Culling](#2-photosort--import--culling)
3. [PhotoLeader — Catalog, Tags, Map & Slideshow](#3-photoleader--catalog-tags-map--slideshow)
4. [PhotoLab — RAW & JPEG Darkroom Editor](#4-photolab--raw--jpeg-darkroom-editor)
5. [PhotoDenoise — Neural RAW Denoising & Sensor Training](#5-photodenoise--neural-raw-denoising--sensor-training)
6. [PhotoPrint — Multi-Photo Layout & Print Studio](#6-photoprint--multi-photo-layout--print-studio)
7. [PhotoView — Fast Image Viewer](#7-photoview--fast-image-viewer)

---

## 1. End-to-End Photography Workflow

PhotoStudio Suite is designed around open standard files (`RAW`, `JPEG`, `DNG`, `.xmp`, and `.photolab.json` sidecars) so every application cooperates seamlessly:

1. **Ingest & Cull (`PhotoSort`):** Read your SD card, pair `RAW + JPEG` shots automatically, flag keepers (`1–5★`) or rejects (`X`), and copy/rename keepers into your dated archive folder.
2. **Organize & Geotag (`PhotoLeader`):** Browse folders, assign hierarchical keywords, tag GPS coordinates on the map, present slideshows in fullscreen (`F11`), and launch selected shots into `PhotoLab` or `PhotoPrint`.
3. **Neural Denoise & Develop (`PhotoLab` / `PhotoDenoise`):** Apply sensor-calibrated neural denoising (`0. AI Sensor Denoise`), Lensfun optical corrections, scene-referred `Exposure` + `AgX Tone Mapping`, local masked layers, and export color-managed sRGB JPEGs or 16-bit TIFFs.
4. **Print & Quick View (`PhotoPrint` / `PhotoView`):** Arrange multiple photos onto calibrated print sheets or inspect exported folders at instant speed.

---

## 2. PhotoSort — Import & Culling

- **Automatic RAW + JPEG Pairing:** Matching filenames (e.g., `IMG_1234.CR3` + `IMG_1234.JPG`) are grouped as a single logical item; rating or deleting affects the pair consistently.
- **Instant Embedded Preview:** Decodes full-resolution embedded JPEG previews from RAW files for zero-lag culling.
- **Loupe Inspection:** Press `Z`, middle-click, or double left-click to toggle 1:1 Loupe; scroll wheel adjusts zoom (`100%–400%`). At `1:1 Fit`, `Left / Right Arrow` or `Space / BackSpace` steps between photos.
- **Batch Transfer & Rename:** Copy or move selected/rated files into target directories with automatic EXIF timestamp naming (`YYYY-MM-DD_HH-MM-SS`).

---

## 3. PhotoLeader — Catalog, Tags, Map & Slideshow

- **Library Grid & Split Metadata Inspector:** Browse folders with live search, star rating filters (`1★+` to `5★`), tag filters, and EXIF camera/lens/exposure telemetry.
- **System Clipboard Integration (`Ctrl+C` / `Ctrl+X`):** Copies or cuts selected items (automatically bundling paired `RAW + JPEG + .xmp` files) directly to the GNOME/XDG clipboard so you can paste them into GNOME Files (Nautilus) or another folder.
- **Hierarchical Keywords & XMP Sync:** Assign multi-level tags (e.g., `Nature|Birds|Long-tailed Tit`) and ratings (`1–5★`, `0` clear); changes write cleanly to `.xmp` sidecars and JPEG/EXIF metadata.
- **Interactive GPS Map (`libshumate`):** View geotagged shots on OpenStreetMap or drag/click to assign coordinates to untagged photos.
- **Detail & Loupe + Slideshow (`S` / `B`):**
  - Navigate with `Space` / `BackSpace` or `Arrow Keys` in both Library Grid and Detail view; double left-click toggles between Grid and Detail.
  - Select slide duration (**`1s / 2s / 3s / 5s / 8s`**) directly in the Detail toolbar, toggle **Ken Burns (`B`)** smooth motion, and enter **Fullscreen (`F11`)** — both Fullscreen and Slideshow automatically switch the canvas backdrop to **pure black (`#000000`)**.

---

## 4. PhotoLab — RAW & JPEG Darkroom Editor

### Scene-Referred 32-bit Linear Pipeline
1. **0. AI Sensor Denoise:** Neural noise reduction using .onnx + .pdcal sensor profiles trained in PhotoDenoise. Works on RAW files (Off, Export Only, or Active in Preview); automatically bypassed on JPEGs.
2. **1. Lens Correction (Lensfun):** Automatic TCA, vignetting, and distortion correction from EXIF camera/lens tags.
3. **2. Crop & 3. Rotate / Perspective:** Interactive framing handles, aspect ratio locks, horizon rotation, and keystone tilt.
4. **4. White Balance:** Linear Temperature (1400 K – 12000 K) and Tint.
5. **5. Exposure & Highlights:** Linear EV exposure, highlight compression, shadow recovery, and black point (supports multiple stacked layers via +).
6. **6. AgX Tone Mapping:** Filmic S-curve dynamic range compression with natural highlight desaturation.
7. **7. Color Balance:** Vibrance, saturation, and shadow/highlight split warmth (supports multiple layers via +).
8. **8. Local Contrast:** Positive clarity for crisp detail, or negative clarity (-0.25 to -0.85) on masked backgrounds for creamy bokeh / Orton glow (supports multiple layers via +).
9. **9. Denoise & 10. Sharpen:** Secondary luma/chroma cleanup and edge-aware deconvolution sharpening (supports multiple layers via +).

### Local Masks & Exclusive Header Eye Toggle
- Every tonal/color/detail module and added layer (+) supports **Radial (Ellipse)**, **Linear Gradient**, **Drawn Brush**, **Parametric Only (Jz / hz)**, and **Closed Bezier Path** masks.
- Combine spatial shapes with **Perceptual Lightness (Jz Min / Max / Feather)** and the **360° Hue Ring** (drag around the wheel for Hue Center, scroll wheel for Hue Width).
- **Header Eye Icon:** Any module or layer with an active mask displays an **eye button** right next to its title in the module header. Click it anytime — even when the module is collapsed — to preview the yellow mask overlay and on-canvas handles (exclusive: turning on one eye automatically disables all others).

### Custom User Presets & Preset Manager
- **Save Preset (+):** Select which of the 11 modules to save and toggle **Reset unchecked modules to default when applying** (keeps full-look presets clean without carrying over old crops or masks).
- **Preset Manager (⚙):** Update an existing preset from the currently open photo, rename it, or delete obsolete presets.

---

## 5. PhotoDenoise — Neural RAW Denoising & Sensor Training

- **GPU CUDA & CPU Inference:** Uses an isolated Python environment (~/.local/share/photodenoise/venv) with ONNX Runtime (CUDA or CPU) configured in 2 clicks via **Setup AI Env**.
- **Split-Screen Inspector:** Compare raw sensor noise against neural denoising at 100%–400% magnification with Denoise Strength (%) and Detail & Edge Preservation (%) sliders.
- **Sensor Calibration & Training:** Capture 5× dark frames per ISO (1600–51200) + 5 diverse scenes (5× ISO 100 + 5× high ISO) to calibrate read/shot noise (.pdcal) and train a custom .onnx model shared automatically with **PhotoLab**.
- **Batch DNG Export (Ctrl+E):** Outputs 16-bit Linear DNG files (*_denoised.dng) with full EXIF/XMP preservation.

---

## 6. PhotoPrint — Multi-Photo Layout & Print Studio

- **Select Photos Grid:** Browse folders, navigate with Arrow Keys or Space / BackSpace, mark photos for print (M / 0), and inspect sharpness via bidirectional double left-click (Select Photos <-> Detail & Loupe).
- **Print Layout Composer:** Arrange photos onto 10×15 cm, 13×18 cm, or A4 paper with exact dimensions, borderless Fill or Fit borders, optional date/EXIF/watermark overlays, and direct system printing (Ctrl+P).

---

## 7. PhotoView — Fast Image Viewer

- Opens single files or entire directories instantaneously (including RAW embedded previews and SVG vector graphics).
- Supports smooth cursor-centered zoom, 1s / 2s / 3s / 5s / 8s Slideshow (S) with Ken Burns (B), automatic pure-black (#000000) backdrop in Fullscreen (F11) and Slideshow, system clipboard copy (Ctrl+C), and direct printing (Ctrl+P).

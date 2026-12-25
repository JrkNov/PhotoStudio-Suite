# PhotoStudio Suite — Complete User Guide (v3.8.135)

## 1. End-to-End Photography Workflow

PhotoStudio Suite is designed around open standard files (RAW, JPEG, DNG, .xmp, and .photolab.json sidecars) so every application cooperates seamlessly:

1. **Import & Rename (PhotoLeader):** Copy photos from an SD card or folder into dated subfolders with EXIF timestamp rename presets and duplicate detection.
2. **Rapid Culling (PhotoSort):** Open the shoot folder, inspect sharpness with the 1:1 Loupe (Z), star keepers (1–5★), and purge unrated rejects (Shift+Del) in seconds.
3. **Catalog, Tag & Geotag (PhotoLeader):** Assign hierarchical keywords, adjust capture timestamps, geotag on OpenStreetMap, present slideshows in fullscreen (F11), and launch selected shots into PhotoLab or PhotoPrint.
4. **Neural Denoise & Develop (PhotoLab / PhotoDenoise):** Apply sensor-calibrated neural denoising (0. AI Sensor Denoise), Lensfun optical corrections, scene-referred Exposure + AgX Tone Mapping, local masked layers, and export color-managed sRGB JPEGs or 16-bit TIFFs.
5. **Print & Quick View (PhotoPrint / PhotoView):** Print sheets using Fill & Crop or Fit Entire Photo (10×15 cm, 13×18 cm, A4) with live DPI verification or inspect folders at instant speed.

---

## 2. PhotoSort — Fast RAW+JPEG Culling Studio

- **Automatic RAW + JPEG Pairing:** Matching filenames (e.g. IMG_1234.CR3 + IMG_1234.JPG) are grouped as a single logical pair; rating or deleting applies to both files and their .xmp sidecar together.
- **1:1 Loupe Inspection:** Press Z, middle-click, or double left-click to toggle the 1:1 Loupe; scroll wheel zooms (1.0×–10.0×) and preserves zoom/pan across consecutive frames to compare eye sharpness in bursts. At 1:1 Fit, Left / Right Arrow or Space / BackSpace steps through photos.
- **Smart Rating & Elimination Cleanup:** Press 1–5 to rate; press 0 on an unrated shot to mark 1★, or press 0 on a rated shot to clear it back to 0★. Press Del to delete the current RAW+JPEG pair, or Shift+Del to purge all unrated (0★) pairs in one sweep.

---

## 3. PhotoLeader — Import, Catalog, Tags, Map & Slideshow

- **Import Wizard & Batch Rename:** Copy photos from SD cards or folders into dated subfolders (YYYY-MM-DD_TEXT) with up to 10 customizable EXIF rename presets ({YYYY}, {MM}, {DD}, {HH}, {mm}, {ss}, {SEQ3}, {TEXT}, {ORIG}), lowercase extension conversion, and catalog-wide duplicate detection.
- **Library Grid & Split Metadata Inspector:** Browse folders or virtual albums with live search, star rating filters (1★+ to 5★), Untagged/No-GPS filters, and full EXIF camera/lens/exposure telemetry. Double-click any thumbnail or double-click the top-right inspector preview image to open Detail & Loupe.
- **System Clipboard Integration (Ctrl+C / Ctrl+X / Ctrl+V):** Copies or cuts selected items (automatically bundling paired RAW + JPEG + .xmp files) to the GNOME/XDG clipboard for direct pasting in GNOME Files (Nautilus) or another folder.
- **Hierarchical Keywords & XMP Sync:** Assign multi-level tags (e.g. Fauna/Birds/Titmouse) and ratings (0–5★); changes write cleanly to .xmp sidecars and JPEG/EXIF metadata.
- **Interactive GPS Map (libshumate):** Assign GPS coordinates from the inspector mini-map or filter photos spatially on the full-screen OpenStreetMap view (M).
- **Detail & Loupe + Slideshow (S / B):** Select slide duration (1s / 2s / 3s / 5s / 8s) directly in the Detail toolbar, toggle Ken Burns (B) smooth motion, and enter Fullscreen (F11) — both Fullscreen and Slideshow automatically switch the canvas backdrop to pure black (#000000).

---

## 4. PhotoLab — 32-bit RAW & JPEG Darkroom Editor

### Scene-Referred 32-bit Linear Pipeline
1. **0. AI Sensor Denoise:** Neural noise reduction using .onnx + .pdcal sensor profiles trained in PhotoDenoise. Works on RAW files (Off, Export Only, or Active in Preview); automatically bypassed on JPEGs.
2. **1. Lens Correction (Lensfun):** Automatic TCA, vignetting, and distortion correction from EXIF camera/lens tags.
3. **2. Crop & 3. Rotate / Perspective:** Interactive framing handles with aspect ratio presets (Free Aspect, 3:2 10×15, 4:3, 5:4 8×10, 7:5 13×18, √2:1 ISO A4/A5, 16:9, 1:1) plus Flip, horizon rotation, and keystone tilt.
4. **4. White Balance:** Linear Temperature (1400 K – 12000 K) and Tint with point/area neutral eyedropper.
5. **5. Exposure & Highlights:** Linear EV exposure, spatially smoothed highlight compression and shadow lift (halo-free), and black point (supports multiple stacked layers via +).
6. **6. AgX Tone Mapping & Vignette:** Filmic S-curve dynamic range compression with natural highlight desaturation and post-crop creative **Vignette** (-1.0 to +0.5).
7. **7. Color Balance:** Vibrance, saturation, and shadow/highlight split warmth (supports multiple layers via +).
8. **8. Local Contrast:** Perceptual positive clarity for crisp detail without tonal banding, or edge-preserving negative clarity (-0.05 to -2.50) across the full slider range for smooth skin/background softening (supports multiple layers via +).
9. **9. Denoise & 10. Sharpen:** Secondary luma/chroma cleanup and edge-aware deconvolution sharpening (supports multiple layers via +).

### Local Masks & Exclusive Header Eye Toggle
- Every tonal/color/detail module and added layer (+) supports **Radial (Ellipse)**, **Linear Gradient**, **Drawn Brush**, **Parametric Only (Jz / hz)**, and **Closed Bezier Path** masks.
- Combine spatial shapes with **Perceptual Lightness (Jz Min / Max / Feather)** and the **360° Hue Ring** (drag around the wheel for Hue Center, scroll wheel for Hue Width).
- **Header Eye Icon:** Any module or layer with an active mask displays an **eye button** right next to its title in the module header. Click it anytime — even when the module is collapsed — to preview the yellow mask overlay and on-canvas handles (exclusive: turning on one eye automatically disables all others).

### Custom User Presets & Preset Manager
- **Save Preset (+):** Select which of the 11 modules to save and toggle **Reset unchecked modules to default when applying** (keeps full-look presets clean without carrying over old crops or masks).
- **Preset Manager (⚙) & Undo (↶ / Ctrl+Z):** Update, rename, or delete saved presets, or step backward through up to 25 edit states using the top-right **Undo (↶)** button or **Ctrl+Z**.

---

## 5. PhotoDenoise — Neural RAW Denoising & Sensor Training

- **GPU CUDA & CPU Inference:** Uses an isolated Python environment (~/.local/share/photodenoise/venv) with ONNX Runtime (CUDA or CPU) configured in 2 clicks via **Setup AI Env**.
- **Split-Screen Inspector:** Compare raw sensor noise against neural denoising at 100%–400% magnification with Denoise Strength (%) and Detail & Edge Preservation (%) sliders.
- **Sensor Calibration & Training:** Capture 5× dark frames per ISO (1600–51200) + 5 diverse scenes (5× ISO 100 + 5× high ISO) to calibrate read/shot noise (.pdcal) and train a custom .onnx model stored in ~/.config/photostudio/sensor_profiles/ and shared automatically with **PhotoLab**.
- **Batch DNG Export (Ctrl+E):** Outputs 16-bit Linear DNG files (*_denoised.dng) with full EXIF/XMP preservation.

---

## 6. PhotoPrint — Calibrated Photo Print & Sheet Preview Studio

- **Select Photos Grid & Selection Assistant:** Browse folders (or launch from PhotoLeader), select photos individually (M / 0) or by orientation (Landscape + Square / Portrait + Square), and check live **Theoretical DPI** for your selected paper size.
- **Detail & Loupe:** Double-click any thumbnail to inspect full resolution with Wheel Loupe (Z) and Clipping Alerts (O); double left-click or Esc returns to Select Photos.
- **WYSIWYG Print Preview (One Photo per Sheet):** Configure **10 × 15 cm**, **13 × 18 cm**, or **A4** paper, **Fill & Crop (Borderless 1:1)** or **Fit Entire Photo**, optional **Date & Time**, **EXIF Metadata**, and **Custom Watermark**, inspect every sheet in Print Preview (exclude sheets with Del / K), and print via **PRINT NOW (P)**.

---

## 7. PhotoView — Fast Image Viewer

- Opens single files or entire directories instantaneously (including RAW embedded previews and SVG vector graphics).
- Supports smooth cursor-centered zoom, 1s / 2s / 3s / 5s / 8s Slideshow (S) with Ken Burns (B), automatic pure-black (#000000) backdrop in Fullscreen (F11) and Slideshow, system clipboard copy (Ctrl+C), and direct printing (Ctrl+P).

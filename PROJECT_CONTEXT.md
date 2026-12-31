# PhotoStudio Suite (v6.11.5) — Technical Context

## Overview
Native Linux photography suite (Vala, GTK4, libadwaita, C/OpenMP, OpenCL, ONNX Runtime) consisting of 6 integrated apps: PhotoLeader, PhotoSort, PhotoLab, PhotoDenoise, PhotoPrint, and PhotoView.

## Architecture & Key Rules
- Shared Pipeline: Linear 32-bit float RGBA color space, OpenCL GPU + OpenMP CPU fallback, unified ONNX Runtime RAW Bayer denoiser.
- PhotoLab: Multi-instance scene-referred modules (Exposure, Color Balance, Local Contrast, Denoise, Sharpen) with Radial, Linear, Brush, Path, and Jz/hz parametric masks.
- PhotoLeader: SQLite catalog, EXIF/XMP/IPTC sync, Favorite Folders (up to 10), atomic single/batch rename across RAW, JPEG, XMP, and .photolab.json.
- Packaging: Built via ./build-suite.sh into photostudio-suite__amd64.deb.

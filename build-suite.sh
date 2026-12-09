#!/usr/bin/env bash
set -e

BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERSION="${1:-3.3.0}"
PKG_NAME="photostudio-suite_${VERSION}_amd64.deb"

echo "=== 1/4: Kompiluji release verze vsech peti aplikaci ==="
for app in PhotoLeader PhotoSort PhotoPrint PhotoView PhotoLab PhotoDenoise; do
    echo " -> Sestavuji $app..."
    if [ ! -d "$BASE_DIR/$app/build-release" ]; then
        meson setup "$BASE_DIR/$app/build-release" "$BASE_DIR/$app" --buildtype=release -Dc_args="-O3"
    fi
    ninja -C "$BASE_DIR/$app/build-release"
done

strip "$BASE_DIR/PhotoLeader/build-release/photoleader"
strip "$BASE_DIR/PhotoSort/build-release/photosort"
strip "$BASE_DIR/PhotoPrint/build-release/photoprint"
strip "$BASE_DIR/PhotoView/build-release/photoview"
strip "$BASE_DIR/PhotoLab/build-release/photolab"
strip "$BASE_DIR/PhotoDenoise/build-release/photodenoise"

echo "=== 2/4: Pripravuji strukturu balicku $PKG_NAME ==="
rm -rf "$BASE_DIR/suite-pkg"
mkdir -p "$BASE_DIR/suite-pkg/DEBIAN" \
         "$BASE_DIR/suite-pkg/usr/bin" \
         "$BASE_DIR/suite-pkg/usr/share/applications" \
         "$BASE_DIR/suite-pkg/usr/share/icons/hicolor/scalable/apps" \
         "$BASE_DIR/suite-pkg/usr/share/photodenoise"

cp "$BASE_DIR/PhotoLeader/build-release/photoleader" "$BASE_DIR/suite-pkg/usr/bin/photoleader"
cp "$BASE_DIR/PhotoSort/build-release/photosort" "$BASE_DIR/suite-pkg/usr/bin/photosort"
cp "$BASE_DIR/PhotoPrint/build-release/photoprint" "$BASE_DIR/suite-pkg/usr/bin/photoprint"
cp "$BASE_DIR/PhotoView/build-release/photoview" "$BASE_DIR/suite-pkg/usr/bin/photoview"
cp "$BASE_DIR/PhotoLab/build-release/photolab" "$BASE_DIR/suite-pkg/usr/bin/photolab"
cp "$BASE_DIR/PhotoDenoise/build-release/photodenoise" "$BASE_DIR/suite-pkg/usr/bin/photodenoise"
cp "$BASE_DIR/PhotoDenoise/tools/train_sensor_onnx.py" "$BASE_DIR/PhotoDenoise/tools/onnx_gpu_worker.py" "$BASE_DIR/suite-pkg/usr/share/photodenoise/"
chmod 755 "$BASE_DIR/suite-pkg/usr/share/photodenoise/"*.py
chmod 755 "$BASE_DIR/suite-pkg/usr/bin/"*

cp "$BASE_DIR/PhotoLeader/data/cz.jirka.photoleader.svg" "$BASE_DIR/suite-pkg/usr/share/icons/hicolor/scalable/apps/"
cp "$BASE_DIR/PhotoSort/cz.jirka.photosort.svg" "$BASE_DIR/suite-pkg/usr/share/icons/hicolor/scalable/apps/"
cp "$BASE_DIR/PhotoPrint/cz.jirka.photoprint.svg" "$BASE_DIR/suite-pkg/usr/share/icons/hicolor/scalable/apps/"
cp "$BASE_DIR/PhotoView/cz.jirka.photoview.svg" "$BASE_DIR/suite-pkg/usr/share/icons/hicolor/scalable/apps/"
cp "$BASE_DIR/PhotoLab/data/icons/cz.photostudio.PhotoLab.svg" "$BASE_DIR/suite-pkg/usr/share/icons/hicolor/scalable/apps/cz.jirka.photolab.svg"
cp "$BASE_DIR/PhotoLab/data/icons/photolab.svg" "$BASE_DIR/suite-pkg/usr/share/icons/hicolor/scalable/apps/"
cp "$BASE_DIR/PhotoDenoise/data/cz.jirka.photodenoise.svg" "$BASE_DIR/suite-pkg/usr/share/icons/hicolor/scalable/apps/"
chmod 644 "$BASE_DIR/suite-pkg/usr/share/icons/hicolor/scalable/apps/"*

cp "$BASE_DIR/PhotoLeader/data/cz.jirka.photoleader.desktop" "$BASE_DIR/suite-pkg/usr/share/applications/"
cp "$BASE_DIR/PhotoSort/cz.jirka.photosort.desktop" "$BASE_DIR/suite-pkg/usr/share/applications/"
cp "$BASE_DIR/PhotoPrint/cz.jirka.photoprint.desktop" "$BASE_DIR/suite-pkg/usr/share/applications/"
cp "$BASE_DIR/PhotoView/cz.jirka.photoview.desktop" "$BASE_DIR/suite-pkg/usr/share/applications/"
cp "$BASE_DIR/PhotoLab/data/cz.jirka.photolab.desktop" "$BASE_DIR/suite-pkg/usr/share/applications/"
cp "$BASE_DIR/PhotoDenoise/data/cz.jirka.photodenoise.desktop" "$BASE_DIR/suite-pkg/usr/share/applications/"
chmod 644 "$BASE_DIR/suite-pkg/usr/share/applications/"*

cat << CTRL > "$BASE_DIR/suite-pkg/DEBIAN/control"
Package: photostudio-suite
Version: ${VERSION}
Section: graphics
Priority: optional
Architecture: amd64
Maintainer: Jirka <jirka@localhost>
Depends: libgtk-4-1, libadwaita-1-0, libgexiv2-2, libjson-glib-1.0-0, libsqlite3-0, libshumate-1.0-1, libraw23t64 | libraw23 | libraw20, liblensfun1, libgdk-pixbuf-2.0-0, ocl-icd-libopencl1, libtiff6 | libtiff5, libonnxruntime1.21 | libonnxruntime
Conflicts: photoleader, photosort, photoprint, photoview, photolab, photodenoise
Replaces: photoleader, photosort, photoprint, photoview, photolab, photodenoise
Description: Complete Photography Studio Suite (PhotoLeader, PhotoSort, PhotoPrint, PhotoView, PhotoLab, PhotoDenoise)
 Native GTK4 and Libadwaita photography suite combining catalog management,
 rapid RAW+JPEG culling, image viewing, GPU-accelerated RAW darkroom processing,
 and layout print studio in a single package.
CTRL

cat << 'POST' > "$BASE_DIR/suite-pkg/DEBIAN/postinst"
#!/bin/sh
set -e
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -f -t /usr/share/icons/hicolor || true
fi
if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database -q /usr/share/applications || true
fi
POST
cp "$BASE_DIR/suite-pkg/DEBIAN/postinst" "$BASE_DIR/suite-pkg/DEBIAN/postrm"
chmod 755 "$BASE_DIR/suite-pkg/DEBIAN/postinst" "$BASE_DIR/suite-pkg/DEBIAN/postrm"

echo "=== 3/4: Sestavuji .deb balicek ==="
dpkg-deb --build --root-owner-group "$BASE_DIR/suite-pkg" "$BASE_DIR/$PKG_NAME"
rm -rf "$BASE_DIR/suite-pkg"

echo "=== 4/4: Hotovo! ==="
ls -lh "$BASE_DIR/$PKG_NAME"

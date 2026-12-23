#!/usr/bin/env bash
set -e

PKG_NAME="photodenoise"
PKG_VER="1.0.0"
ARCH=$(dpkg --print-architecture)
BUILD_DIR="build_deb"
STAGE_DIR="pkg_deb_root"
DEB_FILE="${PKG_NAME}_${PKG_VER}_${ARCH}.deb"

echo "=== 1/4 Kompilace Release verze ==="
rm -rf "$BUILD_DIR" "$STAGE_DIR"
meson setup "$BUILD_DIR" --prefix=/usr --buildtype=release
ninja -C "$BUILD_DIR"

echo "=== 2/4 Instalace souboru do docasneho stromu ==="
DESTDIR="$PWD/$STAGE_DIR" ninja -C "$BUILD_DIR" install

echo "=== 3/4 Zjistovani systemovych zavislosti ==="
mkdir -p "$STAGE_DIR/DEBIAN"
mkdir -p debian
printf "Source: photodenoise\nSection: graphics\nPriority: optional\nMaintainer: Jirka <jirka@localhost>\n\nPackage: photodenoise\nArchitecture: any\n" > debian/control

DEPS=$(dpkg-shlibdeps -O "$STAGE_DIR/usr/bin/photodenoise" 2>/dev/null | sed 's/^shlibs:Depends=//')
rm -rf debian

if [ -z "$DEPS" ]; then
    DEPS="libgtk-4-1, libadwaita-1-0, libjson-glib-1.0-0, libgexiv2-2, libtiff6 | libtiff5, libraw23t64 | libraw23, libonnxruntime1.21 | libonnxruntime"
fi

printf "Package: %s\nVersion: %s\nSection: graphics\nPriority: optional\nArchitecture: %s\nDepends: %s\nMaintainer: Jirka <jirka@localhost>\nDescription: AI Sensor Calibration & RAW Denoise to 16-bit DNG\n Offline RAW denoiser with sensor noise calibration (.pdcal),\n ONNX Runtime neural denoising, 1:1 split loupe, and 16-bit DNG export.\n" "$PKG_NAME" "$PKG_VER" "$ARCH" "$DEPS" > "$STAGE_DIR/DEBIAN/control"

printf "#!/bin/sh\nset -e\ncommand -v update-desktop-database >/dev/null 2>&1 && update-desktop-database -q /usr/share/applications || true\ncommand -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -q -t -f /usr/share/icons/hicolor || true\nexit 0\n" > "$STAGE_DIR/DEBIAN/postinst"
chmod 0755 "$STAGE_DIR/DEBIAN/postinst"

echo "=== 4/4 Sestaveni .deb balicku ==="
dpkg-deb --build --root-owner-group "$STAGE_DIR" "$DEB_FILE"

rm -rf "$BUILD_DIR" "$STAGE_DIR"
echo ""
echo "HOTOVO! Instalacni balicek vytvoren:"
ls -lh "$DEB_FILE"

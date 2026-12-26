#!/bin/bash
set -eu
base=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
mkdir -p "$scratch/out"
run() {
    env -i HOME="$scratch" XDG_RUNTIME_DIR="$scratch" PATH=/usr/bin LANG=C.UTF-8 \
     QT_QPA_PLATFORM=offscreen QT_SCALE_FACTOR=1 QT_QUICK_BACKEND=software \
     MNTG_FONTS="$base/../assets/fonts" \
     timeout 25 /usr/lib/qt6/bin/qmltestrunner -input "$base/$1"
}
cd "$scratch/out"
run tst_preview.qml
run tst_surface.qml
run tst_notices.qml
run tst_tray.qml
run tst_connectivity.qml
run tst_displays.qml
run tst_fixes.qml
run tst_lazy.qml
run tst_lyrics.qml

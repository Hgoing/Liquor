#!/bin/sh
# Builds winpc.msstyles: Wine light theme (LGPL) recolored to Windows 11 light + rounder controls.
set -e
cd "$(dirname "$0")"
W=../engine-src/sources/wine
rm -rf out && mkdir -p out/img
cp src/*.svg src/light.rc src/resources.h out/
python3 recolor.py out
cd out
for s in *.svg; do CONVERT=magick perl ../$W/tools/buildimage "$s" "${s%.svg}.bmp" 2>/dev/null; done
B=../../engine-src/build64
$B/tools/wrc/wrc -u -o light.res --nostdinc -I. -I$B/include -I../$W/include -D__WINESRC__ light.rc
$B/tools/winegcc/winegcc -o winpc.msstyles --wine-objdir $B -b x86_64-w64-mingw32 -Wl,--wine-builtin -shared -Wb,--data-only light.res
ls -la winpc.msstyles

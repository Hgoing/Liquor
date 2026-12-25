#!/bin/sh
# Assembles Liquor Engine 1.0 into ~/Library/Application Support/Liquor/LiquorEngine:
# our Wine 10 core (dist) + open-source libs + DXMT + DXVK-macOS (+ optional user-supplied Apple GPTK via GPTK_DIR).
set -e
E=$(cd "$(dirname "$0")" && pwd); D="${OUT_DIR:-$HOME/Library/Application Support/Liquor/LiquorEngine}"; S=$E/deps/src
GPTK="${GPTK_DIR:-}"   # Optional: official Apple Game Porting Toolkit redist/lib path (never redistributed)
NEW="$D.new"; rm -rf "$NEW"; mkdir -p "$NEW/graphics"
cp -a $E/dist/bin $E/dist/lib $E/dist/share "$NEW/"
mkdir -p "$NEW/graphics/dxmt" "$NEW/graphics/dxvk"
if [ -n "$GPTK" ] && [ -d "$GPTK/wine" ] && [ -d "$GPTK/external" ]; then
  mkdir -p "$NEW/graphics/d3dmetal"
  cp -a "$GPTK/wine/." "$NEW/graphics/d3dmetal/"
  cp -a "$GPTK/external" "$NEW/graphics/"
fi
cp -a $S/dxmt/v0.81/x86_64-windows $S/dxmt/v0.81/i386-windows $S/dxmt/v0.81/x86_64-unix "$NEW/graphics/dxmt/"
cp -a $S/dxvk/*/x86_64-windows $S/dxvk/*/i386-windows "$NEW/graphics/dxvk/"
# drop debug info from our build (1.4 GB -> 0.65 GB, start-up time measured the same); keep code and exports
find "$NEW/lib/wine/x86_64-windows" -type f -exec x86_64-w64-mingw32-strip --strip-debug {} + 2>/dev/null || true
find "$NEW/lib/wine/i386-windows" -type f -exec i686-w64-mingw32-strip --strip-debug {} + 2>/dev/null || true
find "$NEW/lib/wine/x86_64-unix" -name '*.so' -exec strip -S {} + 2>/dev/null || true
cp $E/winpc-compat.txt "$NEW/share/wine/"   # engine compat rules (ntdll reads at process start)
cp $E/../AppIcon.icns "$NEW/share/wine/winpc.icns"   # Dock icon of running programs (ntdll bundle link)
cp -a $S/addons/mono $S/addons/gecko "$NEW/share/wine/"   # WineHQ Wine Mono / Gecko, installed offline
cp $E/../engine-src/sources/wine/LICENSE "$NEW/LICENSE-wine.txt" 2>/dev/null || true
echo "Liquor Engine 1.0 ($(cd $E/../engine-src/sources/wine && cat VERSION 2>/dev/null))" > "$NEW/VERSION"
cp $E/deps/x86_64/lib/libSDL2-2.0.0.dylib "$NEW/lib/"   # game controllers (winebus dlopens it)
mkdir -p "$NEW/lib/gstreamer" && cp -a $E/deps/gstreamer-x86_64/ "$NEW/lib/gstreamer/"   # video playback (official GStreamer runtime, x86_64)
# feature gate: an engine missing any of these breaks real programs silently (2026-12-18: built without
# GStreamer -> no H.264 video -> a game's main character never appeared). Refuse to install it.
for f in lib/libSDL2-2.0.0.dylib lib/wine/x86_64-unix/winegstreamer.so lib/wine/x86_64-windows/winegstreamer.dll lib/wine/i386-windows/winegstreamer.dll lib/gstreamer/lib/gstreamer-1.0/libgstlibav.dylib \
         lib/gstreamer/lib/gstreamer-1.0/libgstisomp4.dylib lib/gstreamer/lib/gstreamer-1.0/libgstdeinterlace.dylib lib/gstreamer/lib/gstreamer-1.0/libgstvideoparsersbad.dylib lib/gstreamer/lib/gstreamer-1.0/libgstapplemedia.dylib \
         lib/gstreamer/libexec/gstreamer-1.0/gst-plugin-scanner lib/wine/x86_64-unix/winecoreaudio.so \
         lib/wine/x86_64-unix/winebus.so lib/wine/x86_64-unix/winevulkan.so lib/wine/x86_64-unix/winemac.so \
         graphics/dxmt graphics/dxvk share/wine/mono share/wine/gecko; do
  [ -e "$NEW/$f" ] || { echo "MISSING $f: engine not installed"; exit 1; }
done
# run real programs on a throwaway computer (video, 32-bit DXMT, fonts, no outside library paths)
sh $E/../tools/smoke/smoke.sh "$NEW" || { echo "smoke test failed: engine not installed"; exit 1; }
# Wine updates every computer (wineboot -u: fresh builtin DLLs in system32) when wine.inf is newer than
# the computer's .update-timestamp. Without this, stale DLLs from an older engine keep loading silently
# (2026-12-18: an old CrossOver winegstreamer.dll stayed in system32). Same after hand-installing a module.
touch "$NEW/share/wine/wine.inf"
# old engine to the Trash (empty it to get ~0.7 GB back); not deleted in case the new one misbehaves
[ -d "$D" ] && mv "$D" "$HOME/.Trash/WinPCEngine-old-$(date +%s)"
mv "$NEW" "$D"
cat "$D/VERSION"

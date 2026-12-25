#!/bin/sh
# Engine smoke gate: run real programs on a throwaway computer before an engine is installed.
# Usage: smoke.sh <engine dir>. Exit 0 = pass. Catches silent losses (2026-12-18: no video decoding).
R=$1; S=$(cd "$(dirname "$0")" && pwd); W=$(mktemp -d /tmp/winpc-smoke.XXXXXX); fail=0
bad=$(find "$R" \( -name '*.so' -o -name '*.dylib' -o -path '*/bin/*' -type f -perm +111 -o -name gst-plugin-scanner \) -exec otool -L {} + 2>/dev/null | grep -E '^\s+(/Library/Frameworks|/opt/homebrew|/usr/local|/Users/)' | sort -u)
[ -n "$bad" ] && { echo "FAIL outside library paths:"; echo "$bad" | head; fail=1; }
x86_64-w64-mingw32-gcc "$S/sr.c" -o "$W/sr.exe" -lole32 -lmfplat -lmfreadwrite -lmfuuid -luuid -ld3d11 || exit 1
i686-w64-mingw32-gcc "$S/t32.c" -o "$W/t32.exe" -lgdi32 || exit 1
export WINEPREFIX="$W/pc" WINELOADER="$R/bin/wine" WINESERVER="$R/bin/wineserver" WINEDEBUG=-all \
  WINEDLLPATH="$R/lib/wine/x86_64-windows:$R/lib/wine/i386-windows:$R/lib/wine/" DYLD_FALLBACK_LIBRARY_PATH="$R/lib:/usr/lib" \
  WINPC_NO_HOST_DRIVES=1 WINPC_CACHE_ROOT="$W/cache" WINPC_GRAPHICS=auto WINPC_GRAPHICS_ROOT="$R/graphics" \
  WINPC_GRAPHICS_DLLPATH="$R/graphics/d3dmetal" CX_APPLEGPTK_LIBD3DSHARED_PATH="$R/graphics/external/libd3dshared.dylib"
"$R/bin/wine" wineboot -i >/dev/null 2>&1; "$R/bin/wineserver" -w
# as the app's prepareEngine(): the DXMT bridge is imported by name, so it lives in the system dirs
cp "$R/graphics/dxmt/x86_64-windows/winemetal.dll" "$W/pc/drive_c/windows/system32/"
cp "$R/graphics/dxmt/i386-windows/winemetal.dll" "$W/pc/drive_c/windows/syswow64/"
cp "$W/sr.exe" "$W/t32.exe" "$S/t.mp4" "$W/pc/drive_c/"
cd "$W/pc/drive_c"
"$R/bin/wine" 'C:\sr.exe' > "$W/sr.out" 2>&1
grep -q '^FRAMES 30' "$W/sr.out" && echo "ok   H.264 video 30/30 (64-bit, auto graphics)" || { echo "FAIL H.264 video:"; grep -E '^(device|reader|settype|read|FRAMES)' "$W/sr.out"; fail=1; }
# D3DMetal too: it is the one that aborted on YUV textures (2026-12-18), auto picks DXMT for this test
WINPC_GRAPHICS=d3dmetal "$R/bin/wine" 'C:\sr.exe' > "$W/sr2.out" 2>&1
grep -q '^FRAMES 30' "$W/sr2.out" && echo "ok   H.264 video 30/30 (D3DMetal)" || { echo "FAIL H.264 video on D3DMetal:"; grep -E '^(device|reader|settype|read|FRAMES)|failed assertion' "$W/sr2.out"; fail=1; }
WINEDEBUG=+loaddll "$R/bin/wine" 'C:\t32.exe' > "$W/t32.out" 2>&1
grep -q '^d3d11 .* device 00000000' "$W/t32.out" && grep -q 'winemetal.dll.*builtin' "$W/t32.out" && echo "ok   32-bit D3D11 on DXMT" || { echo "FAIL 32-bit D3D11/DXMT"; fail=1; }
grep -q '^FONTS 600/600' "$W/t32.out" && echo "ok   fonts 600/600" || { echo "FAIL fonts:"; grep FONTS "$W/t32.out"; fail=1; }
"$R/bin/wineserver" -k 2>/dev/null; [ $fail = 0 ] && rm -rf "$W" || echo "kept $W"
exit $fail

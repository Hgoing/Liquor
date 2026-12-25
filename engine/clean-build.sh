#!/bin/sh
# Frees disk taken by intermediate engine builds. The installed engine (Application Support/WinPC/WinPCEngine)
# is not touched. After this, rebuild with build-deps.sh (if deps removed) and build-engine.sh.
#   clean-build.sh          object files of the engine build (engine/build) — about 5 GB
#   clean-build.sh --all    also engine/dist and deps build trees
set -e
E=$(cd "$(dirname "$0")" && pwd)
du -sh "$E/build" "$E/dist" "$E/deps" 2>/dev/null || true
[ -d "$E/build" ] && find "$E/build" -name '*.o' -delete
if [ "$1" = "--all" ]; then
  rm -rf "$E/dist"
  [ -d "$E/deps/build" ] && rm -rf "$E/deps/build"
fi
du -sh "$E/build" "$E/dist" "$E/deps" 2>/dev/null || true

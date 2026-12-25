#!/bin/sh
# WinPC Engine: builds the Wine 10 core from engine-src with our own x86_64 libraries (engine/deps)
# and installs it to engine/dist. No CrossOver binaries. Run build-deps.sh first.
# Host tools (widl, wrc, winegcc, sfnt2fon) come from engine-src/build64 (x86_64, under Rosetta). If build64 is
# removed to free disk, rebuild them: mkdir build64 && cd build64 && arch -x86_64 ../sources/wine/configure
#   --enable-archs=x86_64 --without-x CC="clang -arch x86_64" && make __tools__; then rebuild sfnt2fon with
#   freetype (see the clang line in docs/collab/STATE.md).
set -e
export PATH=/opt/homebrew/opt/bison/bin:/opt/homebrew/opt/flex/bin:$PATH
E=$(cd "$(dirname "$0")" && pwd); W=$E/../engine-src/sources/wine; P=$E/deps/x86_64
# video playback (Media Foundation / DirectShow -> winegstreamer). Headers: official GStreamer devel framework;
# runtime libs + plugins: official universal runtime pkg, unpacked into dist/lib/gstreamer by package.sh.
# Never build without it: games draw characters/cutscenes from H.264 video (Femme in PUKEY GODDESS SHOT TRICK).
G=/Library/Frameworks/GStreamer.framework/Versions/1.0
# game controllers (Xbox, DualSense, Switch Pro): winebus uses SDL2 (official 2.32.10 source, built x86_64 into
# deps/x86_64, id @rpath/libSDL2-2.0.0.dylib). cups and unwind come with macOS.
cd $E/build
if [ ! -f Makefile ]; then
  PKG_CONFIG_PATH=$P/lib/pkgconfig PKG_CONFIG_LIBDIR=$P/lib/pkgconfig \
  arch -x86_64 $W/configure --with-wine-tools=$E/../engine-src/build64 --prefix=$E/dist --enable-archs=i386,x86_64 --disable-tests \
    --without-x --with-gstreamer --with-cups --without-sane --without-gphoto --without-krb5 \
    --without-netapi --without-pcap --without-usb --without-v4l2 --with-sdl --without-capi \
    --without-oss --without-pulse --with-unwind --with-freetype --with-gnutls --with-vulkan \
    CC="clang -arch x86_64" CXX="clang++ -arch x86_64" \
    CPPFLAGS="-I$P/include" LDFLAGS="-L$P/lib" \
    FREETYPE_CFLAGS="-I$P/include/freetype2" FREETYPE_LIBS="-L$P/lib -lfreetype" \
    GNUTLS_CFLAGS="-I$P/include" GNUTLS_LIBS="-L$P/lib -lgnutls" \
    GSTREAMER_CFLAGS="-I$G/include/gstreamer-1.0 -I$G/include/glib-2.0 -I$G/lib/glib-2.0/include -I$G/include" \
    GSTREAMER_LIBS="-L$G/lib -lgstreamer-1.0 -lgstvideo-1.0 -lgstaudio-1.0 -lgsttag-1.0 -lgstbase-1.0 -lgobject-2.0 -lglib-2.0 -Wl,-rpath,@loader_path/../../gstreamer/lib" > configure.log 2>&1
fi
make -j$(sysctl -n hw.ncpu) > make.log 2>&1
make install > install.log 2>&1
cp -a $P/lib/*.dylib $E/dist/lib/
echo built $E/dist

#!/bin/sh
# Builds the engine's third-party libraries for x86_64 from engine-src/sources into engine/deps/x86_64.
# gmp -> nettle -> gnutls (TLS for schannel), freetype (fonts). Shared libs, install name @rpath/<lib>.
set -e
E=$(cd "$(dirname "$0")" && pwd); S=$E/../engine-src/sources; P=$E/deps/x86_64; B=$E/deps/build
mkdir -p $P $B
export CC="clang -arch x86_64" CXX="clang++ -arch x86_64" CFLAGS="-O2 -mmacosx-version-min=11.0" \
  CPPFLAGS="-I$P/include" LDFLAGS="-L$P/lib -Wl,-headerpad_max_install_names" \
  PKG_CONFIG_PATH=$P/lib/pkgconfig PKG_CONFIG_LIBDIR=$P/lib/pkgconfig LIBTOOLIZE=glibtoolize
H="--host=x86_64-apple-darwin --build=aarch64-apple-darwin --prefix=$P --disable-static --enable-shared"
J=$(sysctl -n hw.ncpu)
step() { [ -f $B/$1.done ] && return; rm -rf $B/$1; cp -Rp "$2" $B/$1; cd $B/$1; shift 2; "$@"; make -j$J; make install; touch $B/$(basename $(pwd)).done; }
step gmp $S/gnutls/gmp sh -c "./configure $H --disable-assembly"
step nettle $E/deps/src/nettle-3.10 sh -c "./configure $H --disable-documentation --disable-openssl --enable-mini-gmp=no"
step gnutls $E/deps/src/gnutls-3.8.3 sh -c "./configure $H --with-included-libtasn1 --with-included-unistring --without-p11-kit --without-idn --without-zstd --without-brotli --without-zlib --without-tpm --without-tpm2 --disable-doc --disable-tests --disable-cxx --disable-tools --disable-nls --disable-guile"
step freetype $E/deps/src/freetype-2.13.3 sh -c "./configure $H --without-png --without-harfbuzz --without-brotli --without-bzip2 --with-zlib=yes"
# install names -> @rpath so the engine can ship them next to its libraries
for l in $P/lib/*.dylib; do [ -L $l ] && continue
  install_name_tool -id @rpath/$(basename $l) $l
  for d in $(otool -L $l | awk 'NR>1{print $1}' | grep "^$P/"); do install_name_tool -change $d @rpath/$(basename $d) $l; done
done
ls $P/lib/*.dylib

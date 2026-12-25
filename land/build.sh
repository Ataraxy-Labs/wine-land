#!/bin/bash
# Builds the Wine programs named in land/programs.txt from this tree, as 64-bit Windows modules, into land/out.
# It configures the tree and builds only what those programs need, not all of Wine.
set -e
cd "$(dirname "$0")/.."
if [ ! -f Makefile ]; then
  ./configure --enable-win64 --without-x --without-freetype --without-wayland --disable-tests > land/configure.log 2>&1 || { tail -30 land/configure.log; exit 1; }
fi
mkdir -p land/out/x86_64-windows
for p in $(grep -v '^#' land/programs.txt); do
  m=$(sed -n 's/^MODULE *= *//p' "programs/$p/Makefile.in")
  make -j"$(nproc)" "programs/$p/x86_64-windows/$m" > "land/build-$p.log" 2>&1 || { tail -40 "land/build-$p.log"; exit 1; }
  cp "programs/$p/x86_64-windows/$m" land/out/x86_64-windows/
  echo "built $m"
done
ls -la land/out/x86_64-windows

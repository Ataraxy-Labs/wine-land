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
# stdiopipe is ours, not a Wine program: one file, built with the same compiler
mkdir -p land/out/bin
x86_64-w64-mingw32-gcc -O2 -Wall -o land/out/bin/stdiopipe.exe land/stdiopipe/stdiopipe.c -lntdll 2>&1 | tail -20
[ -f land/out/bin/stdiopipe.exe ] && echo "built stdiopipe.exe"
ls -la land/out/x86_64-windows land/out/bin
# TEMPORARY: build the patched wineserver and ntdll.so
git apply land/tmp/wine.patch || echo "patch does not apply"
grep -n "^server/wineserver\|^dlls/ntdll/ntdll.so\|^dlls/ntdll/unix/file.o" Makefile | cut -c1-150 | head
( time make -j"$(nproc)" server/wineserver dlls/ntdll/ntdll.so ) > land/build-wine.log 2>&1 && echo "wine patch build ok" || echo "wine patch build FAILED"
grep -n "warning\|error" land/build-wine.log | head -20; tail -6 land/build-wine.log
ls -la server/wineserver dlls/ntdll/ntdll.so || true

#!/bin/bash
# Packs what land/build.sh built into land-wine-kit.tar.gz: the changed Wine programs, the node wrapper, the
# wine-mono setup and an install script. The kit keeps this tree's layout so that the scripts find their files.
set -e
cd "$(dirname "$0")/.."
sha=$(git rev-parse HEAD 2>/dev/null || echo unknown)
k=land/kit-out/land-wine-kit; rm -rf land/kit-out; mkdir -p "$k/land/bin" "$k/land/out" "$k/dlls/appwiz.cpl"
cp -r land/out/x86_64-windows land/out/bin "$k/land/out/"
cp land/bin/winenode "$k/land/bin/"; cp land/setup-mono.sh "$k/land/"; cp dlls/appwiz.cpl/addons.c "$k/dlls/appwiz.cpl/"
cp COPYING.LIB "$k/"
cat > "$k/SOURCE.txt" <<TXT
These are programs of Wine 12.0-rc2 with land's changes, built from
https://github.com/Ataraxy-Labs/wine-land at commit $sha.
Wine is LGPL 2.1 or later (COPYING.LIB). The source of every file here is in that repository.
TXT
cat > "$k/install.sh" <<'SH'
#!/bin/sh
# install.sh WINE_DIR : lays land's Wine programs over those of a stock Wine 12.0-rc2 build in WINE_DIR, and puts
# winenode on the PATH of a GitHub Actions job. Wine looks in its own module folder first, so ours go in front of it.
set -e
here=$(cd "$(dirname "$0")" && pwd); wine_dir=${1:?usage: install.sh /path/to/the/wine/build}
d="$wine_dir/lib/wine/x86_64-windows"
[ -d "$d" ] || { echo "install.sh: $d is not there" >&2; exit 1; }
sudo mount -t overlay overlay -o "lowerdir=$here/land/out/x86_64-windows:$d" "$d"
cmp -s "$d/sc.exe" "$here/land/out/x86_64-windows/sc.exe" || { echo "install.sh: our programs are not in front" >&2; exit 1; }
[ -z "$GITHUB_PATH" ] || echo "$here/land/bin" >> "$GITHUB_PATH"
echo "land's Wine programs are in place: $(ls "$here/land/out/x86_64-windows" | tr '\n' ' ')"
SH
chmod +x "$k/install.sh" "$k/land/bin/winenode" "$k/land/setup-mono.sh"
tar -czf land/kit-out/land-wine-kit.tar.gz -C land/kit-out land-wine-kit
ls -la land/kit-out/land-wine-kit.tar.gz; tar -tzf land/kit-out/land-wine-kit.tar.gz | head -20

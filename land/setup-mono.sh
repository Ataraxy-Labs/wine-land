#!/bin/bash
# Installs wine-mono (Wine's open source .NET Framework runtime) into the current WINEPREFIX, so that .NET Framework
# 4.x programs run. The version and its sha256 are read from this tree (dlls/appwiz.cpl/addons.c), so the runtime
# always matches the Wine it is installed into. A second run does nothing.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
src="$here/../dlls/appwiz.cpl/addons.c"
ver=$(sed -n 's/^#define MONO_VERSION "\(.*\)"/\1/p' "$src")
sha=$(awk '/#define MONO_ARCH "x86"/{f=1;next} f&&/#define MONO_SHA/{gsub(/"/,"",$3);print $3;exit}' "$src")
[[ "$ver" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$sha" =~ ^[0-9a-f]{64}$ ]] || { echo "setup-mono: cannot read MONO_VERSION and MONO_SHA from $src"; exit 1; }

prefix="${WINEPREFIX:-$HOME/.wine}"
monodir="$prefix/drive_c/windows/mono/mono-2.0"
stamp="$prefix/drive_c/windows/mono/land-mono-version"
name="wine-mono-$ver-x86.msi"
url="https://dl.winehq.org/wine/wine-mono/$ver/$name"
cache="${XDG_CACHE_HOME:-$HOME/.cache}/wine"   # Wine itself looks for the file here
msi="$cache/$name"

now() { date +%s.%N; }
since() { awk -v a="$1" -v b="$(now)" 'BEGIN{printf "%.1f", b-a}'; }
sha256() { if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }
# uninstaller --list writes to stderr
listed() { local l; l=$(wine uninstaller --list 2>&1 | tr -d '\r' || true); grep -q 'Wine Mono' <<<"$l"; }

if [ -d "$monodir" ] && [ "$(cat "$stamp" 2>/dev/null)" = "$ver" ]; then
  echo "setup-mono: wine-mono $ver is already installed in $prefix, nothing to do"; exit 0
fi
if [ -d "$monodir" ] && listed; then
  echo "setup-mono: a Wine Mono is already installed in $prefix (not by this script, version not checked), nothing to do"; exit 0
fi

mkdir -p "$cache"
t0=$(now)
if [ -f "$msi" ] && [ "$(sha256 "$msi")" = "$sha" ]; then
  echo "setup-mono: using cached $msi"
else
  curl -fsSL --retry 3 -o "$msi.part" "$url"
  got=$(sha256 "$msi.part")
  if [ "$got" != "$sha" ]; then
    rm -f "$msi.part"; echo "setup-mono: sha256 of $url is $got, addons.c wants $sha"; exit 1
  fi
  mv "$msi.part" "$msi"
fi
dl=$(since "$t0")
mb=$(( $(wc -c < "$msi") / 1048576 ))
echo "setup-mono: $name sha256 $sha ok (${mb} MB, got in $dl s)"

# The MSI's last step (CREATELINKS) makes Windows symlinks, which Wine keeps in a "user." extended attribute, and hard
# links. A prefix on a filesystem that cannot do both (an overlay over tmpfs on some kernels) fails there with 1603.
# Then windows\mono is put in a directory next to the prefix that can, and the prefix gets a symlink to it.
can_link() {   # can_link DIR: user xattrs and hard links both work in DIR
  local f="$1/.land-probe-$$" r=0
  : > "$f" || return 1
  ln "$f" "$f.2" 2>/dev/null || r=1
  if command -v python3 >/dev/null; then python3 -c 'import os,sys; os.setxattr(sys.argv[1], "user.land", b"1")' "$f" 2>/dev/null || r=1
  elif command -v setfattr >/dev/null; then setfattr -n user.land -v 1 "$f" 2>/dev/null || r=1; fi
  rm -f "$f" "$f.2"; return $r
}
store="${SETUP_MONO_STORE:-$prefix-mono}"
if [ ! -e "$prefix/drive_c/windows/mono" ] && [ ! -L "$prefix/drive_c/windows/mono" ] && ! can_link "$prefix/drive_c/windows"; then
  mkdir -p "$store"
  can_link "$store" || { echo "setup-mono: neither $prefix nor $store can hold user xattrs and hard links; set SETUP_MONO_STORE to a directory that can"; exit 1; }
  ln -s "$store" "$prefix/drive_c/windows/mono"
  echo "setup-mono: $prefix cannot hold user xattrs ($(df --output=fstype "$prefix" 2>/dev/null | tail -1)), so windows/mono is a symlink to $store ($(df --output=fstype "$store" 2>/dev/null | tail -1))"
fi
size() { du -skc "$prefix" "$store" 2>/dev/null | tail -1 | cut -f1; }
before=$(size)
t1=$(now)
log=$(mktemp -d)
wmsi=$(winepath -w "$msi" | tr -d '\r')
rc=0; WINEDEBUG=err+all,fixme-all wine msiexec /i "$wmsi" /qn /l*v "$(winepath -w "$log/msi.log" | tr -d '\r')" 2> "$log/wine.err" || rc=$?
inst=$(since "$t1")
timeout 60 wineserver -w || true   # let the prefix settle so its size on disk is the real one
if [ $rc -ne 0 ]; then
  echo "setup-mono: msiexec /i $wmsi /qn failed, rc=$rc (msi errors come as the code modulo 256: 67 is 1603)"
  df -h "$prefix" | tail -1
  echo "-- wine said:"; tail -15 "$log/wine.err"
  echo "-- msi log:"; iconv -f UTF-16 -t UTF-8 "$log/msi.log" 2>/dev/null | tr -d '\r' > "$log/msi.txt" || tr -d '\0\r' < "$log/msi.log" > "$log/msi.txt"
  grep -n -i -B3 -A2 -E 'return value 3|error|fail' "$log/msi.txt" | tail -40; tail -5 "$log/msi.txt"
  exit 1
fi
rm -rf "$log"
[ -d "$monodir" ] || { echo "setup-mono: $monodir is missing after the install"; exit 1; }
listed || { echo "setup-mono: 'wine uninstaller --list' does not show Wine Mono after the install"; exit 1; }
echo "$ver" > "$stamp"
after=$(size)
echo "setup-mono: installed wine-mono $ver: msiexec took $inst s, download $dl s, total $(since "$t0") s, prefix grew by $(( (after - before) / 1024 )) MB (windows/mono is $(du -skL "$prefix/drive_c/windows/mono" | cut -f1 | awk '{printf "%d", $1/1024}') MB)"

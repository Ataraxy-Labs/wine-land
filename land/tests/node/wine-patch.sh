# Run by hand from the top of the tree (bash land/tests/node/wine-patch.sh), after land/build.sh. Not one of the tests.
# Tries this tree's server/ and dlls/ntdll/unix/ on node.exe with no winenode: builds wineserver and ntdll.so
# (seconds, the tree is already configured), puts them in a copy of the stock Wine build, and pipes node there.
. land/tests/node/get-node.sh
B=$(dirname "$(dirname "$(command -v wine)")"); W=${TMPDIR:-/tmp}/land-wine-patched; T=$(mktemp -d); fail=0
make -j"$(nproc)" server/wineserver dlls/ntdll/ntdll.so > land/build-wine.log 2>&1 || { tail -20 land/build-wine.log; exit 1; }
wineserver -k; sleep 1
# a real copy: with links into the stock build, Wine finds its way back to the stock ntdll.so
rm -rf "$W"; cp -a "$B" "$W"
ns=$W/lib/wine/x86_64-unix/ntdll.so; ws=$(readlink -f "$W/bin/wineserver")
rm -f "$ns" "$ws"; cp dlls/ntdll/ntdll.so "$ns"; cp server/wineserver "$ws"
export PATH=$W/bin:$PATH
echo "wine is $(command -v wine), $(wine --version 2>&1)"
is() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1: got [$2], wanted [$3]"; fail=1; fi; }
x86_64-w64-mingw32-gcc -O2 -o "$T/probe.exe" land/tests/node/probe.c -lntdll
echo hi | wine "$T/probe.exe" "$T/rep" 2>&1 | cat; echo "--- probe, all three Unix pipes"; tr -d '\r' < "$T/rep"
for v in v20.18.0 v18.20.4 v22.11.0; do
  N=$(get_node $v) || { echo "FAIL  $v: download"; fail=1; continue; }
  out=$(wine "$N" -p process.platform < /dev/null 2> "$T/e" | tr -d '\r'); is "$v stdout piped" "$out" win32
  out=$(wine "$N" -e "console.error('E'); console.log('O')" < /dev/null 2>&1 > "$T/o" | tr -d '\r'); is "$v stderr piped" "$out" E
  is "$v stdout a file meanwhile" "$(tr -d '\r' < "$T/o")" O
  n=$(wine "$N" -e "for (let i = 0; i < 20000; i++) console.log('line ' + i); process.exitCode = 3" < /dev/null | wc -l; echo "${PIPESTATUS[0]}")
  is "$v 20000 lines into wc -l, then exit code 3" "$(echo $n)" "20000 3"
  wine "$N" -e "setInterval(() => console.log('y'), 1)" < /dev/null 2> /dev/null | head -3 > "$T/o"; is "$v reader leaves early (head)" "$(tr -d '\r' < "$T/o" | tr '\n' ' ')" "y y y "
  # not fixed by this tree yet: reading a Unix pipe on stdin. Shown, not judged.
  out=$(echo "hello in" | timeout 20 wine "$N" -e "process.stdin.on('data', d => console.log('got ' + d))" 2>&1 | tr -d '\r' | grep -E "^got|code:|^Error|syscall" | tr '\n' ' ')
  echo "note  $v stdin piped and read: $out"
done
wineserver -k
exit $fail

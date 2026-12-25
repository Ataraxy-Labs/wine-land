# TEMPORARY: the stock Wine with this tree's patched wineserver and ntdll.so laid over it
. land/tests/node/get-node.sh
B=$(dirname "$(dirname "$(command -v wine)")"); W=/tmp/wp; T=$(mktemp -d)
echo "stock: $B"; ls "$B" "$B/bin" "$B/lib/wine" | tr '\n' ' '; echo
wineserver -k; sleep 1
rm -rf $W; mkdir -p $W; cp -as "$B/." $W/ 2>&1 | tail -2
rm -rf $W/bin; cp -aL "$B/bin" $W/bin
ls -la $W/lib/wine/x86_64-unix/ntdll.so $W/bin/wineserver server/wineserver dlls/ntdll/ntdll.so
rm -f $W/lib/wine/x86_64-unix/ntdll.so $W/bin/wineserver
cp dlls/ntdll/ntdll.so $W/lib/wine/x86_64-unix/ntdll.so; cp server/wineserver $W/bin/wineserver
export PATH=$W/bin:$PATH
echo "wine is $(command -v wine), $(wine --version 2>&1)"
x86_64-w64-mingw32-gcc -O2 -o "$T/probe.exe" land/tests/node/probe.c -lntdll
show() { echo "--- probe: $1"; tr -d '\r' < "$T/rep"; rm -f "$T/rep"; }
wine "$T/probe.exe" "$T/rep" < /dev/null 2> "$T/err" | cat;  show "PATCHED stdin=/dev/null stdout=pipe stderr=file"; head -5 "$T/err"
echo hi | wine "$T/probe.exe" "$T/rep" > "$T/out";           show "PATCHED stdin=pipe stdout=file stderr=pipe"
N=$(get_node v20.18.0)
row() { printf '%-50s rc=%-3s out=[%s] err=[%s]\n' "$1" "$2" "$(tr -d '\r' < "$T/o" | head -c 60 | tr '\n' ' ')" "$(tr -d '\r' < "$T/e" | grep -m1 -E 'rror' | head -c 90)"; : > "$T/o"; : > "$T/e"; }
wine "$N" -p process.platform < /dev/null > "$T/o" 2> "$T/e"; row "in=null out=file err=file" $?
wine "$N" -p process.platform < /dev/null 2> "$T/e" | cat > "$T/o"; row "in=null out=PIPE err=file" "${PIPESTATUS[0]}"
wine "$N" -e "console.error('E'); console.log('O')" < /dev/null 2>&1 > "$T/o" | cat > "$T/e"; row "in=null out=file err=PIPE" "${PIPESTATUS[0]}"
wine "$N" -e "for (let i = 0; i < 20000; i++) console.log('line ' + i); process.exitCode = 3" < /dev/null 2> "$T/e" | wc -l > "$T/o"; row "20000 lines into wc -l, exit 3" "${PIPESTATUS[0]}"
echo hi | wine "$N" -p process.platform > "$T/o" 2> "$T/e"; row "in=PIPE (unused) out=file" $?
echo hi | timeout 20 wine "$N" -e "process.stdin.on('data', d => console.log('got ' + d))" > "$T/o" 2> "$T/e"; row "in=PIPE (read) out=file" $?
echo "console.log(6*7)" | timeout 20 wine "$N" - > "$T/o" 2> "$T/e"; row "in=PIPE (script on stdin)" $?
for v in v18.20.4 v22.11.0; do M=$(get_node $v); wine "$M" -p process.platform < /dev/null 2> "$T/e" | cat > "$T/o"; row "$v in=null out=PIPE err=file" "${PIPESTATUS[0]}"; done
wineserver -k
exit 1

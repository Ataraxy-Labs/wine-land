# Run by hand from the top of the tree (bash land/tests/node/diag.sh), after land/build.sh. Not one of the tests.
# Prints what Wine tells a program about each kind of standard handle, and under which of them node.exe starts
# without land/bin/winenode. It is how the reason for land/stdiopipe was found.
. land/tests/node/get-node.sh
T=$(mktemp -d); here=$PWD
x86_64-w64-mingw32-gcc -O2 -o "$T/probe.exe" land/tests/node/probe.c -lntdll || echo "probe build failed"
show() { echo "--- probe: $1"; tr -d '\r' < "$T/rep"; rm -f "$T/rep"; }
wine "$T/probe.exe" "$T/rep" < /dev/null 2> "$T/err" | cat;            show "stdin=/dev/null stdout=pipe stderr=file"
echo hi | wine "$T/probe.exe" "$T/rep" > "$T/out";                     show "stdin=pipe stdout=file stderr=pipe(inherited)"
wine "$T/probe.exe" "$T/rep" < "$T/out" > "$T/out2" 2>&1;              show "stdin=file stdout=file stderr=file"
script -qefc "wine $T/probe.exe $T/rep" /dev/null > "$T/pty" 2>&1;     show "all three a pseudo-terminal (script)"
wine land/out/bin/stdiopipe.exe "$T/probe.exe" "$T/rep" < /dev/null 2> "$T/err" | cat; show "through stdiopipe: stdin=/dev/null stdout=pipe stderr=file"
echo hi | wine land/out/bin/stdiopipe.exe "$T/probe.exe" "$T/rep" 2>&1 | cat; show "through stdiopipe: all three pipes"

N=$(get_node v20.18.0) || { echo "no node"; exit 1; }
row() { printf '%-58s rc=%-3s out=[%s] err=[%s]\n' "$1" "$2" "$(tr -d '\r' < "$T/o" | head -c 60 | tr '\n' ' ')" "$(tr -d '\r' < "$T/e" | grep -m1 -E 'Error|rror:' | head -c 70)"; : > "$T/o"; : > "$T/e"; }
echo "--- node v20.18.0, stock wine"
wine "$N" -p process.platform < /dev/null > "$T/o" 2> "$T/e"; row "in=null out=file err=file" $?
wine "$N" -p process.platform < /dev/null 2> "$T/e" | cat > "$T/o"; row "in=null out=PIPE err=file" "${PIPESTATUS[0]}"
wine "$N" -p process.platform < /dev/null 2>&1 > "$T/o" | cat > "$T/e"; row "in=null out=file err=PIPE (stderr unused)" "${PIPESTATUS[0]}"
wine "$N" -e "console.error('E'); console.log('O')" < /dev/null 2>&1 > "$T/o" | cat > "$T/e"; row "in=null out=file err=PIPE (stderr written)" "${PIPESTATUS[0]}"
echo hi | wine "$N" -p process.platform > "$T/o" 2> "$T/e"; row "in=PIPE out=file err=file (stdin unused)" $?
echo hi | wine "$N" -e "process.stdin.on('data', d => console.log('got ' + d))" > "$T/o" 2> "$T/e"; row "in=PIPE out=file err=file (stdin read)" $?
echo "console.log(6*7)" | wine "$N" - > "$T/o" 2> "$T/e"; row "in=PIPE out=file err=file (script on stdin)" $?
echo "console.log(6*7)" > "$T/s.js"; wine "$N" - < "$T/s.js" > "$T/o" 2> "$T/e"; row "in=FILE out=file err=file (script on stdin)" $?
script -qefc "wine $N -p process.platform" /dev/null > "$T/o" 2> "$T/e" < /dev/null; row "all pseudo-terminal (script)" $?
for v in v18.20.4 v22.11.0; do
  M=$(get_node $v) || continue
  echo "--- node $v, stock wine"
  wine "$M" -p process.platform < /dev/null > "$T/o" 2> "$T/e"; row "in=null out=file err=file" $?
  wine "$M" -p process.platform < /dev/null 2> "$T/e" | cat > "$T/o"; row "in=null out=PIPE err=file" "${PIPESTATUS[0]}"
done

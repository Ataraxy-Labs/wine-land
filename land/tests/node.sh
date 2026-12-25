# node.exe runs under Wine with its output and input piped, when started through land/bin/winenode
. land/tests/node/get-node.sh
T=$(mktemp -d); fail=0
ok() { echo "ok    $1"; }
bad() { echo "FAIL  $1"; fail=1; }
is() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1: got [$2], wanted [$3]"; fi; }
cat > "$T/app.js" <<'JS'
const os = require('os');
console.log('script ' + process.argv.slice(2).join(',') + ' ' + os.platform());
console.error('to stderr');
for (let i = 0; i < 20000; i++) console.log('line ' + i);
process.exitCode = 0;
JS
echo "node.exe v20.18.0, v18.20.4 and v22.11.0 through land/bin/winenode: stdout, stderr and stdin piped, exit codes"
for v in v20.18.0 v18.20.4 v22.11.0; do
  export WINENODE_EXE=$(get_node $v) || { bad "$v: download"; continue; }
  echo "== node $v"
  out=$(land/bin/winenode -p process.platform 2> "$T/err" | tr -d '\r'); is "$v process.platform, stdout piped" "$out" win32
  [ -s "$T/err" ] && { echo "      stderr: $(head -3 "$T/err")"; }
  out=$(land/bin/winenode -p process.version | tr -d '\r'); is "$v process.version" "$out" "$v"
  land/bin/winenode -e "process.exit(3)"; is "$v process.exit(3)" $? 3
  land/bin/winenode -e "console.log('bye'); process.exit(3)" | grep -q bye; is "$v exit code through a pipe" "${PIPESTATUS[0]}" 3
  land/bin/winenode "$T/app.js" a "b c" > "$T/out" 2> "$T/err"; is "$v script file exit code" $? 0
  is "$v script file first line" "$(head -1 "$T/out" | tr -d '\r')" "script a,b c win32"
  is "$v script file, every line arrives" "$(tr -d '\r' < "$T/out" | wc -l | tr -d ' ')" 20001
  is "$v stderr is kept apart" "$(tr -d '\r' < "$T/err")" "to stderr"
  n=$(land/bin/winenode "$T/app.js" 2> /dev/null | grep -c '^line 1999[0-9]'); is "$v piped into grep" "$n" 10
  out=$(land/bin/winenode "$T/app.js" 2>&1 > /dev/null | tr -d '\r'); is "$v stderr piped, stdout not" "$out" "to stderr"
  out=$(echo "hello in" | land/bin/winenode -e "process.stdin.on('data', d => process.stdout.write('got ' + d))" | tr -d '\r'); is "$v stdin piped" "$out" "got hello in"
  out=$(echo "console.log(6*7)" | land/bin/winenode - | tr -d '\r'); is "$v script on stdin" "$out" 42
  land/bin/winenode -e "throw new Error('boom')" > /dev/null 2> "$T/err"; is "$v uncaught error exit code" $? 1
  grep -q "Error: boom" "$T/err" && ok "$v uncaught error on stderr" || bad "$v uncaught error on stderr: $(head -2 "$T/err")"
  land/bin/winenode -e "setInterval(() => console.log('y'), 1)" | head -3 > "$T/out"; is "$v reader leaves early (head)" "$(tr -d '\r' < "$T/out" | tr '\n' ' ')" "y y y "
done
exit $fail

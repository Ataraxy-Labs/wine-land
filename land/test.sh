#!/bin/bash
# Runs each test in land/tests/*.sh with this tree's programs laid over the stock Wine build, and says which passed
# (with the first line the test printed). WINEDLLPATH only adds programs the stock build lacks: Wine looks in its own
# module directory first, so the workflow mounts land/out over that directory to replace the ones it has.
# A test is a shell file that exits 0 when the thing it tries works. It gets 120 seconds, or what a line
# "# land-timeout: N" in it says. A failing test shows its last 24 lines.
# A test that prints a line starting with "---- " shows what follows it instead, also when it passes.
cd "$(dirname "$0")/.."
export WINEDEBUG=-all WINEDLLPATH="$PWD/land/out"
fail=0
for t in land/tests/*.sh; do
  secs=$(sed -n 's/^# land-timeout: *\([0-9][0-9]*\).*/\1/p' "$t" | head -1)
  out=$(timeout "${secs:-120}" bash "$t" 2>&1 < /dev/null); rc=$?
  out=$(printf '%s\n' "$out" | tr -d '\r')
  if [ $rc -eq 0 ]; then
    echo "PASS  $(basename "$t" .sh)  $(printf '%s\n' "$out" | head -1 | cut -c1-200)"
    printf '%s\n' "$out" | sed -n '/^---- /,$p' | sed 's/^/      /'
  else
    echo "FAIL  $(basename "$t" .sh)  rc=$rc"
    if printf '%s\n' "$out" | grep -q '^---- '; then printf '%s\n' "$out" | sed -n '/^---- /,$p' | sed 's/^/      /'
    else printf '%s\n' "$out" | tail -24 | sed 's/^/      /'; fi
    fail=1
  fi
done
exit $fail

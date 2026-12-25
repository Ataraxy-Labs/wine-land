#!/bin/bash
# Runs each test in land/tests/*.sh with this tree's programs laid over the stock Wine build, and says which passed
# (with the first line the test printed). WINEDLLPATH only adds programs the stock build lacks: Wine looks in its own
# module directory first, so the workflow mounts land/out over that directory to replace the ones it has.
# A test is a shell file that exits 0 when the thing it tries works.
cd "$(dirname "$0")/.."
export WINEDEBUG=-all WINEDLLPATH="$PWD/land/out"
fail=0
for t in land/tests/*.sh; do
  out=$(timeout 120 bash "$t" 2>&1 < /dev/null); rc=$?
  if [ $rc -eq 0 ]; then echo "PASS  $(basename "$t" .sh)  $(printf '%s\n' "$out" | tr -d '\r' | head -1 | cut -c1-200)"; else echo "FAIL  $(basename "$t" .sh)  rc=$rc"; printf '%s\n' "$out" | tr -d '\r' | tail -90 | sed 's/^/      /'; fail=1; fi
done
exit $fail

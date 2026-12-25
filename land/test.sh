#!/bin/bash
# Runs each test in land/tests/*.sh with this tree's programs laid over the stock Wine build, and says which passed.
# A test is a shell file that exits 0 when the thing it tries works.
cd "$(dirname "$0")/.."
export WINEDEBUG=-all WINEDLLPATH="$PWD/land/out"
fail=0
for t in land/tests/*.sh; do
  out=$(timeout 120 bash "$t" 2>&1 < /dev/null); rc=$?
  if [ $rc -eq 0 ]; then echo "PASS  $(basename "$t" .sh)"; else echo "FAIL  $(basename "$t" .sh)  rc=$rc"; printf '%s\n' "$out" | tr -d '\r' | tail -200 | sed 's/^/      /'; fail=1; fi
done
exit $fail

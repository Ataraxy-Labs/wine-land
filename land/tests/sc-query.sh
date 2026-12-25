# sc query lists services, and sc query, queryex and qc NAME ask about one
sc() { out=$(wine sc "$@" 2>&1); rc=$?; out=$(printf '%s\n' "$out" | tr -d '\r'); }
names() { printf '%s\n' "$out" | sed -n 's/^SERVICE_NAME: //p'; }

sc query type= service state= all; all=$out; n=$(names | wc -l)
echo "sc query type= service state= all -> rc=$rc, $n services:" $(names)
printf '%s\n' "$all" | grep DIAG
[ $rc -eq 0 ] || exit 1
[ "$n" -ge 3 ] || exit 1
[ "$(printf '%s\n' "$all" | grep -c '^DISPLAY_NAME: ')" -eq "$n" ] || exit 1
[ "$(printf '%s\n' "$all" | grep -c 'STATE  *: [1-7]  [A-Z_]')" -eq "$n" ] || exit 1

# the default lists only what runs: a list that is not empty and has no stopped service in it
sc query; run=$out; r=$(names | wc -l); one=$(names | head -1)
echo "sc query -> rc=$rc, $r services:" $(names)
printf '%s\n' "$run" | grep DIAG
[ $rc -eq 0 ] && [ "$r" -ge 1 ] && [ "$r" -le "$n" ] || exit 1
[ "$(printf '%s\n' "$run" | grep -c 'STATE  *: 4  RUNNING')" -eq "$r" ] || exit 1

sc query "$one"; echo "sc query $one -> rc=$rc:" $(printf '%s\n' "$out" | grep -E 'SERVICE_NAME|STATE|PID')
[ $rc -eq 0 ] || exit 1
printf '%s\n' "$out" | grep -q "^SERVICE_NAME: $one$" || exit 1
printf '%s\n' "$out" | grep -q 'STATE  *: 4  RUNNING' || exit 1
printf '%s\n' "$out" | grep -q 'PID' && exit 1

sc queryex "$one"; echo "sc queryex $one -> rc=$rc:" $(printf '%s\n' "$out" | grep -E 'SERVICE_NAME|STATE|PID')
[ $rc -eq 0 ] || exit 1
printf '%s\n' "$out" | grep -q "^SERVICE_NAME: $one$" || exit 1
printf '%s\n' "$out" | grep -q 'PID  *: [1-9][0-9]*$' || exit 1

sc qc "$one"; echo "sc qc $one -> rc=$rc"; printf '%s\n' "$out" | grep ' : '
[ $rc -eq 0 ] || exit 1
printf '%s\n' "$out" | grep -q "^SERVICE_NAME: $one$" || exit 1
printf '%s\n' "$out" | grep -q 'START_TYPE  *: [0-4]  *[A-Z_]' || exit 1
printf '%s\n' "$out" | grep -q 'BINARY_PATH_NAME  *: .' || exit 1
printf '%s\n' "$out" | grep -q 'DISPLAY_NAME  *: ' || exit 1

# a service that does not exist is an error (1060)
sc query land-no-such-service; echo "sc query land-no-such-service -> rc=$rc"
[ $rc -ne 0 ] || exit 1
echo "DIAGNOSTIC RUN: failing on purpose so the lines above are shown"; exit 1

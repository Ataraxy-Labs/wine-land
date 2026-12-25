# sc query lists services, and sc query, queryex and qc NAME ask about one
all=$(wine sc query type= service state= all 2>&1 | tr -d '\r'); rc=$?
n=$(echo "$all" | grep -c '^SERVICE_NAME: ')
echo "sc query type= service state= all -> rc=$rc, $n services"
echo "$all" | grep -E '^(DIAG|SERVICE_NAME|DISPLAY_NAME)|STATE' | head -30
run=$(wine sc query 2>&1 | tr -d '\r'); rrc=$?
echo "sc query -> rc=$rrc, $(echo "$run" | grep -c '^SERVICE_NAME: ') services"
echo "$run" | head -24
set -e
[ $rc -eq 0 ] && [ $rrc -eq 0 ]
[ "$n" -ge 3 ]
[ "$(echo "$all" | grep -c '^DISPLAY_NAME: ')" -ge 3 ]
[ "$(echo "$all" | grep -c 'STATE  *: [1-7]  [A-Z_]')" -eq "$n" ]
# the default lists only what runs, so it is a smaller, non-empty list with no stopped service in it
echo "$run" | grep -q '^SERVICE_NAME: '
echo "$run" | grep -q 'STATE  *: 4  RUNNING'
! echo "$run" | grep -q 'STOPPED'
[ "$(echo "$run" | grep -c '^SERVICE_NAME: ')" -le "$n" ]
one=$(echo "$run" | sed -n 's/^SERVICE_NAME: //p' | head -1)
q=$(wine sc query "$one" 2>&1 | tr -d '\r'); echo "$q"
echo "$q" | grep -q "^SERVICE_NAME: $one$"
echo "$q" | grep -q 'STATE  *: 4  RUNNING'
! echo "$q" | grep -q 'PID'
qx=$(wine sc queryex "$one" 2>&1 | tr -d '\r'); echo "$qx"
echo "$qx" | grep -q "^SERVICE_NAME: $one$"
echo "$qx" | grep -q 'PID  *: [1-9][0-9]*$'
qc=$(wine sc qc "$one" 2>&1 | tr -d '\r'); echo "$qc"
echo "$qc" | grep -q "^SERVICE_NAME: $one$"
echo "$qc" | grep -q 'START_TYPE  *: [0-4]  *[A-Z_]'
echo "$qc" | grep -q 'BINARY_PATH_NAME  *: .'
echo "$qc" | grep -q 'DISPLAY_NAME  *: '
# a service that does not exist is an error (1060)
if wine sc query land-no-such-service > /dev/null 2>&1; then echo "sc query of a missing service succeeded"; exit 1; fi

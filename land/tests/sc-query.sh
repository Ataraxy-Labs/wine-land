# sc query lists services, and sc query NAME still asks about one
out=$(wine sc query type= service state= all 2>&1 | tr -d '\r'); rc=$?
echo "sc query type= service state= all -> rc=$rc, $(echo "$out" | grep -c '^SERVICE_NAME: ') services"
echo "$out" | head -12
echo "WINEDLLPATH=$WINEDLLPATH"; ls -la "$WINEDLLPATH/x86_64-windows/"
set -e
echo "$out" | grep -q "^SERVICE_NAME: "
echo "$out" | grep -q "STATE "
[ "$(echo "$out" | grep -c '^SERVICE_NAME: ')" -ge 3 ]
wine sc query | tr -d '\r' | grep -q "RUNNING"
one=$(echo "$out" | sed -n 's/^SERVICE_NAME: //p' | head -1)
wine sc query "$one" | tr -d '\r' | grep -q "SERVICE_NAME: $one"

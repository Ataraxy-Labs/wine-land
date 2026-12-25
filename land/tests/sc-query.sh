# sc query lists services, and sc query NAME still asks about one
set -e
out=$(wine sc query type= service state= all | tr -d '\r')
echo "$out" | grep -q "^SERVICE_NAME: "
echo "$out" | grep -q "STATE "
n=$(echo "$out" | grep -c "^SERVICE_NAME: ")
[ "$n" -ge 3 ]
wine sc query | tr -d '\r' | grep -q "RUNNING"
one=$(echo "$out" | sed -n 's/^SERVICE_NAME: //p' | head -1)
wine sc query "$one" | tr -d '\r' | grep -q "SERVICE_NAME: $one"

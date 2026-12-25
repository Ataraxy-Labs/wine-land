# powershell.exe hands the call to the host's pwsh: output, exit code, -File, stdin and for /f all come through
export POWERSHELL_TELEMETRY_OPTOUT=1 POWERSHELL_UPDATECHECK=Off
echo "host pwsh: $(command -v pwsh) $(pwsh -NoProfile -Command '$PSVersionTable.PSVersion.ToString()' 2>&1)"
bad=0
check() {  # check NAME WANT GOT
  if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "WRONG $1: wanted [$2] got [$3]"; bad=1; fi
}
d=$(mktemp -d /tmp/land-ps.XXXXXX); cd "$d"

# the powershell.exe that Wine loads has to be the one we built
mod=$(dirname "$(command -v wine)")/../lib/wine/x86_64-windows/powershell.exe
if cmp -s "$mod" "$WINEDLLPATH/x86_64-windows/powershell.exe"; then echo "ok    Wine's powershell.exe is ours"
else echo "WRONG $mod is not our build"; bad=1; fi
find /opt/wine ~/.wine/drive_c -iname 'powershell.exe' 2>/dev/null | sed 's/^/  found: /'

out=$(wine cmd /c powershell -Command "Write-Output bridged-ok" 2>&1 | tr -d '\r')
check "cmd /c powershell -Command" "bridged-ok" "$out"

wine cmd /c powershell -Command "exit 7" > /dev/null 2>&1; rc=$?
check "exit code through cmd /c" 7 $rc
wine powershell -NoProfile -Command "exit 3" > /dev/null 2>&1; rc=$?
check "exit code direct" 3 $rc

out=$(wine powershell -NoProfile -Command 'Write-Output "linux=$IsLinux"' 2>&1 | tr -d '\r')
check "it is Linux PowerShell" "linux=True" "$out"

out=$(echo 'Write-Output from-stdin' | wine powershell -NoProfile -Command - 2>&1 | tr -d '\r')
check "-Command - reads stdin" "from-stdin" "$out"

out=$(wine powershell -NoProfile -WindowStyle Hidden -Sta -Command "Write-Output no-window" 2>&1 | tr -d '\r')
check "-WindowStyle and -Sta are dropped" "no-window" "$out"

cat > args.ps1 <<'PS'
param($a, $b)
Write-Output "script a=$a b=$b"
exit 5
PS
sed 's/$/\r/' > t.bat <<'BAT'
@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0args.ps1" arg1 "two words"
echo file-errorlevel=%errorlevel%
powershell -NoProfile -ExecutionPolicy Bypass -File args.ps1 rel
powershell -Command "exit 7"
echo errorlevel=%errorlevel%
for /f "delims=" %%i in ('powershell -NoProfile -Command "Write-Output captured-value"') do set V=%%i
echo forf=%V%
echo Write-Output piped-in| powershell -NoProfile -Command -
powershell -NoProfile -Command "[Console]::Error.WriteLine('to-stderr'); Write-Output to-stdout" > both.txt 2>&1
set LAND_T=fromcmd
powershell -NoProfile -Command "Write-Output env=$env:LAND_T"
powershell -NoProfile -Command "[Console]::Error.WriteLine('lost'); Write-Output kept" 2>nul
powershell -NoProfile -Command "Write-Output one; Write-Output two" | findstr two
BAT
out=$(wine cmd /c t.bat 2>&1 | tr -d '\r')
echo "$out" | sed 's/^/  bat: /'
has() { if echo "$out" | grep -qxF -- "$2"; then echo "ok    $1"; else echo "WRONG $1: no line [$2]"; bad=1; fi; }
has "-File with a Windows path and arguments" "script a=arg1 b=two words"
has "-File exit code in a batch file" "file-errorlevel=5"
has "-File with a relative path" "script a=rel b="
has "errorlevel in a batch file" "errorlevel=7"
has "for /f captures the output" "forf=captured-value"
has "a pipe into -Command -" "piped-in"
has "a variable set in the batch file" "env=fromcmd"
has "2>nul keeps stdout" "kept"
if echo "$out" | grep -q lost; then echo "WRONG 2>nul let stderr through"; bad=1; else echo "ok    2>nul drops stderr"; fi
has "a pipe out of powershell" "two"
check "2>&1 into a file" "to-stderr to-stdout" "$(tr -d '\r' < both.txt | sort | tr '\n' ' ' | sed 's/ $//')"

out=$(LAND_PWSH=/nonexistent/pwsh wine powershell -Command "exit 7" 2>&1); rc=$?
check "no host pwsh: still returns 0" 0 "$rc"
case "$out" in *"not found on the host"*) echo "ok    no host pwsh: says so";; *) echo "WRONG no host pwsh: got [$out]"; bad=1;; esac

ls "$(winepath -u "$(wine cmd /c echo %TEMP% | tr -d '\r')" 2>/dev/null)" 2>/dev/null | grep -c '^psh' | sed 's/^/leftover status files: /'
cd /; rm -rf "$d"
exit $bad

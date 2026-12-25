# chcp works with no console (output piped, as in a CI job): a valid code page is set, an invalid one is refused
out=$(wine cmd /c chcp 65001 2>&1 | tr -d '\r'; exit ${PIPESTATUS[0]}); rc1=$?
echo "chcp 65001 -> rc=$rc1, $out"
out437=$(wine cmd /c chcp 437 2>&1 | tr -d '\r'; exit ${PIPESTATUS[0]}); rc2=$?
echo "chcp 437 -> rc=$rc2, $out437"
bad=$(wine cmd /c chcp 99999 2>&1 | tr -d '\r'; exit ${PIPESTATUS[0]}); rc3=$?
echo "chcp 99999 -> rc=$rc3, $bad"
cur=$(wine cmd /c chcp 2>&1 | tr -d '\r'; exit ${PIPESTATUS[0]}); rc4=$?
echo "chcp -> rc=$rc4, $cur"
dir=$(mktemp -d)
printf '@echo off\r\nchcp 65001 > nul\r\nif errorlevel 1 exit /b 1\r\necho ok\r\n' > "$dir/utf8.bat"
bat=$(cd "$dir" && wine cmd /c utf8.bat 2>&1 | tr -d '\r'; exit ${PIPESTATUS[0]}); rc5=$?
echo "utf8.bat -> rc=$rc5, $bat"
rm -rf "$dir"
set -e
[ $rc1 -eq 0 ]; echo "$out" | grep -q "65001"
[ $rc2 -eq 0 ]; echo "$out437" | grep -q "437"
[ $rc3 -ne 0 ]; ! echo "$bad" | grep -q "99999"
[ $rc4 -eq 0 ]; echo "$cur" | grep -Eq "[0-9]+"
[ $rc5 -eq 0 ]; [ "$bat" = "ok" ]
exit 1 # diag

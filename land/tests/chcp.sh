# chcp works with no console (output piped, as in a CI job): a valid code page is set, an invalid one is refused
run() { wine cmd /c "$@" 2>&1 | tr -d '\r'; return "${PIPESTATUS[0]}"; }
utf8=$(run chcp 65001); rc1=$?
echo "chcp 65001 -> rc=$rc1, $utf8"
us=$(run chcp 437); rc2=$?
echo "chcp 437 -> rc=$rc2, $us"
bad=$(run chcp 99999); rc3=$?
echo "chcp 99999 -> rc=$rc3, $bad"
cur=$(run chcp); rc4=$?
echo "chcp -> rc=$rc4, $cur"
dir=$(mktemp -d)
printf '@echo off\r\nchcp 65001 > nul\r\nif errorlevel 1 exit /b 1\r\necho ok\r\n' > "$dir/utf8.bat"
bat=$(cd "$dir" && run utf8.bat); rc5=$?
echo "utf8.bat -> rc=$rc5, $bat"
rm -rf "$dir"
set -e
# the chcp.com that Wine loads is the one built from this tree
cmp "$(dirname "$(command -v wine)")/../lib/wine/x86_64-windows/chcp.com" "$WINEDLLPATH/x86_64-windows/chcp.com"
[ $rc1 -eq 0 ]; echo "$utf8" | grep -q "^Active code page: 65001$"
[ $rc2 -eq 0 ]; echo "$us" | grep -q "^Active code page: 437$"
[ $rc3 -ne 0 ]; echo "$bad" | grep -q "^Invalid code page$"
[ $rc4 -eq 0 ]; echo "$cur" | grep -q "^Active code page: [1-9][0-9]*$"
[ $rc5 -eq 0 ]; [ "$bat" = "ok" ]

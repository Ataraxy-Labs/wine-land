# chcp works with no console (output piped, as in a CI job): a valid code page is set, an invalid one is refused
#
# Wine looks in its own module directory before WINEDLLPATH, so a module in land/out never replaces a stock one
# of the same name. To run ours, take a copy without the "Wine builtin DLL" mark (at 0x40, after the DOS header)
# and start cmd in its directory: cmd looks there first and Wine then runs the file itself.
dir=$(mktemp -d)
cp "$WINEDLLPATH/x86_64-windows/chcp.com" "$dir/chcp.com"
printf '\0' | dd of="$dir/chcp.com" bs=1 seek=64 conv=notrunc 2> /dev/null
printf '@echo off\r\nchcp 65001 > nul\r\nif errorlevel 1 exit /b 1\r\necho ok\r\n' > "$dir/utf8.bat"
cd "$dir"
run() { wine cmd /c "$@" 2>&1 | tr -d '\r'; return "${PIPESTATUS[0]}"; }
utf8=$(run chcp 65001); rc1=$?
echo "chcp 65001 -> rc=$rc1, $utf8"
us=$(run chcp 437); rc2=$?
echo "chcp 437 -> rc=$rc2, $us"
bad=$(run chcp 99999); rc3=$?
echo "chcp 99999 -> rc=$rc3, $bad"
cur=$(run chcp); rc4=$?
echo "chcp -> rc=$rc4, $cur"
bat=$(run utf8.bat); rc5=$?
echo "utf8.bat -> rc=$rc5, $bat"
cd /; rm -rf "$dir"
set -e
[ $rc1 -eq 0 ]; echo "$utf8" | grep -q "^Active code page: 65001$"
[ $rc2 -eq 0 ]; echo "$us" | grep -q "^Active code page: 437$"
[ $rc3 -ne 0 ]; echo "$bad" | grep -q "^Invalid code page$"
[ $rc4 -eq 0 ]; echo "$cur" | grep -q "^Active code page: [1-9][0-9]*$"
[ $rc5 -eq 0 ]; [ "$bat" = "ok" ]
exit 1 # diag

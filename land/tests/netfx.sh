# land-timeout: 900
# .NET Framework 4.x programs run under Wine once wine-mono is installed.
# The first part must work: install wine-mono, build a .NET Framework program with mcs, run it, check what it prints
# and its exit code. The checks after it (WinForms, registry, https, nuget.exe) are tried and reported, and do not
# fail the test.
here=$(cd "$(dirname "$0")" && pwd); src="$here/netfx"; setup="$here/../setup-mono.sh"
work=$(mktemp -d); cd "$work"
lines=(); bad=0
say()  { lines+=("$1"); echo "$1"; }
must() { if [ "$2" = ok ]; then say "PASS $1"; else say "FAIL $1"; bad=1; fi; }   # fails the test
try()  { if [ "$2" = ok ]; then say "PASS $1"; else say "FAIL $1 (optional)"; fi; }
finish() { echo "---- netfx summary"; printf '%s\n' "${lines[@]}"; exit $bad; }
ok() { "$@" >/dev/null 2>&1 && echo ok || echo no; }
is_clr() {   # a PE file whose CLR header directory (the 15th) is set is a .NET assembly, not a native program
  python3 - "$1" <<'PY'
import struct, sys
d = open(sys.argv[1], 'rb').read()
pe = struct.unpack_from('<I', d, 0x3c)[0]
assert d[:2] == b'MZ' and d[pe:pe+4] == b'PE\0\0'
opt = pe + 24
magic = struct.unpack_from('<H', d, opt)[0]
rva, size = struct.unpack_from('<II', d, opt + (96 if magic == 0x10b else 112) + 14 * 8)
print("PE32" if magic == 0x10b else "PE32+", "CLR header rva=0x%x size=%d" % (rva, size))
sys.exit(0 if rva and size else 1)
PY
}

# 1. the compiler: mono's mcs, no Microsoft tools
t=$(date +%s)
if ! command -v mcs >/dev/null; then
  sudo apt-get install -y -qq --no-install-recommends mono-mcs >apt.log 2>&1 || { sudo apt-get update -qq >/dev/null 2>&1; sudo apt-get install -y -qq --no-install-recommends mono-mcs >apt.log 2>&1; } || tail -5 apt.log
fi
say "INFO mcs: $(mcs --version 2>&1 | head -1) (apt took $(( $(date +%s) - t )) s)"
mcs -nologo -out:hello.exe "$src/hello.cs" 2>&1 | tail -5
must "build hello.exe with mcs" "$(ok test -s hello.exe)"
[ -s hello.exe ] || finish
say "INFO hello.exe: $(is_clr hello.exe 2>&1 | tail -1); $(file -b hello.exe 2>/dev/null)"
must "hello.exe is a CLR assembly, not a native program" "$(ok is_clr hello.exe)"

# what happens before wine-mono is there (only told, not judged)
if [ ! -d "${WINEPREFIX:-$HOME/.wine}/drive_c/windows/mono" ]; then
  out=$(timeout 60 wine hello.exe 2>&1 | tr -d '\r'); rc=${PIPESTATUS[0]}
  say "INFO before setup-mono: wine hello.exe -> rc=$rc, $(echo "$out" | grep -c '^CLR=') CLR lines, said: $(echo "$out" | head -2 | tr '\n' ' ' | cut -c1-120)"
  say "INFO wine works at all: $(wine --version) cmd says '$(wine cmd /c echo hi 2>&1 | tr -d '\r')' winepath says '$(winepath -w "$work" 2>&1 | tr -d '\r')' TMPDIR=$work"
fi

# 2. wine-mono
probe() { f="$1/.probe$$"; : > "$f" 2>/dev/null || { echo "$1:unwritable"; return; }; x=no; l=no
  python3 -c 'import os,sys; os.setxattr(sys.argv[1], "user.land", b"1")' "$f" 2>/dev/null && x=yes; ln "$f" "$f.2" 2>/dev/null && l=yes; rm -f "$f" "$f.2"
  echo "$1($(df --output=fstype "$1" | tail -1)):xattr=$x,link=$l"; }
say "INFO kernel $(uname -r); $(probe "${WINEPREFIX:-$HOME/.wine}/drive_c/windows") $(probe /opt/wine-rw) $(probe "$HOME") $(probe /tmp)"
out=$(bash "$setup" 2>&1); rc=$?; echo "$out"
say "INFO $(echo "$out" | grep 'symlink to' | tail -1)"
say "INFO $(echo "$out" | grep '^setup-mono: .*sha256' | tail -1)"
say "INFO $(echo "$out" | tail -1)"
must "setup-mono.sh installs wine-mono" "$([ $rc -eq 0 ] && echo ok)"
[ $rc -eq 0 ] || { lines+=("$(echo "$out" | cut -c1-300)"); finish; }
say "INFO uninstaller --list: $(wine uninstaller --list 2>/dev/null | tr -d '\r' | grep -i mono | tr '\n' ';')"
t=$(date +%s.%N); out=$(bash "$setup" 2>&1); rc=$?
must "setup-mono.sh a second time does nothing ($(awk -v a="$t" -v b="$(date +%s.%N)" 'BEGIN{printf "%.2f", b-a}') s): $out" "$([ $rc -eq 0 ] && echo "$out" | grep -q 'nothing to do' && echo ok)"

# 3. the program
t=$(date +%s.%N)
out=$(timeout 120 wine hello.exe alpha "two words" 2>&1 | tr -d '\r'); rc=${PIPESTATUS[0]}
echo "$out"
say "INFO wine hello.exe took $(awk -v a="$t" -v b="$(date +%s.%N)" 'BEGIN{printf "%.1f", b-a}') s: $(echo "$out" | grep -E '^(CLR|OS|BITS|RUNTIME)=' | tr '\n' ' ')"
must "hello.exe exit code is 42 (got $rc)" "$([ "$rc" = 42 ] && echo ok)"
has() { echo "$out" | grep -qE "$1" && echo ok; }
must "CLR version is 4.0.30319.x" "$(has '^CLR=4\.0\.30319\.[0-9]+$')"
must "OSVersion is Windows NT" "$(has '^OS=Microsoft Windows NT [0-9]+\.[0-9]+\.[0-9]+')"
must "runtime is Mono" "$(has '^RUNTIME=Mono ')"
must "arguments arrive" "$(has '^ARGS=alpha\|two words$')"
must "string formatting" "$(has '^FORMAT=1,234,567\.89\|BEEF\|   pad\|2026-12-25$')"
must "List<T>" "$(has '^LIST=count=10 sum=385 evens=5 first=100$')"
must "file IO in the temp dir" "$(has '^FILE=bytes=19 lines=3 last_len=5 deleted=True$')"
must "Regex" "$(has '^REGEX=11\|3\|0\|x86\|a<1>b<2>c<3>$')"
[ $bad -eq 0 ] || finish

# 4. things tried and reported; none of them fails the test
# registry
mcs -nologo -out:registry.exe "$src/registry.cs" 2>&1 | tail -5
out=$(timeout 60 wine registry.exe 2>&1 | tr -d '\r'); rc=${PIPESTATUS[0]}; echo "$out"
regq() { wine reg query "$1" /v "$2" 2>/dev/null | tr -d '\r' | sed -n "s/^ *$2 *REG_[A-Z_]* *//p"; }
prod=$(regq 'HKLM\Software\Microsoft\Windows NT\CurrentVersion' ProductName)
ans=$(regq 'HKCU\Software\LandNetfx' answer)
say "INFO registry: $(echo "$out" | grep '^REG' | tr '\n' ' '); reg.exe sees ProductName='$prod' answer=$ans"
try "registry: read HKLM, write and read back HKCU, reg.exe agrees" "$([ "$rc" = 0 ] && [ -n "$prod" ] && echo "$out" | grep -qxF "REG_PRODUCT=$prod" && echo "$out" | grep -qx 'REG_RW=42|wine-mono|DWord' && [ "$ans" = 0x2a ] && echo ok)"
wine reg delete 'HKCU\Software\LandNetfx' /f >/dev/null 2>&1

# https
mcs -nologo -out:webclient.exe "$src/webclient.cs" 2>&1 | tail -5
out=$(timeout 90 wine webclient.exe https://example.com 2>&1 | tr -d '\r'); rc=${PIPESTATUS[0]}
say "INFO webclient https rc=$rc: $(echo "$out" | tail -2 | tr '\n' ' ' | cut -c1-400)"
try "WebClient fetches https://example.com" "$([ "$rc" = 0 ] && echo "$out" | grep -q 'title=Example Domain' && echo ok)"
if [ "$rc" != 0 ]; then
  out=$(timeout 90 wine webclient.exe http://example.com 2>&1 | tr -d '\r'); rc=${PIPESTATUS[0]}
  say "INFO webclient plain http rc=$rc: $(echo "$out" | tail -1 | cut -c1-300)"
fi

# nuget.exe
if curl -fsSL --retry 2 -o nuget.exe https://dist.nuget.org/win-x86-commandline/latest/nuget.exe; then
  t=$(date +%s.%N)
  out=$(timeout 120 wine nuget.exe help 2>&1 | tr -d '\r'); rc=${PIPESTATUS[0]}
  echo "$out" | head -8
  say "INFO nuget.exe ($(( $(wc -c < nuget.exe) / 1024 )) KB, $(is_clr nuget.exe 2>&1 | tail -1)) help -> rc=$rc in $(awk -v a="$t" -v b="$(date +%s.%N)" 'BEGIN{printf "%.1f", b-a}') s, $(echo "$out" | wc -l) lines, first: $(echo "$out" | grep -m1 . | cut -c1-80)"
  try "nuget.exe help" "$([ "$rc" = 0 ] && echo "$out" | grep -q '^NuGet Version: [0-9]' && echo "$out" | grep -q '^usage: NuGet' && echo ok)"
else
  try "nuget.exe help (download failed)" no
fi

# WinForms window on a virtual X display
t=$(date +%s)
sudo apt-get install -y -qq --no-install-recommends xvfb xauth x11-utils libmono-system-windows-forms4.0-cil \
  libx11-6 libxext6 libxrender1 libxrandr2 libxi6 libxcursor1 libxcomposite1 libxinerama1 libxfixes3 libfreetype6 libfontconfig1 >apt2.log 2>&1 || tail -5 apt2.log
say "INFO apt for xvfb and the WinForms reference assemblies took $(( $(date +%s) - t )) s"
mcs -nologo -out:winforms.exe -r:System.Windows.Forms.dll -r:System.Drawing.dll "$src/winforms.cs" 2>&1 | tail -5
if [ -s winforms.exe ] && command -v xvfb-run >/dev/null; then
  timeout 60 wineserver -w   # so wine starts again, this time with a display
  cat > wf.sh <<'WF'
timeout 90 wine winforms.exe > wf.out 2>&1 &
pid=$!
seen=no
for i in $(seq 1 60); do
  if xwininfo -root -tree 2>/dev/null | grep -q '"land netfx window"'; then seen=yes; xwininfo -root -tree | grep '"land netfx window"' | head -1 > wf.x; break; fi
  kill -0 $pid 2>/dev/null || break
  sleep 0.5
done
wait $pid; echo "rc=$? seen=$seen" > wf.rc
WF
  timeout 150 xvfb-run -a bash wf.sh > xvfb.log 2>&1
  tr -d '\r' < wf.out; cat wf.rc xvfb.log 2>/dev/null
  say "INFO winforms: $(cat wf.rc 2>/dev/null) program said: $(tr -d '\r' < wf.out | grep '^WINFORMS' | tr '\n' ';' | cut -c1-300) X server saw: $(sed 's/^ *//' wf.x 2>/dev/null | cut -c1-100)"
  try "WinForms window opens under xvfb" "$(grep -q 'rc=7 seen=yes' wf.rc 2>/dev/null && grep -q 'WINFORMS shown .*visible=True' wf.out && echo ok)"
else
  try "WinForms window opens under xvfb (could not build it or no xvfb-run)" no
fi
finish

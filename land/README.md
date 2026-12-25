# Wine, with land's fixes for CI jobs

This is Wine 12.0-rc2 (see the first commit) plus changes that make Windows programs behave in a CI job on a Linux
machine. Wine is LGPL 2.1 or later: anyone given a build of this tree is owed this source.

- `land/programs.txt` names the Wine programs we changed.
- `land/build.sh` builds just those, as Windows modules, into `land/out`.
- `land/test.sh` runs `land/tests/*.sh` with those modules laid over a stock Wine build. `WINEDLLPATH=land/out` is
  not enough for that: Wine looks in its own module directory first, so a program the stock build already has would
  still be the stock one. The workflow mounts `land/out` over that directory before the tests.
- `.github/workflows/land.yml` does both on a land machine for every push.
- `land/stdiopipe` and `land/bin/winenode` make Node run when its output is piped. Stock Wine hands a Windows
  program the Unix pipe itself, and Node (libuv) gives up on it with `Error: open EISDIR`. `winenode ARGS` starts
  `node.exe` with Windows pipes instead and copies the bytes; `stdiopipe.exe PROGRAM ARGS` does it for any program.
  `land/tests/node/diag.sh` prints the evidence.
  The fix in Wine itself is in `server/file.c` and `dlls/ntdll/unix/file.c` and covers output only. No test here
  builds it; `land/tests/node/wine-patch.sh` does, by hand: it builds `wineserver` and `ntdll.so` from this tree
  (seconds), puts them in a copy of the stock build and pipes Node there with no `winenode`.

A change to a program in `programs/` needs no rebuild of Wine. A change to `dlls/` or `server/` does, and is not set
up here yet.

## .NET Framework programs (wine-mono)

The stock prefix has no .NET runtime, so a .NET Framework 4.x program (one that needs `mscoree.dll`) exits with 255
and prints nothing. Programs that carry their own .NET 8 or 10 runtime never needed this.

`land/setup-mono.sh` installs wine-mono, Wine's open source .NET Framework runtime, into the current `WINEPREFIX`:

- It reads the version and sha256 from `dlls/appwiz.cpl/addons.c` (`MONO_VERSION` 11.3.0 for this Wine), downloads
  `wine-mono-11.3.0-x86.msi` from dl.winehq.org into `~/.cache/wine` and refuses a file whose sha256 differs.
- It runs `wine msiexec /i ... /qn`, then checks that `drive_c/windows/mono/mono-2.0` exists and that
  `wine uninstaller --list` shows Wine Mono.
- A second run sees its version stamp and does nothing (0.01 s).
- The MSI ends by making Windows symlinks, which Wine 12 keeps in a `user.WINEREPARSE` extended attribute. The CI
  prefix is an overlay over tmpfs, and on the runner's 6.1 kernel tmpfs has no `user.` attributes, so the plain
  install fails with msiexec exit code 67 (1603). The script tests for this first and, when the prefix cannot hold
  the attribute, makes `drive_c/windows/mono` a symlink to `<prefix>-mono` (`~/.wine-mono`, ext4 on the runner).

Measured on the land runner (8 vCPU, Ubuntu 24.04), two runs: msiexec took 5.6 s and 7.0 s, the 79 MB download
0.3 s, the whole script 13.6 s and 15.1 s (most of the rest is waiting for wineserver to go idle so the size can be
read). Disk grows by 314 MB, of which `windows/mono` is 227 MB. The download kept in `~/.cache/wine` is 79 MB more.

`land/tests/netfx.sh` installs `mono-mcs` with apt (10 to 13 s), builds the programs in `land/tests/netfx/` with
`mcs` and runs them. The whole test takes about 45 s. What it found:

| Check | Result |
| --- | --- |
| `hello.exe` built by `mcs` is a CLR assembly (PE32, CLR header set) | works |
| `wine hello.exe` before wine-mono | exit code 255, no output |
| `wine hello.exe` after: `Environment.Version` 4.0.30319.42000, Mono 6.13.0, 64-bit, exit code 42 | works, 0.5 s |
| string formatting, `List<T>`, file IO in the temp dir, `Regex`, arguments | works |
| registry: read HKLM, write and read back HKCU, `reg.exe` sees the same values | works |
| `System.Net.WebClient` fetching https://example.com (TLS 1.2) | works |
| `nuget.exe help` (NuGet 8.0.1.101) | works, 1.0 s |
| WinForms window under `xvfb-run -a`, seen by `xwininfo`, painted in its own colour | works |

Nothing we tried failed once the symlink problem was out of the way. Things to know:

- `Environment.OSVersion` says `Microsoft Windows NT 6.2.9200.0` although the prefix is Windows 10 (the registry says
  build 19045). Windows does the same to a program with no Windows 10 manifest, and `mcs` writes none.
- `wine uninstaller --list` writes its list to stderr.
- Not tried: WPF, 32-bit (`-platform:x86`) programs, `nuget restore`, C++/CLI assemblies.

`land/test.sh` gives a test 120 seconds unless it has a `# land-timeout: N` line, and shows what a test prints after
a line starting with `---- `, also when the test passes.

# Wine, with land's fixes for CI jobs

This is Wine 12.0-rc2 (see the first commit) plus changes that make Windows programs behave in a CI job on a Linux
machine. Wine is LGPL 2.1 or later: anyone given a build of this tree is owed this source.

- `land/programs.txt` names the Wine programs we changed.
- `land/build.sh` builds just those, as Windows modules, into `land/out`.
- `land/test.sh` runs `land/tests/*.sh` with those modules laid over a stock Wine build. `WINEDLLPATH=land/out` is
  not enough for that: Wine looks in its own module directory first, so a program the stock build already has would
  still be the stock one. The workflow mounts `land/out` over that directory before the tests.
- `.github/workflows/land.yml` does both on a land machine for every push.

A change to a program in `programs/` needs no rebuild of Wine. A change to `dlls/` or `server/` does, and is not set
up here yet.

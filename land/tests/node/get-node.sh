# get_node VERSION: prints the path of that Windows node.exe, downloading it once per machine
get_node() {
  d=${TMPDIR:-/tmp}/land-node/$1
  [ -s "$d/node.exe" ] || { mkdir -p "$d" && curl -fsSL --retry 3 -o "$d/node.exe.part" "https://nodejs.org/dist/$1/win-x64/node.exe" && mv "$d/node.exe.part" "$d/node.exe"; } || return 1
  echo "$d/node.exe"
}

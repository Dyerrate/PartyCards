#!/bin/zsh
# Takes a picture of every screen in the gallery on each booted simulator given.
# Usage: scripts/screenshots.sh <output folder> <simulator name>... [-- <screen name>...]
# The app has to be installed on them already, as a debug build.
set -u
app=com.subspatialstudio.partycards
out=$1; shift
phones=()
while (( $# )) && [[ $1 != -- ]]; do phones+=("$1"); shift; done
(( $# )) && shift
screens=("$@")

shoot() {
  local phone=$1 folder="$out/${1// /-}"
  mkdir -p "$folder"
  xcrun simctl status_bar "$phone" override --time 9:41 --batteryState charged --batteryLevel 100 2>/dev/null
  local names=("${screens[@]}")
  if (( ${#names} == 0 )); then
    # The app prints the names and stays open, so stop reading at the last line.
    names=("${(@f)$(xcrun simctl launch --console-pty --terminate-running-process "$phone" $app -screen list \
      | tr -d '\r' | sed -n -e '/END/q' -e '/^[a-z0-9-]*$/p')}")
  fi
  for name in $names; do
    xcrun simctl launch --terminate-running-process "$phone" $app -screen "$name" >/dev/null
    # Long enough for cards to turn over and the coffin to open.
    sleep 2.6
    xcrun simctl io "$phone" screenshot "$folder/$name.png" >/dev/null 2>&1 || echo "$phone: no picture of $name"
  done
}

for phone in "${phones[@]}"; do shoot "$phone" & done
wait

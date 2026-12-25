#!/bin/sh
# Checks the real lock from a signed Debug build on a Mac with a display.
#
#   scripts/signed-lockout/run.sh prepare <new output folder>
#   scripts/signed-lockout/run.sh lock <output folder>
#
# "prepare" builds a marked Curfew Dev and changes nothing on screen. "lock"
# takes the screen for about four minutes, one short lock at a time. Each lock
# ends by itself within a minute, even if this script is stopped.
set -eu

root=$(cd "$(dirname "$0")/../.." && pwd)
marker=CurfewAcceptanceFixture
product='DerivedData/Build/Products/Debug/Curfew Dev.app'

prepare() {
  mkdir "$1"
  out=$(cd "$1" && pwd)
  # The marker makes Curfew keep its settings in a temporary place, register
  # no background helper and never shut the Mac down. Release builds ignore it.
  cp "$root/Curfew/Info.plist" "$out/Info.plist"
  /usr/libexec/PlistBuddy -c "Add :$marker bool true" "$out/Info.plist"
  xcodebuild build -project "$root/Curfew.xcodeproj" -scheme Curfew \
    -configuration Debug -destination 'platform=macOS' \
    -derivedDataPath "$out/DerivedData" INFOPLIST_FILE="$out/Info.plist" \
    >"$out/build.log" 2>&1 || {
    tail -n 30 "$out/build.log" >&2
    exit 1
  }
  swiftc -swift-version 5 -o "$out/signed-lockout" "$root/scripts/signed-lockout/main.swift"
  "$out/signed-lockout" check "$out/$product"
}

lock() {
  out=$(cd "$1" && pwd)
  exec "$out/signed-lockout" "$out/$product" "$out"
}

case "${1:-}:$#" in
  prepare:2) prepare "$2" ;;
  lock:2) lock "$2" ;;
  *)
    sed -n '4,5p' "$0" >&2
    exit 2
    ;;
esac

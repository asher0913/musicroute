#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
app="$("$root/Tools/build.sh")"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
destination="$root/.build/releases"
mkdir -p "$destination"
archive="$destination/MusicRoute-$version-macOS-Development.zip"
pending="$archive.pending"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$app" "$pending"
/usr/bin/unzip -tq "$pending" >&2
round_trip="$(/usr/bin/mktemp -d "$destination/verify.XXXXXX")"
/usr/bin/ditto -x -k "$pending" "$round_trip"
/usr/bin/codesign --verify --deep --strict --all-architectures "$round_trip/MusicRoute.app"
/usr/bin/cmp "$app/Contents/MacOS/MusicRoute" "$round_trip/MusicRoute.app/Contents/MacOS/MusicRoute"
/bin/mv "$pending" "$archive"
/usr/bin/shasum -a 256 "$archive" > "$archive.sha256"
printf '%s\n' "$archive"

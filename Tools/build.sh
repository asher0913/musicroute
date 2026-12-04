#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
out="$root/.build"
bundle="$out/MusicRoute.app"
driver="$bundle/Contents/PlugIns/MusicRouteOutput.driver"
identity="${MUSICROUTE_SIGNING_IDENTITY:-Apple Development}"
arch_flags=(-arch arm64 -arch x86_64)
mkdir -p "$driver/Contents/MacOS" "$driver/Contents/Resources" "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp "$root/Driver/Info.plist" "$driver/Contents/Info.plist"
cp "$root/Driver/LICENSE.txt" "$driver/Contents/Resources/"
cp "$root/LICENSE" "$bundle/Contents/Resources/LICENSE.txt"
cp "$root/Sources/Info.plist" "$bundle/Contents/Info.plist"
cp "$root/Tools/change-driver.sh" "$root/Tools/authorize-driver.applescript" "$bundle/Contents/Resources/"
xcrun clang "${arch_flags[@]}" -std=gnu17 -O2 -fblocks -Wno-parentheses -Wno-unused-value -mmacosx-version-min=15.4 -bundle \
    "$root/Driver/NullAudio.c" -framework CoreFoundation -framework CoreAudio -o "$driver/Contents/MacOS/MusicRouteOutput"
xcrun clang "${arch_flags[@]}" -std=gnu17 -O2 -fobjc-arc -fblocks -Wall -Wextra -Werror -mmacosx-version-min=15.4 \
    "$root"/Sources/*.m -framework Foundation -framework AppKit -framework CoreAudio -framework Security \
    -o "$bundle/Contents/MacOS/MusicRoute"
codesign --force --sign "$identity" --options runtime --timestamp=none "$driver"
signing_team="$(codesign -dv --verbose=2 "$driver" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
[[ "$signing_team" =~ ^[A-Z0-9]{10}$ ]]
/usr/libexec/PlistBuddy -c "Add :MusicRouteSigningTeam string $signing_team" "$bundle/Contents/Info.plist"
codesign --force --sign "$identity" --options runtime --timestamp=none "$bundle"
codesign --verify --deep --strict --all-architectures "$bundle"
printf '%s\n' "$bundle"

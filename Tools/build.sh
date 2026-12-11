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
for language in en zh-Hans; do
    cp -R "$root/Resources/$language.lproj" "$bundle/Contents/Resources/"
done
iconset="$out/AppIcon.iconset"
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
    /usr/bin/sips -z "$size" "$size" "$root/Resources/AppIcon.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
    retina=$((size * 2))
    /usr/bin/sips -z "$retina" "$retina" "$root/Resources/AppIcon.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
/usr/bin/iconutil -c icns "$iconset" -o "$bundle/Contents/Resources/AppIcon.icns"
xcrun clang "${arch_flags[@]}" -std=gnu17 -O2 -fobjc-arc -fblocks -Wall -Wextra -Werror -mmacosx-version-min=15.4 \
    "$root"/Sources/*.m "$root/Sources/Equalizer.c" -framework Foundation -framework AppKit -framework CoreAudio -framework Security \
    -o "$bundle/Contents/MacOS/MusicRoute"
codesign --force --sign "$identity" --options runtime --timestamp=none "$bundle/Contents/MacOS/MusicRoute"
signing_team="$(codesign -dv --verbose=2 "$bundle/Contents/MacOS/MusicRoute" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
[[ "$signing_team" =~ ^[A-Z0-9]{10}$ ]]
xcrun clang "${arch_flags[@]}" -std=gnu17 -O2 -fblocks -Wno-parentheses -Wno-unused-value -mmacosx-version-min=15.4 -bundle \
    -D "MUSICROUTE_SIGNING_TEAM=\"$signing_team\"" \
    "$root/Driver/MusicRouteOutput.c" -framework CoreFoundation -framework CoreAudio -framework Security -o "$driver/Contents/MacOS/MusicRouteOutput"
codesign --force --sign "$identity" --options runtime --timestamp=none "$driver"
/usr/libexec/PlistBuddy -c "Add :MusicRouteSigningTeam string $signing_team" "$bundle/Contents/Info.plist"
codesign --force --sign "$identity" --options runtime --timestamp=none "$bundle"
codesign --verify --deep --strict --all-architectures "$bundle"
printf '%s\n' "$bundle"

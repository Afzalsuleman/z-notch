#!/usr/bin/env bash
# Builds dist/Z Notch.app for Apple Silicon and Intel. The two builds run side by side. ARCHS=arm64 builds only that one.
set -euo pipefail
cd "$(dirname "$0")/.."; . scripts/env.sh
log=.build/logs; mkdir -p "$log"
archs=${ARCHS:-arm64 x86_64}; pids=(); built=()
for arch in $archs; do
  built+=(".build/$arch/release/ZNotch"); rm -f "$log/$arch.log"
  swift build -c release --product ZNotch --triple "$arch-apple-macosx14.0" --scratch-path ".build/$arch" >"$log/$arch.log" 2>&1 & pids+=($!)
done
ok=1; for p in "${pids[@]}"; do wait "$p" || ok=0; done
[ $ok = 1 ] || { grep -hE 'error' "$log"/*.log; exit 1; }

app="dist/Z Notch.app"; rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
lipo -create "${built[@]}" -output "$app/Contents/MacOS/ZNotch"
cp Resources/Info.plist "$app/Contents/Info.plist"
# Pictures, clips and music of the themes; the untouched originals stay behind.
for d in Assets/*/; do [ -d "$d" ] || continue; d=$(basename "$d"); [ "$d" = sources ] || { mkdir -p "$app/Contents/Resources/Assets"; cp -R "Assets/$d" "$app/Contents/Resources/Assets/$d"; }; done

set=.build/ZNotch.iconset; rm -rf "$set"; mkdir -p "$set"
"$app/Contents/MacOS/ZNotch" --icon "$PWD/.build/icon.png"
for s in 16 32 128 256 512; do
  sips -z $s $s .build/icon.png --out "$set/icon_${s}x$s.png" >/dev/null
  sips -z $((s*2)) $((s*2)) .build/icon.png --out "$set/icon_${s}x$s@2x.png" >/dev/null
done
iconutil -c icns "$set" -o "$app/Contents/Resources/ZNotch.icns"
codesign --force --sign - "$app"   # ad-hoc: free, valid on this Mac
echo "Built $app ($(lipo -archs "$app/Contents/MacOS/ZNotch"))"

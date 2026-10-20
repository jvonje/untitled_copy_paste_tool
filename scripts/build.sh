#!/bin/bash
# Builds build/untitled_copy_paste_tool.app
#   scripts/build.sh            build only
#   scripts/build.sh --install  build, copy to /Applications and (re)launch
set -euo pipefail
cd "$(dirname "$0")/.."

NAME="untitled_copy_paste_tool"
APP="build/$NAME.app"

mkdir -p build
BIN="build/$NAME"
# Plain swiftc (no SwiftPM needed). -Osize: smallest binary, same runtime behaviour for UI code.
compile() {
  swiftc -Osize -wmo -target "$(uname -m)-apple-macos13.0" -sdk "$1" \
    -framework AppKit -framework Carbon -framework ServiceManagement \
    Sources/$NAME/*.swift -o "$BIN"
}
# Command Line Tools sometimes ship an SDK newer than the compiler: try the default
# SDK first, then the other installed ones, newest first. Override with SDK=/path.
SDKS="${SDK:-$(xcrun --show-sdk-path) $(ls -d "$(xcode-select -p)"/SDKs/MacOSX[0-9]*.sdk 2>/dev/null | sort -rV)}"
built=0
for sdk in $SDKS; do
  if compile "$sdk" 2>build/compile.log; then built=1; USED_SDK="$sdk"; echo "Compiled with $(basename "$sdk")"; break; fi
done
[ $built = 1 ] || { cat build/compile.log; exit 1; }

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$NAME"
strip -x "$APP/Contents/MacOS/$NAME"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# App icon (regenerated only when missing)
if [ ! -f build/AppIcon.icns ]; then
  ICONSET="build/AppIcon.iconset"
  rm -rf "$ICONSET" && mkdir -p "$ICONSET"
  swiftc -sdk "$USED_SDK" scripts/make_icon.swift -o build/make_icon
  build/make_icon build/AppIcon-1024.png
  for s in 16 32 128 256 512; do
    sips -z $s $s build/AppIcon-1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) build/AppIcon-1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Sign with the stable self-signed identity from scripts/make_cert.sh if present, so the
# Accessibility permission survives rebuilds. Falls back to ad-hoc signing.
IDENTITY="untitled_copy_paste_tool signing"
if security find-certificate -c "$IDENTITY" >/dev/null 2>&1; then
  codesign --force --sign "$IDENTITY" --options runtime "$APP"
  echo "Signed with \"$IDENTITY\""
else
  codesign --force --sign - --options runtime "$APP"
  echo "Signed ad-hoc (run scripts/make_cert.sh once to keep Accessibility across rebuilds)"
fi

echo "Built $APP ($(du -sh "$APP" | cut -f1))"

if [ "${1:-}" = "--install" ]; then
  pkill -x "$NAME" 2>/dev/null || true
  rm -rf "/Applications/$NAME.app"
  cp -R "$APP" /Applications/
  open "/Applications/$NAME.app"
  echo "Installed to /Applications/$NAME.app"
fi

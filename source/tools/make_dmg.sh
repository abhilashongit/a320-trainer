#!/bin/zsh
# Builds a ready-to-run disk image of the trainer (macOS, Apple silicon).
# Usage: zsh source/tools/make_dmg.sh [version]
# Output: release/A320-Trainer-<version>.dmg and a .sha256 file next to it.
# The import cache (app/.godot) is left out to keep the image small; the launcher
# prepares the cockpit on first start (about 20 minutes).
set -euo pipefail

VERSION="${1:-0.2.0}"
ROOT="${0:A:h:h:h}"
OUT="$ROOT/release"
WORK="$(mktemp -d)"
STAGE="$WORK/A320Trainer"
DMG="$OUT/A320-Trainer-$VERSION.dmg"

for need in "$ROOT/app/project.godot" "$ROOT/engine/Godot.app" "$ROOT/app/bin/a320_bridge" "$ROOT/app/cockpit/cockpit.gltf"; do
  [[ -e "$need" ]] || { echo "Missing: $need (run setup.sh first)"; exit 1; }
done

mkdir -p "$STAGE" "$OUT"
echo "== Copying app and engine"
rsync -a --exclude '.DS_Store' --exclude '__pycache__' --exclude '.godot' \
  "$ROOT/app" "$ROOT/engine" "$STAGE/"

echo "== Scrub personal defaults from the staged copy and rebuild the display helper"
sed -i '' 's/<dd id="sid">[0-9]*<\/dd>/<dd id="sid">—<\/dd>/' "$STAGE/app/displays/EFB.html" 2>/dev/null || true
sed -i '' '/SIMBRIEF_USERID"\] = "/d' "$STAGE/app/tools/screens.swift"
if grep -Eq 'SIMBRIEF_USERID"\] = "[0-9]|<dd id="sid">[0-9]' "$STAGE/app/tools/screens.swift" "$STAGE/app/displays/EFB.html" 2>/dev/null; then echo "personal ID still present"; exit 1; fi
swiftc -O -o "$STAGE/app/bin/a320_screens.new" "$STAGE/app/tools/screens.swift"
mv "$STAGE/app/bin/a320_screens.new" "$STAGE/app/bin/a320_screens"
codesign --force --sign - "$STAGE/app/bin/a320_screens"
rm -rf "$STAGE/app/__pycache__"

echo "== Launcher"
APP="$STAGE/A320 Trainer.app/Contents"
mkdir -p "$APP/MacOS"
cp "$ROOT/A320 Trainer.app/Contents/Info.plist" "$APP/Info.plist"
cat > "$APP/MacOS/run" <<'RUN'
#!/bin/zsh
ROOT="${0:A:h:h:h:h}"
GODOT="$ROOT/engine/Godot.app/Contents/MacOS/Godot"
if [[ ! -d "$ROOT/app/.godot/imported" ]]; then
  osascript -e 'display notification "First start: preparing the cockpit, about 20 minutes. The window opens when it is ready." with title "A320 Trainer"'
  /usr/bin/arch -arm64 "$GODOT" --headless --path "$ROOT/app" --import
fi
exec /usr/bin/arch -arm64 "$GODOT" --path "$ROOT/app"
RUN
chmod +x "$APP/MacOS/run"

cp "$ROOT/LICENSE" "$ROOT/NOTICE.md" "$ROOT/docs/USER_GUIDE.md" "$STAGE/"
cat > "$STAGE/READ ME FIRST.txt" <<TXT
A320 Trainer $VERSION  (non-commercial; Apple silicon Mac)

1. Drag the A320Trainer folder out of this disk image to your Mac (for example Documents).
   It needs about 4 GB once prepared. Keep the folder together.
2. Open Terminal once and run, replacing the path if you put it elsewhere:
     xattr -dr com.apple.quarantine ~/Documents/A320Trainer
   (The app is not notarized, so macOS blocks it otherwise.)
3. Open "A320 Trainer" in that folder. The first start prepares the cockpit and takes
   about 20 minutes; later starts open straight away.

Controls and features: USER_GUIDE.md. Credits and licences: NOTICE.md.
Author: Abhilash Kar. Built on FlyByWire Simulations' open-source A32NX.
Contains third-party assets under non-commercial licences (see NOTICE.md); no commercial use.
TXT

echo "== Disk image"
rm -f "$DMG"
hdiutil create -volname "A320 Trainer $VERSION" -srcfolder "$WORK" -ov \
  -format UDZO -imagekey zlib-level=9 "$DMG"
( cd "$OUT" && shasum -a 256 "${DMG:t}" > "${DMG:t}.sha256" )
rm -rf "$WORK"
echo "Done: $DMG"
ls -lh "$DMG"

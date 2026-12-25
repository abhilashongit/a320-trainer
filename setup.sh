#!/bin/zsh
# One-time setup. Everything stays inside this folder.
set -euo pipefail
ROOT="${0:A:h}"
APP="$ROOT/app"
VERSION="4.7.2-stable"
ZIP="Godot_v${VERSION}_macos.universal.zip"
URL="https://github.com/godotengine/godot/releases/download/${VERSION}"
GODOT="$ROOT/engine/Godot.app/Contents/MacOS/Godot"

free_gb=$(df -g "$ROOT" | awk 'NR==2 {print $4}')
if [[ ! -f "$APP/cockpit/cockpit.gltf" ]] && (( free_gb < 8 )); then
  echo "Please free some space first: 8 GB needed, ${free_gb} GB available."; exit 1
fi

if [[ ! -x "$GODOT" ]]; then
  echo "== Godot engine"
  mkdir -p "$ROOT/engine"; cd "$ROOT/engine"
  curl -fL --retry 3 -o "$ZIP" "$URL/$ZIP"
  curl -fL --retry 3 -o SHA512-SUMS.txt "$URL/SHA512-SUMS.txt"
  grep " $ZIP\$" SHA512-SUMS.txt | shasum -a 512 -c -
  ditto -x -k "$ZIP" .
  rm "$ZIP" SHA512-SUMS.txt
fi

python_tools() {
  [[ -x "$ROOT/.venv/bin/python" ]] || python3 -m venv "$ROOT/.venv"
  "$ROOT/.venv/bin/pip" install --quiet --disable-pip-version-check numpy pillow
}

if [[ ! -f "$APP/cockpit/cockpit.gltf" ]]; then
  echo "== Cockpit model from FlyByWire"
  python_tools
  "$ROOT/.venv/bin/python" "$APP/tools/fetch_assets.py" "$APP"
fi

# Sounds are extracted once from FlyByWire's sound project (a32nx-wwise-master.zip).
if [[ ! -f "$APP/data/sounds.json" ]]; then
  wwise=("$ROOT"/*wwise*.zip(N))
  if (( ${#wwise} )); then
    echo "== Cockpit sounds"
    python_tools
    "$ROOT/.venv/bin/python" "$APP/tools/sounds.py" "${wwise[1]}" "$APP"
  else
    echo "No sounds yet: put FlyByWire's sound project zip in this folder and run setup again."
  fi
fi

# The overhead circuit breaker list: the app and the systems bridge read the same file.
mkdir -p "$APP/data"
cp "$ROOT/source/a320_bridge/breakers.json" "$APP/data/breakers.json"

echo "== Cockpit screens helper"
if [[ ! -x "$APP/bin/a320_screens" || "$APP/tools/screens.swift" -nt "$APP/bin/a320_screens" ]]; then
  if command -v swiftc >/dev/null; then
    swiftc -O -o "$APP/bin/a320_screens" "$APP/tools/screens.swift"
  else
    echo "Screens need Apple's command line tools: run 'xcode-select --install', then setup again."
  fi
fi

chmod +x "$APP/bin/a320_bridge"
codesign --verify "$APP/bin/a320_bridge" 2>/dev/null || codesign --force --sign - "$APP/bin/a320_bridge"

echo "== Preparing the cockpit for your Mac (about 20 minutes the first time)"
"$GODOT" --headless --path "$APP" --import

LAUNCH="$ROOT/A320 Trainer.app/Contents"
mkdir -p "$LAUNCH/MacOS"
cat > "$LAUNCH/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>A320 Trainer</string>
  <key>CFBundleIdentifier</key><string>local.personal.a320trainer</string>
  <key>CFBundleExecutable</key><string>run</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSArchitecturePriority</key><array><string>arm64</string></array>
  <key>LSRequiresNativeExecution</key><true/>
</dict></plist>
PLIST
cat > "$LAUNCH/MacOS/run" <<'RUN'
#!/bin/zsh
ROOT="${0:A:h:h:h:h}"
exec /usr/bin/arch -arm64 "$ROOT/engine/Godot.app/Contents/MacOS/Godot" --path "$ROOT/app"
RUN
chmod +x "$LAUNCH/MacOS/run"
echo "Ready. Open 'A320 Trainer' in this folder."

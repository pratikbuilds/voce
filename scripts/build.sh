#!/bin/sh
# Builds Voce two ways:
#   build/voce       the command-line program, for development
#   build/Voce.app   a double-clickable app with the audio.cpp library inside it
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
lib="$root/engine/vendor/audiocpp/lib/libaudiocpp.0.dylib"
[ -f "$lib" ] || { echo "Run scripts/fetch-deps.sh first." >&2; exit 1; }

# Let Blood download the compiler version pinned in workspace.blood if needed.
export BLOOD_TOOLCHAIN_AUTO=1

mkdir -p build
blood build app.main -o build/voce

app="build/Voce.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks" "$app/Contents/Resources"
cp build/voce "$app/Contents/MacOS/voce"
cp "$lib" "$app/Contents/Frameworks/libaudiocpp.0.dylib"
# The window's Download buttons run these.
cp scripts/install-kokoro.sh scripts/fetch-caramel.sh "$app/Contents/Resources/"
# The icon, drawn by scripts/make-icon.sh.
cp assets/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp LICENSE THIRD_PARTY.md "$app/Contents/Resources/"
# The skill file that tells AI agents how to use Voce. The Agents page points at it.
mkdir -p "$app/Contents/Resources/skills"
cp -R skills/voce "$app/Contents/Resources/skills/"

# eSpeak-ng, which Kokoro uses to turn words into sounds, travels inside the
# app so that nobody has to install Homebrew to use Voce. Three things are
# copied from this Mac's Homebrew: the library, the one library it needs in
# turn (pcaudio), and its data folder. engine/shim.c tells audio.cpp where
# they are. Both libraries are GPL 3; their licences go in beside them.
brew_espeak=/opt/homebrew/opt/espeak-ng
brew_pcaudio=/opt/homebrew/opt/pcaudiolib
if [ -e "$brew_espeak/lib/libespeak-ng.1.dylib" ]; then
    espeak="$app/Contents/Resources/espeak"
    mkdir -p "$espeak/licenses"
    # -L copies the files that Homebrew's links point to, not the links.
    cp -L "$brew_espeak/lib/libespeak-ng.1.dylib" "$brew_pcaudio/lib/libpcaudio.0.dylib" "$espeak/"
    cp -RL "$brew_espeak/share/espeak-ng-data" "$espeak/espeak-ng-data"
    cp -L "$brew_espeak/COPYING" "$espeak/licenses/espeak-ng-COPYING"
    cp -L "$brew_pcaudio/COPYING" "$espeak/licenses/pcaudiolib-COPYING"
    chmod -R u+w "$espeak"
    # The library asks for pcaudio by its Homebrew path. Make it ask for the
    # copy that sits next to it instead ("@loader_path" means "my own folder").
    install_name_tool -id "@loader_path/libespeak-ng.1.dylib" "$espeak/libespeak-ng.1.dylib" 2>/dev/null
    install_name_tool -change "$brew_pcaudio/lib/libpcaudio.0.dylib" "@loader_path/libpcaudio.0.dylib" "$espeak/libespeak-ng.1.dylib" 2>/dev/null
    install_name_tool -id "@loader_path/libpcaudio.0.dylib" "$espeak/libpcaudio.0.dylib" 2>/dev/null
    codesign --force --sign - "$espeak/libpcaudio.0.dylib" "$espeak/libespeak-ng.1.dylib" 2>/dev/null
else
    echo "note: eSpeak-ng is not installed with Homebrew, so the app is built without it." >&2
fi

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Voce</string>
    <key>CFBundleDisplayName</key><string>Voce</string>
    <key>CFBundleIdentifier</key><string>dev.voce.app</string>
    <key>CFBundleExecutable</key><string>voce</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>NSHumanReadableCopyright</key><string>MIT licence. Includes eSpeak-ng (GPL 3); see Resources/espeak/licenses.</string>
</dict>
</plist>
PLIST

# build/voce finds the library by its absolute path in this checkout. Inside the
# bundle, point both the program and the library at the Frameworks folder
# instead, so the app still works if the checkout moves.
bundled="@executable_path/../Frameworks/libaudiocpp.0.dylib"
install_name_tool -change "$lib" "$bundled" "$app/Contents/MacOS/voce"
install_name_tool -id "$bundled" "$app/Contents/Frameworks/libaudiocpp.0.dylib" 2>/dev/null

# Ad hoc signature: enough to run on this Mac. Sharing the app with other
# people needs a Developer ID signature and notarisation.
codesign --force --sign - "$app/Contents/Frameworks/libaudiocpp.0.dylib" 2>/dev/null
codesign --force --sign - "$app" 2>/dev/null

echo "built build/voce and $app"

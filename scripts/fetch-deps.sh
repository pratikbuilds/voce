#!/bin/sh
# Gets what is needed to build and run Voce, each checked against a pinned SHA-256:
#   1. the audio.cpp library  -> engine/vendor/audiocpp/
#   2. the Kokoro model and eSpeak-ng, by running scripts/install-kokoro.sh
# Safe to run again: finished downloads are skipped.
set -eu

AUDIOCPP_TAG="v0.9.9"
AUDIOCPP_ARCHIVE="audio-$AUDIOCPP_TAG-lib-macos-arm64-metal.tar.gz"
AUDIOCPP_SHA="8c32913588233c2d99c055dc8c2630b27dd4166bf9dcdc0a6cf3263910f9597d"

root=$(cd "$(dirname "$0")/.." && pwd)
vendor="$root/engine/vendor/audiocpp"
lib="$vendor/lib/libaudiocpp.0.dylib"

if [ "$(uname -sm)" != "Darwin arm64" ]; then
    echo "Voce currently supports only macOS on Apple silicon." >&2
    exit 1
fi

check_sha() { # file expected
    actual=$(shasum -a 256 "$1" | cut -d' ' -f1)
    if [ "$actual" != "$2" ]; then
        echo "checksum mismatch for $1" >&2
        echo "  expected $2" >&2
        echo "  got      $actual" >&2
        exit 1
    fi
}

if [ ! -f "$lib" ]; then
    echo "Downloading audio.cpp $AUDIOCPP_TAG..."
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    curl -fL --retry 3 -o "$tmp/$AUDIOCPP_ARCHIVE" \
        "https://github.com/0xShug0/audio.cpp/releases/download/$AUDIOCPP_TAG/$AUDIOCPP_ARCHIVE"
    check_sha "$tmp/$AUDIOCPP_ARCHIVE" "$AUDIOCPP_SHA"
    mkdir -p "$tmp/x" "$vendor/include" "$vendor/lib"
    tar -xzf "$tmp/$AUDIOCPP_ARCHIVE" -C "$tmp/x"
    cp "$tmp/x/include/audiocpp.h" "$vendor/include/audiocpp.h"
    cp "$tmp/x/LICENSE" "$vendor/LICENSE"
    # The archive holds one real file and two symbolic links to it. Blood refuses
    # symbolic links inside a package, so keep only the real file, under the name
    # the library records for itself.
    cp "$tmp/x/libs/libaudiocpp.0.1.0.dylib" "$lib"
fi

# The library ships with the install name "@rpath/libaudiocpp.0.dylib", which
# only resolves if the program knows a search folder. Test binaries live in
# Blood's cache and know none, so point the name at this checkout instead.
# scripts/build.sh rewrites it again for the app bundle. Changing the file
# breaks its signature, so sign it again (ad hoc).
if [ "$(otool -D "$lib" | tail -1)" != "$lib" ]; then
    install_name_tool -id "$lib" "$lib" 2>/dev/null
    codesign --force --sign - "$lib" 2>/dev/null
fi
echo "audio.cpp library: $lib"

# The model and eSpeak-ng: the same script the window's Download button runs.
"$root/scripts/install-kokoro.sh"
echo "Done. Next: scripts/build.sh"

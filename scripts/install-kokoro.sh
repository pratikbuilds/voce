#!/bin/sh
# Installs what the Kokoro voices need on this Mac:
#   1. the Kokoro model (190 MB) -> ~/Library/Application Support/Voce/models/
#   2. eSpeak-ng, with Homebrew, unless this script is inside Voce.app, which
#      carries its own copy. Kokoro uses it to turn words into phonemes.
# The Voce window runs this when you press Download, and shows the last line it
# printed. scripts/fetch-deps.sh runs it too. Safe to run again.
set -eu

# An app opened from Finder does not get Homebrew's folder on its PATH.
PATH="/opt/homebrew/bin:$PATH"

MODEL_FILE="kokoro-82m-q8_0.gguf"
MODEL_URL="https://huggingface.co/audio-cpp/audio.cpp-gguf/resolve/main/Kokoro-82M-GGUF/$MODEL_FILE"
MODEL_SHA="9a4ca6176460cdc8c7845b804c0bbe85a4791ee3ffff568a3fdadbb708c63f47"
models="$HOME/Library/Application Support/Voce/models"

# Inside Voce.app this script sits in Contents/Resources, next to the app's own eSpeak-ng.
here=$(cd "$(dirname "$0")" && pwd)
if [ ! -e "$here/espeak/libespeak-ng.1.dylib" ] && [ ! -e /opt/homebrew/lib/libespeak-ng.dylib ]; then
    if ! command -v brew >/dev/null; then
        echo "Homebrew is missing. Install it from brew.sh, then try again."
        exit 1
    fi
    echo "Installing eSpeak-ng with Homebrew..."
    brew install --quiet espeak-ng
fi

if [ ! -f "$models/$MODEL_FILE" ]; then
    echo "Downloading the Kokoro model..."
    mkdir -p "$models"
    # -sS: no progress meter, but still print errors. The window shows progress
    # itself, from the size of the .part file.
    curl -fsSL --retry 3 -o "$models/$MODEL_FILE.part" "$MODEL_URL"
    echo "Checking the download..."
    actual=$(shasum -a 256 "$models/$MODEL_FILE.part" | cut -d' ' -f1)
    if [ "$actual" != "$MODEL_SHA" ]; then
        rm -f "$models/$MODEL_FILE.part"
        echo "The download was damaged. Try again."
        exit 1
    fi
    mv "$models/$MODEL_FILE.part" "$models/$MODEL_FILE"
fi
echo "Kokoro is ready."

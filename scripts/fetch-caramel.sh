#!/bin/sh
# Installs Caramel-2, the optional second speech engine, into
#   ~/Library/Application Support/Voce/caramel-2/src
# Caramel-2 is a Python program, so this needs uv (which fetches Python 3.12)
# and ffmpeg (Caramel-2 uses it to finish its audio). The model is 2.4 GB.
# The Voce window runs this when you press Download, and shows the last line
# it printed. Safe to run again: finished steps are skipped.
set -eu

# An app opened from Finder does not get Homebrew's folder on its PATH.
PATH="/opt/homebrew/bin:$PATH"

# The commit of github.com/naklecha/caramel-2 that Voce was tested with.
CARAMEL_COMMIT="f44268ee688ffb1d857c65905e0e35a5e5dd30f8"

dir="$HOME/Library/Application Support/Voce/caramel-2/src"

if [ "$(uname -sm)" != "Darwin arm64" ]; then
    echo "Caramel-2 needs a Mac with Apple silicon." >&2
    exit 1
fi
for tool in uv ffmpeg; do
    if ! command -v "$tool" >/dev/null; then
        command -v brew >/dev/null || { echo "Homebrew is missing. Install it from brew.sh, then try again."; exit 1; }
        echo "Installing $tool with Homebrew..."
        brew install "$tool"
    fi
done

if [ ! -f "$dir/caramel.py" ]; then
    mkdir -p "$dir"
    echo "Fetching the Caramel-2 program..."
    git clone --quiet https://github.com/naklecha/caramel-2.git "$dir"
fi
git -C "$dir" fetch --quiet origin "$CARAMEL_COMMIT" 2>/dev/null || true
git -C "$dir" checkout --quiet "$CARAMEL_COMMIT"

echo "Installing Python packages..."
if [ ! -x "$dir/.venv/bin/python" ]; then
    uv venv --quiet --python 3.12 "$dir/.venv"
fi
uv pip install --quiet --python "$dir/.venv/bin/python" -r "$dir/requirements.txt"

if [ ! -f "$dir/weights/model.safetensors" ]; then
    echo "Downloading the Caramel-2 model (2.4 GB)..."
    "$dir/.venv/bin/hf" download naklecha/caramel-2 \
        config.json tokenizer.json model.safetensors vocoder.safetensors voices.safetensors \
        --local-dir "$dir/weights"
fi
echo "Caramel-2 is ready."

---
name: voce
description: Turn text into spoken audio (a WAV file) on this Mac with local speech models, with no cloud service and no API key. Use when the user asks for a voiceover, narration, text to speech, or to "say" or "read out" some text, for a video or anything else.
---

# Voce: local text to speech

Voce runs speech models on the user's Mac. Nothing leaves the machine.

## If the `voce` MCP server is connected

Use its two tools.

- `list_voices` returns every voice with its engine, language and gender.
- `synthesize` takes `text` and `output_path` (an absolute path ending in
  `.wav`), plus optional `voice`, `speed` (Kokoro voices, 0.5 to 2.0) and
  `tone` (Caramel voices: normal, thinking, happy, excited, serious, shout).
  It returns the file path and the length in seconds.

## Otherwise, use the command line

```sh
voce voices --json
voce say --voice af_heart -o /absolute/path/out.wav "The words to speak."
voce say --voice caramel-2-female --tone happy -o out.wav --file script.txt
```

If `voce` is not on the PATH, it is at `build/voce` in the Voce checkout, or
`Voce.app/Contents/MacOS/voce` inside the app.

## Choosing a voice

- **Kokoro voices** (`af_*`, `am_*` American; `bf_*`, `bm_*` British) are
  fast: a minute of audio takes a few seconds. Good default: `af_heart`.
- **Caramel voices** (`caramel-2-female`, `caramel-2-male`) sound more human
  and take a tone, but need about as long as the audio lasts. Use them for
  short, expressive lines.

## Good practice

- Write the script as plain sentences. Voce splits long text into sentences itself.
- Spell out numbers, symbols and abbreviations the way they should be said.
- Tell the user where the file was written and how long it is.
- Every request is recorded, with your client name and the text, in the
  History page of the Voce window. The user can see what you asked for.

## If a model is missing

The error says so. The user downloads models from the Voce window (the
Download button), or with `scripts/fetch-deps.sh` in the checkout.

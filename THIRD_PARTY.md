# Other people's work in Voce

Voce's own source code is under the MIT licence (see `LICENSE`). It is built on
the projects below, each under its own licence.

| What | Used for | Licence | In the repository? | In `Voce.app`? |
|---|---|---|---|---|
| [audio.cpp](https://github.com/0xShug0/audio.cpp) | Runs the Kokoro model | Apache 2.0 | Headers only; `scripts/fetch-deps.sh` downloads the library | Yes |
| [Kokoro-82M](https://huggingface.co/hexgrad/Kokoro-82M) | The 28 Kokoro voices | Apache 2.0 | No | No; downloaded on first run |
| [eSpeak-ng](https://github.com/espeak-ng/espeak-ng) | Turns words into sounds for Kokoro | GPL 3.0 or later | No | Yes |
| [pcaudiolib](https://github.com/espeak-ng/pcaudiolib) | Needed by eSpeak-ng | GPL 3.0 or later | No | Yes |
| [Caramel-2](https://github.com/naklecha/caramel-2) | The two Caramel voices | Apache 2.0 | No | No; optional download |
| [Blood](https://github.com/anomalyco/blood) and its `ui` and `mcp` packages | The language and the window | See that project | No | Compiled in |

## What the GPL parts mean

The source code in this repository contains no GPL code, so it can be used
under the MIT licence.

`Voce.app`, as built by `scripts/build.sh`, includes unmodified copies of
eSpeak-ng and pcaudiolib taken from Homebrew. Those two libraries are under the
GPL, version 3 or later. If you pass a built `Voce.app` on to someone else, the
GPL's terms apply to that copy of the app as a whole: keep the licence files in
`Voce.app/Contents/Resources/espeak/licenses`, and make the source available.
Voce's source is this repository; the libraries' source is at the links above
(eSpeak-ng 1.52.0 and pcaudiolib 1.3 at the time of writing).

This is a plain-language summary, not legal advice.

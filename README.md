<p align="center">
  <img src="assets/icon-256.png" width="128" alt="The Voce icon: a waveform made of dots">
</p>

<h1 align="center">Voce</h1>

<p align="center">
  Local text to speech for macOS, written in <a href="https://github.com/anomalyco/blood">Blood</a>.<br>
  Type a script, pick a voice, get a WAV or M4A file. Nothing leaves your Mac.
</p>

<p align="center">
  <a href="https://github.com/pratikbuilds/voce/releases/latest"><b>Download for Apple silicon</b></a>
  ·
  <a href="#build-it-yourself">Build it yourself</a>
  ·
  <a href="DECISIONS.md">Why it is built this way</a>
</p>

![The Voce window: a list of voices on the left, a dotted waveform with a playhead, and the script below it](assets/shot-sky.png)

## What it does

- **30 voices, two models.** 28 from Kokoro-82M, which is fast and clear, and 2 from
  Caramel-2, which hesitates and laughs like a person.
- **Made for voiceovers.** Long scripts are spoken in chunks and joined. Click the dotted
  waveform to play from any point, then save as WAV or M4A.
- **AI agents can use it.** `voce mcp` is an MCP server, so Claude Code, Cursor and others
  can ask for a voiceover. The History page shows which agent asked for what.
- **Private and free to run.** No account, no cloud, no cost per word.
- **Small.** The program is 2.4 MB and draws a frame in about half a millisecond.

| | | |
|---|---|---|
| ![The blue theme](assets/shot-sky.png) | ![The pink theme](assets/shot-sakura.png) | ![The white theme](assets/shot-mono.png) |

The script box is a real editor, with selection, the clipboard, undo and redo:

![A selection across two paragraphs in the script box](assets/shot-editor.png)

One program, three ways to use it:

- **A window**: `open build/Voce.app`
- **A command line**: `voce say "Hello" -o hello.wav`
- **An MCP server**, so an AI agent can make voiceovers: `voce mcp`

It has two engines, and the voice you pick decides which one speaks:

| | Kokoro-82M | Caramel-2 (optional) |
|---|---|---|
| Sounds | clear and neutral | like a person: it hesitates, laughs, has six tones |
| Voices | 28 English | 2 English |
| Control | speed | tone |
| Time for 7 s of speech (M5 Pro) | about 1 s | about 9 s |
| Size | 190 MB | 2.4 GB, plus Python |
| Runs | inside Voce, through [audio.cpp](https://github.com/0xShug0/audio.cpp) | as a separate Python program |

This is an MVP and a learning project. [DECISIONS.md](DECISIONS.md) records why it is built
the way it is.

## Download

Get `Voce.zip` from the [latest release](https://github.com/pratikbuilds/voce/releases/latest),
unzip it and move `Voce.app` to your Applications folder. It needs macOS 15 or newer on
Apple silicon. On first run it downloads the Kokoro model (190 MB).

The app is not notarised by Apple, so macOS refuses to open it the first time. Either:

- try to open it once, then go to System Settings → Privacy & Security and press
  **Open Anyway**, or
- run `xattr -dr com.apple.quarantine /Applications/Voce.app` once in Terminal.

## Build it yourself

To build it you need macOS 15 or newer on Apple silicon, Xcode Command Line Tools,
[Blood](https://github.com/anomalyco/blood#get-started) and [Homebrew](https://brew.sh).
The finished `Voce.app` carries its own eSpeak-ng, so the people you give it to do not
need Homebrew.

```sh
scripts/fetch-deps.sh   # audio.cpp library, Kokoro model (190 MB), eSpeak-ng
scripts/build.sh        # build/voce and build/Voce.app
```

`fetch-deps.sh` checks each download against a pinned SHA-256. `scripts/make-icon.sh`
redraws the app icon; its result is already in `assets/`. The model goes in
`~/Library/Application Support/Voce/models`.

For the Caramel-2 voices as well:

```sh
scripts/fetch-caramel.sh   # uv, ffmpeg, Caramel-2 and its model (2.4 GB)
```

## Use

```sh
build/voce say "Hello from Voce."                    # saves voce-output.wav and plays it
build/voce say --voice bm_george --speed 1.1 -o intro.wav "Welcome back."
build/voce say --file script.txt -o narration.wav    # a whole script
build/voce say --json -o a.wav "For scripts."        # prints {"file":...,"seconds":...}
build/voce say --voice caramel-2-female --tone happy -o yay.wav "Wait... it actually works?"
build/voce voices                                    # 30 voices, with their engine
open build/Voce.app                                  # the window
build/voce open script.txt                           # the window, with a script loaded
```

The window has a sidebar and a page. The sidebar lists the voices, grouped by model; the
speaker icon on a voice plays a short sample of it. Under the voices are the History and
Agents pages and a row of colour themes.

On the script page: type a line, or copy a script anywhere and press **Paste**. Pick a voice,
then its speed (Kokoro) or tone (Caramel-2), then press **Generate** (or Cmd+Enter); it plays
when done, and the dot display at the top shows the recording and follows playback.
**WAV** and **M4A** save what you just heard to `~/Documents/Voce/voce-001.wav` or `.m4a`
(then `-002`, and so on) and show it in Finder. Click the waveform to play from there; the
buttons either side of Play skip five seconds. Changing the text, voice or speed clears the result, so Save can
never write audio that no longer matches.

The first time it opens, a welcome screen offers to download the Kokoro model. **History**
lists everything Voce has spoken, for you and for agents, and can put any entry back in the
script box.

### With an AI agent

`voce mcp` speaks MCP on standard input and output. It offers two tools, `list_voices` and
`synthesize` (`text`, `output_path`, optional `voice`, `speed` and `tone`). The window's
**Agents** page has the lines to copy, with this Mac's paths filled in, and a button that adds
Voce to Claude Code. By hand:

```sh
claude mcp add --scope user voce -- /absolute/path/to/build/voce mcp
```

`skills/voce/SKILL.md` is a short guide that tells an agent when to use Voce and which voice
to pick. Each request an agent makes is recorded, with the agent's name, in History.

## How the code is laid out

Two packages. `engine` is the only place that touches C. `app` is everything else, in four
layers; a file only uses files from its own layer or the ones above it in this table.

| Layer | Files | What is in it |
|---|---|---|
| **Engine** | `engine/shim.c`, `engine/engine.blood` | The call into audio.cpp: `extern service`, slices as (pointer, length), handles |
| **Rules** (no files, no screen) | `app/script.blood`, `wav.blood`, `wave.blood`, `typing.blood`, `lines.blood`, `voices.blood`, `themes.blood`, `args.blood` | Splitting a script, encoding WAV, waveform peaks, the script box's editing rules, the voice list, the colour themes, the command line's options |
| **Services** (files and other programs) | `app/support.blood`, `background.blood`, `prefs.blood`, `model.blood`, `speaker.blood`, `narrate.blood`, `caramel.blood`, `install.blood`, `history.blood`, `agents.blood` | Where Voce keeps its files, running other programs without waiting, saved settings, finding the model, the two engines behind one `Speaker` interface, speaking a whole script, running Caramel-2 and the downloads in the background, the history file, the lines agents need |
| **Faces** | `app/main.blood`, `mcp_server.blood`, `window*.blood` | The command line, the MCP server and the window: three ways into the same services |

The window is one namespace, `app.window`, in seven files:

| File | What is in it |
|---|---|
| `window.blood` | `Msg`, `State`, and the loop that opens the window and runs it |
| `window_update.blood` | `update`: what each message does |
| `window_script.blood` | The script box: keys and the mouse become edits to the script |
| `window_speaking.blood` | The Generate job, playback, voice samples, saving |
| `window_draw.blood` | `draw`: the sidebar and the script page with its dot display |
| `window_pages.blood` | The Welcome, Agents and History pages |
| `window_parts.blood` | Colours, shared styles (`Look`), buttons and dots |

To learn Blood from it, read in this order: `wav.blood` and `script.blood` (plain functions
and tests), `args.blood` (structs and failures), `engine.blood` (calling C), `speaker.blood`
(services and layers), `caramel.blood` (running another program without freezing),
`main.blood` (`provide` and `needs`), `mcp_server.blood`, then the window files.

## How fast it is

Measured on an M5 Pro, 29 December 2026, with the build `scripts/build.sh` makes (Blood's
default build is the optimised one).

| What | Result |
|---|---|
| Program size | 2.4 MB (the audio.cpp library beside it is 46 MB) |
| Launch until the window is on screen | 0.3 to 0.6 s |
| Memory while idle | about 115 MB |
| Working out one frame of the script page during playback | 0.47 ms, of the 40 ms a frame has |
| Working out one frame of History with 50 entries | 0.34 ms |
| Kokoro: 11 s of speech | 1.5 s, about 7 times faster than real time |

The two frame times come from `app/window_speed_tests.blood`, which draws the window without
a screen: `blood test -k "speed:" --release --show-output`. They cover this app's own code,
not the GPU's work of putting pixels on screen. A development build (`--dev`) is about 16
times slower per frame, so always measure with `--release`.

## Develop

```sh
blood test          # 62 tests; none needs the model or plays sound
blood check && blood lint
blood lint --dead   # code nothing calls
scripts/build.sh
```

## How the window stays responsive

Speaking, downloading and playing all take a while, and the window would freeze if it did
any of them itself. So each runs as another program (`app/background.blood`), and a timer
asks how it is getting on:

- **Generate** runs this same program as `voce say --pieces DIR`. It writes each chunk to a
  folder as it is finished, and the window adds them to the waveform as they appear.
- **Voice samples** are `voce say` too. **Playback** is macOS's `afplay`.
- **Downloads** are the scripts in `scripts/`.

Stop and Cancel end only the program Voce started, by its process number.

## Limits

- English voices only.
- Caramel-2 starts again for every chunk (about a second each time) and its text can use
  its own marks, such as `<p:500>` for a pause. Write numbers out as words for it.
- The script box is the app's own (`app/lines.blood`, `app/typing.blood`,
  `app/window_script.blood`). It has clicking, dragging and Shift+arrows to select, double
  and triple click, Up and Down, word and paragraph jumps, copy, cut, paste, select all,
  undo and redo, and it scrolls to keep the caret in view. It scrolls a whole line at a
  time, the caret does not blink, and a click in a line with accented letters or emoji can
  land a letter off.
- Seeking writes the rest of the recording to a temporary file, because `afplay` can only
  play a file from its start.
- Output is mono: WAV (16-bit; 24 kHz from Kokoro, 48 kHz from Caramel-2) or M4A. No captions.
- The last 50 recordings are kept in `~/Library/Application Support/Voce/takes` for
  History; older ones are removed.
- `build/Voce.app` is signed for this Mac only. Giving it to other people needs an Apple
  Developer ID signature and notarisation, which `scripts/build.sh` does not do.
- It has not yet been run on a Mac other than the one it was written on.

## Licences

Voce's own code is under the MIT licence: see [LICENSE](LICENSE). The projects it is built
on, and what the GPL libraries inside `Voce.app` mean if you pass the app on, are in
[THIRD_PARTY.md](THIRD_PARTY.md).

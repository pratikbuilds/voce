# Decision log

What was decided, why, and what went wrong on the way. Newest section last.
Written 2026-12-28, during the first build of the MVP.

## 1. Market research (before building)

Question: do apps like this already exist?

Yes. Local text to speech on the Mac is a crowded space:

| App | What it is | How it differs from Voce |
|---|---|---|
| [Voicebox](https://github.com/jamiepine/voicebox) | Open-source local voice studio | Larger scope |
| [MimikaStudio](https://github.com/BoltzmannEntropy/MimikaStudio) | Mac app, several engines, voice cloning, MCP server | Business Source License, unsigned DMG |
| [Out Loud](https://sourceforge.net/projects/out-loud/) | Free, open-source, Kokoro, cross-platform | No agent interface found |
| [Spokio](https://apps.apple.com/app/id6761289149) | Mac App Store, offline, aimed at voiceovers | Closed source, English only |
| [Kokori](https://www.producthunt.com/products/kokori) | Mac app with a local API server | Closed source |
| [KokoroTTS](https://github.com/kjyv/KokoroTTS/wiki) | Open-source Mac app that speaks selected text | Not for long narration |
| Kokoro MCP servers, [Local Voice MCP](https://www.pkgstats.com/pkg:@codecraftersllc/local-voice-mcp) | Agent tools, no window | Python or Node, no app |
| audio.cpp's own WebUI | Browser studio for 185 model families | Not a native app |

What I did not find: an open-source app that is native (no Python, Node or browser), has a
window, a command line and an MCP server in one binary, and is small enough to read in an
afternoon. Nothing wraps Caramel-2 in a native app either.

**Decision: build it.** The goal is to learn Blood and share the result. The app does not
need to beat Voicebox; it needs to be small, real and readable. These figures come from web
search summaries and were not verified by installing each app.

## 2. Scope of the MVP

- **macOS on Apple silicon only.** Hex's Linux and Windows support is a large share of its
  host code. One platform keeps the project readable.
- **One binary, three interfaces** (window, CLI, MCP). They share one pipeline
  (`narrate_to_file`), so a fix in one fixes all three.
- **Name: Voce** (Italian for "voice"). A working name; easy to change, it appears in
  `scripts/build.sh`, `app/model.blood` and the usage text.

## 3. Engine: audio.cpp, model: Kokoro-82M

- **audio.cpp** (v0.9.9, Apache 2.0) was chosen by the user over sherpa-onnx. It ships a
  prebuilt macOS arm64 Metal library with a C API, so no CMake build is needed.
- **Kokoro-82M** (`kokoro-82m-q8_0.gguf`, 190 MB, Apache 2.0) is small, fast and has 28
  English voices in one file. Measured here on an M5 Pro: 24.1 s of speech in 1.78 s
  including model load.
- **Pinned, with checksums.** `scripts/fetch-deps.sh` pins the audio.cpp release and the
  SHA-256 of both downloads. audio.cpp releases every week or two; upgrading is a deliberate
  edit of that script.
- **English only for now.** The small model file handles other languages only with extra
  resources (a 930 MB multilingual file exists). Kokoro also requires the language to match
  the voice, which `voices.language_of` derives from the voice id.

### Caramel-2 was first left out (superseded by section 10)

You asked for [Caramel-2](https://github.com/naklecha/caramel-2) and agreed to run it as a
Python helper process. I did not build that, for three reasons:

1. Your last message said "lets just use audio.cpp", and audio.cpp does not support Caramel-2.
2. It needs a 2.4 GB download plus Python, `uv` and `ffmpeg`. Downloads here ran at roughly
   120 to 500 KB/s, so the model alone would have taken one to several hours.
3. It would add a second language and a process protocol to a project whose point is to be
   understood.

The code is ready for it: Caramel-2 would be one more `layer` of the `Speaker` service in
`app/speaker.blood`. Nothing else would change. **Open question for you**: add it as a helper
process next, or wait for a native port?

## 4. Architecture

Copied from Hex's shape, shrunk to two packages:

```
engine/   the only package that touches C
  shim.c         flat C functions over audio.cpp
  engine.blood   extern service Shim  ->  private wrappers  ->  service Tts
app/      everything else, pure Blood
  Speaker service (Kokoro layer, Fake layer)
  narrate -> wav -> file
  main (CLI), window, mcp_server
```

- **A C shim instead of binding audio.cpp directly.** audio.cpp uses C structs,
  NUL-terminated strings and pointer-to-pointer outputs. Blood's FFI is simplest with
  (pointer, length) slices and integer handles. `shim.c` is 194 lines and has no logic.
- **Two services, `engine.Tts` and `app.Speaker`.** `Tts` mirrors the engine (load,
  synthesize, free). `Speaker` is what the app wants (speak this text in this voice). The
  second engine, when it comes, implements `Speaker` and need not look like audio.cpp.
- **Blood forced the `Tts` service, and it was right.** My first version had app code
  `provide` the C service where it was needed. The compiler refused: only `main` may hand out
  a C service or a layer that needs one. So `engine` now wraps `Shim` in an ordinary service,
  `main` provides `Shim` and `Tts.Live` once, and no other function mentions C.
- **Fakes for tests.** `Tts.Fake` and `Speaker.Fake` return silence sized by the text. All
  30 tests run without the model, without sound and without touching the real disk
  (`std.sys.MemFs`).
- **`app` declares `caps` without `.Net`.** The compiler refuses any network use in the app.
  "Nothing leaves your Mac" is checked, not promised. (The audio.cpp C library is outside
  that check; it is trusted code.)

## 5. Smaller choices

- **Own WAV encoder (34 lines)** instead of Blood's `audio` package. A WAV header is 44
  bytes; writing it is a good first exercise and avoids a dependency.
- **Hand-written argument parser** instead of the `cli` package, for the same reason: four
  options, readable in one screen.
- **Playback through `afplay`**, macOS's built-in player, started as a separate process.
  Blood's `audio` package cannot reach the speakers, and Hex's own player is 700 lines of
  Objective-C. Cost: no pause button, no progress bar.
- **Clipboard through `pbpaste`** and Finder through `open -R`, for the same reason.
- **Chunks of at most 300 bytes, joined with 250 ms of silence.** Speech models make more
  mistakes on long input. Both numbers are constants in `app/narrate.blood`.
- **Speed is passed as text** ("1.0") all the way to C. audio.cpp takes options as strings,
  so converting to a float and back would add code and nothing else.
- **The window speaks one chunk per timer message.** `ui` runs `update` on the window's
  thread, so speaking a whole script in one call would freeze the window. Each `Step`
  message speaks one chunk and schedules the next, and the window redraws in between. This
  needs no threads. Cost: the window is unresponsive for the fraction of a second each chunk
  takes.
- **A model path you name is never silently replaced.** `--model /wrong/path` used to fall
  back to the default model and succeed. It now fails with a message. Found by testing the
  built binary, then covered by a test.
- **The model lives in `~/Library/Application Support/Voce/models`**, so the app works when
  started from Finder, where the current folder is `/`.

## 6. Problems hit and how they were solved

1. **Blood refuses symbolic links inside a package.** audio.cpp's archive has one library
   file and two links to it. Fix: keep only the real file, named `libaudiocpp.0.dylib`, and
   link with `libs: ["audiocpp.0"]`.
2. **Test programs could not find the library.** The library's install name is
   `@rpath/libaudiocpp.0.dylib`, and Blood's test binaries live in a cache folder with no
   search path. Blood also does not pass `DYLD_LIBRARY_PATH` to tests. Fix:
   `fetch-deps.sh` rewrites the library's install name to its absolute path in the checkout
   (`install_name_tool -id`) and re-signs it. `build.sh` rewrites it again to
   `@executable_path/../Frameworks/` inside `Voce.app`.
3. **Kokoro needs eSpeak-ng.** The first real run failed with "Could not load eSpeak-ng".
   Kokoro uses it to turn English words into phonemes, and audio.cpp looks for it in
   Homebrew's folder. Fix: `brew install espeak-ng`, added to `fetch-deps.sh`.
   **This matters for sharing**: eSpeak-ng is GPL 3.0. Voce does not bundle it; each user
   installs it. Bundling it would put GPL obligations on the whole app.
4. **`ui.run` cannot take an `update` that uses services.** The compiler rejected it
   ("block_expand"). Fix: the separate `ui.app` package's `run`, which is written to accept
   such a closure.
5. **`try` wraps exactly one kind of failure.** `Process.run` has two, so `try` on it does
   not compile. Fix: `let out: Option<Output> = try ...`, in one helper, `run_tool`.
6. **Blood's package fetch is one large git clone** (about 240 MB) and took over ten minutes
   on this connection. It is cached in `~/.cache/blood` afterwards.
7. **A 48 MB library inside a package disables Blood's test result cache** (limit 16 MB).
   Tests still run in a few seconds, so this was left alone.

## 7. Window redesign (same day, after your feedback)

You said the first window's design and flow were poor. What was wrong, and what changed:

| First version | Now |
|---|---|
| Title overlapped the close buttons | Top padding clears them |
| Script shown twice with no purpose | One entry row; the panel under it shows the numbered chunks the script will be spoken in, dimmed once spoken |
| "Speak" and "Save as WAV" each generated the audio again | One action, **Generate**. Then **Play** and **Save WAV** reuse that recording |
| No way to stop | **Stop** ends a job or playback |
| No progress shown | A progress bar while generating |
| Voices listed as `af_heart` | "Heart · Female · American" |
| Save could write audio that no longer matched the screen | Changing text, voice or speed clears the result |
| Long scripts only by clipboard | Also `voce open script.txt` |
| Blood's default theme: red accent, large rounded controls | macOS dark greys, system blue, 13 pt text, 28 pt buttons |

You also said the app looked like Blood rather than like a Mac app. `ui` draws every pixel
itself on the GPU; it does not use AppKit buttons or lists, so nothing looks native for free.
The colours are now a small `palette()` function in `app/window.blood`, and the buttons are
one 25-line `button` function there instead of `ui.kit.button`, whose red cannot be changed
from outside. Two limits remain: the window is always dark (it does not follow the system's
light or dark setting), and the speed control is still `ui.kit.segments`.

Still weak: the entry field is one line, so a pasted script is edited elsewhere. A real
multi-line editor is the next UI job. `ui` offers two (`v.editor`, `v.platform_field`); I
could not work out either well enough from its source to explain it, so neither is used.

## 8. What was verified, and how

- `blood test`: 30 tests pass. `blood check` passes. `blood lint` reports 5 advice-level
  notes and no warnings (see below).
- CLI: real speech files made with three voices; a four-paragraph script (24.1 s);
  error paths for a missing file, empty text, unknown voice, bad speed and a wrong model path.
- MCP: a real session over a pipe (`initialize`, `tools/list`, two `tools/call`). Output was
  clean JSON with nothing on standard error.
- Window: opens from `Voce.app` and draws correctly with a short and a long script (checked
  by screenshot). One generate-and-play run completed in the first layout ("Playing 3.58 s
  of audio"). In the redesigned layout a 23 s script was generated and played, and the
  progress bar, Stop, and the Play / Stop / Save row were seen in screenshots. I did not
  make those clicks (this session cannot control the mouse), so they were presumably yours;
  a logged run confirmed the window never starts a job by itself.
- **Not verified:** that the audio says the right words. I checked the files are well-formed
  and not silent, but I cannot listen. Generate, Stop, Play, Save WAV, Paste, the voice
  list and the speed control are covered by tests of their logic, not by clicking.

## 9. Known gaps

- Lint advice left in place: three functions take several `str` parameters in a row
  (`narrate_to_file`, `speak_to_file`, `raw_synthesize`). A small `Request` struct would fix
  it. Two discarded `try` results are deliberate and commented.
- No multi-line editor. `ui` has one (`v.editor`), but it needs document and ownership
  plumbing beyond `ui.app.run`.
- No captions (SRT), no loudness normalisation, no MP3 or M4A.
- No app icon, no Developer ID signature, no notarisation. No licence chosen for the code.
- Blood is pre-alpha and released three versions in the three days before this was written.
  The compiler is pinned to 0.0.25 in `workspace.blood`.

## 10. Caramel-2 added as a second engine (same day)

You asked to hear Caramel-2 and to support both engines. Both are now in the app.

- **Samples to listen to** are in `build/samples/`: the same sentence from Caramel-2
  (female, male excited, thinking) and from Kokoro (Heart, Michael). I cannot hear them.
- **The voice decides the engine.** There is no engine switch. `caramel-2-female` and
  `caramel-2-male` are two more voices at the top of the list; choosing one swaps the Speed
  control for a Tone control, because that is what each engine can do.
- **Caramel-2 runs as a separate program, once per chunk**, exactly as its README shows:
  `python caramel.py --voice V --tone T -o OUT.wav -- "text"`. Voce then reads the WAV file.
  - Why not link it like Kokoro: it is Python on Apple's MLX; audio.cpp cannot run it.
  - Why no helper script of our own that keeps the model loaded: starting Python and loading
    the model measured about 1 second per chunk, against 4 to 14 seconds to speak a chunk.
    Saving that second would need our own Python code plus a two-way pipe protocol in Blood
    (`std.sys.spawn_io`). Not worth it yet. This way Voce contains no Python at all.
  - Cost: `voce` now needs `.Process` to speak with these voices, and Caramel-2 is a separate
    2.4 GB install (`scripts/fetch-caramel.sh`, pinned to one commit).
- **The window does not wait for it.** A chunk takes seconds, so the window starts
  Caramel-2 in the background (`caramel.start`) and asks four times a second whether it has
  finished (`caramel.poll`). A one-line shell script writes the exit status to a file when
  Caramel-2 ends; that file is the signal. Stop kills it (`caramel.cancel`). The command
  line and MCP server simply wait (`caramel.speak`).
- **A WAV reader was needed** (`wav.decode`, 16-bit and 24-bit), because Caramel-2 writes
  24-bit 48 kHz files. Voce's output stays 16-bit.
- **`Delivery` struct.** `speak(text, voice, speed)` became `speak(text, how)` with
  `Delivery { voice, speed, tone }`. It also removed two of the linter's "too many strings in
  a row" notes.
- **Shorter chunks for Caramel-2** (200 bytes, Kokoro 300): its README says long text causes
  most of its mistakes.
- **Four takes per chunk** (`caramel.TAKES`), Caramel-2's own default: it makes four and
  keeps the cleanest. Setting it to 1 is about twice as fast.
- **ffmpeg is installed** because Caramel-2 uses it in its final audio step. It runs without
  ffmpeg, but that is not what its author ships.

A bug found on the way: **Paste could never have worked.** `std.sys.argv_command` discards a
program's output, so `pbpaste` always returned nothing. `run_tool` now keeps the output.
Paste has still not been clicked in the real window.

Checked: Caramel-2 through the command line (7.8 s of speech in 8.8 s, two chunks), through
MCP, and the window's start / poll / cancel path through a temporary debug command (a line
with quotes and a dollar sign came back intact; cancel left nothing running). The window was
seen with a Caramel voice selected, by screenshot. Generating with a Caramel voice by
clicking has not been done.

## 11. Glass redesign and model inspector (same day, after your feedback)

You said the window felt slow, looked like an old Mac app, and should show the model and its
settings.

- **Native glass.** The window's backdrop is now macOS's own glass (`NSGlassEffectView` on
  macOS 26 and later), switched on with `ui.Window.set_glass`. `ui.app.run` gives no access to
  the window, so `app/window.blood` holds a copy of that 45-line function, `run_on_glass`,
  with three lines added. If `ui.app.run` changes in a later Blood, this copy must follow.
- **Three panels**: voices grouped by engine on the left, the script in the middle, and an
  inspector on the right. Panels use `glass: .Surface`, buttons are capsules with
  `glass: .Pill`, and the colours are white at low opacity so the glass shows through.
- **Inspector.** It names the model behind the chosen voice, whether it is installed or
  loaded, what it runs on, its size, sample rate, chunk size and rough speed, then that
  engine's settings and the Generate button. The facts are two constant tables in
  `window.blood`; they are written by hand, not measured live.
- **Quality setting for Caramel-2** (Fast / Balanced / Best = 1, 2 or 4 takes per chunk).
  The window starts on Balanced; the command line keeps Caramel-2's default of 4 and gained
  `--takes`.
- **Speed.** Kokoro is now loaded when the window opens, so the first Generate no longer
  waits for it. I do not know which part felt slow to you, so this is a guess at the cause.
- **Mobbin.** You installed its plugin, but its server needs you to sign in, and its
  library covers iOS and web only, not macOS. This design was made without it.
- **A mistake of mine:** one screenshot was taken as a screen region and caught another
  window on your screen (a video) instead of the app. I deleted the file. Screenshots are
  taken of the app's own window only.

Not verified by clicking: the new layout was checked by one screenshot of its opening state.

## 12. Third window: one script, a voice with a colour (2026-12-28)

The glass three-panel window was rejected: it looked untasteful, the Generate
button was stranded, and the script appeared twice (once in the field, once in
the chunk list). A Mobbin search (web apps only; Mobbin has no Mac apps) gave
three layouts; the user picked "editor with a settings rail" and asked for it
to be more fun, pastel, and not a copy of ElevenLabs.

- **The script is shown once.** The chunk list is gone. Progress is a row of
  beads beside the Stop button, one per chunk.
- **Our own script box (`app/typing.blood`).** Blood 0.0.25 has a one-line
  field and a shared-document editor whose wiring (owners, revisions, edit
  deltas) we could not explain. So the window draws the script as wrapped text
  and handles keys itself: type, Backspace, Left, Right, Enter, Cmd+V.
  Known limits: no clicking to place the caret, no Up/Down, no selection,
  no undo. The caret is a "|" character put into the text.
- **Each voice has a pastel.** Eight pastels are shared out in voice order.
  The chosen voice's pastel washes the window, fills its card, the chosen
  settings and Generate.
- **Settings and actions sit under the script**, with Generate at the end of
  the action row. The right rail holds the voice card (with the model facts)
  and the cast of voices, two to a row.
- Mockups and the Mobbin board are in `build/redesign/`.

## 13. One colour, real buttons, and downloading models in the window (2026-12-28)

Feedback on section 12: the per-voice pastels looked bad, the Generate button
looked wrong, the script area was not clearly a text area, and nothing in the
window explained how a model gets onto the Mac.

- **One colour.** The pastels are gone. The accent is macOS system blue; the
  rest is white at some opacity on the dark glass.
- **Buttons are rows, not `button_box`.** `button_box` puts its label at the
  top of the box, which we had been correcting with hand-tuned padding. A row
  with `align` and `justify` set to `.Center` centres the label properly.
  Blood's `ui` has no AppKit button to use: it draws everything itself.
- **The script sits on a bordered page** that scrolls. The border turns blue
  while the page has the keyboard.
- **Models download from the window (`app/install.blood`).** When the chosen
  voice's model is missing, a card says what the download is and offers a
  Download button, and Generate is disabled. The button runs the same shell
  script a developer would run (`scripts/install-kokoro.sh` or
  `scripts/fetch-caramel.sh`) in the background; the window reads the script's
  log every half second and shows its last line. `scripts/build.sh` copies
  both scripts into `Voce.app/Contents/Resources`.
- An app opened from Finder has no Homebrew on its PATH, so both scripts add
  `/opt/homebrew/bin` themselves.
- Not done: cancelling a download, and a progress figure for Caramel-2.

## 14. A brand, a sidebar, icons and a waveform (2026-12-28)

Feedback on section 13: still not creative enough; think about branding and
how information is shown; icons are welcome.

- **Brand.** Voce has a mark (the SF Symbol `waveform` on a rounded square)
  and one signature colour, a warm orange-red (`BRAND`, 0xff6a3d), the way
  Apple's own apps each have a tint. Nothing else in the window is coloured.
- **Sidebar on the left**, as Mac apps have it: the mark and name, then the
  voices grouped by model. Each group heading carries an icon saying whether
  its model is on this Mac.
- **Icons are SF Symbols**, drawn with `v.system_symbol_styled`. The model's
  facts are four icon-and-words pairs in the header instead of a table.
- **The recording is shown as its waveform** (`app/wave.blood`), drawn with
  `v.canvas`, with Play, Stop, its length and Save beside it. It grows as each
  chunk is spoken, which replaces the progress beads.

## 15. Sidebar edge to edge, motion, clear glass (2026-12-28)

- The sidebar was a rounded panel inset from the window edge, so the window's
  three round buttons straddled its corner. It now runs edge to edge down the
  left side with the buttons inside it, and is a shade darker than the rest.
- Panels no longer use `glass: .Surface`: on this window it drew as flat grey.
- The window glass is `.Clear` instead of `.Regular`.
- Motion: `animate: true` on voice rows, buttons and the script page (colours
  fade, the page springs to a new size); `fade_enter` on the recording strip
  and the download card; unspoken waveform bars breathe (`Drift.Breathe`) and
  a quarter circle spins (`Drift.Spin`) while generating.
- Not seen running: the generating and finished states. Synthetic clicks from
  the terminal did not reach the window, so only the idle window was checked
  by screenshot.

## 16. No colour (2026-12-28)

The orange-red brand colour from section 14 was my guess and the user hated
it. Asked directly, they chose no colour: the accent is white with near-black
lettering, and the icons are grey. The waveform mark stays.

## 17. A moving dotted waveform, a history, and a skill for agents (2026-12-28)

- **The waveform is a grid of dots** (72 columns of 7), in the spirit of the
  dot scope in Hex. A first try drew each column as one dashed canvas line;
  the dash length turned out to be in pixels and the dots merged, so every dot
  is now its own small box. That also lets `animate: true` fade each dot.
- **It moves with playback.** Playback is the `afplay` program, which tells us
  nothing, so the window notes the clock when it starts (`std.perf.now_ns`)
  and a `PlayTick` message every 33 ms works out how far through it is.
  Played dots are bright, the rest dim, and the current column swells.
- **History (`app/history.blood`).** One JSON line per recording in
  `~/Library/Application Support/Voce/history.jsonl`: when, who, voice, text,
  file, seconds. The MCP server records the name the agent gave when it
  connected (`clientInfo`); the window records "You". The sidebar's History
  button shows the list. `voce say` does not record yet.
- **`skills/voce/SKILL.md`** tells an agent when and how to use Voce, by MCP
  or by command line.
- `VOCE_DEMO=1` opens the window with a made-up waveform part way through
  playing. It exists so the player can be looked at without clicking.

## 18. The player fills its strip (2026-12-28)

The waveform had a fixed width and left a hole before the time. Three audio
players on Mobbin (Epidemic Sound, Krea AI, [untitled]) all do the same thing:
a play button, a waveform that takes all the width between, and
"elapsed / total" at the end. The strip now does that. The number of columns
comes from the window's width (`v.width()`); `s.wave` keeps 240 values and each
column reads the one the same share of the way along. Play and Stop are one
button, and Save is an icon.

## 19. A dot display as Voce's look, a welcome screen and an Agents page (2026-12-29)

- **One idea carries the design: a dot display**, like a hi-fi or a departure
  board. The waveform, the "VOCE" wordmark (four letters as 7 rows of 5 dots
  in `WORDMARK`), the download bar and the status lamp are all dots. Small
  labels are capitals in the fixed-width face; reading text stays in the
  system face. Still no colour.
- **The display is always there**, at the top of the script page: voice name,
  a lamp with one word (STANDBY, GENERATING, PLAYING, RECORDED, NOT ON THIS
  MAC), the dots, the play button and the model's facts. Before, the player
  appeared and disappeared and the page jumped.
- **Choices sit in one track** (`segment`) instead of loose pills, and the
  speed setting shares the bottom row with Generate.
- **On this glass a see-through white reads as flat grey**, so cards and unlit
  dots are darkened with see-through black instead.
- **Welcome screen** (`draw_welcome`): shown until "Start speaking" is pressed
  once (a marker file, `~/Library/Application Support/Voce/welcomed`). Step 1
  downloads Kokoro with a dot progress bar; step 2 offers the Claude Code line.
  The layout follows the numbered setup lists of Graphite and Resend on Mobbin.
- **Agents page** (`draw_agents`, `app/agents.blood`): three lines to copy
  (Claude Code, any MCP client, the skill) and what the two tools do. The
  skill folder is now copied into Voce.app by `scripts/build.sh`.
- **Bug found on the way:** `std.sys.Env.arg(0)` is the first word after the
  program's name, not the program's path. The in-app download only found its
  script when the app was started from the checkout. `app.install.program()`
  now asks `std.sys.Process.self_path()`.
- **The window opens before the model loads.** Loading Kokoro at start-up held
  the window back for several seconds after each rebuild; the first Generate
  loads it instead.
- `VOCE_DEMO=welcome|agents|history|player` opens one view directly, so each
  can be looked at without clicking.

## 20. Colour themes, after Rex (2026-12-29)

Monochrome on grey glass had no character. The Rex terminal's answer is a
theme of three decisions: the whole canvas is tinted, the text is tinted to
match, and one accent does all the pointing. Voce now does the same
(`app/themes.blood`): six themes of its own (Phosphor, Iris, Sakura, Matcha,
Sky, Mono), each just `canvas`, `text` and `accent`. `palette(k)` works every
other shade out from those. The canvas tint is laid over the glass at 86%, so
a little of the desktop still shows. The lit dots, the wordmark, the chosen
voice and Generate take the accent. The sidebar's row of dots switches theme,
and the choice is kept in `~/Library/Application Support/Voce/theme`.

## 21. First round of "what a user would want" (2026-12-29)

- **Script box:** Cmd+Z (the last 200 versions are remembered), Cmd+A (the next
  key replaces everything), Option and Cmd with the arrows (word and
  paragraph jumps), Home, End, forward Delete, and Cmd+Enter for Generate.
  `typed` now gets a copy of the text so it can work out where a jump lands,
  and sends one `Caret(position)` message instead of `Left`/`Right`.
- **Still not a real editor.** Clicking to place the caret and Up/Down need to
  know where each line wraps, which only `ui` knows. `ui`'s own editor
  (`v.editor` with a `SharedDocument`) was looked at again: it expects the app
  to turn key presses into `ui.doc.Edit` values and manage pane owners and
  revisions, with no worked example to learn from. Left for a step of its own.
- **Voice samples:** the speaker icon on a Kokoro voice row plays "Hi, I'm
  Bella. This is how I sound." The sample is made once and kept in
  `~/Library/Application Support/Voce/previews/`. Kokoro makes one on the
  spot. Caramel-2 needs several seconds, so its sample is started in the
  background like a Generate chunk (`app.caramel.start`), and `SampleStep`
  checks on it every quarter second. Generate waits while one is being made,
  because Caramel-2 has one scratch file.
- **Takes are kept:** each recording made in the window is its own file in
  `.../Voce/takes/`, so History can play it. Nothing deletes old takes yet.
- **History:** "Use script" puts an entry's words and voice back in the script box.
- **Agents:** "Connect to Claude Code" runs the `claude mcp add` line in a
  login shell (`zsh -lc`, so `claude` is found as it is in a terminal).
- **Not done:** Space to play or pause (a window-wide Space key could fire
  while typing, and key presses cannot be tested from here), clicking the
  waveform to seek (`afplay` cannot start part way in), per-sentence
  regeneration, pronunciation and pauses, other file formats, cancelling a download.

## 22. Clean-up and measurements (2026-12-29)

- **Measured before changing anything.** `app/window_speed_tests.blood` draws
  the window without a screen and times a frame. Result: 0.47 ms a frame in
  the optimised build, 7.7 ms in a development build. `blood build` makes the
  optimised one by default, so the shipped app was already fast; nothing
  needed speeding up for its own sake. The numbers are in the README.
- **`blood lint --dead`** found one unused function (`model_state`), removed.
  Three items are used only by tests, on purpose: the two fake engines and
  `engine.abi_version`.
- **One place for file locations** (`app/support.blood`): six files each
  built `~/Library/Application Support/Voce/...` by hand, and four made a
  folder then wrote a file. Saved settings moved to `app/prefs.blood`, so
  `themes.blood` is only colours and `agents.blood` only command lines.
- **One path for every edit to the script** (`edit` in `window_update.blood`).
  Typing, pasting, erasing, undo, Clear and "Use script" each used to reset
  the same four things themselves. The arrow keys send `Move(Motion)` and
  `app.typing.go` works out where the caret lands, so `draw` no longer copies
  the whole script every frame for the key handler.
- **The "2 chunks · 310 characters" note** was worked out on every frame by
  splitting the script again. It is now kept in `State.note` and refreshed
  when the script or voice changes.
- **Shared styles** (`Look` in `window_parts.blood`): four pages each defined
  their own title, card and small-text styles, with slightly different sizes.
  They now share one set. A voice row's styles are made twice a frame, not 30 times.
- **`window.blood` (1,500 lines) became six files** in the same namespace,
  split by job: state and loop, update, speaking, draw, pages, parts.
- **Left alone:** the lint's `silent_try_discard` notes. Each marks a place
  where a failure is ignored on purpose (a closed pipe, a folder that already exists).

## 23. A true waveform, seeking and pause (2026-12-29)

- **The waveform was a solid block.** Each column showed the single loudest
  sample of its stretch, and nearly every stretch of speech has one loud
  sample. Columns now show the average loudness (`app.wave.levels`), which
  is low for soft sounds and gaps and high for vowels. Checked against a real
  9-second Kokoro recording before changing the code.
- **Smaller dots, more rows** (11 rows of 3-point dots, was 7 of 4), so a
  column has six heights to show, not four.
- **Seeking.** Click anywhere on the waveform to play from there; two buttons
  skip five seconds back and forward. `afplay` can only play a file from its
  start, so `play_from` writes the rest of the recording to a scratch file
  (`app.wave.tail`) and plays that.
- **Stop during playback is now pause.** The playhead stays, and Play goes on from it.
- **`PlayTick` carries a run number.** Every seek starts a new chain of
  timers; a tick from an older chain is ignored, so they cannot pile up.

## 24. A script box that behaves like a text editor (2026-12-29)

- **What was wrong.** The box showed the script as one block of wrapped text
  and only knew keys I had written by hand. No mouse, no selection, no copy.
- **What `ui` offers, checked again.** `v.field` and `v.text_field` have
  selection, clipboard and undo built in but are one line only (they turn
  line breaks into spaces). `v.editor` is multi-line but leaves every key
  and click to the app and has no worked example. `v.platform_field` is not
  backed by a native editor on the Mac. So the box stays our own.
- **The box now lays out its own lines** (`app/lines.blood`). `wrap` decides
  where lines break from a table of character widths that `draw` measures.
  Because the app knows what is on each line, it can map a click to a
  character, move the caret up and down, and draw a selection.
- **A selection is two places**, `anchor` and `caret`. Each line is drawn as
  up to three pieces: before the selection, the selection on a wash of the
  accent, and after it. The caret is a thin bar between pieces, not a
  character put into the text as before.
- **Every change is `replace(from, to, piece)`**: typing, pasting, cutting,
  Backspace and Delete, with or without a selection.
- **Scrolling still belongs to `ui`.** The input handler sits on the block of
  lines inside the scroll area, so the rectangle it is given moves with the
  page and a click lands on the right line however far it is scrolled.
- **Tested without a screen.** A test opens a headless window, presses and
  drags at real coordinates and checks the caret and selection.
- **Cost.** A frame of the script page went from 0.47 ms to 0.67 ms.

## 25. Getting ready to ship (2026-12-29)

- **One way to do slow work** (`app/background.blood`). Generate, voice
  samples, downloads and playback each used their own shell wrapper, and
  Kokoro ran inside the window, freezing it for seconds per chunk. Now all
  four are background jobs with a name, a log, a pid file and a status file.
  Stop and Cancel end the job by its process number; before, Stop ran
  `killall afplay`, which would have stopped any other program's `afplay` too.
- **The window no longer loads a model.** Generate runs this same program as
  `voce say --pieces DIR`, which writes each chunk and then a marker file.
  The window reads a chunk only once its marker exists. Cost: about half a
  second to start the program per Generate. Gain: no freeze, one code path
  for both engines, and about 190 MB less memory in the window.
- **The script box scrolls itself** to keep the caret in view. `ui`'s scroll
  area cannot be moved from the app, so the box draws only the lines from
  `first` down, and `app.lines.first_shown` picks `first`. The box's height is
  only known when an event arrives, so every script-box message carries the
  first line shown and how many lines fit (`Msg.Script(edit, first, rows)`).
- **Redo** is a second list of versions; undo and redo are one function.
- **eSpeak-ng travels inside the app.** audio.cpp reads two environment
  variables for its location; `engine/shim.c` sets them when the app's own
  copy exists. Kokoro has no load option for this (checked by asking the
  library for its option list), so the environment variables are the way.
- **Licence: MIT for the source.** The built app also contains eSpeak-ng and
  pcaudiolib, which are GPL 3, so a copy of the app passed to someone else
  falls under the GPL as a whole. `THIRD_PARTY.md` says this plainly.
- **M4A** comes from macOS's own `afconvert`. **Old recordings** beyond the
  newest 50 are removed after each Generate.
- **The icon** is drawn by a short Swift script, in the window's dot style.
- **Tested in the real window** with computer use: Generate, Stop, seek,
  pause, paste, scrolling, voice samples, History, Agents, both saves. That
  found two bugs the tests had missed: saving M4A failed when
  `~/Documents/Voce` did not exist yet, and a marker file left by a stopped
  or earlier job made the next Generate take in a chunk of the old script.
  Both are fixed, the second with a test.
- **The model's name in the display is a link** to its makers' page.
- **Not done:** Developer ID signing and notarisation (needs the owner's
  Apple account), a run on a second Mac, widths for non-ASCII characters.
- **Three themes, not six** (Sky, Mono, Sakura). Six was more choice than
  the feature deserves. A saved theme that no longer exists falls back to
  Sky, because themes are saved by name.

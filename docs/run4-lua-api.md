# RUN4 Lua API v1

Target **RUN4 2.1** for new scripts. Lua handles notes, patterns, parameters and the display. RUN4 renders the audio graph and routes it through the host track. Share the Lua script and its assets as a package.

## Choose a starting point

| What you want to build | Where to start |
|---|---|
| A playable synth with its own sound | [First Voice](#start-with-a-playable-instrument) and the [FM and sample recipes](#sound-design-recipes) |
| A sequencer for the track's existing instrument | [Independent Script Play, Stop and Record](#independent-script-play-stop-and-record) and MIDI routing |
| A performance instrument with macros and visual feedback | [Parameters and performance display](#parameters-and-performance-display) and the [macro recipe](#add-a-performance-macro-and-a-freeze-button) |
| A script to share or hand back to an agent | [Use this guide with an authoring tool](#use-this-guide-with-an-authoring-tool) |

One script is active in the app at a time. It can run several pattern lanes and send MIDI to track instruments. Its own patch has one stereo output. In Poly, the track carrying the Script layer receives that output. Layers in the patch share its voice count and effects rack.

In an AUv3 host, only one RUN4 plug-in instance per host process can use the Script layer at a time. The first instance to claim the script runtime keeps it for that instance's lifetime. If you use several RUN4 plug-ins in the same host process, load your script in the instance that owns the Script layer.

## Starter pack

[First Voice, MIDI Steps and Macro Voice](examples/starter-pack/README.md) are complete examples with editable Lua source, control maps and instructions for standalone and AUv3. Import each example's ZIP individually or select its source folder in **Settings › Scripts › Import… › From Files…**.

## Bringing a community script to RUN4 2.1

RUN4 2.1 still uses Lua API v1. The three starter scripts work on 2.0 as well. The additions below help when importing existing scripts. They are separate from the module names you can use in a native RUN4 patch.

**Find the right transport.** On a Poly track, **SCRIPT** starts or stops the script’s pattern. **SEQ** previews the track’s steps. Each has a **PRINT** button for recording its own pattern to Tape. Hold the main **REC** button to choose the length and count-in. Use **TAPE** in the bottom row to play the recording after the take finishes. A script can hide its transport or map recording to its own keys.

**Check the sound source.** For a live looper in standalone, choose **… › Routing › Source › Mic** on the script card. Keep monitoring off when using speakers. Record a short sound with the script’s capture controls, switch Mic off and play the loop. In AUv3 check the input supplied by the host. Granular Tape can pick an audio file in AUv3 even when the standalone project sample picker is unavailable.

| Imported script uses | What to check in 2.1 |
|---|---|
| A custom engine | RUN4 evaluates supported engine code in its own runtime. It does not launch SuperCollider or load compiled plug-ins. Try the actual sound as well as the display. |
| Wavetables, grains or effects | Support now includes VOsc, GrainIn, NHHall, DiodeRingMod and FFTSubbandPower. Available operations and sound can differ from the original engine. |
| SoundFile | Test with a readable RIFF/WAVE file inside the script sandbox. Seek offsets count frames. Reads use interleaved samples. |
| An nb note player | If the requested library is missing, RUN4 provides a limited MIDI adapter for common nb paths such as `include('nb/lib/nb')`. A supplied library takes precedence. Choose a connected MIDI port and check the receiving instrument. The adapter sends on channel 1. |

The adapter supports `nb:init()`, `nb:add_param(id, name)` and the parameter’s `get_player()`. The player provides `note_on`, `note_off`, `play_note` and `stop_all`. Velocity is normalized from 0 to 1 and timed notes use beats. The adapter does not install external mods or synth engines.

If a script opens but stays silent, read **… › Settings › Diagnostics** on its card. For a missing library, check that the package includes its dependencies. An unavailable engine feature can affect just one sound. For an engine memory warning, try a lighter patch. MIDI output needs a destination even if the script itself produces no audio.

## Check capabilities before using optional APIs

`run4.api_version` identifies the API contract. Optional features also depend on the host. Read `run4.features or {}` and check for the function you call. For instance, Macro Voice follows Macro 1 when the standalone performance API is available and uses its local cutoff on AUv3.

```lua
local run4 = require "run4"
local features = run4.features or {}
local can_watch = features.performance_tools == true
  and run4.performance and type(run4.performance.watch) == "function"
local macro

local function start_macro_watch()
  if can_watch then
    run4.performance.watch(function(frame)
      macro = frame.macros and frame.macros[1]
      -- Refresh your sound or display here.
    end)
  end
end

local function cutoff_for_voice(local_cutoff)
  if type(macro) == "number" then return 100 * (80 ^ macro) end
  return local_cutoff
end

local function stop_macro_watch()
  if can_watch then run4.performance.watch(nil) end
  macro = nil
end
```

Call `start_macro_watch()` from your script's `init()` and `stop_macro_watch()` from `cleanup()`. Use `cutoff_for_voice()` when applying the parameter. For project edits, use the same pattern with `features.project_music` and the relevant function, such as `run4.poly.edit`. Offer that action only when available. Keep the script's sound and pattern usable in either host.

## Start with a playable instrument

1. Create a folder named `firstvoice` with a file named `firstvoice.lua`. Copy the example below into the file.
2. Select the folder in **Settings › Scripts › Import… › From Files…**. Load it from the Script layer on a Poly track.
3. Play the Poly keys. The script starts as an instrument with a playable voice and a cutoff parameter below the display.

<!-- quickstart -->
```lua
local run4 = require "run4"
assert(run4.api_version == 1, "First Voice needs RUN4 Lua API v1")

function init()
  assert(run4.load {
    voices = 4,
    output = { level = 0.45 },
    modules = {
      { id = "lead", kind = "osc", params = { wave = 2, level = 0.45 } },
      { id = "tone", kind = "filter", params = { cutoff = 1600, res = 0.25 } },
      { id = "env", kind = "env", params = { a = 0.008, d = 0.2, s = 0.55, r = 0.18 } },
      { id = "amp", kind = "vca" },
    },
    connections = {
      { "voice.pitch", "lead.pitch" }, { "voice.gate", "env.gate" },
      { "lead.out", "tone.in" }, { "tone.out", "amp.in" },
      { "env.out", "amp.cv" }, { "amp.out", "out.in" },
    },
  })

  params:add_number("cutoff", "Cutoff", 100, 8000, 1600)
  params:set_action("cutoff", function(hz)
    assert(run4.set("tone.cutoff", hz))
    redraw()
  end)

  midi.connect(1).event = function(bytes)
    local msg = midi.to_msg(bytes)
    if msg.type ~= "note_on" and msg.type ~= "note_off" then return end
    local id = (msg.ch - 1) * 128 + msg.note
    if msg.type == "note_on" and msg.vel > 0 then
      assert(run4.note_on(id, msg.note, msg.vel / 127))
    else
      assert(run4.note_off(id))
    end
  end
end

function enc(n, delta)
  if n == 1 then
    params:set("cutoff", params:get("cutoff") + delta * 80)
  end
end

function redraw()
  screen.clear()
  screen.level(15)
  screen.move(6, 14)
  screen.text("FIRST VOICE")
  screen.level(7)
  screen.move(6, 54)
  screen.text("E1 CUTOFF " .. params:get("cutoff"))
  screen.update()
end
```

A script package uses matching folder and entry-file names. Keep WAV files and local Lua modules inside the folder. Save settings, recordings and generated files under `norns.state.data`, the script's writable data folder. Read packaged assets via `norns.state.path` and shared samples via `_path.audio`. For compatibility with existing norns scripts, RUN4 redirects legacy writes to shared sample paths and paths inside the script package into the script's data folder. When the script reads a legacy path, its saved copy takes precedence over the original. Keep the script self-contained and use local, licensed assets. RUN4 runs Lua 5.3 with a sandboxed set of libraries. Native libraries, arbitrary shell commands and direct network access are outside the script interface.

## Audio API

Use `local run4 = require "run4"`. Check `run4.api_version == 1`. On earlier v1 builds, use `local features = run4.features or {}` before checking `features.samples` or `features.reverb_freeze`. Check for `run4.note_hz` and `run4.sequencer` before using them on those builds.

| Call | Contract |
|---|---|
| `run4.load(patch)` | Install one instrument per script session, typically in `init()`. Returns `true` or `false, reason`. A successful load occupies the script's instrument slot. |
| `run4.note_on(id, note, velocity)` | Start a voice using integer MIDI note 0–127 and velocity in (0, 1]. |
| `run4.note_hz(id, hz, velocity)` | Start a voice with a frequency argument in 1–24,000 Hz and the same velocity convention. |
| `run4.note_off(id)` | Release the voice identified by `id`. |
| `run4.all_off()` | Release every voice in the current patch. Effect tails can continue. |
| `run4.load_sample(slot, path)` | Replace a WAV in slot 1–8 after loading the patch. Check `run4.features.live_samples` and handle `false, reason`. Pass `true` as the third argument for `true, seconds` on success. On builds with `run4.features.sample_peaks`, pass `true, true` after the path for `true, seconds, peaks`. The table contains 120 absolute peaks in playback order from the decoded sample. A short file can repeat a frame across bins. |
| `run4.set("id.parameter", value)` | Change a numeric module, effect, voice, output or main parameter. The value must be finite and within ±48,000 at the API boundary. Use each parameter's musical range in your UI. |

Audio event calls return `true` when accepted or `false, reason` when refused. Acceptance schedules the event. An audible result also needs a connected audio path, held notes, gain and a host output route. Note IDs are nonnegative integers up to 2,147,483,647. Reuse an ID for its matching note-off. Use separate ID ranges for live MIDI and sequence voices. For a held MIDI key, `(channel - 1) * 128 + note` gives one ID per note and channel.

### Patch format

| Field | Value |
|---|---|
| `voices` | Integer 1–8, default 4. Fewer voices are a good starting point for a layered patch. |
| `voice` | Optional `mode` (0 poly, 1 mono, 2 legato), `glide` in seconds and `bend` in semitones. |
| `output` | Optional `level`, `pan` and `spread`. The output level defaults to 0.55 when the table is omitted. |
| `main` | Optional `level` for the final output and `input` for passing the selected Script Routing input into the effect rack. |
| `modules` | Up to 24 entries of `{ id = "osc1", kind = "osc", params = { level = 0.4 } }`. |
| `connections` | Up to 64 ordered pairs of `{ "source.port", "destination.port" }`. Connect output to input. Up to 16 sources can feed one input. The graph must be acyclic. |
| `effects` | Optional ordered rack of up to six entries with the same shape as modules. Use the effect names below. |
| `samples` | Optional array of local WAV paths, with slots numbered from 1. Up to eight files and 8 MiB total. |

Module and effect IDs are unique, 1–24 lowercase ASCII letters or digits. `voice`, `out` and `main` are reserved IDs. Use `voice` and `out` as fixed endpoints. Keep a source-to-amp-to-`out.in` path. Connect modulation to its designated input. Use `{ ["end"] = 0.9 }` for a sample's end position because `end` is a Lua keyword. Each parameter table can carry up to eight named numeric values. Set defaults at load and use `run4.set()` for live changes.

Initial WAV paths are relative to the script directory, for example `samples = { "samples/glass.wav" }`. RUN4 decodes the first channel of PCM 16/24/32-bit or 32-bit float WAV. A missing or unreadable file refuses the patch. In the sampler, `start` and `end` are normalized positions. `track = 0` disables pitch tracking and `track = 1` tracks notes, with C4 at original speed.

### Accept a sample from Tape

Declare an audio file parameter for each sample input. That gives it a picker in **Parameters** and a destination in **Tape › Edit Sample › Send Loop to… › Script Sample** while the script is active. Point a `sample` module at the same slot number.

```lua
-- In init(), after run4.load().
params:add_file("loop_sample", "Loop sample")
params:set_action("loop_sample", function(path)
  if path == "-" or path == "" then return end
  if (run4.features or {}).live_samples then
    local ok, reason = run4.load_sample(2, path)
    if not ok then print("Loop sample: " .. reason) end
  end
end)
```

The host supplies a read-only WAV path in shared audio. Replacing a slot leaves the patch and transport running. The 8 MiB total includes packaged and replaced samples. **Phase Garden** demonstrates slot 2 with pitch tracking and an optional loop while held.

### Voice modules and endpoints

A dash marks an empty port or parameter column. The tables give the exact keys for `params` and `run4.set()`. Use the suggested ranges when exposing controls. The `voice.voices` setter changes the active voice count within 1–8.

| Kind | Inputs | Outputs | Parameters and suggested ranges |
|---|---|---|---|
| `voice` | — | `pitch`, `gate`, `vel`, `random` | `voices` 1–8 integers, `mode` 0 poly, 1 mono, 2 legato, `glide` 0–2 s, `bend` -12 to 12 semitones |
| `out` | `in`, `pan` | — | `level` 0–1, `pan` -1 to 1, `spread` 0–1 |
| `osc` | `pitch`, `fm`, `pwm` | `out` | `wave` 0 sine, 1 triangle, 2 saw, 3 pulse, `tune` -24 to 24 semitones, `fine` -50 to 50 cents, `pw` 0.05–0.95, `fm` 0–48 semitones, `level` 0–1 |
| `supersaw` | `pitch` | `out` | `tune` -24 to 24 semitones, `detune` 0–1, `level` 0–1 |
| `fmop` | `pitch`, `pm` | `out` | `ratio` 0.25–16, `fine` -50 to 50 cents, `index` 0–10, `level` 0–1 |
| `noise` | — | `out` | `color` 0 white, 1 pink, 2 brown, `level` 0–1 |
| `string` | `pitch`, `trig` | `out` | `decay` 0.1–10 s, `damp` 0–0.95, `level` 0–1 |
| `formant` | `pitch`, `vowel` | `out` | `vowel` 0–4, `level` 0–1 |
| `sample` | `pitch`, `trig` | `out` | `slot` 1–8, `start` 0–1, `end` 0–1, `loop` 0 off, 1 on, `track` 0–1, `level` 0–1, `reverse` 0 forward, 1 reverse |
| `grain` | `pitch`, `gate` | `out` | `slot` 1–8, `position` 0–1, `size` 0.01–0.25 s, `scatter` 0–0.5 of the file, `density` 4–40 per second, `level` 0–1 |
| `filter` | `in`, `mod`, `pitch` | `out` | `type` 0 lowpass, 1 highpass, 2 bandpass, 3 notch, `cutoff` 20–18000 Hz, `res` 0–1, `mod` -8 to 8 octaves, `track` 0–1 |
| `vca` | `in`, `cv` | `out` | `level` 0–1 |
| `mixer` | `in1`, `in2`, `in3`, `in4` | `out` | `l1` 0–1, `l2` 0–1, `l3` 0–1, `l4` 0–1 |
| `drive` | `in`, `mod` | `out` | `type` 0 saturate, 1 fold, 2 clip, `amount` 1–20, `level` 0–1 |
| `crush` | `in` | `out` | `bits` 1–16, `rate` 200–48000 Hz |
| `comb` | `in`, `pitch` | `out` | `tune` -24 to 24 semitones, `decay` 0.01–8 s, `level` 0–1 |
| `ring` | `a`, `b` | `out` | — |
| `slew` | `in` | `out` | `time` 0–2 s |
| `scale` | `in` | `out` | `amount` -4 to 4, `offset` -1 to 1 |
| `env` | `gate` | `out` | `a` 0.001–10 s, `d` 0.001–10 s, `s` 0–1, `r` 0.001–10 s, `curve` -8 to 8, `vel` 0–1 |
| `lfo` | `rate` | `out` | `wave` 0 sine, 1 triangle, 2 saw, 3 square, 4 random, `rate` 0.01–40 Hz, `level` 0–1 |
| `sh` | `in` | `out` | `rate` 0.1–40 Hz |
| `drift` | — | `out` | `rate` 0.01–20 Hz, `level` 0–1 |

For subtractive sound, start with `osc` or `supersaw`, a `filter`, then an envelope-controlled `vca`. The oscillator waveform codes are 0 sine, 1 triangle, 2 saw and 3 pulse. `tune` is in semitones and `fine` is in cents for the oscillator. An FM voice uses one `fmop.out` into another `fmop.pm`. The carrier's `index` controls modulation depth. Filter cutoff and LFO rate are in Hz. Filter resonance, envelope sustain and envelope velocity sensitivity use 0–1. Envelope attack, decay and release are in seconds. Use `scale` to shape modulation depth, for example `lfo.out → scale.in → filter.mod`.

**Granular Tape** reads a selected WAV from its declared sample parameter. Choose a file or send a Tape loop to Script Sample. Play the Poly keys or start the script's cloud. Position selects where new grains read from. Size and Scatter control duration and how far their start points spread. A held gate spawns grains, and releasing it lets the current grains finish. C4 reads at the original rate. The same sample-slot limits apply.

### Effects

Effects run after the polyphonic voice mix. Use the rack order to choose whether drive colors the sound before or after echoes. With `main.input = 1`, the selected Script Routing source feeds the rack. An audio-only patch can use empty `modules` and `connections` lists. **FX Rack** uses this mode as an effect return with three recipes. Keep initial mix and feedback values moderate.

| Kind | Parameters and suggested ranges |
|---|---|
| `filter` | `type` 0 lowpass, 1 highpass, `cutoff` 20–18000 Hz, `res` 0–1 |
| `drive` | `amount` 1–20, `mix` 0–1 |
| `crush` | `bits` 1–16, `rate` 200–48000 Hz, `mix` 0–1 |
| `tape` | `wow` 0–1, `flutter` 0–1, `drive` 0–1 |
| `chorus` | `rate` 0.05–5 Hz, `depth` 0–1, `mix` 0–1 |
| `phaser` | `rate` 0.02–5 Hz, `depth` 0–1, `mix` 0–1 |
| `pitch` | `semis` -24 to 24 semitones, `mix` 0–1 |
| `grains` | `density` 1–80 per second, `size` 0.01–0.5 s, `mix` 0–1 |
| `delay` | `time` 0.01–2 s, `feedback` 0–0.95, `tone` 200–18000 Hz, `spread` 0–1, `mix` 0–1 |
| `reverb` | `size` 0–1, `damp` 0–1, `mix` 0–1, `freeze` 0 off, 1 hold |
| `comp` | `threshold` 0.01–1, `ratio` 1–20, `gain` 0.5–4 |
| `width` | `width` 0–2 |

Delay time is in seconds and tone is in Hz. Reverb freeze is 0 for normal operation and 1 to hold the current tail while blocking fresh input into that tail.

## Sound design recipes

### Make an FM voice with moving color

In First Voice, replace the table passed to `run4.load()` with the table returned by `moving_fm_patch()`. Put this helper above `init()` and use `assert(run4.load(moving_fm_patch()))` inside `init()`. The `tone` module keeps the existing cutoff control working.

```lua
local function moving_fm_patch()
  return {
    voices = 4,
    output = { level = 0.45 },
    modules = {
      { id = "spark", kind = "fmop", params = { ratio = 2.01, level = 0.62 } },
      { id = "body", kind = "fmop", params = { ratio = 1, index = 0.85, level = 0.55 } },
      { id = "motion", kind = "lfo", params = { rate = 0.22, level = 0.25 } },
      { id = "tone", kind = "filter", params = { cutoff = 1600, res = 0.24, mod = 1.8 } },
      { id = "env", kind = "env", params = { a = 0.008, d = 0.23, s = 0.48, r = 0.2 } },
      { id = "amp", kind = "vca" },
    },
    connections = {
      { "voice.pitch", "spark.pitch" }, { "voice.pitch", "body.pitch" },
      { "voice.gate", "env.gate" }, { "spark.out", "body.pm" },
      { "body.out", "tone.in" }, { "motion.out", "tone.mod" },
      { "tone.out", "amp.in" }, { "env.out", "amp.cv" }, { "amp.out", "out.in" },
    },
    effects = {
      { id = "echo", kind = "delay", params = { time = 0.1875, feedback = 0.25, mix = 0.16 } },
      { id = "room", kind = "reverb", params = { size = 0.45, damp = 0.6, mix = 0.13 } },
    },
  }
end
```

Try `spark.ratio = 2` for a clearer harmonic tone, or `2.01` for a slightly inharmonic texture. Bring up `body.index` to make the FM brighter. The slow LFO opens and closes the filter while a note is held. Bring `motion.level` down to zero to hear what the LFO contributes. Try the patch first with one held note and then with a chord.

### Add a sampled attack

Use a short mono WAV that you recorded or have permission to share. Put it at `samples/tick.wav` in the script folder. Add these entries to the FM patch.

| Patch field | Add |
|---|---|
| `samples` | `{ "samples/tick.wav" }` |
| `modules` | `{ id = "tick", kind = "sample", params = { slot = 1, track = 0, loop = 0, level = 0.16 } }` |
| `connections` | `{ "voice.gate", "tick.trig" }` and `{ "tick.out", "tone.in" }` |

Each new voice triggers the sample. The sample stays at its recorded pitch and plays into the same filter as the FM layer. Turn the sample down until you miss it when muted. To crossfade the layers, insert a `mixer` before `tone.in`, move `body.out` and `tick.out` to `in1` and `in2`, and map the macro to `l1` and `l2`. When creating a looped texture, choose `start < end` and compare the loop seam on a held note.

### Turn one patch into several sounds

| Sound | Patch starting point | Performance control |
|---|---|---|
| Dub stab | Saw or FM into a short envelope and lowpass, followed by delay. | Map a key to a momentary rise in `echo.mix` and `echo.feedback`. Restore both when the key is released. |
| Metallic percussion | Noise into `comb.in`, tuned from `voice.pitch` through `comb.pitch`, then through a short VCA envelope. | Map a knob to `comb.decay` and filter cutoff. |
| Unstable pad | Supersaw or looped sample plus `drift.out` into `out.pan` through a `scale` module. | Use a macro to move detune, pan depth and reverb mix together. |

Treat each scene as a saved set of patch parameters. Use interpolation for continuous controls and choose a discrete value on either side of the midpoint for waveform or mode changes. Leave headroom for several voices and effect tails.

## Independent Script Play, Stop and Record

Call `run4.sequencer.configure(on_change)` once from `init()`. The sequencer begins stopped. In the callback `on_change(playing, first_on_edge)`, start a `clock.run()` job on Play. On Stop, cancel the job and any note-release timers, and release just the sequence voices. Keys and pads use their own note IDs and stay playable.

If your script writes a finished phrase to POLY and also listens to live keys, use `run4.sequencer.configure(on_change, {instrument_pattern=true})` as SEED does. While the script is loaded and its transport is visible, the host track's pitched POLY steps go directly to its instrument. Live keys still follow **Keys to Script** and **Thru**. Omit the option for a script that processes the pattern itself. A fixed-length Print stops the sequencer before the first step of the next cycle. Free Print continues until stopped.

- `run4.sequencer.sync(division, offset)` waits for the next grid boundary inside a running sequence job. Both arguments are in beats. Use `0.25` for sixteenth notes at four quarter-note beats per bar. The optional offset shifts the grid. A second wait with a positive offset after an even step's regular boundary can give that step swing.
- For a script with no pattern to start or print, call `run4.sequencer.show_transport(false)` in `init()`. This hides the Script Play and Print controls. Use `true` to show them again.
- `run4.sequencer.is_playing()` exposes Script Play state for the display. `run4.sequencer.set_playing(boolean)` lets a script button change that same state. It is session state.
- During **Play Together** or **REC**, `first_on_edge` can be true. Play an authored step-one hit before the first `sync()` in that case. A step-one rest still consumes one step. Plain Script Play waits for the next grid boundary.
- The script shares RUN4's beat grid while the host is moving. It continues at the same BPM on its own grid while the host is stopped. **Stop All** also stops the Script sequencer.
- **REC** uses the Poly recording length and count-in. Record from the Poly track carrying the Script layer. The take goes into that track's Tape. The same edge schedules the first script step and the recording. Leave tape arming, host transport and count-in to RUN4.

### Add two pattern lengths to First Voice

Place this function after the `require "run4"` line and call `install_pattern()` at the end of `init()`. Both lanes use sixteenth notes. One repeats after five steps and the other after seven, so their accents move against each other. Each lane owns its own note ID and release timer.

```lua
local function install_pattern()
  local seq = assert(run4.sequencer, "This pattern needs Script Play")
  local division = 0.25
  local lanes = {
    { id = 2048, notes = { 48, false, 55, false, 60 }, velocity = 0.68, gate = 0.55 },
    { id = 2049, notes = { false, 72, false, 67, false, false, 70 }, velocity = 0.48, gate = 0.35 },
  }
  local job

  local function release(lane)
    if lane.timer then
      clock.cancel(lane.timer)
      lane.timer = nil
    end
    if lane.held then
      assert(run4.note_off(lane.id))
      lane.held = false
    end
  end

  seq.configure(function(playing, first_on_edge)
    if job then
      clock.cancel(job)
      job = nil
    end
    for _, lane in ipairs(lanes) do release(lane) end
    if not playing then return end
    job = clock.run(function()
      local tick = 0
      while seq.is_playing() do
        if not first_on_edge then seq.sync(division) end
        first_on_edge = false
        for _, lane in ipairs(lanes) do
          release(lane)
          local note = lane.notes[tick % #lane.notes + 1]
          if note then
            assert(run4.note_on(lane.id, note, lane.velocity))
            lane.held = true
            lane.timer = clock.run(function()
              clock.sleep(clock.get_beat_sec() * division * lane.gate)
              lane.timer = nil
              release(lane)
            end)
          end
        end
        tick = tick + 1
      end
    end)
  end)
end
```

In this pattern, lane 1 starts with a hit and lane 2 starts with a rest. Both evaluate their first step on the same REC edge. Use `false` for rests so the Lua arrays retain their length. Swap pitches, add accents with velocity, or reduce density by occasionally skipping a hit while advancing the step. Keep each release tied to its own lane, so stopping the pattern leaves the keys playable.

`clock.run(fn, ...)` starts a coroutine and returns its cancel ID. `clock.sleep(seconds)` is useful for releasing gates, with `clock.get_beat_sec()` for conversion. Use beat-grid waits for step onsets. Classic norns scripts may keep `clock.transport.start`, `clock.transport.stop` and `clock.sync()` for the legacy transport behavior. For new scripts, use the independent Script sequencer for patterns and keep any global tempo changes deliberate.

For a MIDI-only sequencer, use `midi.connect(1)` and `port:note_on(note, velocity, channel)` / `port:note_off(note, 0, channel)`. MIDI velocity is 0–127 and channels are 1–16. Choose the destination under **Script Routing › Plays**. Pair every outgoing note with an off on the same port, channel and note. Live MIDI arrives at `port.event(bytes)`. `midi.to_msg(bytes)` decodes `type`, `ch`, `note` and `vel` for note events. Handle a velocity-zero Note On as a release.

## RUN4 scales, patterns, Tape and transport

`run4.features.project_music` is available in compatible standalone builds. Load the script
on a Poly track to use these tools. The script's audio track is the target for harmony,
Poly and Tape. TÓLF targets its currently selected track when TÓLF is active.

The project calls take a completion function `function(value, error)`. They return
`true` when queued or `false, reason` if a request is already open or invalid. RUN4
services one request at a time. Read replies arrive asynchronously. An edit or print
waits for the user to choose **Review Request** in the Script panel or local Controller.
Approval returns `{ applied = true }`. Cancel or a changed destination returns
`nil, reason`. An edit applies as one Undo. Reloading or stopping the script discards
its pending request.

### Scales and Chords

`run4.harmony.read(octave, callback)` returns `root` (0–11), `root_note` (MIDI),
`scale` and `voicing` labels, `intervals` (semitones above the root), and `chords`.
Each entry in `chords` is the voiced MIDI note list for the corresponding scale degree.
Use octave `3` for C3 (MIDI 48). Middle C is C4 (MIDI 60). Choose an octave from
-1 to 7. The result follows the Poly Scale Guide when
active and the track's Chord settings otherwise. Both can use custom scales.
`run4.harmony.snap(note, harmony)` returns the nearest allowed MIDI note in 0–127.
Store the harmony snapshot and reuse it while playing.

### Poly and TÓLF patterns

`run4.poly.pattern(callback)` and `run4.tolf.pattern(callback)` return the track index
(1-based), pattern length and step rows. Poly provides `beats_per_step` and pitched
steps. TÓLF provides `clock_division` and its saved step rows. An empty index may have
no row. TÓLF includes note lists for Synth tracks.

`run4.poly.edit(steps, callback[, options])` and `run4.tolf.edit(steps, callback)`
propose a patch. Each row has a distinct 1-based `step` and one or more changes.
Omitted fields and unlisted steps retain their current values.

| Field | Poly | TÓLF |
|---|---|---|
| `notes` | Up to eight distinct MIDI notes (0–127), or an empty list to clear the chord | The same on a Synth track |
| `velocity`, `chance` | 0–1 | 0–1 |
| `gate`, `length_steps` | Gate 0.01–1, span in steps within the pattern | |
| `gate_mode` | | `"oneShot"`, `"gate"` or `"hold"` |

Set `options.extend_to` on a Poly edit to grow the pattern as part of the same Undo,
up to 128 steps. Poly edits work on instrument tracks and pitched rows, keeping Kit pad
hits out of the patch. Before applying, RUN4 verifies that the target still matches the
one presented for approval.

```lua
local run4 = require "run4"
local function send_chord()
  local queued, reason = run4.harmony.read(3, function(harmony, err)
    if not harmony then print(err); return end
    local sent, message = run4.poly.edit({
      { step = 1, notes = harmony.chords[1], velocity = 0.75, chance = 1 },
    }, function(result, failure)
      if not result then print(failure) end
    end)
    if not sent then print(message) end
  end)
  if not queued then print(reason) end
end
```

Open the bundled **Chord Progression** script from **Poly › Chords › Chord Progression** or the script library.
Set **Harmony** to **Track** to follow the Poly track. Tap the script display's title to switch between suggestions and strum strings. **Follow Bass** adds the chord root in a low octave. Under **Parameters › Send progression to Poly**, review the four chord edits and apply them.

### Tape

`run4.tape.status(callback)` returns `track`, `has_take` and `state` (`idle`,
`stopped`, `playing`, `recording` or `overdubbing`). `run4.tape.print(callback)`
proposes Script Print on that track. Configure Script Play before calling it. Approval
arms the existing capture using the user's length, count-in and sync settings. A
successful reply means it was armed. To use a selected take as an audio source, see
[Accept a sample from Tape](#accept-a-sample-from-tape).

### Transport

`run4.transport.state()` returns `bpm`, `beat`, `playing` (host transport), and
`script_playing` (the script's own sequence). `run4.transport.sync(beats, offset)`
uses the existing clock's beat-grid wait inside a coroutine. For an independent
Script Play sequence that can run while the host is stopped, keep using
`run4.sequencer.sync`. Transport queries are also available in the AUv3.

## Performance controls, slices, audio events and scenes

Check `run4.features.performance_tools` before using this group. It is available on a
Poly track in the standalone app. The watchers are callbacks on the script thread,
delivered at control rate when values change. Use `watch(nil)` to unsubscribe. For a
musical action that must land on the beat grid, schedule it with the existing script
sequencer. For a modulator inside a synth voice, use the patch's audio modules.

### Map a RUN4 control to your sound

`run4.performance.watch(function(controls) ... end)` supplies the script's host track
number, `macros[1..8]` and `modulators[1..4]`. Values are normalized to 0–1.
Check `active_modulators[i]` before using an output from the Mod page. An existing
RUN4 assignment keeps that modulator active. `controls.pad` is present while the
Performance Pad drives the script's track. Its `x` and `y` fields are 0–1.

Let the user choose a source in Parameters. Route the value to the sound while keeping
the user's base parameter available as a fallback. To drive the same sound from a
hardware knob, use RUN4's existing MIDI Learn on the bank's macro.

### Analyze a selected sample or Tape loop

Add a file parameter with `params:add_file`. A display tap or a key can open its browser
with `run4.samples.choose("sample_param", callback)`. The callback acknowledges the
picker opening. The parameter action receives the file after selection. Cancel keeps
the current value. The user chooses an audio file from the
RUN4 sample browser or sends a loop from **Tape › Edit Sample › Send Loop to… › Script
Sample**. `run4.samples.slices("sample_param", callback)` analyzes the export in
that parameter. It returns `frames`, `sample_rate`, `seconds`, `loop_start`, `loop_end`
and a sorted `markers` array of normalized positions starting at 0 and ending at 1.
When the Tape loop has a source tempo, the result also includes `beats` for the
exported loop. Consecutive markers define a playable slice. A sample with no detected
transients has one slice.

Use a mono or stereo loop up to 30 seconds. The sound engine's sample-slot limits
apply separately. The callback follows the same `value, reason` contract as the
project calls. A script can analyze the file the user assigned to its parameter.
Older projects can refresh that selection by choosing the sample again.

### React to another track

In the script's **Routing › Source**, select another RUN4 track by number.
`run4.reactive.watch(function(meter) ... end)` receives `track`, `active`,
`envelope` (0–1), `onset_count` and the last rise's `strength` (0–1). Compare
`onset_count` across frames and initialize your counter from the first frame.
The meter coalesces updates. After an increase, queue a visual pulse or accent
for the next script step. The callback describes activity at meter cadence, so use
the script sequencer for beat alignment.

### Follow scene changes

`run4.scene.watch(function(index) ... end)` gives the active Set scene's 1-based
number on initial subscription and after it changes. Use it to select a script-local
variation. The callback observes the scene after RUN4 applies it.

## Parameters and performance display

RUN4 calls `init()` when loading the script and requests an initial `redraw()`. Optional `cleanup()` runs on normal unload. Keep the script's Play/Stop callback responsible for releasing its pattern notes while the script stays loaded.

| Interface | Use |
|---|---|
| `params:add_number(id, label, min, max, default)` | Discrete numeric values such as root note or integer steps. |
| `params:add_control(id, label, controlspec.new(min, max, warp, step, default, units))` | A ranged control, with `"lin"` or `"exp"` warp. Use a positive range for exponential controls. |
| `params:add_option(id, label, choices, default)` | A choice indexed from 1. Translate to 0-based audio codes where needed. |
| `params:add_binary(id, label, "toggle", default)` | A 0/1 toggle. |
| `params:add_group(id, label, count)` | Label the following `count` parameters in the host list. |
| `params:set_action(id, fn)` | Apply an edit. Register controls after `run4.load()`, then apply initial values explicitly or use `params:bang()` after registering the actions. |
| `params:get(id)`, `params:set(id, value)`, `params:delta(id, steps)` | Use these from keys and encoders so the host Parameters list and the script stay in sync. |

Give parameters stable IDs and accurate labels. Keep edits audibly meaningful and label the current K/E mappings on each page. The host shows visible parameters in declaration order. It can restore saved values after `init()`, so apply changes through actions. `key(n, z)` receives K1–K3 and `z` of 1 for press or 0 for release. `enc(n, delta)` receives E1–E3 and signed steps. Optional `enc_reset(n)` provides the script's double-tap reset behavior.

Scripts can name K1–K3 and E1–E3 separately on each page. Call `run4.controls.page` when entering the page. After handling a gesture, call `show` with its control ID and an optional formatted value, then redraw. Call `draw` just before `screen.update()`. The label occupies the top of the LCD for about 0.9 seconds after the last gesture. Unnamed controls use the script's usual display. This also reaches Controllers that mirror the script LCD.

```lua
-- In init(), and whenever the page changes
if run4.controls then
  run4.controls.page {K1="Page", K2="Audition", K3="Hold",
                      E1="Position", E2="Grain Size", E3="Scatter"}
end
-- In enc(), after changing the value
if run4.controls then run4.controls.show("E2", string.format("%.0f ms", size * 1000)) end
-- In redraw(), after drawing the instrument
if run4.controls then run4.controls.draw() end
screen.update()
```

### RUN4 MOD targets

After declaring the parameter in `init()`, call `run4.controls.modulate(id, encoder)` to expose it under the script's name in the host's **MOD › Add Target** picker. Omit `encoder` for a parameter you edit elsewhere. Use `1`, `2` or `3` to show the associated encoder beside the parameter name. Routes are saved to the script and parameter ID, including when a different page reuses the same encoder. Check for `run4.controls.modulate` when supporting earlier RUN4 builds.

In Poly › Scripts or the on-screen Controller, hold an exposed parameter or its linked encoder to open the MOD assignment menu. If an encoder has several exposed parameters, choose the parameter first.

Expose up to 16 visible controls. RUN4 modulates controls and tapers through their existing curves, rounds integer and option parameters to a legal choice, and switches binary toggles at the midpoint. The MOD value goes to `params:set_action` only when the effective value changes. Keep these callbacks light. `params:get()` and `params:get_raw()` still return the values edited by hand and saved with the project. Read `run4.controls.value(id)` if your sound or display needs the effective value. Files, text, triggers and momentary controls remain on the normal script input path.

```lua
params:add_control("position", "Position", controlspec.new(0, 1, "lin", 0, 0.5))
params:set_action("position", function(value) run4.set("cloud.position", value) end)
if run4.controls.modulate then run4.controls.modulate("position", 1) end
```

The screen is **128 × 64** with levels 0–15. Call `screen.clear()` once per frame, draw, and finish with `screen.update()`. `screen.move(x, y)` sets the pen and the baseline for text. `screen.text()`, `screen.text_right()` and `screen.text_center()` draw at that point. Set `screen.font_size()` and use `screen.text_extents(text)` to check a label's width when columns share a line. Use `screen.line()` with `screen.stroke()`, or `screen.rect()` and `screen.circle()` with `screen.fill()` for meters, sequencers and modulation graphics. Draw on control changes or use a `metro` around 10–15 Hz for animation. Keep high-rate audio work in the patch. `poll.set("amp_out_l", callback)` with a time in seconds and `poll:start()` can drive an output meter.

### Touch controls on the display

Define `screen.touch(phase, id, x, y)` at script scope or during `init()` to opt in. `x` is 0–127 from left to right and `y` is 0–63 from top to bottom. Coordinates follow the same grid at every display size. Each finger keeps its ID from `"down"` through `"move"`, then ends with `"up"` or `"cancel"`. Treat both ending phases as a release for held notes and controls. Move messages arrive at up to 60 Hz per finger and can skip intermediate pixels. Touch starts inside the display, with coordinates clamped to its edge when a drag crosses it.

```lua
function screen.touch(phase, id, x, y)
  if phase == "down" and y >= 46 then
    params:set("variation", math.floor(x / 32) + 1)
  end
end
```

Here, `variation` is an existing four-choice parameter. Keep its encoder or Parameters control for hardware and older RUN4 versions. **Chord Progression** uses taps to select progression slots and suggested chords. **FX Rack** adds sliders that track horizontal drags.

### Add a performance macro and a freeze button

This recipe uses the FM patch's `body`, `tone`, `echo` and `room` IDs. Put `install_performance()` above `init()` and call it in `init()` after registering First Voice's cutoff. Use this version of `enc()` in place of the quickstart version. The macro, freeze and cutoff remain editable from the host's Parameters list.

```lua
local function install_performance()
  local features = run4.features or {}
  params:add_number("bloom", "Bloom", 0, 100, 25)
  local function apply_bloom(value)
    local x = value / 100
    assert(run4.set("body.index", 0.35 + x * 2.2))
    assert(run4.set("echo.mix", 0.08 + x * 0.25))
    assert(run4.set("room.mix", 0.10 + x * 0.22))
    redraw()
  end
  params:set_action("bloom", apply_bloom)

  if features.reverb_freeze then
    params:add_binary("freeze", "Freeze", "toggle", 0)
    params:set_action("freeze", function(value)
      assert(run4.set("room.freeze", value))
      redraw()
    end)
  end
  apply_bloom(params:get("bloom"))
end

function enc(n, delta)
  if n == 1 then
    params:set("cutoff", params:get("cutoff") + delta * 80)
  elseif n == 2 then
    params:set("bloom", params:get("bloom") + delta * 2)
  end
end

function key(n, z)
  if n == 3 and z == 1 and (run4.features or {}).reverb_freeze then
    params:set("freeze", 1 - params:get("freeze"))
  end
end
```

In `redraw()`, try a horizontal bar for Bloom and a small label for Freeze. Use the same `params` values the user sees below the display. This replacement draws two rows of feedback and keeps the key labels on their own row.

```lua
function redraw()
  local bloom = params:get("bloom")
  local can_freeze = (run4.features or {}).reverb_freeze
  local frozen = can_freeze and params:get("freeze") == 1
  screen.clear()
  screen.font_size(8)
  screen.level(15)
  screen.move(4, 10)
  screen.text("MOVING FM")
  screen.level(8)
  screen.move(124, 10)
  screen.text_right(tostring(params:get("cutoff")) .. " HZ")
  screen.move(4, 28)
  screen.text("BLOOM")
  screen.move(124, 28)
  screen.text_right(tostring(bloom) .. "%")
  screen.level(3)
  screen.rect(4, 34, 120, 5)
  screen.fill()
  if bloom > 0 then
    screen.level(13)
    screen.rect(4, 34, math.floor(1.2 * bloom), 5)
    screen.fill()
  end
  if frozen then
    screen.level(15)
    screen.move(4, 51)
    screen.text("FROZEN")
  end
  screen.level(7)
  screen.move(4, 62)
  screen.text("E1 CUT  E2 BL")
  if can_freeze then
    screen.move(124, 62)
    screen.text_right("K3 FRZ")
  end
  screen.update()
end
```

Use a fresh redraw when a parameter, step or page changes. For an animated LFO or meter, refresh at a modest rate. Keep a little horizontal space between left and right labels and verify the largest numeric values. Distinguish the moving playhead from the pattern's active notes, for example use brightness 4 for a rest, 8 for a programmed hit and 15 for the playhead.

## Troubleshooting

Open **Script card › … › Settings › Diagnostics** after an import or load error. Keep the error returned by `run4.load()`, for example with `assert(run4.load(patch))`, so Diagnostics can show the reason. When narrowing down silence, play one dry voice first, then bring in its modulation and effects one at a time.

| Symptom | First checks |
|---|---|
| Script fails on load | Check the version and the returned error from `run4.load()`. Confirm exact kind, ID and port spellings, and that WAVs sit inside the package. |
| Keys are silent | Confirm Script layer and Script Routing. Check that `midi.connect(1).event` receives notes and that a source reaches `out.in` through an audible VCA and output level. |
| Play starts the wrong notes | Use the Script panel's Play for its pattern. The Poly sequencer plays its saved steps from its own transport. |
| Notes hang or stop with the wrong button | Cancel gate timers on Script Stop and release only the sequence IDs. Pair all live MIDI and outgoing MIDI notes with note-offs. |
| A knob moves without an audible change | Check that its `params:set_action()` runs, that `run4.set()` accepts the key, and that the module affects the current path. |
| The first recorded step is shifted | Use the independent transport callback's `first_on_edge` for step one and grid waits for later onsets. Test a pattern starting with a hit and one starting with a rest. |
| Labels overlap | Use separate rows or measured, aligned columns. Check the longest text, parameter values and every page at 128 × 64. |

## Use this guide with an authoring tool

Give the tool this Markdown file and describe the instrument, sequencer or performance interface you want. The quickstart, patch schema and control contracts above are self-contained.

- Specify how the user plays it, what each key or encoder does and whether it runs its own pattern.
- Request a local folder named after the script with its matching `<name>.lua`, any assets and a brief control map.
- Have the tool identify the API features it used and state what it actually verified.

A brief for a tool can be as short as this.

> Build a RUN4 2.1 script from the attached API reference. I want [describe the sound and how it should feel when played]. The keys should [behavior]. K1–K3 and E1–E3 should [assignments]. The display should show [useful feedback]. Use the documented module, port and parameter names. Deliver the Lua and its assets as a local script folder, with a short control map and any checks you ran.

For a device check, import the package in RUN4 2.1. Play and release a chord, change a parameter from the list and the mapped encoder, and check each display page. If the script has a sequencer, try its Play/Stop with existing Poly steps and Tapes. Verify that Script Stop releases the sequence while a held key stays audible. Save and reopen to check parameter recall. For a Tape take, check the first hit or intentional rest against the recording start.

## Agent prompt examples

In RUN4, open **Settings › Scripts › Lua SDK & Examples** or use **Lua SDK & Examples** in the
Script Builder header. Share this guide with your authoring tool, copy a brief, then
edit it to describe the sound and controls you want.

### Build my idea

```text
Use the attached RUN4 Lua API guide to build my idea for RUN4 2.1. I want [instrument, effect or sequencer]. It should sound [describe the sound] and I should be able to play it with [keys, pads, touch, K1–K3 and E1–E3]. Design a legible 128×64 display that shows what is happening while I play. Give me an importable .lua or a folder with its assets, a short control map, and a five-minute device test. Use APIs from the supplied guide and tell me which parts you tested.
```

### Playable macro synth

```text
Use the attached RUN4 Lua API guide to build a detuned, playable synth. One Morph control should move the filter and detune together. Let me choose a local value, Macro 1, active Mod 1, or Performance Pad X in Parameters. Keep my base value when the external control is idle. Show the source and value graphically. Deliver the Lua and a test for held notes, source switching, and a MIDI knob mapped to the RUN4 macro.
```

### Chop a Tape loop

```text
Use the attached RUN4 Lua API guide to make a one-file beat slicer. Let me send a Tape loop or choose a file in Parameters. Use the returned slice markers, draw them on the display, and let touch or E1 select a slice. K2 auditions it with a short release. Handle silence, missing samples, and a rejected sample cleanly. Deliver the Lua and a test using a drum loop with an obvious first hit.
```

### Follow the drums

```text
Use the attached RUN4 Lua API guide to make a display and rhythmic accent that react to a second RUN4 track selected in Routing. Show its envelope and count distinct onsets. Let me turn the accent off, and when enabled use the script sequencer to place it on the next beat subdivision. Deliver the Lua and tell me how to verify silence, source changes, and repeated hits.
```

### Change with each Set scene

```text
Use the attached RUN4 Lua API guide to write an independent four-variation melodic sequencer. On a RUN4 Set scene change, choose a new variation and show it on the display. Start and stop from Script Play/Stop and keep live key input playable. Deliver the Lua and a test that changes scenes with the tapes running.
```

### Combine loops, controls, drums and scenes

```text
Use the attached RUN4 Lua API guide to build a performance instrument that chops an explicitly selected Tape loop, plays a different variation for each Set scene, maps Macro 1 to density, and uses onsets from a second track to queue a fill. Keep the pattern on Script Play and show the scene, slice, density and reaction state at 128×64. Give me an importable Lua package, the controls, and a test that exercises all four features together. Report which checks require a real device.
```

## Examples in RUN4

Open **Poly › Scripts › Load Script › Examples › Phase Garden** to try a script with its own sound, sequencer and display. Play notes on RUN4’s keys, start the script’s pattern, and explore its five pages **Play**, **Tone**, **Mod**, **Seq** and **FX**.

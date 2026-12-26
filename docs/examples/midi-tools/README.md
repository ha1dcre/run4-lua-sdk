# RUN4 MIDI tools

Five free Lua scripts that connect RUN4's Chord Pads, Strum, Arp, keys and macros to other synths. Each one is a single readable file. Change it, break it, make it yours.

| Script | What it does | E1 · E2 · E3 | K1 · K2 · K3 |
|---|---|---|---|
| [Chord Send](chordsend/chordsend.lua) | Plays another synth with your chords. Split sends bass, chord and top notes on three MIDI channels. | Output · Bass split or channel · Top split | All notes off · Split · Learn the split from your last chord |
| [MIDI Echo](midiecho/midiecho.lua) | Tempo-synced repeats that fade and can climb through a scale. | Output · Time · Climb | All notes off · Echo on/off · Clear the tail |
| [Humanize](humanize/humanize.lua) | Chance, timing, velocity and octave jumps for chords, arps and patterns. | Output · Chance · Timing | All notes off · Bypass · Octave jumps |
| [Macro to CC](macrocc/macrocc.lua) | Four lanes turn RUN4 macros into MIDI CC for synths and effects. | Lane · CC number · Value | Next output · Macro or Local · Send all |
| [Squiggle](squiggle/squiggle.lua) | Draw a curve with your finger and it moves a knob on another synth, or a macro inside RUN4, in time. Two curves with their own CC and length. | Length · CC number · Depth | Next output · Other curve · Shape |

Channels, split points, scales and ranges are in **Parameters**.

## Install

Import a script's ZIP in **Settings › Scripts › Import… › From Files…**, then load it on a Poly track's Script layer. RUN4 runs one script at a time.

## Play a synth in AUM

1. Import the script in the RUN4 app first. The plug-in uses the same library.
2. Load RUN4 as an instrument in AUM and load the script on a Poly track.
3. In AUM's MIDI routing, connect the output **RUN4 Script** to your synth.
4. Set the script's output to **AU Host**. Chord Send, Macro to CC and Squiggle start there. MIDI Echo and Humanize start on RUN4's own sound.
5. Play a Chord Pad.

With **Split** on, set each receiving synth to its own channel: chord 1, bass 2, top 3.

## Play hardware from the RUN4 app

Connect the device and turn E1 until its name appears.

## Good to know

- Squiggle can move RUN4 itself. Choose the output **RUN4 Macros**, tap the three dots on the script card, open **Crow** and map **Out 1** and **Out 2** to a macro.
- Turn **Thru** on in Script Routing to hear the RUN4 track as well.
- Macro to CC follows RUN4's macros in the app. In the plug-in, use each lane's Value.
- MIDI Echo and Humanize add their timing on top of what you play. RUN4's own clock and patterns stay as they are.
- Before RUN4 2.2, let the transport run for the tightest echoes: while it is stopped, script MIDI leaves with the audio buffer and can shift by its length, up to about 23 ms. From 2.2 on it keeps its exact distance either way, and live notes pass through Chord Send, MIDI Echo and Humanize without the script's usual delay.

To export the import ZIPs, run `python3 docs/examples/midi-tools/package.py <output-directory>`.

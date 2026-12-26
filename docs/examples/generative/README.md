# RUN4 generative scripts

Eight free Lua scripts that play along with you. Each one is a single readable file. Change it, break it, make it yours.

| Script | What it does | E1 · E2 · E3 | K1 · K2 · K3 |
|---|---|---|---|
| [Long Tide](longtide/longtide.lua) | Play one chord. Every note loops at its own length, so the pattern hardly ever repeats. The next chord drifts in note by note. | Loop length · Spread · Shimmer | Clear · New loop lengths · Hold |
| [Shadow](shadow/shadow.lua) | Follows another track and answers its hits with notes from your chord or a scale. | Chance · Note length · Octaves | Clear the chord · Shape · Grid |
| [Gravity](gravity/gravity.lua) | Draw lines and drop balls. Every bounce is a note, short lines are high, long lines are low. | Drop rate · Drop position · Bounce | Clear balls · New lines · Remove the last line |
| [Pendula](pendula/pendula.lua) | Every note of your chord hangs on a pendulum and sounds as it swings through the middle. They drift apart and meet again. | Cycle · Swings · Note length | Clear · Line up · One or both ways |
| [Interlock](interlock/interlock.lua) | Hold one key and two parts weave around it, like the paired players of a gamelan. | Speed · Figure · Accent | All notes off · Way of sharing · New figure |
| [Sticks](sticks/sticks.lua) | A drummer you direct. Seven grooves, ghost notes and fills on RUN4's Kit. | Energy · Swing · Loose | Fill · Next groove · Breakdown |
| [Spin](spin/spin.lua) | Your chord sits on a wheel. Every step gives it a spin and plays what it lands on. | Speed · Luck · Rests | Clear · Rolls · New slices |
| [Afterglow](afterglow/afterglow.lua) | Always listening. Catch the last moment you played and it stays, dreamy, backwards or in pieces. | Length · Tone · Level | Let go · Catch · Mode |

The note scripts play the instrument of the track they sit on. Set **Output** in Parameters to send the notes to a MIDI device, or to another synth in AUM through **RUN4 Script**. Chords and drawings are saved with the project. You can also type a chord such as `C3 G3 Eb4` into **Chord** in Parameters.

## Install

Import a script's ZIP in **Settings › Scripts › Import… › From Files…**, then load it on a Poly track's Script layer.

## First steps

- **Long Tide:** Pick a pad sound and play a chord. It starts by itself.
- **Shadow:** Put a drum loop on a Tape track. Open the script's Routing and set **Source** to that track. Press **SCRIPT**, start the Tape and play a chord. Shadow needs the RUN4 app, the plug-in has no track meters.
- **Gravity:** Press **SCRIPT**, then drag on the display to draw a line. Tap a line to remove it, tap an empty spot to drop a ball. A key on the keyboard sets the root note.
- **Pendula, Spin:** Play a chord. They start by themselves.
- **Interlock:** Hold a key. In Parameters the high part can play another track or another synth.
- **Sticks:** Set a Poly track's Type to Kit and load a kit, then press **SCRIPT**. For drums outside RUN4, choose the output and the General MIDI notes in Parameters. If the Kit keyboard is moved to another octave, move it back to C3.
- **Afterglow:** Play something and press **K2**. It hears the track it sits on. Routing › Source can be the mic or another track. With **SCRIPT** on, it catches a new moment every few bars.

To record any of them to Tape, use **PRINT**.

## Thanks

Some ideas came from the maker community around [open-field](https://github.com/LaP0573/open-field) for the OP-1 field: Slow-Magic's pendulum, hooligan333's kotekan, midnightops94's relay78, hasis's BTLS and rphljng's moody. The scripts here are written from scratch for RUN4.

To export the import ZIPs, run `python3 docs/examples/generative/package.py <output-directory>`.

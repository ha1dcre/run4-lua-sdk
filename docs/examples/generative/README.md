# RUN4 generative scripts

Twelve free Lua scripts that play along with you or move RUN4 itself. Each one is a single readable file. Change it, break it, make it yours.

| Script | What it does | E1 · E2 · E3 | K1 · K2 · K3 |
|---|---|---|---|
| [Long Tide](longtide/longtide.lua) | Play one chord. Every note loops at its own length, so the pattern hardly ever repeats. The next chord drifts in note by note. | Loop length · Spread · Shimmer | Clear · New loop lengths · Hold |
| [Shadow](shadow/shadow.lua) | Follows another track and answers its hits with notes from your chord or a scale. | Chance · Note length · Octaves | Clear the chord · Shape · Grid |
| [Gravity](gravity/gravity.lua) | Draw lines and drop balls. Every bounce is a note, short lines are high, long lines are low. | Drop rate · Drop position · Bounce | Clear balls · New lines · Remove the last line |
| [Pendula](pendula/pendula.lua) | Every note of your chord hangs on a pendulum and sounds as it swings through the middle. They drift apart and meet again. | Cycle · Swings · Note length | Clear · Line up · One or both ways |
| [Interlock](interlock/interlock.lua) | Hold one key and two parts weave around it, like the paired players of a gamelan. | Speed · Figure · Accent | All notes off · Way of sharing · New figure |
| [Sticks](sticks/sticks.lua) | A drummer you direct. Seven grooves, ghost notes and fills on RUN4's Kit. | Energy · Swing · Loose | Fill · Next groove · Breakdown |
| [Spin](spin/spin.lua) | Your chord sits on a wheel. Every step gives it a spin and plays what it lands on. | Speed · Luck · Rests | Clear · Rolls · New slices |
| [Turing](turing/turing.lua) | One knob between chance and a loop. Turn it down for new notes, all the way up to freeze what you hear. | Lock · Length · Range | New loop · Speed · Rests |
| [Conductor](conductor/conductor.lua) | One chord, four players: bass, pad, arp and melody, each on its own track or synth. | Player · Style · Busy | Stop and clear · Mute · New ideas |
| [Patch](patch/patch.lua) | A small modular system. Draw cables from clock, LFOs, chance, an envelope or another track to notes, macros and MIDI. | Clock · Selected module | All notes off · Next patch · Surprise |
| [Follow](follow/follow.lua) | Another track moves RUN4's macros. Duck a pad under the beat, or let a loop open a filter. | Sensitivity · Rise · Fall | Hold · Level or hits · Depth |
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
- **Turing:** Press **SCRIPT**. Turn E1 to 100 when you like what you hear. Drag across the bars to draw your own loop. A key sets the root.
- **Conductor:** Give T2, T3 and T4 a sound and play a chord. Tap a row to mute it. In Parameters each player can go to any track, TÓLF or another synth.
- **Patch:** Press **SCRIPT**. Drag from a name on the left to a name on the right to plug in a cable, drag the same way again to pull it out. Tap a name to edit it with E2 and E3.
- **Follow:** Open the script's Routing and set **Source** to the track it should hear, then map its outputs as described below. It runs as soon as it is loaded. Follow needs the RUN4 app, the plug-in has no track meters.
- **Afterglow:** Play something and press **K2**. It hears the track it sits on. Routing › Source can be the mic or another track. With **SCRIPT** on, it catches a new moment every few bars.

To record any of them to Tape, use **PRINT**.

## Move RUN4's macros

Patch, Turing and Follow can move macros on T1 to T4.

1. Tap the three dots on the script card and choose **Crow**.
2. Tap **Map** beside **Out 1** or **Out 2** and pick a track and a macro.
3. Give that macro its targets in **Perform**, as usual.

| Script | Out 1 | Out 2 |
|---|---|---|
| Patch | MACRO A | MACRO B |
| Turing | The notes of the loop | A second loop of the same length |
| Follow | Up with the sound | Down with the sound, for ducking |

The map is saved with the project.

To export the import ZIPs, run `python3 docs/examples/generative/package.py <output-directory>`.

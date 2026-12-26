# RUN4 2.1 Lua starter pack

Each example is a complete Lua script with no sample assets. Import an individual ZIP or its source folder in **Settings › Scripts › Import… › From Files…**, then load it on a Poly track's Script layer. Edit the matching Lua file to make your own version.

For AUv3, import the example in standalone first, then load it from RUN4 in your host. Only one RUN4 instance per host process can use the Script layer at a time.

| Example | Controls | Try it |
|---|---|---|
| [First Voice](firstvoice/firstvoice.lua) | Poly keys or MIDI play the synth. E1 changes Cutoff. | In standalone and AUv3 Instrument, play a chord, move E1 and release the chord. Save and reopen to check cutoff recall. |
| [MIDI Steps](midisteps/midisteps.lua) | Tap SCRIPT to start or stop the eight-step pattern. Use PRINT beside SCRIPT to capture it to Tape. E1 transposes it. E2 selects MIDI channel 1–16. | In standalone set **Script Routing › Plays** to a track with a playable instrument. In AUv3, choose **AU Host** and route **RUN4 Script** MIDI to a receiving instrument in a compatible host such as AUM. Match the channels. Start and stop the script, including during a note, and listen for a clean release. |
| [Macro Voice](macrovoice/macrovoice.lua) | Poly keys or MIDI play the synth. Hold K2 to audition. E1 sets local cutoff and E2 selects Local or Macro 1. | In standalone, select Macro 1 and use MIDI Learn on Macro 1 in the script track's Perform bank. Play a note and turn the assigned hardware knob. In AUv3 the filter uses the local cutoff, even if the preset selects Macro 1. |

MIDI Steps sends note events to another instrument. Macro Voice uses RUN4's MIDI Learn so the script can follow the same macro whether you move it onscreen or from hardware. The scripts use the [RUN4 Lua API v1](../../run4-lua-api.md).

To export the three importable ZIPs and a single download containing them, run `python3 docs/examples/starter-pack/package.py <output-directory>` from the RUN4 source checkout.

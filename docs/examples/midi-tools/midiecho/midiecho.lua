-- MIDI Echo · tempo-synced note repeats that fade and climb through a scale.
-- Load it on a Poly track and play the keys, Chord Pads or Arp.
-- E1 also reaches MIDI devices, or other synths in AUM through RUN4 Script.
--
-- E1 output   E2 time   E3 climb in scale steps
-- K1 all notes off   K2 echo on/off   K3 clear the tail
local run4 = require "run4"
local scales = {
  { "Chromatic", { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 } },
  { "Major", { 0, 2, 4, 5, 7, 9, 11 } }, { "Minor", { 0, 2, 3, 5, 7, 8, 10 } },
  { "Dorian", { 0, 2, 3, 5, 7, 9, 10 } }, { "Mixolydian", { 0, 2, 4, 5, 7, 9, 10 } },
  { "Major Pentatonic", { 0, 2, 4, 7, 9 } }, { "Minor Pentatonic", { 0, 3, 5, 7, 10 } },
}
local roots = { "C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B" }
local times = { { "1/16", 1 / 4 }, { "1/8 T", 1 / 3 }, { "1/8", 1 / 2 }, { "1/8 D", 3 / 4 },
                { "1/4", 1 }, { "1/4 D", 3 / 2 }, { "1/2", 2 } }
local THIS_TRACK, MAX_TAILS = 6, 48    -- output 6 stands for RUN4 (port 1); 7-16 are the host or MIDI devices

local held = {}                        -- source key -> dry voice
local voices = {}                      -- "port:channel:note" -> the voice that owns the note
local tails, era, lit = 0, 0, 0
local ladder = {}

local function names(list)
  local out = {}
  for i, item in ipairs(list) do out[i] = item[1] end
  return out
end

local function port_number(output) return output == THIS_TRACK and 1 or output end

local function out_name(output)
  if output == THIS_TRACK then return "RUN4" end
  local port = midi.vports[output]
  return port and port.connected and port.name or "Not connected"
end

-- The newest note owns a pitch. An older note's release then leaves it alone.
local function start(note, velocity)
  local port, channel = port_number(params:get("output")), params:get("channel")
  local voice = { port = port, channel = channel, note = note, key = port .. ":" .. channel .. ":" .. note }
  if voices[voice.key] then midi.connect(port):note_off(note, 0, channel) end
  voices[voice.key] = voice
  midi.connect(port):note_on(note, velocity, channel)
  return voice
end

local function stop(voice)
  if not voice or voices[voice.key] ~= voice then return end
  voices[voice.key] = nil
  midi.connect(voice.port):note_off(voice.note, 0, voice.channel)
end

local function clear_tail()
  era, tails, lit = era + 1, 0, 0
  local dry = {}
  for _, voice in pairs(held) do dry[voice] = true end
  local wet = {}
  for _, voice in pairs(voices) do if not dry[voice] then wet[#wet + 1] = voice end end
  for _, voice in ipairs(wet) do stop(voice) end
end

local function all_off()
  held = {}
  clear_tail()
end

local function build_ladder()
  local set = {}
  for _, interval in ipairs(scales[params:get("scale")][2]) do set[(interval + params:get("root") - 1) % 12] = true end
  ladder = {}
  for note = 0, 127 do if set[note % 12] then ladder[#ladder + 1] = note end end
end

local function climbed(note, steps)
  if steps == 0 then return note end
  local at = 1
  for i, rung in ipairs(ladder) do if rung <= note then at = i else break end end
  return ladder[at + steps]            -- nil past the top or bottom of the MIDI range
end

local function echo(note, velocity)
  if tails >= MAX_TAILS then return end
  tails = tails + 1
  local mine = era
  clock.run(function()
    for i = 1, params:get("repeats") do
      local wait = times[params:get("time")][2] * clock.get_beat_sec()
      if i > 1 then wait = wait * (1 - params:get("gate") / 100) end
      clock.sleep(wait)
      if era ~= mine then return end
      local level = math.floor(velocity * (params:get("feedback") / 100) ^ i + 0.5)
      if level < 1 then break end
      local pitch = climbed(note, i * params:get("climb"))
      local voice = pitch and start(pitch, level)
      lit = i
      redraw()
      clock.sleep(times[params:get("time")][2] * clock.get_beat_sec() * params:get("gate") / 100)
      if era ~= mine then return end
      stop(voice)
    end
    tails = tails - 1
    if tails == 0 then lit = 0; redraw() end
  end)
end

local function midi_input(bytes)
  local event = midi.to_msg(bytes)
  local source = event.note and (event.ch - 1) * 128 + event.note
  if event.type == "note_on" and event.vel > 0 then
    if held[source] then stop(held[source]); held[source] = nil end
    if params:get("dry") == 1 then held[source] = start(event.note, event.vel) end
    if params:get("echo") == 1 then echo(event.note, event.vel) end
  elseif event.type == "note_on" or event.type == "note_off" then
    stop(held[source])
    held[source] = nil
  elseif event.type == "cc" and event.cc >= 120 then
    all_off()
  elseif event.type == "cc" then
    midi.connect(port_number(params:get("output"))):cc(event.cc, event.val, params:get("channel"))
  elseif event.type == "pitchbend" then
    midi.connect(port_number(params:get("output"))):pitchbend(event.val, params:get("channel"))
  end
end

function init()
  params:add_number("output", "Output", THIS_TRACK, 16, THIS_TRACK, function(param) return out_name(param:get()) end)
  params:add_number("channel", "MIDI channel", 1, 16, 1)
  params:add_binary("echo", "Echo", "toggle", 1)
  params:add_binary("dry", "Dry notes", "toggle", 1)
  params:add_option("time", "Time", names(times), 4)
  params:add_number("repeats", "Repeats", 1, 8, 4)
  params:add_number("feedback", "Velocity kept", 30, 100, 72, function(param) return param:get() .. "%" end)
  params:add_number("gate", "Note length", 10, 95, 50, function(param) return param:get() .. "%" end)
  params:add_number("climb", "Climb", -7, 7, 0)
  params:add_option("root", "Root", roots, 1)
  params:add_option("scale", "Scale", names(scales), 2)
  -- Newer RUN4 versions pass live notes on to other synths at once. RUN4's own instruments keep their usual timing.
  local function fast()
    if run4.midi and run4.midi.low_latency then run4.midi.low_latency(params:get("output") ~= THIS_TRACK) end
  end
  for _, id in ipairs({ "output", "channel" }) do params:set_action(id, function() all_off(); fast(); redraw() end) end
  for _, id in ipairs({ "root", "scale" }) do params:set_action(id, function() build_ladder(); redraw() end) end
  for _, id in ipairs({ "dry", "time", "repeats", "feedback", "climb" }) do params:set_action(id, redraw) end
  params:set_action("echo", function(on) if on == 0 then clear_tail() end; redraw() end)
  build_ladder()
  midi.connect(1).event = midi_input
  midi.add, midi.remove = redraw, redraw
  redraw()
end

function key(n, z)
  if z == 0 then return end
  if n == 1 then all_off(); redraw()
  elseif n == 2 then params:set("echo", 1 - params:get("echo"))
  elseif n == 3 then clear_tail(); redraw() end
end

local knobs = { "output", "time", "climb" }
function enc(n, delta) params:delta(knobs[n], delta) end
function enc_reset(n) params:set(knobs[n], ({ THIS_TRACK, 4, 0 })[n]) end

function redraw()
  local on = params:get("echo") == 1
  screen.clear()
  screen.level(15); screen.move(2, 9); screen.text("MIDI ECHO")
  screen.level(8); screen.move(126, 9); screen.text_right(out_name(params:get("output")):sub(1, 14))
  -- one bar per repeat: height is velocity, position follows the climb
  for i = 0, params:get("repeats") do
    local size = 18 * (params:get("feedback") / 100) ^ i
    local lift = util.clamp(i * params:get("climb"), -8, 8)
    screen.level(i == 0 and 6 or not on and 2 or i == lit and 15 or 8)
    screen.rect(2 + i * 14, 34 - size / 2 - lift, 10, math.max(1, size)); screen.fill()
  end
  local climb = params:get("climb")
  screen.level(12); screen.move(2, 54)
  screen.text(times[params:get("time")][1] .. "  X" .. params:get("repeats"))
  screen.move(126, 54)
  screen.text_right(climb == 0 and "NO CLIMB" or string.format("CLIMB %+d %s", climb, roots[params:get("root")]))
  screen.level(8); screen.move(2, 63)
  screen.text("K1 OFF  K2 " .. (on and "BYPASS" or "ECHO") .. "  K3 CLEAR")
  screen.update()
end

function cleanup() all_off() end

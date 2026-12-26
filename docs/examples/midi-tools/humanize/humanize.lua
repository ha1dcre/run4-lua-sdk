-- Humanize · loosen chords, arps and patterns with chance, timing and velocity.
-- Load it on a Poly track and play the keys, Chord Pads, Arp or a pattern.
-- E1 also reaches MIDI devices, or other synths in AUM through RUN4 Script.
--
-- E1 output   E2 chance   E3 timing
-- K1 all notes off   K2 bypass   K3 octave jumps on/off
local run4 = require "run4"
local THIS_TRACK = 6                   -- output 6 stands for RUN4 (port 1); 7-16 are the host or MIDI devices
local held = {}                        -- source key -> the voice it started, or a note still waiting
local voices = {}                      -- "port:channel:note" -> the voice that owns the note
local era = 0
local trace = {}                       -- the last 16 notes: delay, velocity and whether they played

local function port_number(output) return output == THIS_TRACK and 1 or output end

local function out_name(output)
  if output == THIS_TRACK then return "RUN4" end
  local port = midi.vports[output]
  return port and port.connected and port.name or "Not connected"
end

local function start(voice)
  voice.started = true
  if voices[voice.key] then midi.connect(voice.port):note_off(voice.note, 0, voice.channel) end
  voices[voice.key] = voice
  midi.connect(voice.port):note_on(voice.note, voice.velocity, voice.channel)
end

local function stop(voice)
  if voices[voice.key] ~= voice then return end
  voices[voice.key] = nil
  midi.connect(voice.port):note_off(voice.note, 0, voice.channel)
end

local function all_off()
  era = era + 1
  held = {}
  local sounding = {}
  for _, voice in pairs(voices) do sounding[#sounding + 1] = voice end
  for _, voice in ipairs(sounding) do stop(voice) end
end

local function later(seconds, action)
  if seconds <= 0 then action(); return end
  local mine = era
  clock.run(function()
    clock.sleep(seconds)
    if era == mine then action() end
  end)
end

-- The release waits as long as the attack did, so the note keeps its length.
local function release(source)
  local voice = held[source]
  if not voice then return end
  held[source] = nil
  later(voice.delay, function()
    if voice.started then stop(voice) else voice.ended = true end
  end)
end

local function play(source, note, velocity)
  release(source)
  local on = params:get("active") == 1
  local delay = on and math.random() * params:get("timing") / 1000 or 0
  if on then
    local spread = params:get("velocity")
    velocity = util.clamp(velocity + math.random(-spread, spread), 1, 127)
    if params:get("octaves") == 1 and math.random(100) <= params:get("octave_chance") then
      local jump = note + (math.random(2) == 1 and 12 or -12)
      if jump >= 0 and jump <= 127 then note = jump end
    end
  end
  local plays = not on or math.random(100) <= params:get("chance")
  trace[#trace + 1] = { delay = delay, velocity = velocity, plays = plays }
  if #trace > 16 then table.remove(trace, 1) end
  if not plays then return end
  local port, channel = port_number(params:get("output")), params:get("channel")
  local voice = { port = port, channel = channel, note = note, velocity = velocity, delay = delay,
                  key = port .. ":" .. channel .. ":" .. note }
  held[source] = voice
  later(delay, function()
    local newer = held[source]
    if newer and newer ~= voice and newer.started then return end    -- the key was struck again meanwhile
    start(voice)
    if voice.ended then later(0.02, function() stop(voice) end) end
  end)
end

local function midi_input(bytes)
  local event = midi.to_msg(bytes)
  local source = event.note and (event.ch - 1) * 128 + event.note
  if event.type == "note_on" and event.vel > 0 then
    play(source, event.note, event.vel)
    redraw()
  elseif event.type == "note_on" or event.type == "note_off" then
    release(source)
  elseif event.type == "cc" and event.cc >= 120 then
    all_off()
  elseif event.type == "cc" then
    midi.connect(port_number(params:get("output"))):cc(event.cc, event.val, params:get("channel"))
  elseif event.type == "pitchbend" then
    midi.connect(port_number(params:get("output"))):pitchbend(event.val, params:get("channel"))
  end
end

function init()
  math.randomseed(math.floor(util.time() * 1000))
  local percent = function(param) return param:get() .. "%" end
  params:add_number("output", "Output", THIS_TRACK, 16, THIS_TRACK, function(param) return out_name(param:get()) end)
  params:add_number("channel", "MIDI channel", 1, 16, 1)
  params:add_binary("active", "Humanize", "toggle", 1)
  params:add_number("chance", "Chance", 0, 100, 90, percent)
  params:add_number("timing", "Timing", 0, 80, 18, function(param) return param:get() .. " ms" end)
  params:add_number("velocity", "Velocity spread", 0, 50, 14)
  params:add_binary("octaves", "Octave jumps", "toggle", 0)
  params:add_number("octave_chance", "Octave chance", 0, 100, 15, percent)
  -- Newer RUN4 versions pass live notes on to other synths at once. RUN4's own instruments keep their usual timing.
  local function fast()
    if run4.midi and run4.midi.low_latency then run4.midi.low_latency(params:get("output") ~= THIS_TRACK) end
  end
  for _, id in ipairs({ "output", "channel" }) do params:set_action(id, function() all_off(); fast(); redraw() end) end
  for _, id in ipairs({ "active", "chance", "timing", "velocity", "octaves", "octave_chance" }) do
    params:set_action(id, redraw)
  end
  midi.connect(1).event = midi_input
  midi.add, midi.remove = redraw, redraw
  redraw()
end

function key(n, z)
  if z == 0 then return end
  if n == 1 then all_off(); redraw()
  elseif n == 2 then params:set("active", 1 - params:get("active"))
  elseif n == 3 then params:set("octaves", 1 - params:get("octaves")) end
end

local knobs = { "output", "chance", "timing" }
function enc(n, delta) params:delta(knobs[n], delta) end
function enc_reset(n) params:set(knobs[n], ({ THIS_TRACK, 90, 18 })[n]) end

function redraw()
  local on = params:get("active") == 1
  screen.clear()
  screen.level(15); screen.move(2, 9); screen.text("HUMANIZE")
  screen.level(8); screen.move(126, 9); screen.text_right(out_name(params:get("output")):sub(1, 14))
  -- each note against its grid line: distance is timing, height is velocity, a low dash was skipped
  for i = 0, 15 do screen.level(2); screen.rect(2 + i * 8, 16, 1, 26); screen.fill() end
  for i, note in ipairs(trace) do
    local x, size = 2 + (i - 1) * 8 + math.floor(note.delay * 1000 / 80 * 5 + 0.5), 4 + note.velocity / 127 * 22
    if note.plays then screen.level(on and 13 or 7); screen.rect(x, 42 - size, 2, size)
    else screen.level(4); screen.rect(x, 41, 4, 1) end
    screen.fill()
  end
  screen.level(12); screen.move(2, 53)
  if on then
    screen.text("CHANCE " .. params:get("chance") .. "%")
    screen.move(126, 53); screen.text_right("TIMING " .. params:get("timing") .. " MS")
  else screen.text("BYPASSED") end
  screen.level(8); screen.move(2, 63)
  screen.text("K1 OFF  K2 " .. (on and "BYPASS" or "ACTIVE") .. "  K3 OCT " .. (params:get("octaves") == 1 and "OFF" or "ON"))
  screen.update()
end

function cleanup() all_off() end

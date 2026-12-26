-- Chord Send · play other synths with RUN4's Chord Pads, Strum and Arp.
-- Load it on a Poly track. In AUM, route RUN4 Script to your synth.
-- Turn Split on to send bass, chord and top notes on three MIDI channels.
--
-- E1 output   E2 bass split (or channel)   E3 top split
-- K1 all notes off   K2 split on/off   K3 set the split from your last chord
local run4 = require "run4"
local names = { "C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B" }
local zones = { "bass", "chord", "top" }
local FIRST_OUT, LAST_OUT = 7, 16      -- 7 is the host in AUv3, 7-16 are MIDI devices in the app

local held = {}                        -- source key -> the note it started
local sounding = {}                    -- "port:channel:note" -> number of keys holding it
local pedals = {}                      -- "port:channel" -> sustain is down
local recent, recent_count, last_on = {}, 0, 0
local message, message_job

local function note_name(note)
  return names[note % 12 + 1] .. (note // 12 - 1)
end

local function out_port() return midi.connect(params:get("output")) end

local function out_name(number)
  local port = midi.vports[number]
  return port and port.connected and port.name or "Not connected"
end

local function show(text)
  message = text
  if message_job then clock.cancel(message_job) end
  message_job = clock.run(function()
    clock.sleep(1.5)
    message, message_job = nil, nil
    redraw()
  end)
  redraw()
end

local function zone_for(note)
  if params:get("split") == 0 then return "chord" end
  if note < params:get("bass_below") then return "bass" end
  if note >= params:get("top_from") then return "top" end
  return "chord"
end

local function release(source)
  local voice = held[source]
  if not voice then return end
  held[source] = nil
  local left = sounding[voice.key] - 1
  sounding[voice.key] = left > 0 and left or nil
  if left == 0 then midi.connect(voice.port):note_off(voice.note, 0, voice.channel) end
end

local function all_off()
  local sources = {}
  for source in pairs(held) do sources[#sources + 1] = source end
  for _, source in ipairs(sources) do release(source) end
  for _, pedal in pairs(pedals) do midi.connect(pedal.port):cc(64, 0, pedal.channel) end
  pedals = {}
end

local function remember(note)
  local now = util.time()
  if next(held) == nil and now - last_on > 0.6 then recent, recent_count = {}, 0 end
  last_on = now
  if not recent[note] then recent[note] = true; recent_count = recent_count + 1 end
end

local function play(source, note, velocity)
  release(source)
  remember(note)
  local zone = zone_for(note)
  local out = note + 12 * params:get(zone .. "_octave")
  if out < 0 or out > 127 then return end
  local port, channel = params:get("output"), params:get(zone .. "_channel")
  local key = port .. ":" .. channel .. ":" .. out
  held[source] = { port = port, channel = channel, note = out, zone = zone, key = key }
  sounding[key] = (sounding[key] or 0) + 1
  if sounding[key] == 1 then midi.connect(port):note_on(out, velocity, channel) end
end

-- Sustain, bend, mod wheel and pressure go to every channel in use.
local function to_channels(send)
  local used = {}
  for _, zone in ipairs(params:get("split") == 1 and zones or { "chord" }) do
    local channel = params:get(zone .. "_channel")
    if not used[channel] then used[channel] = true; send(out_port(), channel) end
  end
end

local function midi_input(bytes)
  local event = midi.to_msg(bytes)
  if event.type == "note_on" and event.vel > 0 then
    play((event.ch - 1) * 128 + event.note, event.note, event.vel)
    redraw()
  elseif event.type == "note_on" or event.type == "note_off" then
    release((event.ch - 1) * 128 + event.note)
    redraw()
  elseif event.type == "cc" and event.cc >= 120 then
    all_off()
    redraw()
  elseif event.type == "cc" then
    to_channels(function(port, channel)
      port:cc(event.cc, event.val, channel)
      if event.cc == 64 then
        local id = port.port .. ":" .. channel
        pedals[id] = event.val >= 64 and { port = port.port, channel = channel } or nil
      end
    end)
  elseif event.type == "pitchbend" then
    to_channels(function(port, channel) port:pitchbend(event.val, channel) end)
  elseif event.type == "channel_pressure" then
    to_channels(function(port, channel) port:channel_pressure(event.val, channel) end)
  end
end

local function learn_split()
  if recent_count < 2 then show("PLAY A CHORD FIRST"); return end
  local low, high = 127, 0
  for note in pairs(recent) do low, high = math.min(low, note), math.max(high, note) end
  params:set("bass_below", low + 1)
  params:set("top_from", high)
  params:set("split", 1)
  show("SPLIT SET")
end

function init()
  local function changed() all_off(); redraw() end
  params:add_number("output", "MIDI output", FIRST_OUT, LAST_OUT, FIRST_OUT,
    function(param) return out_name(param:get()) end)
  params:add_binary("split", "Split", "toggle", 0)
  params:add_number("bass_below", "Bass below", 0, 127, 48, function(param) return note_name(param:get()) end)
  params:add_number("top_from", "Top from", 0, 127, 67, function(param) return note_name(param:get()) end)
  for i, zone in ipairs(zones) do
    local label = zone:sub(1, 1):upper() .. zone:sub(2)
    params:add_number(zone .. "_channel", label .. " channel", 1, 16, zone == "chord" and 1 or i == 1 and 2 or 3)
    params:add_number(zone .. "_octave", label .. " octave", -3, 3, 0)
  end
  for _, id in ipairs({ "output", "split", "bass_channel", "chord_channel", "top_channel" }) do
    params:set_action(id, changed)
  end
  for _, id in ipairs({ "bass_below", "top_from", "bass_octave", "chord_octave", "top_octave" }) do
    params:set_action(id, redraw)
  end
  -- Newer RUN4 versions pass live notes on at once, also while the transport runs.
  if run4.midi and run4.midi.low_latency then run4.midi.low_latency(true) end
  midi.connect(1).event = midi_input
  midi.add, midi.remove = redraw, redraw
  redraw()
end

function key(n, z)
  if z == 0 then return end
  if n == 1 then all_off(); show("ALL NOTES OFF")
  elseif n == 2 then params:set("split", 1 - params:get("split"))
  elseif n == 3 then learn_split() end
end

function enc(n, delta)
  local split = params:get("split") == 1
  if n == 1 then params:delta("output", delta)
  elseif n == 2 then params:delta(split and "bass_below" or "chord_channel", delta)
  elseif n == 3 and split then params:delta("top_from", delta) end
end

function enc_reset(n)
  if n == 1 then params:set("output", FIRST_OUT)
  elseif n == 2 and params:get("split") == 1 then params:set("bass_below", 48)
  elseif n == 2 then params:set("chord_channel", 1)
  elseif n == 3 then params:set("top_from", 67) end
end

function redraw()
  local split = params:get("split") == 1
  screen.clear()
  screen.level(15); screen.move(2, 9); screen.text("CHORD SEND")
  local connected = midi.vports[params:get("output")].connected
  screen.level(connected and 8 or 15)
  screen.move(126, 9)
  screen.text_right(connected and out_name(params:get("output")):sub(1, 14) or "NO MIDI OUT")

  -- C1 to C7 as a strip, with the split points and the notes that are sounding
  local function x_for(note) return 2 + util.clamp((note - 24) / 72, 0, 1) * 122 end
  screen.level(2); screen.rect(2, 16, 124, 20); screen.fill()
  if split then
    screen.level(6)
    for _, id in ipairs({ "bass_below", "top_from" }) do
      screen.rect(x_for(params:get(id)), 16, 1, 20); screen.fill()
    end
  end
  screen.level(15)
  for source in pairs(held) do screen.rect(x_for(source % 128), 19, 2, 14); screen.fill() end

  local function column(x, align, title, detail)
    screen.level(12); screen.move(x, 45); align(title)
    screen.level(6); screen.move(x, 53); align(detail)
  end
  if message then
    screen.level(15); screen.move(2, 49); screen.text(message)
  elseif split then
    column(2, screen.text, "BASS CH" .. params:get("bass_channel"), "BELOW " .. note_name(params:get("bass_below")))
    column(66, screen.text_center, "CHORD CH" .. params:get("chord_channel"), "")
    column(126, screen.text_right, "TOP CH" .. params:get("top_channel"), "FROM " .. note_name(params:get("top_from")))
  else
    screen.level(12); screen.move(2, 45); screen.text("ALL NOTES ON CH" .. params:get("chord_channel"))
  end
  screen.level(8); screen.move(2, 63)
  screen.text(split and "K1 OFF  K2 UNSPLIT  K3 LEARN" or "K1 OFF  K2 SPLIT  K3 LEARN")
  screen.update()
end

function cleanup()
  all_off()
end

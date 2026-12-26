-- Spin · your chord sits on a wheel. Every step gives it a spin, and it plays what it lands on.
-- Bigger slices win more often. K3 deals new slices.
-- Load it on a Poly track and play a chord.
--
-- E1 speed   E2 luck (steady to wild)   E3 rests
-- K1 clear   K2 rolls on/off   K3 new slices
local run4 = require "run4"
local seq = assert(run4.sequencer, "Spin needs RUN4 2.0 Script Play")
local THIS_TRACK, MAX = 6, 8                      -- output 6 stands for RUN4 (port 1); 7-16 are the host or MIDI devices
local names = { "C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B" }
local speeds = { { "1/2", 2 }, { "1/4", 1 }, { "1/8", 0.5 }, { "1/8 T", 1 / 3 }, { "1/16", 0.25 }, { "1/16 T", 1 / 6 }, { "1/32", 0.125 } }

local notes, slices = {}, {}                      -- the chord, and each note's share of the wheel
local voices, keys, dry, group = {}, {}, {}, {}
local last_on, commit_job, job = 0, nil, nil
local playing, landed, angle, target = false, nil, 0, 0

local function names_of(list)
  local out = {}
  for i, item in ipairs(list) do out[i] = item[1] end
  return out
end

local function out_name(output)
  if output == THIS_TRACK then return "RUN4" end
  local port = midi.vports[output]
  return port and port.connected and port.name or "Not connected"
end

local function start(note, velocity)
  local output = params:get("output")
  local port, channel = output == THIS_TRACK and 1 or output, params:get("channel")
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

local function all_off()
  local sounding = {}
  for _, voice in pairs(voices) do sounding[#sounding + 1] = voice end
  for _, voice in ipairs(sounding) do stop(voice) end
  dry = {}
end

local function deal()
  for i = 1, MAX do slices[i] = 0.25 + math.random() ^ 2 * 2 end
end

-- Luck 0 lands on the biggest slice every time, 50 follows the slices, 100 treats every note alike.
local function share(i)
  local luck = params:get("luck")
  if luck <= 50 then return slices[i] ^ (1 + ((50 - luck) / 50) ^ 2 * 60) end
  return slices[i] ^ (1 - (luck - 50) / 50)
end

local function wheel()
  local total = 0
  for i = 1, #notes do total = total + share(i) end
  local edges, sum = { 0 }, 0
  for i = 1, #notes do sum = sum + share(i) / total; edges[i + 1] = sum end
  return edges
end

local function spin(length)
  if #notes == 0 then return end
  local place, edges = math.random(), wheel()
  landed = #notes
  for i = 1, #notes do if place < edges[i + 1] then landed = i; break end end
  target = math.floor(angle) + 1 + place                                 -- on round to the place it lands
  if math.random(100) <= params:get("rests") then landed = nil; return end
  local note = notes[landed]
  local velocity = util.clamp(params:get("velocity") + math.random(-16, 12), 1, 127)
  local hits = 1
  if params:get("rolls") == 1 and math.random(100) <= 14 then hits = math.random(2, 4) end
  clock.run(function()
    for i = 1, hits do
      local voice = start(note, math.max(1, math.floor(velocity * (0.6 + 0.4 * i / hits))))
      clock.sleep(length / hits * params:get("gate") / 100)
      stop(voice)
      if i < hits then clock.sleep(length / hits * (1 - params:get("gate") / 100)) end
      if not playing then return end
    end
  end)
end

local function set_chord(list)
  local text = {}
  for i, note in ipairs(list) do text[i] = names[note % 12 + 1] .. (note // 12 - 1) end
  params:set("chord", table.concat(text, " "))
end

local function read_chord(text)
  notes = {}
  for letter, accidental, octave in text:gmatch("([A-Ga-g])([b#]?)(%-?%d+)") do
    local step = ({ C = 0, D = 2, E = 4, F = 5, G = 7, A = 9, B = 11 })[letter:upper()]
    local note = step + (accidental == "b" and -1 or accidental == "#" and 1 or 0) + 12 * (tonumber(octave) + 1)
    if note >= 0 and note <= 127 and #notes < MAX then notes[#notes + 1] = note end
  end
  landed = nil
  redraw()
end

function init()
  math.randomseed(math.floor(util.time() * 1000))
  deal()
  params:add_number("output", "Output", THIS_TRACK, 16, THIS_TRACK, function(param) return out_name(param:get()) end)
  params:add_number("channel", "MIDI channel", 1, 16, 1)
  params:add_option("speed", "Speed", names_of(speeds), 3)
  params:add_number("luck", "Luck", 0, 100, 50)
  params:add_number("rests", "Rests", 0, 95, 15, function(param) return param:get() .. "%" end)
  params:add_number("gate", "Note length", 5, 95, 55, function(param) return param:get() .. "%" end)
  params:add_number("velocity", "Velocity", 24, 115, 88)
  params:add_binary("rolls", "Rolls", "toggle", 1)
  params:add_text("chord", "Chord", "")
  params:set_action("chord", read_chord)
  for _, id in ipairs({ "output", "channel" }) do params:set_action(id, function() all_off(); redraw() end) end
  for _, id in ipairs({ "speed", "luck", "rests", "rolls" }) do params:set_action(id, redraw) end
  if run4.controls and run4.controls.modulate then run4.controls.modulate("luck", 2); run4.controls.modulate("rests", 3) end

  midi.connect(1).event = function(bytes)
    local event = midi.to_msg(bytes)
    if event.type ~= "note_on" and event.type ~= "note_off" then return end
    local source = (event.ch - 1) * 128 + event.note
    stop(dry[source])
    dry[source], keys[source] = nil, nil
    if event.type == "note_off" or event.vel == 0 then return end
    local time = util.time()
    if next(keys) == nil and time - last_on > 0.35 then group = {} end
    last_on = time
    keys[source], group[event.note] = true, true
    dry[source] = start(event.note, event.vel)
    if commit_job then clock.cancel(commit_job) end
    commit_job = clock.run(function()
      clock.sleep(0.12)
      commit_job = nil
      local list = {}
      for note in pairs(group) do list[#list + 1] = note end
      table.sort(list)
      while #list > MAX do table.remove(list) end
      set_chord(list)
      if not seq.is_playing() then seq.set_playing(true) end
    end)
  end

  seq.configure(function(on, first_on_edge)
    if job then clock.cancel(job); job = nil end
    all_off()
    playing, landed = on, nil
    redraw()
    if not on then return end
    job = clock.run(function()
      while seq.is_playing() do
        local length = speeds[params:get("speed")][2]
        if not first_on_edge then seq.sync(length) end
        first_on_edge = false
        spin(length * clock.get_beat_sec())
      end
    end)
  end)
  clock.run(function()
    while true do
      clock.sleep(1 / 25)
      if playing then
        angle = angle + (target - angle) * 0.35
        if angle > 1000 then angle, target = angle - 1000, target - 1000 end
        redraw()
      end
    end
  end)
  redraw()
end

function key(n, z)
  if z == 0 then return end
  if n == 1 then group = {}; set_chord({}); all_off()
  elseif n == 2 then params:set("rolls", 1 - params:get("rolls"))
  elseif n == 3 then deal() end
  redraw()
end

local knobs = { "speed", "luck", "rests" }
function enc(n, delta) params:delta(knobs[n], n == 1 and delta or delta * 2) end
function enc_reset(n) params:set(knobs[n], ({ 3, 50, 15 })[n]) end

function redraw()
  screen.clear()
  screen.level(15); screen.move(2, 9); screen.text("SPIN")
  screen.level(8); screen.move(126, 9)
  screen.text_right(#notes == 0 and "PLAY A CHORD" or not playing and "PRESS SCRIPT" or out_name(params:get("output")):sub(1, 14))
  local cx, cy, radius = 30, 31, 16
  if #notes > 0 then
    local edges = wheel()
    for i = 1, #notes do
      -- each slice is a ring of short strokes; the one it landed on is bright
      local count = math.max(1, math.floor((edges[i + 1] - edges[i]) * 72 + 0.5))
      for k = 0, count - 1 do
        local a = (edges[i] + (edges[i + 1] - edges[i]) * (k + 0.5) / count - 0.25) * 2 * math.pi
        screen.level(i == landed and 15 or i % 2 == 0 and 3 or 6)
        screen.move(cx + math.cos(a) * 9, cy + math.sin(a) * 9)
        screen.line(cx + math.cos(a) * radius, cy + math.sin(a) * radius); screen.stroke()
      end
    end
    local a = (angle % 1 - 0.25) * 2 * math.pi
    screen.level(15); screen.move(cx, cy); screen.line(cx + math.cos(a) * 13, cy + math.sin(a) * 13); screen.stroke()
    for i, note in ipairs(notes) do
      local x, y = 58 + ((i - 1) % 4) * 18, 26 + (i - 1) // 4 * 12
      screen.level(i == landed and 15 or 5); screen.move(x, y)
      screen.text(names[note % 12 + 1] .. (note // 12 - 1))
    end
  else
    screen.level(2); screen.circle(cx, cy, radius); screen.stroke()
  end
  screen.level(12); screen.move(2, 55)
  screen.text(speeds[params:get("speed")][1] .. "  LUCK " .. params:get("luck"))
  screen.move(126, 55); screen.text_right("RESTS " .. params:get("rests") .. "%")
  screen.level(8); screen.move(2, 63)
  screen.text("K1 CLEAR  K2 ROLLS " .. (params:get("rolls") == 1 and "OFF" or "ON") .. "  K3 DEAL")
  screen.update()
end

function cleanup() all_off() end

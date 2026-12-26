-- Pendula · every note of your chord hangs on a pendulum and sounds as it swings through the middle.
-- The pendulums are a little different in length. They drift apart and meet again after one cycle.
-- Load it on a Poly track and play a chord.
--
-- E1 cycle until they meet   E2 swings of the slowest   E3 note length
-- K1 clear   K2 line them up again   K3 sound both ways or one way
local run4 = require "run4"
local seq = assert(run4.sequencer, "Pendula needs RUN4 2.0 Script Play")
local COUNT, THIS_TRACK = 8, 6                    -- output 6 stands for RUN4 (port 1); 7-16 are the host or MIDI devices
local names = { "C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B" }

local bobs, voices, keys, dry = {}, {}, {}, {}
local group, last_on, commit_job = {}, 0, nil
local playing = false
for i = 1, COUNT do bobs[i] = { side = 1, since = 0, span = 1, lit = 0 } end

local function out_name(output)
  if output == THIS_TRACK then return "RUN4" end
  local port = midi.vports[output]
  return port and port.connected and port.name or "Not connected"
end

-- The newest note owns a pitch, so an older note's release never cuts it off.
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

local function still()
  for _, bob in ipairs(bobs) do
    if bob.job then clock.cancel(bob.job); bob.job = nil end
    bob.side, bob.since, bob.span = 1, util.time(), nil
  end
end

-- Bob i makes (slowest + i - 1) full swings in one cycle, and passes the middle twice in each.
local function half_swing(i) return params:get("cycle") / (params:get("swings") + i - 1) / 2 end

local function swing(i)
  local bob = bobs[i]
  -- It starts at its highest point, so the first pass comes after a quarter swing.
  bob.first, bob.since, bob.span = true, util.time(), half_swing(i) / 2 * clock.get_beat_sec()
  clock.sleep(bob.span)
  while true do
    bob.note = bob.want
    bob.first, bob.side = false, -bob.side
    bob.span = half_swing(i) * clock.get_beat_sec()
    bob.since = util.time()
    if bob.note and (params:get("both") == 1 or bob.side < 0) then
      bob.lit = 4
      local voice = start(bob.note, util.clamp(params:get("velocity") - i * 2 + math.random(-6, 6), 1, 127))
      local length = params:get("length") / 100 * bob.span
      clock.run(function() clock.sleep(length); stop(voice) end)
    end
    clock.sleep(bob.span)
  end
end

local function release_all_bobs()
  still()
  for i, bob in ipairs(bobs) do bob.job = clock.run(swing, i) end
end

local function set_chord(notes)
  local text = {}
  for i, note in ipairs(notes) do text[i] = names[note % 12 + 1] .. (note // 12 - 1) end
  params:set("chord", table.concat(text, " "))
end

local function read_chord(text)
  local notes = {}
  for letter, accidental, octave in text:gmatch("([A-Ga-g])([b#]?)(%-?%d+)") do
    local step = ({ C = 0, D = 2, E = 4, F = 5, G = 7, A = 9, B = 11 })[letter:upper()]
    local note = step + (accidental == "b" and -1 or accidental == "#" and 1 or 0) + 12 * (tonumber(octave) + 1)
    if note >= 0 and note <= 127 and #notes < COUNT then notes[#notes + 1] = note end
  end
  -- A small chord fills all eight pendulums in higher octaves.
  local size = #notes
  if size > 0 and params:get("fill") == 1 then
    for i = size + 1, COUNT do
      local note = notes[(i - 1) % size + 1] + 12 * ((i - 1) // size)
      notes[i] = note <= 108 and note or nil
      if not notes[i] then break end
    end
  end
  for i, bob in ipairs(bobs) do
    bob.want = notes[i]
    if not playing then bob.note = bob.want end
  end
  redraw()
end

local function key_down(source, note, velocity)
  local time = util.time()
  if next(keys) == nil and time - last_on > 0.35 then group = {} end
  last_on = time
  keys[source], group[note] = true, true
  stop(dry[source])
  dry[source] = start(note, velocity)
  if commit_job then clock.cancel(commit_job) end
  commit_job = clock.run(function()
    clock.sleep(0.12)
    commit_job = nil
    local notes = {}
    for pitch in pairs(group) do notes[#notes + 1] = pitch end
    table.sort(notes)
    while #notes > COUNT do table.remove(notes) end
    set_chord(notes)
    if not seq.is_playing() then seq.set_playing(true) end
  end)
end

function init()
  math.randomseed(math.floor(util.time() * 1000))
  params:add_number("output", "Output", THIS_TRACK, 16, THIS_TRACK, function(param) return out_name(param:get()) end)
  params:add_number("channel", "MIDI channel", 1, 16, 1)
  params:add_number("cycle", "Cycle", 8, 128, 32, function(param) return param:get() .. " beats" end)
  params:add_number("swings", "Slowest swings", 2, 32, 9)
  params:add_number("length", "Note length", 5, 95, 40, function(param) return param:get() .. "%" end)
  params:add_number("velocity", "Velocity", 24, 120, 88)
  params:add_binary("both", "Both ways", "toggle", 1)
  params:add_binary("fill", "Fill octaves", "toggle", 1)
  params:add_text("chord", "Chord", "")
  params:set_action("chord", read_chord)
  params:set_action("fill", function() read_chord(params:get("chord")) end)
  for _, id in ipairs({ "output", "channel" }) do params:set_action(id, function() all_off(); redraw() end) end
  -- New lengths start from the top, otherwise the pendulums would never meet again.
  for _, id in ipairs({ "cycle", "swings" }) do
    params:set_action(id, function() if playing then release_all_bobs() end; redraw() end)
  end
  for _, id in ipairs({ "length", "both" }) do params:set_action(id, redraw) end

  midi.connect(1).event = function(bytes)
    local event = midi.to_msg(bytes)
    if event.type ~= "note_on" and event.type ~= "note_off" then return end
    local source = (event.ch - 1) * 128 + event.note
    if event.type == "note_on" and event.vel > 0 then key_down(source, event.note, event.vel); return end
    keys[source] = nil
    stop(dry[source])
    dry[source] = nil
  end

  local launch
  seq.configure(function(on, first_on_edge)
    if launch then clock.cancel(launch); launch = nil end
    still()
    playing = on
    if on then
      launch = clock.run(function()
        if not first_on_edge then seq.sync(1) end
        launch = nil
        release_all_bobs()
      end)
    else
      all_off()
      for _, bob in ipairs(bobs) do bob.note = bob.want end
    end
    redraw()
  end)
  clock.run(function() while true do clock.sleep(1 / 20); if playing then redraw() end end end)
  redraw()
end

function key(n, z)
  if z == 0 then return end
  if n == 1 then
    group = {}
    set_chord({})
    for _, bob in ipairs(bobs) do bob.note = nil end
    all_off()
  elseif n == 2 and playing then release_all_bobs()
  elseif n == 3 then params:set("both", 1 - params:get("both")) end
  redraw()
end

local knobs = { "cycle", "swings", "length" }
function enc(n, delta) params:delta(knobs[n], delta) end
function enc_reset(n) params:set(knobs[n], ({ 32, 9, 40 })[n]) end

function redraw()
  screen.clear()
  screen.level(15); screen.move(2, 9); screen.text("PENDULA")
  screen.level(8); screen.move(126, 9)
  screen.text_right(playing and out_name(params:get("output")):sub(1, 14) or "PLAY A CHORD")
  screen.level(2); screen.rect(64, 13, 1, 34); screen.fill()
  local time = util.time()
  for i, bob in ipairs(bobs) do
    local y, x = 13 + (i - 1) * 4.3, 64 + 52
    if playing and bob.span then
      local part = util.clamp((time - bob.since) / bob.span, 0, 1)
      -- the first quarter falls from the top, every later span is one side out and back
      x = 64 + 52 * bob.side * (bob.first and math.cos(math.pi / 2 * part) or math.sin(math.pi * part))
    end
    screen.level(1); screen.rect(math.min(64, x), y + 1, math.abs(x - 64), 1); screen.fill()
    screen.level(bob.lit > 0 and 15 or bob.note and 8 or 2)
    local size = bob.lit > 0 and 4 or 3
    screen.rect(x - size / 2, y, size, 3); screen.fill()
    bob.lit = math.max(0, bob.lit - 1)
  end
  screen.level(12); screen.move(2, 55)
  screen.text(params:get("cycle") .. " BEATS")
  screen.move(126, 55); screen.text_right(params:get("swings") .. "-" .. params:get("swings") + COUNT - 1 .. " SWINGS")
  screen.level(8); screen.move(2, 63)
  screen.text("K1 CLEAR  K2 ALIGN  K3 " .. (params:get("both") == 1 and "ONE WAY" or "BOTH WAYS"))
  screen.update()
end

function cleanup() all_off() end

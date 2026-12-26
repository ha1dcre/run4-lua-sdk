-- Long Tide · one chord becomes a slow piece that hardly ever repeats.
-- Load it on a Poly track and play a chord. Every note gets its own loop length.
-- Play another chord and the notes drift over one by one.
--
-- E1 loop length   E2 spread between the loops   E3 shimmer (octave above)
-- K1 clear   K2 new loop lengths   K3 hold on/off
local run4 = require "run4"
local seq = assert(run4.sequencer, "Long Tide needs RUN4 2.0 Script Play")
local SLOTS, STEP, THIS_TRACK = 8, 0.25, 6        -- output 6 stands for RUN4 (port 1); 7-16 are the host or MIDI devices
local names = { "C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B" }
local offsets = { 0, 3, 7, 12, 17, 23, 29, 37 }   -- sixteenths, for loops of eight beats at full spread
local order = { 1, 2, 3, 4, 5, 6, 7, 8 }

local slots = {}                                  -- note: sounding loop, want: note it takes over at its next turn
local voices, keys, dry = {}, {}, {}
local group, last_on, commit_job, job = {}, 0, nil, nil
local now, playing = 0, false
for i = 1, SLOTS do slots[i] = { next = 0, period = 32, lit = 0 } end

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

local function stop_loops()
  for _, slot in ipairs(slots) do
    if slot.timer then clock.cancel(slot.timer); slot.timer = nil end
    stop(slot.voice)
    slot.voice = nil
  end
end

local function all_off()
  stop_loops()
  for source, voice in pairs(dry) do stop(voice); dry[source] = nil end
end

local function set_periods()
  local base = params:get("length") * 4
  for i, slot in ipairs(slots) do
    slot.period = base + math.floor(offsets[order[i]] * base / 32 * params:get("spread") / 100 + 0.5)
  end
end

local function play(slot)
  if math.random(100) <= params:get("rest") then return end
  local note = slot.note
  if note <= 115 and math.random(100) <= params:get("shimmer") then note = note + 12 end
  if slot.timer then clock.cancel(slot.timer) end
  stop(slot.voice)
  local voice = start(note, util.clamp(params:get("velocity") + math.random(-14, 10), 1, 127))
  slot.voice = voice
  slot.timer = clock.run(function()
    clock.sleep(slot.period * STEP * clock.get_beat_sec() * params:get("hold") / 100)
    stop(voice)
    slot.voice, slot.timer = nil, nil
  end)
end

local function step()
  for _, slot in ipairs(slots) do
    if now >= slot.next then
      slot.note = slot.want
      slot.next = now + slot.period
      if slot.note then play(slot) end
    end
  end
  now = now + 1
end

-- The Chord parameter is the one place that holds the notes, so it is saved with the project.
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
    if note >= 0 and note <= 127 and #notes < SLOTS then notes[#notes + 1] = note end
  end
  for i, slot in ipairs(slots) do
    slot.want = notes[i]
    if not playing then slot.note = slot.want
    -- A loop that was silent joins soon. The others change at their own next turn.
    elseif slot.want and not slot.note then slot.next = now + 1 + (i - 1) * 2 end
  end
  redraw()
end

local function commit()
  commit_job = nil
  local notes = {}
  for note in pairs(group) do notes[#notes + 1] = note end
  table.sort(notes)
  while #notes > SLOTS do table.remove(notes) end
  set_chord(notes)
  if not seq.is_playing() then seq.set_playing(true) end
  redraw()
end

local function key_down(source, note, velocity)
  local time = util.time()
  if next(keys) == nil and time - last_on > 0.35 then group = {} end
  last_on = time
  keys[source] = true
  group[note] = true
  stop(dry[source])
  dry[source] = start(note, velocity)
  if commit_job then clock.cancel(commit_job) end
  commit_job = clock.run(function() clock.sleep(0.12); commit() end)
end

local function key_up(source)
  keys[source] = nil
  stop(dry[source])
  dry[source] = nil
  if params:get("latch") == 0 and next(keys) == nil then
    if commit_job then clock.cancel(commit_job); commit_job = nil end
    set_chord({})
  end
end

function init()
  math.randomseed(math.floor(util.time() * 1000))
  local percent = function(param) return param:get() .. "%" end
  params:add_number("output", "Output", THIS_TRACK, 16, THIS_TRACK, function(param) return out_name(param:get()) end)
  params:add_number("channel", "MIDI channel", 1, 16, 1)
  params:add_number("length", "Loop length", 2, 32, 8, function(param) return param:get() .. " beats" end)
  params:add_number("spread", "Spread", 0, 100, 60, percent)
  params:add_number("shimmer", "Shimmer", 0, 100, 12, percent)
  params:add_number("rest", "Rests", 0, 90, 10, percent)
  params:add_number("hold", "Note length", 5, 95, 45, percent)
  params:add_number("velocity", "Velocity", 20, 117, 78)
  params:add_binary("latch", "Hold chord", "toggle", 1)
  params:add_text("chord", "Chord", "")
  params:set_action("chord", read_chord)
  for _, id in ipairs({ "output", "channel" }) do params:set_action(id, function() all_off(); redraw() end) end
  for _, id in ipairs({ "length", "spread" }) do params:set_action(id, function() set_periods(); redraw() end) end
  for _, id in ipairs({ "shimmer", "latch" }) do params:set_action(id, redraw) end
  set_periods()
  if run4.controls and run4.controls.modulate then
    run4.controls.modulate("length", 1); run4.controls.modulate("spread", 2); run4.controls.modulate("shimmer", 3)
  end

  midi.connect(1).event = function(bytes)
    local event = midi.to_msg(bytes)
    if event.type == "note_on" and event.vel > 0 then
      key_down((event.ch - 1) * 128 + event.note, event.note, event.vel)
    elseif event.type == "note_on" or event.type == "note_off" then
      key_up((event.ch - 1) * 128 + event.note)
    end
  end

  seq.configure(function(on, first_on_edge)
    if job then clock.cancel(job); job = nil end
    stop_loops()
    playing = on
    if on then
      now = 0
      for i, slot in ipairs(slots) do slot.note, slot.next = nil, (i - 1) * 4 end
      job = clock.run(function()
        while seq.is_playing() do
          if not first_on_edge then seq.sync(STEP) end
          first_on_edge = false
          step()
        end
      end)
    else
      for _, slot in ipairs(slots) do slot.note = slot.want end
    end
    redraw()
  end)

  clock.run(function()
    while true do clock.sleep(1 / 15); if playing then redraw() end end
  end)
  redraw()
end

function key(n, z)
  if z == 0 then return end
  if n == 1 then
    group = {}
    set_chord({})
    for _, slot in ipairs(slots) do slot.note = nil end
    all_off()
  elseif n == 2 then
    for i = SLOTS, 2, -1 do
      local j = math.random(i)
      order[i], order[j] = order[j], order[i]
    end
    set_periods()
    for _, slot in ipairs(slots) do slot.next = now + math.random(0, slot.period - 1) end
  elseif n == 3 then
    params:set("latch", 1 - params:get("latch"))
  end
  redraw()
end

local knobs = { "length", "spread", "shimmer" }
function enc(n, delta) params:delta(knobs[n], delta) end
function enc_reset(n) params:set(knobs[n], ({ 8, 60, 12 })[n]) end

function redraw()
  screen.clear()
  screen.level(15); screen.move(2, 9); screen.text("LONG TIDE")
  screen.level(8); screen.move(126, 9)
  screen.text_right(playing and out_name(params:get("output")):sub(1, 14) or "PLAY A CHORD")
  for i, slot in ipairs(slots) do
    local y = 14 + (i - 1) * 4
    if slot.note or slot.want then
      -- each line is one loop: the wave runs to the right edge, where the note sounds
      local progress = playing and util.clamp(1 - (slot.next - now) / slot.period, 0, 1) or 0
      screen.level(slot.want == slot.note and 3 or 1); screen.rect(2, y + 1, 124, 1); screen.fill()
      screen.level(slot.voice and 15 or 7)
      screen.rect(2 + progress * (slot.voice and 119 or 121), y, slot.voice and 5 or 3, 3); screen.fill()
    else
      screen.level(1); screen.rect(2, y + 1, 124, 1); screen.fill()
    end
  end
  screen.level(12); screen.move(2, 54)
  screen.text(params:get("length") .. " BEATS  SPREAD " .. params:get("spread") .. "%")
  screen.move(126, 54); screen.text_right("SHIM " .. params:get("shimmer") .. "%")
  screen.level(8); screen.move(2, 63)
  screen.text("K1 CLEAR  K2 SHUFFLE  K3 HOLD " .. (params:get("latch") == 1 and "OFF" or "ON"))
  screen.update()
end

function cleanup() all_off() end

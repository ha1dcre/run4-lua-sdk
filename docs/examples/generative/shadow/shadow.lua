-- Shadow · follows another track and answers its hits with notes.
-- Put a drum loop on a Tape track. In this script's Routing, set Source to that track.
-- Press SCRIPT, start the Tape, then play a chord to choose the notes.
--
-- E1 chance   E2 note length   E3 octaves
-- K1 clear the chord   K2 shape   K3 grid
local run4 = require "run4"
local seq = assert(run4.sequencer, "Shadow needs RUN4 2.0 Script Play")
local can_listen = (run4.features or {}).performance_tools == true and run4.reactive ~= nil
local THIS_TRACK = 6                              -- output 6 stands for RUN4 (port 1); 7-16 are the host or MIDI devices
local roots = { "C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B" }
local scales = {
  { "Minor Pentatonic", { 0, 3, 5, 7, 10 } }, { "Major Pentatonic", { 0, 2, 4, 7, 9 } },
  { "Minor", { 0, 2, 3, 5, 7, 8, 10 } }, { "Major", { 0, 2, 4, 5, 7, 9, 11 } }, { "Dorian", { 0, 2, 3, 5, 7, 9, 10 } },
}
local grids = { { "Live", 0 }, { "1/16", 0.25 }, { "1/8", 0.5 }, { "1/4", 1 } }
local shapes = { "Walk", "Rise", "Loudness" }

local voices, keys, dry = {}, {}, {}
local chord, last_on = {}, 0
local pool, at = {}, 1
local meter, previous, own_track, queued, last_hit = nil, nil, nil, nil, 0
local job, dirty = nil, true
local history = {}                                -- the last 40 frames: level and the note that answered

local function names(list)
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

-- The notes to choose from: the last chord over some octaves, or the scale while no chord is set.
local function build_pool()
  local set, base = {}, {}
  for note in pairs(chord) do base[#base + 1] = note end
  if #base == 0 then
    for _, interval in ipairs(scales[params:get("scale")][2]) do base[#base + 1] = 47 + params:get("root") + interval end
  end
  pool = {}
  for octave = 0, params:get("octaves") - 1 do
    for _, note in ipairs(base) do
      local pitch = note + octave * 12
      if pitch <= 127 and not set[pitch] then set[pitch] = true; pool[#pool + 1] = pitch end
    end
  end
  table.sort(pool)
  at = util.clamp(at, 1, #pool)
  dirty = true
end

local function answer(strength)
  if math.random(100) > params:get("chance") then return end
  local shape = params:get("shape")
  if shape == 1 then
    at = at + math.random(-2, 2)
    if at < 1 then at = 2 - at elseif at > #pool then at = 2 * #pool - at end
  elseif shape == 2 then at = at % #pool + 1
  else at = math.ceil(strength * #pool) end
  at = util.clamp(at, 1, #pool)
  local voice = start(pool[at], math.floor(45 + 75 * util.clamp(strength, 0, 1)))
  if history[#history] then history[#history].note = voice.note end
  dirty = true
  clock.run(function()
    clock.sleep(params:get("length") / 1000)
    stop(voice)
  end)
end

-- A source that contains this script's own notes would trigger itself for ever.
local function hears_itself() return meter ~= nil and meter.track ~= nil and meter.track == own_track end

local function on_meter(frame)
  if not meter or frame.track ~= meter.track then previous = nil end
  meter = frame
  history[#history + 1] = { level = frame.envelope or 0 }
  if #history > 40 then table.remove(history, 1) end
  local count, time = frame.onset_count or 0, util.time()
  if frame.active and previous and count > previous and seq.is_playing() and not hears_itself() and time - last_hit > 0.06 then
    last_hit = time
    local strength = frame.strength or 0.5
    if grids[params:get("grid")][2] == 0 then answer(strength) else queued = math.max(queued or 0, strength) end
  end
  previous = count
  dirty = true
end

function init()
  math.randomseed(math.floor(util.time() * 1000))
  params:add_number("output", "Output", THIS_TRACK, 16, THIS_TRACK, function(param) return out_name(param:get()) end)
  params:add_number("channel", "MIDI channel", 1, 16, 1)
  params:add_number("chance", "Chance", 0, 100, 85, function(param) return param:get() .. "%" end)
  params:add_number("length", "Note length", 30, 2000, 180, function(param) return param:get() .. " ms" end)
  params:add_number("octaves", "Octaves", 1, 4, 2)
  params:add_option("shape", "Shape", shapes, 1)
  params:add_option("grid", "Grid", names(grids), 2)
  params:add_option("root", "Root", roots, 1)
  params:add_option("scale", "Scale", names(scales), 1)
  for _, id in ipairs({ "output", "channel" }) do params:set_action(id, function() all_off(); dirty = true end) end
  for _, id in ipairs({ "octaves", "root", "scale" }) do params:set_action(id, build_pool) end
  for _, id in ipairs({ "chance", "length", "shape" }) do params:set_action(id, function() dirty = true end) end
  params:set_action("grid", function() queued = nil; dirty = true end)
  build_pool()
  if run4.controls and run4.controls.modulate then
    run4.controls.modulate("chance", 1); run4.controls.modulate("length", 2)
  end

  midi.connect(1).event = function(bytes)
    local event = midi.to_msg(bytes)
    if event.type ~= "note_on" and event.type ~= "note_off" then return end
    local source = (event.ch - 1) * 128 + event.note
    stop(dry[source])
    dry[source], keys[source] = nil, nil
    if event.type == "note_on" and event.vel > 0 then
      local time = util.time()
      if next(keys) == nil and time - last_on > 0.35 then chord = {} end
      last_on = time
      keys[source], chord[event.note] = true, true
      dry[source] = start(event.note, event.vel)
      build_pool()
    end
  end

  seq.configure(function(playing, first_on_edge)
    if job then clock.cancel(job); job = nil end
    queued, dirty = nil, true
    if not playing then all_off(); return end
    job = clock.run(function()
      while seq.is_playing() do
        local grid = grids[params:get("grid")][2]
        if not first_on_edge then seq.sync(grid > 0 and grid or 0.25) end
        first_on_edge = false
        local strength = queued
        queued = nil
        if strength then answer(strength) end
      end
    end)
  end)

  if can_listen then
    run4.performance.watch(function(frame) own_track = frame.track end)
    run4.reactive.watch(on_meter)
  end
  clock.run(function()
    while true do clock.sleep(1 / 20); if dirty then redraw() end end
  end)
  redraw()
end

function key(n, z)
  if z == 0 then return end
  if n == 1 then chord = {}; all_off(); build_pool()
  elseif n == 2 then params:set("shape", params:get("shape") % #shapes + 1)
  elseif n == 3 then params:set("grid", params:get("grid") % #grids + 1) end
end

local knobs = { "chance", "length", "octaves" }
function enc(n, delta) params:delta(knobs[n], n == 2 and delta * 10 or delta) end
function enc_reset(n) params:set(knobs[n], ({ 85, 180, 2 })[n]) end

local function status()
  if not can_listen then return "RUN4 APP ONLY" end
  if not meter or not meter.track then return "ROUTING > SOURCE" end
  if hears_itself() then return "PICK ANOTHER TRACK" end
  if not seq.is_playing() then return "PRESS SCRIPT" end
  return "HEARS T" .. meter.track
end

function redraw()
  dirty = false
  screen.clear()
  screen.level(15); screen.move(2, 9); screen.text("SHADOW")
  screen.level(8); screen.move(126, 9); screen.text_right(status())
  screen.level(1); screen.rect(2, 44, 124, 1); screen.fill()
  local low, high = pool[1] or 0, pool[#pool] or 127
  for i, frame in ipairs(history) do
    local x, size = 2 + (i - 1) * 3.1, frame.level * 28
    if size >= 1 then screen.level(4); screen.rect(x, 44 - size, 2, size); screen.fill() end
    if frame.note then
      screen.level(15); screen.rect(x - 1, 40 - 25 * (frame.note - low) / math.max(1, high - low), 4, 3); screen.fill()
    end
  end
  screen.level(12); screen.move(2, 54)
  screen.text(params:get("chance") .. "%  " .. params:get("length") .. " MS  " .. params:get("octaves") .. " OCT")
  screen.move(126, 54)
  screen.text_right(next(chord) and "CHORD" or roots[params:get("root")])
  screen.level(8); screen.move(2, 63)
  screen.text("K1 CLR  K2 " .. shapes[params:get("shape")]:upper() .. "  K3 " .. grids[params:get("grid")][1]:upper())
  screen.update()
end

function cleanup()
  if can_listen then run4.reactive.watch(nil); run4.performance.watch(nil) end
  all_off()
end

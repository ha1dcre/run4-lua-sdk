-- Sticks · a drummer you direct instead of steps you program.
-- Set a Poly track's Type to Kit and load a kit. Sticks plays its first eight pads.
-- Load it on a Poly track and press SCRIPT.
--
-- E1 energy   E2 swing   E3 loose or tight
-- K1 fill now   K2 next groove (from the next bar)   K3 breakdown: hold back kick and snare
local run4 = require "run4"
local seq = assert(run4.sequencer, "Sticks needs RUN4 2.0 Script Play")
local KIT, STEPS = 6, 16                          -- port 6 strikes RUN4's Kit; 7-16 are the host or MIDI devices
-- RUN4's factory kits: kick, snare, closed hat, open hat, clap, low tom, high tom, percussion on the white keys from C3.
local maps = {
  { "RUN4 Kit", { 48, 50, 52, 53, 55, 57, 59, 60 } },
  { "General MIDI", { 36, 38, 42, 46, 39, 45, 48, 56 } },
}
local pads = { "K", "S", "H", "O", "C", "L", "T", "P" }
-- One character per sixteenth: X accent, x hit, o soft, and digits 1-9 for hits that join as the energy rises (1 early, 9 last).
local grooves = {
  { "POCKET",    { "X.....x...x..5..", "....X.......X..7", "x.x.x.x.x.x.x.x.", "..............6.", "................", "", "", "...8......4....." } },
  { "BOOM BAP",  { "X......x..X....4", "....X..5....X..3", "x5x5x5x5x5x5x5x5", "......7.......7.", "", "", "", "..........8....." } },
  { "HOUSE",     { "X...X...X...X...", "", "7...7...7...7...", "..x...x...x...x.", "....X.......X..6", "", "", "...3..5....3..5." } },
  { "HALFTIME",  { "X.....4...x.....", "........X......6", "x.x5x.x5x.x5x.x5", "..............8.", "........3.......", "", "", "" } },
  { "BREAKBEAT", { "X.x.......xx....", "....X..x.x..X..x", "x.x.x.x.x.x.x.x.", "..........6.....", "", "", "", "" } },
  { "DEMBOW",    { "X...X...X...X...", "...x..X....x..X.", "x.4.x.4.x.4.x.4.", "", "...6..6....6..6.", "", "", "7...7...7...7..." } },
  { "SHUFFLE",   { "X.....x.X.....x.", "..5.X..5..5.X..5", "x..xx..xx..xx..x", "", "", "", "", "............4..." } },
}
local loudness = { X = 118, x = 92, o = 52 }

local voices, job = {}, nil
local groove, queued, step, bar = 1, nil, 0, 0
local filling, fill_until, breakdown = nil, 0, false
local lit, playing, dirty = {}, false, true
for i = 1, 8 do lit[i] = 0 end

local function names(list)
  local out = {}
  for i, item in ipairs(list) do out[i] = item[1] end
  return out
end

local function out_name(output)
  if output == KIT then return "RUN4 KIT" end
  local port = midi.vports[output]
  return port and port.connected and port.name or "Not connected"
end

local function stop(voice)
  if voices[voice.key] ~= voice then return end
  voices[voice.key] = nil
  midi.connect(voice.port):note_off(voice.note, 0, voice.channel)
end

local function hit(pad, velocity)
  local port, channel, note = params:get("output"), params:get("channel"), maps[params:get("map")][2][pad]
  local voice = { port = port, channel = channel, note = note, key = port .. ":" .. channel .. ":" .. note }
  if voices[voice.key] then midi.connect(port):note_off(note, 0, channel) end
  voices[voice.key] = voice
  midi.connect(port):note_on(note, util.clamp(math.floor(velocity + 0.5), 1, 127), channel)
  lit[pad] = velocity
  clock.run(function() clock.sleep(0.09); stop(voice) end)
end

local function all_off()
  local sounding = {}
  for _, voice in pairs(voices) do sounding[#sounding + 1] = voice end
  for _, voice in ipairs(sounding) do stop(voice) end
end

-- How hard a pad is struck on a step of the groove, nil = not at all
local function strength(pad, at)
  local mark = grooves[groove][2][pad]:sub(at, at)
  local energy = params:get("energy")
  if loudness[mark] then
    -- A quiet drummer leaves out ornaments first and never the accents.
    if mark ~= "X" and energy < 30 and math.random(30) > energy + 12 then return nil end
    return loudness[mark] * (0.62 + energy / 100 * 0.42)
  end
  local joins = tonumber(mark)
  if not joins or energy < joins * 10 then return nil end
  if math.random(100) > 35 + (energy - joins * 10) then return nil end
  return pad == 2 and 38 + energy * 0.15 or 50 + energy * 0.3          -- extra snares are ghost notes
end

-- A fill thickens toward the end and travels snare, high tom, low tom, then lands on one with a crash of open hat and kick.
local function fill_hit(at)
  local part = (at - filling + 1) / (STEPS - filling + 1)
  if math.random() > 0.55 + part * 0.45 then return end
  local pad = part < 0.4 and 2 or part < 0.7 and 7 or 6
  if math.random(5) == 1 then pad = ({ 2, 5, 7 })[math.random(3)] end
  hit(pad, 66 + part * 48 + math.random(-8, 8))
  if part > 0.5 and math.random(100) < params:get("energy") then
    local again = pad
    clock.run(function() clock.sleep(clock.get_beat_sec() / 8); if playing then hit(again, 60 + part * 30) end end)
  end
end

local function play_step(at)
  if at == 1 then
    bar = bar + 1
    if queued then groove, queued = queued, nil end
    filling = nil
  end
  local every = params:get("fills")
  if not filling and at == 9 and every > 0 and bar % every == 0 then filling = math.random(2) == 1 and 9 or 13 end
  if fill_until > 0 and not filling then filling = at end
  local in_fill = filling and at >= filling
  for pad = 1, 8 do
    local held_back = breakdown and (pad == 1 or pad == 2 or pad == 5)
    local force = strength(pad, at)
    if force and not held_back and not (in_fill and pad ~= 1) then hit(pad, force + math.random(-6, 6)) end
  end
  if in_fill and not breakdown then fill_hit(at) end
  if at == 1 and fill_until > 0 then fill_until = 0; filling = nil end
  if at == STEPS and filling then fill_until = 0 end
  dirty = true
end

function init()
  math.randomseed(math.floor(util.time() * 1000))
  params:add_number("output", "Output", KIT, 16, KIT, function(param) return out_name(param:get()) end)
  params:add_number("channel", "MIDI channel", 1, 16, 10)
  params:add_option("map", "Drum notes", names(maps), 1)
  params:add_option("groove", "Groove", names(grooves), 1)
  params:add_number("energy", "Energy", 0, 100, 55, function(param) return param:get() .. "%" end)
  params:add_number("swing", "Swing", 0, 100, 18, function(param) return param:get() .. "%" end)
  params:add_number("loose", "Loose", 0, 100, 25, function(param) return param:get() .. "%" end)
  params:add_number("fills", "Fill every", 0, 16, 4, function(param) return param:get() == 0 and "Only K1" or param:get() .. " bars" end)
  for _, id in ipairs({ "output", "channel", "map" }) do params:set_action(id, function() all_off(); dirty = true end) end
  params:set_action("groove", function(number) if playing then queued = number else groove = number end; dirty = true end)
  for _, id in ipairs({ "energy", "swing", "loose" }) do params:set_action(id, function() dirty = true end) end
  if run4.controls and run4.controls.modulate then
    run4.controls.modulate("energy", 1); run4.controls.modulate("swing", 2); run4.controls.modulate("loose", 3)
  end

  seq.configure(function(on, first_on_edge)
    if job then clock.cancel(job); job = nil end
    all_off()
    playing, step, bar, filling, fill_until, dirty = on, 0, 0, nil, 0, true
    if queued then groove, queued = queued, nil end
    if not on then return end
    job = clock.run(function()
      if not first_on_edge then seq.sync(1) end
      while seq.is_playing() do
        step = step % STEPS + 1
        local at = step
        -- Loose lets every step breathe a little late. The one stays put.
        local late = at == 1 and 0 or math.random() * params:get("loose") / 100 * 0.022
        if late > 0.001 then clock.run(function() clock.sleep(late); if playing then play_step(at) end end)
        else play_step(at) end
        -- Even steps come late: up to a triplet feel at 66, beyond that harder.
        local swing = step % 2 == 1 and params:get("swing") / 100 * 0.125 or 0
        if step % 2 == 1 then seq.sync(0.5, 0.25 + swing) else seq.sync(0.5) end
      end
    end)
  end)
  clock.run(function()
    while true do
      clock.sleep(1 / 20)
      if playing or dirty then redraw() end
    end
  end)
  redraw()
end

function key(n, z)
  if n == 1 and z == 1 then fill_until = 1
  elseif n == 2 and z == 1 then
    local base = queued or groove
    params:set("groove", base % #grooves + 1)
  elseif n == 3 and z == 1 then breakdown = not breakdown end
  dirty = true
end

local knobs = { "energy", "swing", "loose" }
function enc(n, delta) params:delta(knobs[n], delta * 2) end
function enc_reset(n) params:set(knobs[n], ({ 55, 18, 25 })[n]) end

function redraw()
  dirty = false
  screen.clear()
  screen.level(15); screen.move(2, 9); screen.text(grooves[groove][1])
  screen.level(8); screen.move(126, 9)
  screen.text_right(not playing and "PRESS SCRIPT" or queued and "> " .. grooves[queued][1] or filling and "FILL" or "BAR " .. (bar - 1) % 16 + 1)
  for pad = 1, 8 do
    local x, size = 2 + (pad - 1) * 15.6, lit[pad] / 127 * 22
    screen.level(2); screen.rect(x, 14, 13, 22); screen.fill()
    if size > 1 then screen.level(15); screen.rect(x, 36 - size, 13, size); screen.fill() end
    screen.level(breakdown and (pad == 1 or pad == 2 or pad == 5) and 2 or 7)
    screen.move(x + 4, 44); screen.text(pads[pad])
    lit[pad] = lit[pad] * 0.6
  end
  for i = 1, STEPS do
    screen.level(playing and i == step and 15 or i % 4 == 1 and 5 or 2)
    screen.rect(2 + (i - 1) * 7.8, 47, 6, 1); screen.fill()
  end
  screen.level(12); screen.move(2, 55)
  screen.text("ENERGY " .. params:get("energy"))
  screen.move(126, 55); screen.text_right("SW " .. params:get("swing") .. "  LOOSE " .. params:get("loose"))
  screen.level(8); screen.move(2, 63)
  screen.text("K1 FILL  K2 NEXT  K3 " .. (breakdown and "FULL KIT" or "BREAKDOWN"))
  screen.update()
end

function cleanup() all_off() end

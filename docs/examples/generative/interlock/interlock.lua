-- Interlock · hold one key and two parts weave around it, like the paired players of a gamelan.
-- Neither part is complete alone. Together they make one fast line.
-- Load it on a Poly track. The second part can play another track or another synth.
--
-- E1 speed   E2 figure   E3 accent
-- K1 all notes off   K2 way of sharing   K3 new figure
local run4 = require "run4"
local seq = assert(run4.sequencer, "Interlock needs RUN4 2.0 Script Play")
local names = { "C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B" }
local scales = {
  { "Selisir", { 0, 1, 3, 7, 8 } }, { "Minor Pentatonic", { 0, 3, 5, 7, 10 } }, { "Major Pentatonic", { 0, 2, 4, 7, 9 } },
  { "Minor", { 0, 2, 3, 5, 7, 8, 10 } }, { "Major", { 0, 2, 4, 5, 7, 9, 11 } }, { "Dorian", { 0, 2, 3, 5, 7, 9, 10 } },
}
local speeds = { { "1/8", 0.5 }, { "1/8 T", 1 / 3 }, { "1/16", 0.25 }, { "1/16 T", 1 / 6 }, { "1/32", 0.125 } }
-- Steps above the held note. The line never repeats a step twice in a row, so the parts always alternate.
local figures = {
  { 0, 1, 2, 1, 0, 2, 1, 2 }, { 2, 1, 0, 2, 1, 0, 1, 2 }, { 0, 2, 1, 2, 0, 1, 0, 2, 1, 0, 2, 1, 2, 0, 1, 2 },
  { 1, 0, 1, 2, 1, 2, 0, 2 }, { 0, 1, 2, 0, 1, 2, 0, 1, 2, 1, 0, 2, 1, 2, 0, 1 }, {},
}
-- Which part plays a step: "Middle" shares the middle tone, "Turns" hands over at every step, "Doubled" adds an outer tone to the low one.
local ways = { "Middle", "Turns", "Doubled" }

local voices, held, order = {}, {}, {}
local at, job, playing, dirty = 0, nil, false, true
local lit = { {}, {} }

local function names_of(list)
  local out = {}
  for i, item in ipairs(list) do out[i] = item[1] end
  return out
end

local function out_name(port)
  if port == 1 then return "RUN4" end
  local vport = midi.vports[port]
  return vport and vport.connected and vport.name or "Not connected"
end

local function start(part, note, velocity)
  local port, channel = params:get("output" .. part), params:get("channel" .. part)
  local voice = { port = port, channel = channel, note = note, key = port .. ":" .. channel .. ":" .. note }
  if voices[voice.key] then midi.connect(port):note_off(note, 0, channel) end
  voices[voice.key] = voice
  midi.connect(port):note_on(note, velocity, channel)
  return voice
end

local function stop(voice)
  if voices[voice.key] ~= voice then return end
  voices[voice.key] = nil
  midi.connect(voice.port):note_off(voice.note, 0, voice.channel)
end

local function all_off()
  local sounding = {}
  for _, voice in pairs(voices) do sounding[#sounding + 1] = voice end
  for _, voice in ipairs(sounding) do stop(voice) end
end

-- A step of the scale above the held key. A key outside the scale takes its place on it.
local function pitch(step)
  local set, root = scales[params:get("scale")][2], params:get("root") - 1
  local centre = params:get("centre") - root
  local octave, best, distance = centre // 12, 1, 12
  for i, interval in ipairs(set) do
    local d = math.abs(centre % 12 - interval)
    if d < distance then best, distance = i, d end
  end
  local index = best - 1 + step
  return util.clamp(root + 12 * (octave + index // #set) + set[index % #set + 1], 0, 127)
end

local function parts_for(step, position)
  local way = params:get("way")
  if way == 2 then return position % 2 == 1, position % 2 == 0 end
  if way == 3 then return step <= 1, step ~= 1 end
  return step <= 1, step >= 1
end

local function new_figure()
  local figure, last = figures[#figures], nil
  for i = 1, 16 do
    local step
    repeat step = math.random(0, 2) until step ~= last and not (i == 16 and step == figure[1])
    figure[i], last = step, step
  end
end

local function play_step(length)
  local figure = figures[params:get("figure")]
  at = at % #figure + 1
  local step = figure[at]
  local low, high = parts_for(step, at)
  local accent = (at - 1) % 4 == 0 and params:get("accent") or 0
  for part, plays in ipairs({ low, high }) do
    if plays then
      local note = pitch(step + (part == 2 and params:get("way") == 3 and step == 0 and 3 or 0))
      local voice = start(part, note, util.clamp(74 + accent + math.random(-5, 5), 1, 127))
      lit[part] = { step = at }
      clock.run(function() clock.sleep(length * params:get("gate") / 100); stop(voice) end)
    end
  end
  dirty = true
end

function init()
  math.randomseed(math.floor(util.time() * 1000))
  for part = 1, 2 do
    params:add_number("output" .. part, part == 1 and "Low part" or "High part", 1, 16, 1, function(param) return out_name(param:get()) end)
    params:add_number("channel" .. part, part == 1 and "Low channel" or "High channel", 1, 16, 1)
  end
  params:add_option("speed", "Speed", names_of(speeds), 3)
  params:add_number("figure", "Figure", 1, #figures, 1, function(param) return param:get() == #figures and "New" or tostring(param:get()) end)
  params:add_option("way", "Sharing", ways, 1)
  params:add_number("accent", "Accent", 0, 40, 22)
  params:add_number("gate", "Note length", 10, 95, 60, function(param) return param:get() .. "%" end)
  params:add_number("centre", "Held key", 24, 108, 60, function(param) return names[param:get() % 12 + 1] .. (param:get() // 12 - 1) end)
  params:add_option("root", "Root", names, 1)
  params:add_option("scale", "Scale", names_of(scales), 1)
  params:add_binary("latch", "Hold key", "toggle", 1)
  new_figure()
  for part = 1, 2 do
    params:set_action("output" .. part, function() all_off(); dirty = true end)
    params:set_action("channel" .. part, function() all_off(); dirty = true end)
  end
  params:set_action("figure", function() at, dirty = 0, true end)
  for _, id in ipairs({ "speed", "way", "accent", "centre", "scale", "root" }) do params:set_action(id, function() dirty = true end) end

  midi.connect(1).event = function(bytes)
    local event = midi.to_msg(bytes)
    if event.type ~= "note_on" and event.type ~= "note_off" then return end
    for i = #order, 1, -1 do if order[i] == event.note then table.remove(order, i) end end
    held[event.note] = nil
    if event.type == "note_on" and event.vel > 0 then
      held[event.note] = true
      order[#order + 1] = event.note
      params:set("centre", util.clamp(event.note, 24, 108))
      if not seq.is_playing() then seq.set_playing(true) end
    elseif #order > 0 then params:set("centre", util.clamp(order[#order], 24, 108)) end
  end

  seq.configure(function(on, first_on_edge)
    if job then clock.cancel(job); job = nil end
    all_off()
    playing, at, dirty = on, 0, true
    if not on then return end
    job = clock.run(function()
      while seq.is_playing() do
        local length = speeds[params:get("speed")][2]
        if not first_on_edge then seq.sync(length) end
        first_on_edge = false
        if params:get("latch") == 1 or next(held) then play_step(length * clock.get_beat_sec()) end
      end
    end)
  end)
  clock.run(function() while true do clock.sleep(1 / 20); if dirty then redraw() end end end)
  redraw()
end

function key(n, z)
  if z == 0 then return end
  if n == 1 then all_off(); if seq.is_playing() then seq.set_playing(false) end
  elseif n == 2 then params:set("way", params:get("way") % #ways + 1)
  elseif n == 3 then new_figure(); params:set("figure", #figures); at = 0 end
  dirty = true
end

local knobs = { "speed", "figure", "accent" }
function enc(n, delta) params:delta(knobs[n], delta) end
function enc_reset(n) params:set(knobs[n], ({ 3, 1, 22 })[n]) end

function redraw()
  dirty = false
  screen.clear()
  screen.level(15); screen.move(2, 9); screen.text("INTERLOCK")
  screen.level(8); screen.move(126, 9)
  screen.text_right(playing and names[params:get("centre") % 12 + 1] .. (params:get("centre") // 12 - 1) or "HOLD A KEY")
  local figure = figures[params:get("figure")]
  local width = 124 / #figure
  for i, step in ipairs(figure) do
    local low, high = parts_for(step, i)
    local x, y, now = 2 + (i - 1) * width, 36 - step * 8, playing and i == at
    if low then screen.level(now and 15 or 9); screen.rect(x, y, width - 2, high and 3 or 6); screen.fill() end
    if high then screen.level(now and 15 or 4); screen.rect(x, low and y + 3 or y, width - 2, low and 3 or 6); screen.fill() end
  end
  screen.level(12); screen.move(2, 54)
  screen.text(speeds[params:get("speed")][1] .. "  " .. scales[params:get("scale")][1]:upper())
  screen.move(126, 54); screen.text_right("ACC " .. params:get("accent"))
  screen.level(8); screen.move(2, 63); screen.text("K1 OFF  K2 " .. ways[params:get("way")]:upper() .. "  K3 NEW")
  screen.update()
end

function cleanup() all_off() end

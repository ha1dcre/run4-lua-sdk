-- Turing · one knob between chance and a loop. Turn it down for new notes, all the way up to freeze what you hear.
-- Press SCRIPT to run it. A key on the keyboard sets the root. Drag across the bars to draw your own loop.
-- The loop also moves RUN4: open Crow in the script card's menu and map Out 1 (the notes) and Out 2 (a second loop) to macros.
--
-- E1 lock   E2 length   E3 range
-- K1 new loop   K2 speed   K3 rests
local run4 = require "run4"
local seq = assert(run4.sequencer, "Turing needs RUN4 2.0 Script Play")
local THIS_TRACK, MAX = 6, 16                     -- output 6 stands for RUN4 (port 1); 7-16 are the host or MIDI devices
local TOP, HEIGHT = 13, 32
local names = { "C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B" }
local scales = {
  { "Minor Pentatonic", { 0, 3, 5, 7, 10 } }, { "Major Pentatonic", { 0, 2, 4, 7, 9 } }, { "Minor", { 0, 2, 3, 5, 7, 8, 10 } },
  { "Major", { 0, 2, 4, 5, 7, 9, 11 } }, { "Dorian", { 0, 2, 3, 5, 7, 9, 10 } }, { "Chromatic", { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 } },
}
local speeds = { { "1/4", 1 }, { "1/8", 0.5 }, { "1/8T", 1 / 3 }, { "1/16", 0.25 }, { "1/16T", 1 / 6 }, { "1/32", 0.125 } }
local rests = { 0, 20, 40, 60 }

local loop = {}                                   -- 16 steps: value and second value 0-1, chance 0-1 (rests while below Rests)
local at, voice, playing, job, dirty = 0, nil, false, nil, true
local glide = { 0, 0 }
local flash = {}                                  -- steps that just got a new value
local drawing = {}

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

local function silence()
  if not voice then return end
  local old = voice
  voice = nil
  midi.connect(old.port):note_off(old.note, 0, old.channel)
end

local function new_step(i)
  loop[i] = { math.random(), math.random(), math.random() }
  flash[i] = 4
end

-- The loop is saved with the project, six hex digits for each step.
local function save()
  local text = {}
  for i = 1, MAX do
    for part = 1, 3 do text[#text + 1] = string.format("%02X", math.floor(loop[i][part] * 255 + 0.5)) end
  end
  params:set("loop", table.concat(text))
end

local function load(text)
  local i = 0
  for a, b, c in text:gmatch("(%x%x)(%x%x)(%x%x)") do
    i = i + 1
    if i <= MAX then loop[i] = { tonumber(a, 16) / 255, tonumber(b, 16) / 255, tonumber(c, 16) / 255 } end
  end
  dirty = true
end

local function is_rest(i) return loop[i][3] * 100 < params:get("rests") end

local function pitch(value)
  local set = scales[params:get("scale")][2]
  local degree = math.floor(value * #set * params:get("range") + 0.5)
  return util.clamp(params:get("root") + 12 * (degree // #set) + set[degree % #set + 1], 0, 127)
end

local function play_step(length)
  at = at % params:get("length") + 1
  if math.random(100) > params:get("lock") then new_step(at) end
  dirty = true
  if is_rest(at) then silence(); return end
  local output = params:get("output")
  local note, channel, port = pitch(loop[at][1]), params:get("channel"), output == THIS_TRACK and 1 or output
  silence()
  local mine = { port = port, note = note, channel = channel }
  voice = mine
  midi.connect(port):note_on(note, math.floor(64 + 50 * loop[at][3] + (at == 1 and 12 or 0)), channel)
  clock.run(function()
    clock.sleep(length * clock.get_beat_sec() * params:get("gate") / 100)
    if voice == mine then silence() end
  end)
end

function init()
  math.randomseed(math.floor(util.time() * 1000))
  local percent = function(param) return param:get() .. "%" end
  params:add_number("output", "Output", THIS_TRACK, 16, THIS_TRACK, function(param) return out_name(param:get()) end)
  params:add_number("channel", "Channel", 1, 16, 1)
  params:add_number("lock", "Lock", 0, 100, 85, function(param) return param:get() == 100 and "Frozen" or param:get() .. "%" end)
  params:add_number("length", "Length", 1, MAX, 8)
  params:add_number("range", "Range", 1, 5, 2, function(param) return param:get() .. " oct" end)
  params:add_option("speed", "Speed", names_of(speeds), 4)
  params:add_number("rests", "Rests", 0, 90, 20, percent)
  params:add_number("gate", "Note length", 10, 100, 60, percent)
  params:add_number("root", "Root", 12, 96, 48, function(param) return names[param:get() % 12 + 1] .. (param:get() // 12 - 1) end)
  params:add_option("scale", "Scale", names_of(scales), 1)
  params:add_number("glide", "Macro glide", 0, 100, 40, percent)
  params:add_text("loop", "Loop", "")
  for i = 1, MAX do new_step(i) end
  save()
  params:set_action("loop", load)
  params:set_action("lock", function(value) if value == 100 then save() end; dirty = true end)   -- frozen is worth keeping
  for _, id in ipairs({ "output", "channel" }) do params:set_action(id, function() silence(); dirty = true end) end
  for _, id in ipairs({ "length", "range", "speed", "rests", "root", "scale" }) do params:set_action(id, function() dirty = true end) end

  midi.connect(1).event = function(bytes)
    local event = midi.to_msg(bytes)
    if event.type == "note_on" and event.vel > 0 then params:set("root", util.clamp(event.note, 12, 96)) end
  end

  seq.configure(function(on, first_on_edge)
    if job then clock.cancel(job); job = nil end
    if playing and not on then save() end
    playing, at, dirty = on, 0, true
    silence()
    if not on then return end
    job = clock.run(function()
      while seq.is_playing() do
        local length = speeds[params:get("speed")][2]
        if not first_on_edge then seq.sync(length) end
        first_on_edge = false
        play_step(length)
      end
    end)
  end)

  clock.run(function()
    local count = 0
    while true do
      clock.sleep(1 / 50)
      if at > 0 then
        local follow = 1 - (params:get("glide") / 100) ^ 0.25 * 0.98
        for i = 1, 2 do
          glide[i] = glide[i] + (loop[at][i] - glide[i]) * follow
          crow.output[i].volts = -5 + 15 * glide[i]                    -- the whole range of a mapped macro
        end
      end
      count = count + 1
      if count % 3 == 0 and (dirty or playing) then redraw() end
    end
  end)
  redraw()
end

-- Drag across the bars to draw. Down in the bottom row a step becomes a rest.
function screen.touch(phase, id, x, y)
  if phase == "down" and y > TOP - 3 and y < TOP + HEIGHT + 6 then drawing[id] = true end
  if not drawing[id] then return end
  if phase == "up" or phase == "cancel" then drawing[id] = nil; save(); return end
  local i = util.clamp(math.floor(x / 128 * params:get("length")) + 1, 1, params:get("length"))
  if y > TOP + HEIGHT - 1 then
    loop[i][3] = 0
    if params:get("rests") == 0 then params:set("rests", 20) end
  else
    loop[i][1] = util.clamp(1 - (y - TOP) / (HEIGHT - 2), 0, 1)
    if is_rest(i) then loop[i][3] = 0.95 end
  end
  dirty = true
end

function key(n, z)
  if z == 0 then return end
  if n == 1 then for i = 1, MAX do new_step(i) end; save()
  elseif n == 2 then params:set("speed", params:get("speed") % #speeds + 1)
  elseif n == 3 then
    local next_rests = rests[1]
    for i = #rests, 1, -1 do if rests[i] > params:get("rests") then next_rests = rests[i] end end
    params:set("rests", next_rests)
  end
  dirty = true
end

local knobs = { { "lock", 5, 85 }, { "length", 1, 8 }, { "range", 1, 2 } }
function enc(n, delta) params:delta(knobs[n][1], delta * knobs[n][2]) end
function enc_reset(n) params:set(knobs[n][1], knobs[n][3]) end

function redraw()
  dirty = false
  screen.clear()
  local lock, length = params:get("lock"), params:get("length")
  screen.level(15); screen.move(2, 9); screen.text(lock == 100 and "FROZEN" or lock == 0 and "ALL CHANCE" or "LOCK " .. lock)
  screen.level(8); screen.move(126, 9)
  screen.text_right(playing and at > 0 and not is_rest(at) and names[pitch(loop[at][1]) % 12 + 1] .. (pitch(loop[at][1]) // 12 - 1) or playing and "" or "PRESS SCRIPT")
  local width = 128 / length
  for i = 1, length do
    local height = 2 + loop[i][1] * (HEIGHT - 2)
    local x = (i - 1) * width
    if is_rest(i) then
      screen.level(i == at and 10 or 3); screen.rect(x + 1, TOP + HEIGHT - 1, width - 2, 1); screen.fill()
    else
      screen.level(flash[i] and 13 or i == at and 15 or 3); screen.rect(x + 1, TOP + HEIGHT - height, width - 2, height); screen.fill()
      screen.level(15); screen.rect(x + 1, TOP + HEIGHT - height, width - 2, 1); screen.fill()
    end
    if flash[i] then flash[i] = flash[i] > 1 and flash[i] - 1 or nil; dirty = true end
  end
  screen.level(12); screen.move(2, 54)
  screen.text(length .. " STEPS  " .. speeds[params:get("speed")][1])
  screen.move(126, 54); screen.text_right(names[params:get("root") % 12 + 1] .. (params:get("root") // 12 - 1) .. "  " .. params:get("range") .. " OCT")
  screen.level(8); screen.move(2, 63); screen.text("K1 NEW  K2 SPEED  K3 RESTS " .. params:get("rests"))
  screen.update()
end

function cleanup() silence() end

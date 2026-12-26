-- Patch · a small modular system for RUN4. Draw cables from the left side to the right.
-- Every output fits every input: a gate also has a level, and a slow wave also gives a gate when it starts again.
-- Tap a name to edit it with E2 and E3. Draw the same cable again to pull it out.
-- MACRO A and B move RUN4 itself: open Crow in the script card's menu and map Out 1 and Out 2 to a macro.
--
-- E1 clock   E2 E3 the selected module
-- K1 all notes off   K2 next patch   K3 surprise patch
local run4 = require "run4"
local seq = assert(run4.sequencer, "Patch needs RUN4 2.0 Script Play")
local can_listen = (run4.features or {}).performance_tools == true and run4.reactive ~= nil
local FRAME = 1 / 50
local TOP, ROW, LEFT, RIGHT = 4, 7, 34, 93       -- the jacks on the display

local names = { "C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B" }
local scales = {
  { "MIN PENT", { 0, 3, 5, 7, 10 } }, { "MAJ PENT", { 0, 2, 4, 7, 9 } }, { "MINOR", { 0, 2, 3, 5, 7, 8, 10 } },
  { "MAJOR", { 0, 2, 4, 5, 7, 9, 11 } }, { "DORIAN", { 0, 2, 3, 5, 7, 9, 10 } }, { "CHROM", { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 } },
}
local rates = { { "1/1", 4 }, { "1/2", 2 }, { "1/4", 1 }, { "1/8", 0.5 }, { "1/8T", 1 / 3 }, { "1/16", 0.25 }, { "1/16T", 1 / 6 }, { "1/32", 0.125 } }
local waves = { { "8 BAR", 32 }, { "4 BAR", 16 }, { "2 BAR", 8 }, { "1 BAR", 4 }, { "1/2", 2 }, { "1/4", 1 }, { "1/8", 0.5 } }
local shapes = { "SINE", "RISE", "FALL", "SQUARE" }

-- Modules: name, and up to two parameters { id, label }
local outs = {
  { "KEY" }, { "CLOCK", { "clock", "RATE" }, { "odds", "ODDS" } }, { "LFO 1", { "lfo1", "RATE" }, { "shape1", "SHAPE" } },
  { "LFO 2", { "lfo2", "RATE" }, { "shape2", "SHAPE" } }, { "RANDOM", { "lock", "LOCK" }, { "steps", "STEPS" } },
  { "ENV", { "attack", "ATTACK" }, { "decay", "DECAY" } }, { "LEVEL", { "gain", "GAIN" }, { "smooth", "SMOOTH" } }, { "HITS", { "gain", "GAIN" } },
}
local ins = {
  { "NOTE", { "length", "LENGTH" }, { "plays", "PLAYS" } }, { "PITCH", { "range", "RANGE" }, { "scale", "SCALE" } },
  { "FORCE", { "soft", "SOFTEST" } }, { "ENV", { "attack", "ATTACK" }, { "decay", "DECAY" } }, { "STEP", { "lock", "LOCK" }, { "steps", "STEPS" } },
  { "MACRO A", { "low_a", "FROM" }, { "high_a", "TO" } }, { "MACRO B", { "low_b", "FROM" }, { "high_b", "TO" } }, { "CC", { "cc", "CC" }, { "cc_out", "PORT" } },
}
local KEY, CLOCK, LFO1, LFO2, RANDOM, ENV_OUT, LEVEL, HITS = 1, 2, 3, 4, 5, 6, 7, 8
local NOTE, PITCH, FORCE, ENV_IN, STEP, MACRO_A, MACRO_B, CC = 1, 2, 3, 4, 5, 6, 7, 8
local patches = {
  { "TURING", "2>5 2>1 5>2 3>6" }, { "PULSE", "2>1 3>2 4>3 2>4 6>6" }, { "FOLLOW", "1>1 7>6 7>7" },
  { "ANSWER", "8>1 8>5 5>2 8>3" }, { "PLAYER", "1>1 1>4 6>6 3>7" }, { "WANDER", "4>5 5>1 5>2 6>3 5>4 6>6 5>7" },
}

local cable = {}                                  -- cable[out][in] = true
for o = 1, 8 do cable[o] = {} end
local value, lit_out, lit_in = {}, {}, {}
for i = 1, 8 do value[i], lit_out[i], lit_in[i] = 0, 0, 0 end
local register = {}                               -- RANDOM: a loop of up to 16 values that can lock
local phase, env_stage, env_level = { 0, 0 }, nil, 0
local key_note, keys, voices = nil, {}, {}
local selected, drag, patch_index, patch_name = { side = 1, row = CLOCK }, {}, 1, "TURING"
local playing, job, dirty, depth = false, nil, true, 0
local previous_hits, sent_cc, last_frame = nil, nil, 0
local fire

local function list_names(list)
  local out = {}
  for i, item in ipairs(list) do out[i] = item[1] end
  return out
end

local function port_name(port)
  if port == 1 then return "RUN4" end
  local vport = midi.vports[port]
  return vport and vport.connected and vport.name or "None"
end

local function stop(voice)
  if voices[voice.key] ~= voice then return end
  voices[voice.key] = nil
  midi.connect(voice.port):note_off(voice.note, 0, 1)
end

local function all_off()
  local sounding = {}
  for _, voice in pairs(voices) do sounding[#sounding + 1] = voice end
  for _, voice in ipairs(sounding) do stop(voice) end
end

-- The sum of everything patched into an input, nil when nothing is
local function incoming(input)
  local sum, any = 0, false
  for o = 1, 8 do if cable[o][input] then sum, any = sum + value[o], true end end
  return any and util.clamp(sum, 0, 1) or nil
end

-- ---- what a gate does ----------------------------------------------------------------------------------------------
local function quantized(level)
  local set, root = scales[params:get("scale")][2], 35 + params:get("root") + 12 * params:get("octave")
  local degree = math.floor(level * (#set * params:get("range")) + 0.5)
  return root + 12 * (degree // #set) + set[degree % #set + 1]
end

local function play_note(from)
  local level = incoming(PITCH)
  local note = level and quantized(level) or key_note or quantized(0)
  if from == KEY and key_note and not level then note = key_note end
  local force = incoming(FORCE)
  local velocity = force and params:get("soft") + (120 - params:get("soft")) * force or 92
  note = util.clamp(note, 0, 127)
  local port = params:get("plays")
  local voice = { port = port, note = note, key = port .. ":" .. note, held = from == KEY }
  if voices[voice.key] then midi.connect(port):note_off(note, 0, 1) end
  voices[voice.key] = voice
  midi.connect(port):note_on(note, util.clamp(math.floor(velocity + 0.5), 1, 127), 1)
  if from == KEY then return voice end
  clock.run(function() clock.sleep(params:get("length") / 1000); stop(voice) end)
end

local function step_random()
  local size = params:get("steps")
  local first = register[1] or math.random()
  for i = 1, size - 1 do register[i] = register[i + 1] or math.random() end
  register[size] = math.random(100) > params:get("lock") and math.random() or first
  for i = size + 1, 16 do register[i] = nil end
  value[RANDOM] = register[1]
end

local function gate_in(input, from)
  lit_in[input] = 5
  if input == NOTE then return play_note(from)
  elseif input == ENV_IN then env_stage = "attack"
  elseif input == STEP then step_random(); fire(RANDOM) end
end

-- A gate runs through every cable of an output. STEP goes first, so a note on the same gate hears the new value.
fire = function(out)
  if depth > 3 then return end                    -- a patch may feed back, but not for ever
  depth = depth + 1
  lit_out[out] = 5
  local voice
  for _, input in ipairs({ STEP, ENV_IN, NOTE }) do
    if cable[out][input] then voice = gate_in(input, out) or voice end
  end
  for _, input in ipairs({ PITCH, FORCE, MACRO_A, MACRO_B, CC }) do if cable[out][input] then lit_in[input] = 5 end end
  depth = depth - 1
  dirty = true
  return voice
end

-- ---- what moves by itself ------------------------------------------------------------------------------------------
local function wave(shape, p)
  if shape == 1 then return (1 - math.cos(2 * math.pi * p)) / 2 elseif shape == 2 then return p
  elseif shape == 3 then return 1 - p else return p < 0.5 and 1 or 0 end
end

local function control_frame(seconds)
  if playing then
    for i = 1, 2 do
      local beats = waves[params:get("lfo" .. i)][2]
      phase[i] = phase[i] + seconds / clock.get_beat_sec() / beats
      if phase[i] >= 1 then phase[i] = phase[i] % 1; value[LFO1 + i - 1] = wave(params:get("shape" .. i), phase[i]); fire(LFO1 + i - 1) end
      value[LFO1 + i - 1] = wave(params:get("shape" .. i), phase[i])
    end
  end
  if env_stage == "attack" then
    env_level = env_level + seconds * 1000 / math.max(1, params:get("attack"))
    if env_level >= 1 then env_level, env_stage = 1, "decay" end
  elseif env_stage == "decay" then
    env_level = env_level * 0.01 ^ (seconds * 1000 / params:get("decay"))
    if env_level < 0.01 then env_level, env_stage = 0, nil; value[ENV_OUT] = 0; fire(ENV_OUT) end
  end
  value[ENV_OUT] = env_level
  for i, id in ipairs({ "a", "b" }) do
    local level = incoming(MACRO_A + i - 1)
    if level then
      local from, to = params:get("low_" .. id) / 100, params:get("high_" .. id) / 100
      crow.output[i].volts = -5 + 15 * (from + (to - from) * level)
    end
  end
  local level = incoming(CC)
  if level then
    local now = math.floor(level * 127 + 0.5)
    if now ~= sent_cc then sent_cc = now; midi.connect(params:get("cc_out")):cc(params:get("cc"), now, 1) end
  end
end

local function on_meter(frame)
  local gain = params:get("gain") / 50
  local keep = params:get("smooth") / 100 * 0.9
  value[LEVEL] = value[LEVEL] * keep + util.clamp((frame.envelope or 0) * gain, 0, 1) * (1 - keep)
  if frame.active and previous_hits and (frame.onset_count or 0) > previous_hits then
    value[HITS] = util.clamp((frame.strength or 0.5) * gain, 0, 1)
    fire(HITS)
  end
  previous_hits = frame.onset_count or 0
end

-- ---- the patch ------------------------------------------------------------------------------------------------------
local function save_patch()
  local text = {}
  for o = 1, 8 do for i = 1, 8 do if cable[o][i] then text[#text + 1] = o .. ">" .. i end end end
  params:set("cables", table.concat(text, " "))
end

local function read_patch(text)
  for o = 1, 8 do cable[o] = {} end
  for o, i in text:gmatch("([1-8])>([1-8])") do cable[tonumber(o)][tonumber(i)] = true end
  dirty = true
end

local function load_patch(number)
  patch_index, patch_name = number, patches[number][1]
  params:set("cables", patches[number][2])
end

local function surprise()
  local text, notes = {}, { KEY, CLOCK, CLOCK, LFO2, RANDOM }
  local source = notes[math.random(#notes)]
  text[1] = source .. ">1"
  text[2] = ({ CLOCK, LFO1, KEY })[math.random(3)] .. ">5"
  text[3] = ({ RANDOM, RANDOM, LFO1, LFO2 })[math.random(4)] .. ">2"
  for _ = 1, math.random(2, 4) do text[#text + 1] = math.random(1, can_listen and 8 or 6) .. ">" .. math.random(3, 7) end
  patch_name = "SURPRISE"
  params:set("cables", table.concat(text, " "))
  params:set("clock", math.random(3, 6)); params:set("lfo1", math.random(2, 6)); params:set("lfo2", math.random(1, 5))
  params:set("lock", ({ 0, 60, 90, 100 })[math.random(4)]); params:set("steps", ({ 3, 5, 7, 8, 12, 16 })[math.random(6)])
end

function init()
  math.randomseed(math.floor(util.time() * 1000))
  local percent = function(param) return param:get() .. "%" end
  local ms = function(param) return param:get() .. " ms" end
  params:add_text("cables", "Cables", "")
  params:add_option("clock", "Clock rate", list_names(rates), 4)
  params:add_number("odds", "Clock odds", 0, 100, 100, percent)
  for i = 1, 2 do
    params:add_option("lfo" .. i, "LFO " .. i .. " length", list_names(waves), i == 1 and 3 or 5)
    params:add_option("shape" .. i, "LFO " .. i .. " shape", shapes, 1)
  end
  params:add_number("lock", "Random lock", 0, 100, 80, percent)
  params:add_number("steps", "Random steps", 1, 16, 8)
  params:add_number("attack", "Envelope attack", 0, 4000, 10, ms)
  params:add_number("decay", "Envelope decay", 20, 8000, 600, ms)
  params:add_number("gain", "Level gain", 1, 200, 50, percent)
  params:add_number("smooth", "Level smoothing", 0, 100, 30, percent)
  params:add_number("plays", "Note plays", 1, 16, 1, function(param) return port_name(param:get()) end)
  params:add_number("length", "Note length", 20, 4000, 180, ms)
  params:add_number("range", "Pitch range", 1, 5, 2, function(param) return param:get() .. " oct" end)
  params:add_number("octave", "Lowest octave", 0, 6, 1)
  params:add_option("root", "Root", names, 1)
  params:add_option("scale", "Scale", list_names(scales), 1)
  params:add_number("soft", "Softest note", 1, 110, 30)
  for _, id in ipairs({ "a", "b" }) do
    params:add_number("low_" .. id, "Macro " .. id:upper() .. " from", 0, 100, 0, percent)
    params:add_number("high_" .. id, "Macro " .. id:upper() .. " to", 0, 100, 100, percent)
  end
  params:add_number("cc", "CC number", 0, 119, 74)
  params:add_number("cc_out", "CC output", 7, 16, 7, function(param) return port_name(param:get()) end)
  params:set_action("cables", read_patch)
  params:set_action("plays", function() all_off(); dirty = true end)
  for _, id in ipairs({ "cc", "cc_out" }) do params:set_action(id, function() sent_cc = nil; dirty = true end) end
  for i = 1, 16 do register[i] = math.random() end
  value[RANDOM] = register[1]
  load_patch(1)

  midi.connect(1).event = function(bytes)
    local event = midi.to_msg(bytes)
    if event.type ~= "note_on" and event.type ~= "note_off" then return end
    if keys[event.note] then stop(keys[event.note]); keys[event.note] = nil end
    if event.type == "note_on" and event.vel > 0 then
      key_note, value[KEY] = event.note, util.clamp((event.note - 36) / 60, 0, 1)
      keys[event.note] = fire(KEY)
    end
  end

  seq.configure(function(on, first_on_edge)
    if job then clock.cancel(job); job = nil end
    playing, phase, dirty = on, { 0, 0 }, true
    if not on then all_off(); return end
    job = clock.run(function()
      while seq.is_playing() do
        if not first_on_edge then seq.sync(rates[params:get("clock")][2]) end
        first_on_edge = false
        value[CLOCK] = 1
        if math.random(100) <= params:get("odds") then fire(CLOCK) end
        clock.run(function() clock.sleep(0.05); value[CLOCK] = 0 end)
      end
    end)
  end)
  if can_listen then run4.reactive.watch(on_meter) end
  last_frame = util.time()
  clock.run(function()
    local count = 0
    while true do
      clock.sleep(FRAME)
      control_frame(FRAME)
      count = count + 1
      if count % 3 == 0 and (dirty or playing or env_stage) then redraw() end
    end
  end)
  redraw()
end

-- ---- hands ----------------------------------------------------------------------------------------------------------
local function row_at(y) return util.clamp(math.floor((y - TOP + ROW / 2) / ROW) + 1, 1, 8) end

function screen.touch(phase_name, id, x, y)
  if phase_name == "down" then
    if y > 56 then return end
    drag[id] = { side = x < 64 and 1 or 2, row = row_at(y), x = x, y = y }
  elseif drag[id] and phase_name == "move" then drag[id].x, drag[id].y = x, y
  elseif drag[id] then
    local from = drag[id]
    drag[id] = nil
    local side = x < 64 and 1 or 2
    if phase_name == "up" and side ~= from.side then
      local out, input = from.side == 1 and from.row or row_at(y), from.side == 1 and row_at(y) or from.row
      cable[out][input] = not cable[out][input] or nil
      selected = { side = 2, row = input }
      patch_name = "YOURS"
      save_patch()
    elseif phase_name == "up" then selected = { side = side, row = row_at(y) } end
  end
  dirty = true
end

function key(n, z)
  if z == 0 then return end
  if n == 1 then all_off(); keys = {}; env_stage, env_level = nil, 0
  elseif n == 2 then load_patch(patch_index % #patches + 1)
  elseif n == 3 then surprise() end
  dirty = true
end

local function module() return (selected.side == 1 and outs or ins)[selected.row] end
local coarse = { attack = 10, decay = 25, length = 10, odds = 5, lock = 5, gain = 5, smooth = 5, soft = 5, low_a = 5, high_a = 5, low_b = 5, high_b = 5 }
function enc(n, delta)
  local slot = n == 1 and { "clock" } or module()[n]
  if slot then params:delta(slot[1], delta * (coarse[slot[1]] or 1)) end
  dirty = true
end
local starts = { clock = 4, odds = 100, lfo1 = 3, lfo2 = 5, shape1 = 1, shape2 = 1, lock = 80, steps = 8, attack = 10, decay = 600, gain = 50, smooth = 30,
                 plays = 1, length = 180, range = 2, scale = 1, soft = 30, low_a = 0, low_b = 0, high_a = 100, high_b = 100, cc = 74, cc_out = 7 }
function enc_reset(n)
  local slot = n == 1 and { "clock" } or module()[n]
  if slot then params:set(slot[1], starts[slot[1]]) end
end

local function draw_cable(x1, y1, x2, y2, level)
  screen.level(level)
  local sag = 3 + math.abs(y2 - y1) * 0.08
  screen.move(x1, y1)
  for i = 1, 8 do
    local t = i / 8
    local smooth = t * t * (3 - 2 * t)
    screen.line(x1 + (x2 - x1) * t, y1 + (y2 - y1) * smooth + sag * math.sin(math.pi * t))
  end
  screen.stroke()
end

function redraw()
  dirty = false
  screen.clear()
  local function y_of(row) return TOP + (row - 1) * ROW end
  for o = 1, 8 do for i = 1, 8 do if cable[o][i] then
    draw_cable(LEFT + 2, y_of(o), RIGHT - 2, y_of(i), lit_out[o] > 0 and 15 or 3 + math.floor(value[o] * 7))
  end end end
  for side, list in ipairs({ outs, ins }) do
    for row, item in ipairs(list) do
      local y, chosen = y_of(row), selected.side == side and selected.row == row
      local missing = side == 1 and row >= LEVEL and not can_listen
      screen.level(chosen and 15 or missing and 2 or 7)
      if side == 1 then screen.move(LEFT - 4, y + 2); screen.text_right(item[1]) else screen.move(RIGHT + 5, y + 2); screen.text(item[1]) end
      local bright = side == 1 and (lit_out[row] > 0 and 15 or 4 + math.floor(value[row] * 8)) or lit_in[row] > 0 and 15 or 5
      screen.level(bright); screen.rect((side == 1 and LEFT or RIGHT) - 1, y - 1, 3, 3); screen.fill()
    end
  end
  for _, line in pairs(drag) do
    draw_cable(line.side == 1 and LEFT + 2 or RIGHT - 2, y_of(line.row), line.x, line.y, 15)
  end
  for i = 1, 8 do lit_out[i], lit_in[i] = math.max(0, lit_out[i] - 1), math.max(0, lit_in[i] - 1) end
  screen.level(1); screen.rect(0, 56, 128, 1); screen.fill()
  local item = module()
  screen.level(12); screen.move(2, 63)
  if item[2] then
    screen.text(item[2][2] .. " " .. params:string(item[2][1]):upper():sub(1, 9))
    if item[3] then screen.move(126, 63); screen.text_right(item[3][2] .. " " .. params:string(item[3][1]):upper():sub(1, 9)) end
  else screen.text(key_note and names[key_note % 12 + 1] .. (key_note // 12 - 1) or "PLAY A KEY") end
  if not playing then screen.level(6); screen.move(64, 63); screen.text_center(item[3] and "" or "PRESS SCRIPT")
  elseif not item[3] then screen.level(6); screen.move(126, 63); screen.text_right(patch_name) end
  screen.update()
end

function cleanup()
  if can_listen then run4.reactive.watch(nil) end
  all_off()
end

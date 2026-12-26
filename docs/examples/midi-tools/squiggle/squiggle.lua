-- Squiggle · draw a curve with your finger and it moves a knob on another synth, or a macro inside RUN4, in time.
-- Two curves, each with its own CC and length. Press SCRIPT to run them.
-- For another synth in AUM, route RUN4 Script to it.
-- For RUN4 itself, choose the output RUN4 Macros. Then open Crow in the script card's menu and map Out 1 and Out 2.
--
-- E1 length   E2 CC number   E3 depth
-- K1 next output   K2 other curve   K3 next shape
local run4 = require "run4"
local seq = assert(run4.sequencer, "Squiggle needs RUN4 2.0 Script Play")
local MACROS, FIRST_OUT, LAST_OUT, POINTS, STEP = 6, 7, 16, 64, 1 / 16   -- 6 is RUN4's macros, 7 the host in AUv3, 7-16 MIDI devices
local LEFT, TOP, HEIGHT = 0, 14, 30
local lengths = { { "1 BEAT", 1 }, { "1/2 BAR", 2 }, { "1 BAR", 4 }, { "2 BARS", 8 }, { "4 BARS", 16 }, { "8 BARS", 32 } }
local cc_names = { [1] = "MOD", [7] = "VOLUME", [10] = "PAN", [11] = "EXPR", [71] = "RESO", [74] = "CUTOFF",
                   [91] = "REVERB", [93] = "CHORUS" }
local shapes = {
  function(x) return (1 - math.cos(2 * math.pi * x)) / 2 end,           -- sine, from the bottom
  function(x) return x end,                                             -- rise
  function(x) return 1 - x end,                                         -- fall
  function(x) return 1 - math.abs(2 * x - 1) end,                       -- triangle
  function(x) return math.exp(-4 * ((x * 4) % 1)) end,                  -- four plucks
  function(x) return x * 8 % 2 < 1 and 1 or 0.25 end,                   -- gate
}
local curves = { {}, {} }
local lane, shape, tick, playing, job = 1, 1, 0, false, nil
local last_touch, dirty = {}, true

local function names(list)
  local out = {}
  for i, item in ipairs(list) do out[i] = item[1] end
  return out
end

local function out_name(output)
  if output == MACROS then return "RUN4 Macros" end
  local port = midi.vports[output]
  return port and port.connected and port.name or "Not connected"
end

local function get(i, name) return params:get(name .. i) end

-- 0-127 at a place in the loop (0-1), between the points it was drawn with
local function value_at(i, place)
  local curve, at = curves[i], place * POINTS
  local a, b = curve[math.floor(at) % POINTS + 1], curve[(math.floor(at) + 1) % POINTS + 1]
  local drawn = a + (b - a) * (at % 1)
  if math.abs(b - a) > 40 then drawn = a end                            -- a jump stays a jump
  return math.floor(util.clamp(64 + (drawn - 64) * get(i, "depth") / 100, 0, 127) + 0.5)
end

local function send(i, value)
  if curves[i].sent == value then return end
  curves[i].sent = value
  if params:get("output") == MACROS then crow.output[i].volts = -5 + 15 * value / 127; return end   -- a mapped macro's whole range
  midi.connect(params:get("output")):cc(get(i, "cc"), value, get(i, "channel"))
end

local function place_of(i)
  local length = lengths[get(i, "length")][2]
  return (tick * STEP % length) / length
end

-- The curves are saved with the project, two hex digits for each point.
local function save(i)
  local text = {}
  for p = 1, POINTS do text[p] = string.format("%02X", curves[i][p]) end
  params:set("curve" .. i, table.concat(text))
end

local function load(i, text)
  local p = 0
  for pair in text:gmatch("%x%x") do
    p = p + 1
    if p <= POINTS then curves[i][p] = math.min(127, tonumber(pair, 16)) end
  end
  dirty = true
end

local function draw_shape(i, number)
  for p = 1, POINTS do curves[i][p] = math.floor(shapes[number]((p - 1) / POINTS) * 127 + 0.5) end
end

function init()
  params:add_number("output", "Output", MACROS, LAST_OUT, FIRST_OUT, function(param) return out_name(param:get()) end)
  params:set_action("output", function() curves[1].sent, curves[2].sent = nil, nil; dirty = true end)
  for i = 1, 2 do
    params:add_separator("title" .. i, "Curve " .. i)
    params:add_binary("on" .. i, "Active", "toggle", i == 1 and 1 or 0)
    params:add_option("length" .. i, "Length", names(lengths), i == 1 and 4 or 3)
    params:add_number("cc" .. i, "CC", 0, 119, i == 1 and 74 or 1)
    params:add_number("channel" .. i, "Channel", 1, 16, 1)
    params:add_number("depth" .. i, "Depth", 0, 100, 100, function(param) return param:get() .. "%" end)
    params:add_text("curve" .. i, "Drawing", "")
    draw_shape(i, i == 1 and 1 or 5)
    save(i)
    params:set_action("curve" .. i, function(text) load(i, text) end)
    for _, name in ipairs({ "on", "length", "cc", "channel", "depth" }) do
      params:set_action(name .. i, function() curves[i].sent = nil; dirty = true end)
    end
  end
  seq.configure(function(on, first_on_edge)
    if job then clock.cancel(job); job = nil end
    playing, tick, dirty = on, 0, true
    if not on then return end
    curves[1].sent, curves[2].sent = nil, nil
    job = clock.run(function()
      if not first_on_edge then seq.sync(1) end
      while seq.is_playing() do
        for i = 1, 2 do if get(i, "on") == 1 then send(i, value_at(i, place_of(i))) end end
        tick = tick + 1
        seq.sync(STEP)
      end
    end)
  end)
  midi.add, midi.remove = redraw, redraw
  clock.run(function() while true do clock.sleep(1 / 20); if playing or dirty then redraw() end end end)
  redraw()
end

function screen.touch(phase, id, x, y)
  if phase == "up" or phase == "cancel" then
    if last_touch[id] then last_touch[id] = nil; save(lane) end
    return
  end
  if phase == "down" and (y < TOP - 2 or y > TOP + HEIGHT + 2) then return end
  if phase == "move" and not last_touch[id] then return end
  local point = util.clamp(math.floor((x - LEFT) / 128 * POINTS) + 1, 1, POINTS)
  local value = math.floor(util.clamp(1 - (y - TOP) / HEIGHT, 0, 1) * 127 + 0.5)
  local from = last_touch[id] or { point = point, value = value }
  local step = point >= from.point and 1 or -1
  for p = from.point, point, step do
    local part = point == from.point and 1 or (p - from.point) / (point - from.point)
    curves[lane][p] = math.floor(from.value + (value - from.value) * part + 0.5)
  end
  last_touch[id] = { point = point, value = value }
  if not playing then send(lane, value_at(lane, (point - 1) / POINTS)) end   -- hear it while you draw
  if get(lane, "on") == 0 then params:set("on" .. lane, 1) end
  dirty = true
end

function key(n, z)
  if z == 0 then return end
  if n == 1 then params:set("output", params:get("output") < LAST_OUT and params:get("output") + 1 or MACROS)
  elseif n == 2 then lane = 3 - lane
  elseif n == 3 then
    shape = shape % #shapes + 1
    draw_shape(lane, shape)
    save(lane)
  end
  dirty = true
end

local knobs = { "length", "cc", "depth" }
function enc(n, delta) params:delta(knobs[n] .. lane, delta) end
function enc_reset(n) params:set(knobs[n] .. lane, ({ 4, lane == 1 and 74 or 1, 100 })[n]) end

function redraw()
  dirty = false
  screen.clear()
  local macros = params:get("output") == MACROS
  local connected = macros or midi.vports[params:get("output")].connected
  screen.level(15); screen.move(2, 9); screen.text("SQUIGGLE " .. lane)
  screen.level(connected and 8 or 15); screen.move(126, 9)
  screen.text_right(connected and out_name(params:get("output")):sub(1, 14) or "NO MIDI OUT")
  for _, i in ipairs({ 3 - lane, lane }) do
    if i == lane or get(i, "on") == 1 then
      for p = 1, POINTS do
        local height = value_at(i, (p - 1) / POINTS) / 127 * HEIGHT
        if i == lane then screen.level(2); screen.rect((p - 1) * 2, TOP + HEIGHT - height, 2, height); screen.fill() end
        screen.level(i == lane and 13 or 4); screen.rect((p - 1) * 2, TOP + HEIGHT - height, 2, 1); screen.fill()
      end
    end
  end
  if playing then
    local place = place_of(lane)
    screen.level(6); screen.rect(place * 128, TOP, 1, HEIGHT + 1); screen.fill()
    screen.level(15); screen.rect(place * 128 - 1, TOP + HEIGHT - value_at(lane, place) / 127 * HEIGHT - 1, 3, 3); screen.fill()
  end
  local cc = get(lane, "cc")
  screen.level(12); screen.move(2, 54)
  screen.text(lengths[get(lane, "length")][1] .. "  " .. (macros and "CROW OUT " .. lane or "CC" .. cc .. (cc_names[cc] and " " .. cc_names[cc] or "")))
  screen.move(126, 54); screen.text_right(get(lane, "on") == 1 and get(lane, "depth") .. "%" or "OFF")
  screen.level(8); screen.move(2, 63); screen.text("K1 OUT  K2 CURVE " .. 3 - lane .. "  K3 SHAPE")
  screen.update()
end

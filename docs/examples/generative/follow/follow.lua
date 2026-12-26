-- Follow · another track moves RUN4's macros. Duck a pad under the beat, or let a loop open a filter.
-- In this script's Routing, set Source to the track it should hear.
-- Then open Crow in the script card's menu: Out 1 goes up with the sound, Out 2 goes down. Map each to a macro.
-- It runs as soon as it is loaded. Needs the RUN4 app, the plug-in has no track meters.
--
-- E1 sensitivity   E2 how fast it rises   E3 how slowly it falls
-- K1 hold   K2 follow the level or the hits   K3 depth
local run4 = require "run4"
local can_listen = (run4.features or {}).performance_tools == true and run4.reactive ~= nil
local FRAME, POINTS = 1 / 50, 64
local TOP, HEIGHT = 13, 32
local modes, depths = { "LEVEL", "HITS" }, { 100, 75, 50, 25 }

local heard, level, rising, hold = 0, 0, 0, false
local history, source, hits, sent_cc = {}, nil, nil, {}

local function port_name(output)
  if output == 6 then return "Off" end
  local port = midi.vports[output]
  return port and port.connected and port.name or "Not connected"
end

local function on_meter(frame)
  if frame.track ~= source then source, hits, heard = frame.track, nil, 0 end
  local gain = params:get("gain") / 50
  heard = frame.active and util.clamp((frame.envelope or 0) * gain, 0, 1) or 0
  local count = frame.onset_count or 0
  if frame.active and hits and count > hits and params:get("mode") == 2 then
    rising = util.clamp((frame.strength or 0.5) * gain, 0.2, 1)       -- one hit is one full push, however short it was
  end
  hits = count
end

local function move()
  if hold then return end
  local target = params:get("mode") == 1 and heard or rising
  local up = target > level
  local time = params:get(up and "rise" or "fall") / 1000
  -- the time is how long it takes to get 95 % of the way
  level = level + (target - level) * (time <= FRAME and 1 or 1 - 0.05 ^ (FRAME / time))
  if rising > 0 and level >= rising * 0.94 then rising = 0 end
  if level < 0.0005 then level = 0 end
end

local function send()
  local depth = params:get("depth") / 100
  local values = { level * depth, 1 - level * depth }
  for i = 1, 2 do
    crow.output[i].volts = -5 + 15 * values[i]                         -- the whole range of a mapped macro
    local output = params:get("output")
    local cc = math.floor(values[i] * 127 + 0.5)
    if output > 6 and params:get("cc" .. i) >= 0 and sent_cc[i] ~= cc then
      sent_cc[i] = cc
      midi.connect(output):cc(params:get("cc" .. i), cc, params:get("channel"))
    end
  end
end

function init()
  local ms = function(param) return param:get() .. " ms" end
  local cc = function(param) return param:get() < 0 and "Off" or tostring(param:get()) end
  params:add_option("mode", "Follow", { "Level", "Hits" }, 1)
  params:add_number("gain", "Sensitivity", 5, 200, 60, function(param) return param:get() .. "%" end)
  params:add_number("rise", "Rise", 0, 1000, 10, ms)
  params:add_number("fall", "Fall", 20, 4000, 300, ms)
  params:add_number("depth", "Depth", 0, 100, 100, function(param) return param:get() .. "%" end)
  params:add_number("output", "CC output", 6, 16, 6, function(param) return port_name(param:get()) end)
  params:add_number("channel", "CC channel", 1, 16, 1)
  params:add_number("cc1", "CC up", -1, 119, 74, cc)
  params:add_number("cc2", "CC down", -1, 119, 11, cc)
  params:set_action("mode", function() rising = 0 end)
  for _, id in ipairs({ "output", "channel", "cc1", "cc2" }) do params:set_action(id, function() sent_cc = {} end) end
  for i = 1, POINTS do history[i] = { 0, 0 } end
  if can_listen then run4.reactive.watch(on_meter) end
  clock.run(function()
    local count = 0
    while true do
      clock.sleep(FRAME)
      move()
      send()
      count = count + 1
      if count % 3 == 0 then
        table.remove(history, 1)
        history[POINTS] = { heard, level }
        redraw()
      end
    end
  end)
  redraw()
end

function key(n, z)
  if z == 0 then return end
  if n == 1 then hold = not hold
  elseif n == 2 then params:set("mode", 3 - params:get("mode"))
  elseif n == 3 then
    local at = 0
    for i, depth in ipairs(depths) do if depth == params:get("depth") then at = i end end
    params:set("depth", depths[at % #depths + 1])
  end
end

local knobs = { { "gain", 5, 60 }, { "rise", 10, 10 }, { "fall", 20, 300 } }
function enc(n, delta) params:delta(knobs[n][1], delta * knobs[n][2]) end
function enc_reset(n) params:set(knobs[n][1], knobs[n][3]) end

function redraw()
  screen.clear()
  screen.level(15); screen.move(2, 9); screen.text("FOLLOW " .. modes[params:get("mode")])
  screen.level(8); screen.move(126, 9)
  screen.text_right(not can_listen and "APP ONLY" or hold and "HOLD" or source and "TRACK " .. source or "SET SOURCE")
  local depth = params:get("depth") / 100
  for i, point in ipairs(history) do
    local x = (i - 1) * 1.6
    screen.level(2); screen.rect(x, TOP + HEIGHT * (1 - point[1]), 1.6, HEIGHT * point[1]); screen.fill()
    local y, before = HEIGHT * point[2] * depth, HEIGHT * (history[i - 1] or point)[2] * depth
    screen.level(13); screen.rect(x, TOP + HEIGHT - math.max(y, before), 1.6, math.max(1, math.abs(y - before))); screen.fill()
  end
  for i, value in ipairs({ level * depth, 1 - level * depth }) do     -- the two outputs as meters
    local x = 96 + i * 11
    screen.level(2); screen.rect(x, TOP, 7, HEIGHT + 1); screen.fill()
    screen.level(i == 1 and 13 or 6); screen.rect(x, TOP + HEIGHT * (1 - value), 7, HEIGHT * value + 1); screen.fill()
  end
  screen.level(12); screen.move(2, 54)
  screen.text("RISE " .. params:get("rise") .. "  FALL " .. params:get("fall"))
  screen.level(8); screen.move(110, 54); screen.text_center("1"); screen.move(121, 54); screen.text_center("2")
  screen.move(2, 63); screen.text("K1 HOLD  K2 " .. modes[3 - params:get("mode")] .. "  K3 DEPTH " .. params:get("depth"))
  screen.update()
end

function cleanup()
  if can_listen then run4.reactive.watch(nil) end
end

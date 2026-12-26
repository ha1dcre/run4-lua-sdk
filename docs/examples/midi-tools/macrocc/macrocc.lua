-- Macro to CC · turn synths and effects outside RUN4 with RUN4's macros.
-- In the app, lanes 1-4 follow Macro 1-4 of the script's track.
-- In the plug-in, turn E3 or the lane's Value. Route RUN4 Script to your synth.
--
-- E1 lane   E2 CC number   E3 value (when the lane is on Local)
-- K1 next output   K2 macro or local   K3 send all four values
local run4 = require "run4"
local features = run4.features or {}
local can_watch = features.performance_tools == true
  and run4.performance and type(run4.performance.watch) == "function"
local FIRST_OUT, LAST_OUT, LANES = 7, 16, 4     -- 7 is the host in AUv3, 7-16 are MIDI devices in the app
local cc_names = { [1] = "MOD", [7] = "VOLUME", [10] = "PAN", [11] = "EXPR", [71] = "RESO", [72] = "RELEASE",
                   [73] = "ATTACK", [74] = "CUTOFF", [91] = "REVERB", [93] = "CHORUS" }
local defaults = { 74, 71, 91, 1 }
local lane, macros, sent = 1, {}, {}

local function out_name(output)
  local port = midi.vports[output]
  return port and port.connected and port.name or "Not connected"
end

local function get(i, name) return params:get("lane" .. i .. "_" .. name) end

-- 0-127, or nil while a lane waits for its macro's first value
local function value(i)
  local source = get(i, "source") - 1
  if source == 0 or not can_watch then return get(i, "value") end
  local macro = macros[source]
  if type(macro) ~= "number" then return nil end
  local from, to = get(i, "from"), get(i, "to")
  return math.floor(from + (to - from) * util.clamp(macro, 0, 1) + 0.5)
end

local function send(i, force)
  local now = value(i)
  if not now or (sent[i] == now and not force) then return end
  sent[i] = now
  midi.connect(params:get("output")):cc(get(i, "cc"), now, get(i, "channel"))
end

local function on_controls(frame)
  local first = next(macros) == nil
  for i = 1, 8 do macros[i] = frame.macros and frame.macros[i] end
  for i = 1, LANES do
    -- Loading the script must not make a synth jump. K3 sends on request.
    if first and get(i, "source") > 1 then sent[i] = value(i)
    elseif get(i, "source") > 1 then send(i) end
  end
  redraw()
end

function init()
  params:add_number("output", "MIDI output", FIRST_OUT, LAST_OUT, FIRST_OUT, function(param) return out_name(param:get()) end)
  params:set_action("output", redraw)
  local sources = { "Local" }
  for i = 1, 8 do sources[i + 1] = "Macro " .. i end
  for i = 1, LANES do
    local id = "lane" .. i .. "_"
    params:add_separator(id .. "title", "Lane " .. i)
    params:add_option(id .. "source", "Follows", sources, can_watch and i + 1 or 1)
    params:add_number(id .. "cc", "CC", 0, 119, defaults[i])
    params:add_number(id .. "channel", "Channel", 1, 16, 1)
    params:add_number(id .. "value", "Value", 0, 127, 64)
    params:add_number(id .. "from", "From", 0, 127, 0)
    params:add_number(id .. "to", "To", 0, 127, 127)
    params:set_action(id .. "value", function()
      if get(i, "source") == 1 or not can_watch then send(i) end
      redraw()
    end)
    for _, name in ipairs({ "source", "cc", "channel", "from", "to" }) do
      params:set_action(id .. name, function() sent[i] = value(i); redraw() end)
    end
  end
  if can_watch then run4.performance.watch(on_controls) end
  midi.add, midi.remove = redraw, redraw
  redraw()
end

function key(n, z)
  if z == 0 then return end
  if n == 1 then
    params:set("output", params:get("output") < LAST_OUT and params:get("output") + 1 or FIRST_OUT)
  elseif n == 2 and can_watch then
    local id = "lane" .. lane .. "_source"
    params:set(id, params:get(id) == 1 and lane + 1 or 1)
  elseif n == 3 then
    for i = 1, LANES do send(i, true) end
  end
end

function enc(n, delta)
  if n == 1 then lane = util.clamp(lane + delta, 1, LANES); redraw()
  elseif n == 2 then params:delta("lane" .. lane .. "_cc", delta)
  elseif n == 3 and (get(lane, "source") == 1 or not can_watch) then params:delta("lane" .. lane .. "_value", delta) end
end

function enc_reset(n)
  if n == 1 then lane = 1; redraw()
  elseif n == 2 then params:set("lane" .. lane .. "_cc", defaults[lane])
  elseif n == 3 and (get(lane, "source") == 1 or not can_watch) then params:set("lane" .. lane .. "_value", 64) end
end

function redraw()
  screen.clear()
  screen.level(15); screen.move(2, 9); screen.text("MACRO TO CC")
  local connected = midi.vports[params:get("output")].connected
  screen.level(connected and 8 or 15); screen.move(126, 9)
  screen.text_right(connected and out_name(params:get("output")):sub(1, 14) or "NO MIDI OUT")
  for i = 1, LANES do
    local x, bright = 2 + (i - 1) * 32, i == lane
    local now = value(i)
    screen.level(2); screen.rect(x, 15, 27, 18); screen.fill()
    if now then
      local size = now / 127 * 18
      screen.level(bright and 15 or 7); screen.rect(x, 33 - size, 27, math.max(1, size)); screen.fill()
    end
    screen.level(bright and 15 or 6); screen.move(x, 42)
    screen.text(cc_names[get(i, "cc")] and cc_names[get(i, "cc")]:sub(1, 6) or "CC" .. get(i, "cc"))
    screen.level(bright and 10 or 4); screen.move(x, 51)
    local source = get(i, "source") - 1
    screen.text(can_watch and source > 0 and "MAC " .. source or "LOCAL")
  end
  screen.level(8); screen.move(2, 63)
  screen.text(can_watch and "K1 OUT  K2 SOURCE  K3 SEND" or "K1 OUT  K3 SEND")
  screen.update()
end

function cleanup()
  if can_watch then run4.performance.watch(nil) end
end

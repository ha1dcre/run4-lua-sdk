local run4 = require "run4"
assert(run4.api_version == 1, "Macro Voice needs RUN4 Lua API v1")

local features = run4.features or {}
local can_watch = features.performance_tools == true
  and run4.performance and type(run4.performance.watch) == "function"
local macro, cutoff

local function update_cutoff()
  cutoff = params:get("cutoff")
  if params:get("source") == 2 and macro ~= nil then
    cutoff = math.floor(100 * (80 ^ macro) + 0.5)
  end
  assert(run4.set("tone.cutoff", cutoff))
  redraw()
end

function init()
  assert(run4.load {
    voices = 4,
    output = { level = 0.45 },
    modules = {
      { id = "lead", kind = "osc", params = { wave = 2, level = 0.45 } },
      { id = "tone", kind = "filter", params = { cutoff = 1600, res = 0.25 } },
      { id = "env", kind = "env", params = { a = 0.008, d = 0.2, s = 0.55, r = 0.18 } },
      { id = "amp", kind = "vca" },
    },
    connections = {
      { "voice.pitch", "lead.pitch" }, { "voice.gate", "env.gate" },
      { "lead.out", "tone.in" }, { "tone.out", "amp.in" },
      { "env.out", "amp.cv" }, { "amp.out", "out.in" },
    },
  })

  params:add_option("source", "Control source", { "Local", "Macro 1" }, 1)
  params:add_number("cutoff", "Local cutoff", 100, 8000, 1600)
  params:set_action("cutoff", update_cutoff)
  params:set_action("source", update_cutoff)
  if can_watch then
    run4.performance.watch(function(frame)
      macro = frame.macros and frame.macros[1]
      if type(macro) ~= "number" then macro = nil end
      if params:get("source") == 2 then update_cutoff() end
    end)
  end
  update_cutoff()

  midi.connect(1).event = function(bytes)
    local msg = midi.to_msg(bytes)
    if msg.type ~= "note_on" and msg.type ~= "note_off" then return end
    local id = (msg.ch - 1) * 128 + msg.note
    if msg.type == "note_on" and msg.vel > 0 then
      assert(run4.note_on(id, msg.note, msg.vel / 127))
    else
      assert(run4.note_off(id))
    end
  end
end

function enc(n, d)
  if n == 1 then params:delta("cutoff", d)
  elseif n == 2 then params:delta("source", d) end
end

function key(n, z)
  if n ~= 2 then return end
  if z == 1 then run4.note_on(2048, 48, 0.7)
  else run4.note_off(2048) end
end

function redraw()
  screen.clear()
  screen.level(15)
  screen.move(4, 12); screen.text("MACRO VOICE")
  screen.level(9)
  local source = "LOCAL"
  if params:get("source") == 2 then
    source = macro ~= nil and "MACRO 1" or "MACRO 1 / LOCAL"
  end
  screen.move(4, 28); screen.text(source)
  screen.move(4, 44); screen.text("CUTOFF " .. cutoff .. " HZ")
  screen.move(4, 60); screen.text("E1 LOCAL  E2 SRC  K2")
  screen.update()
end

function cleanup()
  if can_watch then run4.performance.watch(nil) end
  run4.note_off(2048)
end

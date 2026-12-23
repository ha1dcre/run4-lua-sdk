local run4 = require "run4"
assert(run4.api_version == 1, "First Voice needs RUN4 Lua API v1")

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

  params:add_number("cutoff", "Cutoff", 100, 8000, 1600)
  params:set_action("cutoff", function(hz)
    assert(run4.set("tone.cutoff", hz))
    redraw()
  end)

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

function enc(n, delta)
  if n == 1 then
    params:set("cutoff", params:get("cutoff") + delta * 80)
  end
end

function redraw()
  screen.clear()
  screen.level(15)
  screen.move(6, 14)
  screen.text("FIRST VOICE")
  screen.level(7)
  screen.move(6, 54)
  screen.text("E1 CUTOFF " .. params:get("cutoff"))
  screen.update()
end

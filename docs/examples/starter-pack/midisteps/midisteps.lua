local run4 = require "run4"
local seq = assert(run4.sequencer, "MIDI Steps needs RUN4 Script Play")
local pattern = { 48, false, 55, 60, 53, false, 58, 60 }
local division = 0.5
local port, job, held

local function release()
  if held then
    port:note_off(held.note, 0, held.channel)
    held = nil
  end
end

local function stop()
  if job then
    clock.cancel(job)
    job = nil
  end
  release()
end

function init()
  port = midi.connect(1)
  params:add_number("transpose", "Transpose", -24, 24, 0)
  params:add_number("channel", "MIDI channel", 1, 16, 1)
  params:set_action("transpose", redraw)
  params:set_action("channel", redraw)

  seq.configure(function(playing, first_on_edge)
    stop()
    redraw()
    if not playing then return end
    job = clock.run(function()
      local step = 1
      while seq.is_playing() do
        if not first_on_edge then seq.sync(division) end
        first_on_edge = false
        local note = pattern[step]
        if note then
          held = { note = note + params:get("transpose"), channel = params:get("channel") }
          port:note_on(held.note, 96, held.channel)
          clock.sleep(clock.get_beat_sec() * division * 0.5)
          release()
        end
        step = step % #pattern + 1
      end
    end)
  end)
end

function enc(n, d)
  if n == 1 then params:delta("transpose", d)
  elseif n == 2 then params:delta("channel", d) end
end

function redraw()
  screen.clear()
  screen.level(15)
  screen.move(4, 12); screen.text("MIDI STEPS")
  screen.level(9)
  screen.move(4, 28); screen.text(seq.is_playing() and "PLAYING" or "STOPPED")
  screen.move(4, 46); screen.text(string.format("E1 TRANSPOSE %+d", params:get("transpose")))
  screen.move(4, 60); screen.text("E2 CHANNEL " .. params:get("channel"))
  screen.update()
end

function cleanup()
  stop()
end

-- Gravity · draw lines, drop balls, every bounce is a note.
-- Drag on the display to draw a line. Short lines are high, long lines are low.
-- Tap a line to remove it. Tap an empty spot to drop a ball there.
--
-- E1 how often balls fall   E2 where they fall   E3 bounce
-- K1 clear balls   K2 new lines   K3 remove the last line
local run4 = require "run4"
local seq = assert(run4.sequencer, "Gravity needs RUN4 2.0 Script Play")
local THIS_TRACK, MAX_LINES, MAX_BALLS = 6, 8, 12 -- output 6 stands for RUN4 (port 1); 7-16 are the host or MIDI devices
local TOP, FRAME, SUBSTEPS, PULL = 11, 1 / 30, 3, 95
local roots = { "C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B" }
local scales = {
  { "Minor Pentatonic", { 0, 3, 5, 7, 10 } }, { "Major Pentatonic", { 0, 2, 4, 7, 9 } },
  { "Minor", { 0, 2, 3, 5, 7, 8, 10 } }, { "Major", { 0, 2, 4, 5, 7, 9, 11 } }, { "Dorian", { 0, 2, 3, 5, 7, 9, 10 } },
}
local rates = { { "OFF", 0 }, { "4 BARS", 16 }, { "2 BARS", 8 }, { "1 BAR", 4 }, { "1/2", 2 }, { "1/4", 1 }, { "1/8", 0.5 } }
local grids = { { "Free", 0 }, { "1/16", 0.25 }, { "1/8", 0.5 } }

local lines, balls, voices, waiting = {}, {}, {}, {}
local drawing, drop_job, grid_job = {}, nil, nil
local running, dirty = false, true

local function names(list)
  local out = {}
  for i, item in ipairs(list) do out[i] = item[1] end
  return out
end

local function out_name(output)
  if output == THIS_TRACK then return "RUN4" end
  local port = midi.vports[output]
  return port and port.connected and port.name or "Not connected"
end

local function stop(voice)
  if voices[voice.key] ~= voice then return end
  voices[voice.key] = nil
  midi.connect(voice.port):note_off(voice.note, 0, voice.channel)
end

local function start(note, velocity)
  local output = params:get("output")
  local port, channel = output == THIS_TRACK and 1 or output, params:get("channel")
  local voice = { port = port, channel = channel, note = note, key = port .. ":" .. channel .. ":" .. note }
  if voices[voice.key] then midi.connect(port):note_off(note, 0, channel) end
  voices[voice.key] = voice
  midi.connect(port):note_on(note, velocity, channel)
  clock.run(function()
    clock.sleep(params:get("length") / 1000)
    stop(voice)
  end)
end

local function all_off()
  waiting = {}
  local sounding = {}
  for _, voice in pairs(voices) do sounding[#sounding + 1] = voice end
  for _, voice in ipairs(sounding) do stop(voice) end
end

-- 15 scale steps: an 8 pixel line plays the top one, a line across the display the lowest
local function pitch_of(line)
  local steps = scales[params:get("scale")][2]
  local degree = math.floor(14 * (1 - util.clamp((line.size - 8) / 92, 0, 1)) + 0.5)
  local note = 35 + params:get("root") + 12 * params:get("octave") + 12 * (degree // #steps) + steps[degree % #steps + 1]
  return util.clamp(note, 0, 127)
end

local function make_line(x1, y1, x2, y2)
  local dx, dy = x2 - x1, y2 - y1
  local size = math.sqrt(dx * dx + dy * dy)
  if size < 6 then return nil end
  return { x1 = x1, y1 = y1, x2 = x2, y2 = y2, size = size, nx = -dy / size, ny = dx / size, lit = 0 }
end

-- The Lines parameter holds the drawing as "x y x y" for each line, so it is saved with the project.
local function save_lines()
  local text = {}
  for i, line in ipairs(lines) do text[i] = string.format("%d %d %d %d", line.x1, line.y1, line.x2, line.y2) end
  params:set("lines", table.concat(text, ", "))
end

local function read_lines(text)
  lines = {}
  for x1, y1, x2, y2 in text:gmatch("(%d+) (%d+) (%d+) (%d+)") do
    local line = make_line(tonumber(x1), tonumber(y1), tonumber(x2), tonumber(y2))
    if line and #lines < MAX_LINES then lines[#lines + 1] = line end
  end
  dirty = true
end

local function new_lines()
  lines = {}
  local count = math.random(4, 6)
  for i = 1, count do
    local width, lean = math.random(10, 44), math.random(4, 12) * (i % 2 == 0 and -1 or 1)
    -- The first line lies under the drop position, so there is always something to hit.
    local centre = i == 1 and params:get("spout") + math.random(-3, 3) or 64 + math.random(-46, 46)
    local x = util.clamp(math.floor(centre - width / 2), 2, 125 - width)
    local y = 18 + math.floor((i - 0.5) * 36 / count)
    lines[i] = make_line(x, util.clamp(y - lean // 2, TOP + 3, 60), x + width, util.clamp(y + lean // 2, TOP + 3, 60))
  end
  save_lines()
end

local function drop(x)
  if #balls >= MAX_BALLS then table.remove(balls, 1) end
  balls[#balls + 1] = { x = x, y = TOP + 1, vx = math.random() * 4 - 2, vy = 0, age = 0, quiet = 0 }
end

local function hit(line, speed)
  line.lit = 6
  local note, velocity = pitch_of(line), util.clamp(math.floor(28 + speed * 0.95), 1, 127)
  if grids[params:get("grid")][2] == 0 then start(note, velocity)
  else waiting[note] = math.max(waiting[note] or 0, velocity) end
end

-- Swept against each line, so a fast ball never slips through.
local function move(ball, dt)
  ball.vy = ball.vy + PULL * dt
  local x, y = ball.x + ball.vx * dt, ball.y + ball.vy * dt
  ball.age, ball.quiet = ball.age + dt, ball.quiet - dt
  for _, line in ipairs(lines) do
    local from = (ball.x - line.x1) * line.nx + (ball.y - line.y1) * line.ny
    local to = (x - line.x1) * line.nx + (y - line.y1) * line.ny
    if from * to <= 0 and from ~= to then
      local t = from / (from - to)
      local px, py = ball.x + (x - ball.x) * t, ball.y + (y - ball.y) * t
      local along = ((px - line.x1) * (line.x2 - line.x1) + (py - line.y1) * (line.y2 - line.y1)) / (line.size * line.size)
      if along >= 0 and along <= 1 then
        local into = ball.vx * line.nx + ball.vy * line.ny
        local side = from > 0 and 1 or from < 0 and -1 or (into > 0 and -1 or 1)
        local bounce = params:get("bounce") / 100
        ball.vx = ball.vx - (1 + bounce) * into * line.nx
        ball.vy = ball.vy - (1 + bounce) * into * line.ny
        ball.x, ball.y = px + side * line.nx * 0.05, py + side * line.ny * 0.05
        local speed = math.abs(into)
        if speed > 9 and ball.quiet <= 0 then ball.quiet = 0.05; hit(line, speed) end
        return
      end
    end
  end
  ball.x, ball.y = x, y
end

local function frame()
  for _ = 1, SUBSTEPS do
    for _, ball in ipairs(balls) do move(ball, FRAME / SUBSTEPS) end
  end
  for i = #balls, 1, -1 do
    local ball = balls[i]
    if ball.y > 66 or ball.x < -3 or ball.x > 131 or ball.age > 20 then table.remove(balls, i) end
  end
end

local function dropper(first_on_edge)
  while seq.is_playing() do
    local rate = rates[params:get("rate")][2]
    if not first_on_edge then seq.sync(rate > 0 and rate or 0.25) end
    first_on_edge = false
    if rates[params:get("rate")][2] > 0 then drop(params:get("spout")) end
  end
end

local function flush_grid()
  while seq.is_playing() do
    local grid = grids[params:get("grid")][2]
    seq.sync(grid > 0 and grid or 0.25)
    local notes = waiting
    waiting = {}
    for note, velocity in pairs(notes) do start(note, velocity) end
  end
end

function init()
  math.randomseed(math.floor(util.time() * 1000))
  params:add_number("output", "Output", THIS_TRACK, 16, THIS_TRACK, function(param) return out_name(param:get()) end)
  params:add_number("channel", "MIDI channel", 1, 16, 1)
  params:add_option("rate", "Drop every", names(rates), 4)
  params:add_number("spout", "Drop position", 4, 123, 64)
  params:add_number("bounce", "Bounce", 20, 95, 72, function(param) return param:get() .. "%" end)
  params:add_option("grid", "Note grid", names(grids), 1)
  params:add_number("length", "Note length", 30, 2000, 220, function(param) return param:get() .. " ms" end)
  params:add_number("octave", "Lowest octave", 0, 4, 1)
  params:add_option("root", "Root", roots, 1)
  params:add_option("scale", "Scale", names(scales), 1)
  params:add_text("lines", "Lines", "")
  params:set_action("lines", read_lines)
  new_lines()
  for _, id in ipairs({ "output", "channel" }) do params:set_action(id, function() all_off(); dirty = true end) end
  for _, id in ipairs({ "rate", "spout", "bounce", "root" }) do params:set_action(id, function() dirty = true end) end
  if run4.controls and run4.controls.modulate then
    run4.controls.modulate("spout", 2); run4.controls.modulate("bounce", 3)
  end

  -- Keys transpose: the last key sets the root.
  midi.connect(1).event = function(bytes)
    local event = midi.to_msg(bytes)
    if event.type == "note_on" and event.vel > 0 then params:set("root", event.note % 12 + 1) end
  end

  seq.configure(function(playing, first_on_edge)
    if drop_job then clock.cancel(drop_job); clock.cancel(grid_job); drop_job, grid_job = nil, nil end
    running, dirty = playing, true
    if playing then
      grid_job = clock.run(flush_grid)
      drop_job = clock.run(dropper, first_on_edge)
    else
      balls = {}
      all_off()
    end
  end)

  clock.run(function()
    while true do
      clock.sleep(FRAME)
      if running then frame() end
      if running or dirty then redraw() end
    end
  end)
  redraw()
end

local function line_at(x, y)
  local best, distance = nil, 5
  for i, line in ipairs(lines) do
    local along = util.clamp(((x - line.x1) * (line.x2 - line.x1) + (y - line.y1) * (line.y2 - line.y1)) / (line.size * line.size), 0, 1)
    local dx, dy = x - line.x1 - along * (line.x2 - line.x1), y - line.y1 - along * (line.y2 - line.y1)
    local d = math.sqrt(dx * dx + dy * dy)
    if d < distance then best, distance = i, d end
  end
  return best
end

function screen.touch(phase, id, x, y)
  y = math.max(y, TOP + 1)
  local stroke = drawing[id]
  if phase == "down" then drawing[id] = { x1 = x, y1 = y, x2 = x, y2 = y }
  elseif stroke and phase == "move" then stroke.x2, stroke.y2 = x, y
  elseif stroke then
    drawing[id] = nil
    if phase == "up" then
      stroke.x2, stroke.y2 = x, y
      local line = make_line(stroke.x1, stroke.y1, x, y)
      if line then
        if #lines >= MAX_LINES then table.remove(lines, 1) end
        lines[#lines + 1] = line
        save_lines()
      elseif line_at(x, y) then
        table.remove(lines, line_at(x, y))
        save_lines()
      else
        if not seq.is_playing() then seq.set_playing(true) end
        drop(x)
        balls[#balls].y = y
      end
    end
  end
  dirty = true
end

function key(n, z)
  if z == 0 then return end
  if n == 1 then balls = {}; all_off()
  elseif n == 2 then new_lines()
  elseif n == 3 then table.remove(lines); save_lines() end
  dirty = true
end

local knobs = { "rate", "spout", "bounce" }
function enc(n, delta) params:delta(knobs[n], n == 2 and delta * 2 or delta) end
function enc_reset(n) params:set(knobs[n], ({ 4, 64, 72 })[n]) end

function redraw()
  dirty = false
  screen.clear()
  screen.level(12); screen.move(2, 7); screen.text(rates[params:get("rate")][1])
  screen.move(64, 7); screen.text_center(running and roots[params:get("root")] or "PRESS SCRIPT")
  screen.move(126, 7); screen.text_right("BOUNCE " .. params:get("bounce"))
  screen.level(rates[params:get("rate")][2] > 0 and 10 or 2)
  screen.rect(params:get("spout") - 3, TOP - 2, 6, 1); screen.fill()
  for _, line in ipairs(lines) do
    screen.level(line.lit > 0 and 15 or 5)
    line.lit = math.max(0, line.lit - 1)
    screen.move(line.x1, line.y1); screen.line(line.x2, line.y2); screen.stroke()
  end
  screen.level(9)
  for _, stroke in pairs(drawing) do
    screen.move(stroke.x1, stroke.y1); screen.line(stroke.x2, stroke.y2); screen.stroke()
  end
  screen.level(15)
  for _, ball in ipairs(balls) do screen.rect(ball.x - 1, ball.y - 2, 2, 2); screen.fill() end
  screen.update()
end

function cleanup() all_off() end

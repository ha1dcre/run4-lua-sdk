-- Afterglow · it is always listening. Press K2 and the last moment you played stays, dreamy, backwards or in pieces.
-- Load it on a Poly track and play. Routing > Source can also be the mic or another track.
-- With SCRIPT on it catches a new moment by itself every few bars.
--
-- E1 length of the moment   E2 tone   E3 level
-- K1 let go   K2 catch   K3 mode
local run4 = require "run4"
local seq = assert(run4.sequencer, "Afterglow needs RUN4 2.0 Script Play")
local RING_START, RING, REGIONS = 1, 16, { 20, 32 }   -- seconds: 16 s of memory, then two places for a caught moment of up to 10 s
-- seconds: spare sound around a moment for a smooth seam, how far a moment stays behind the recording,
-- and how late sound reaches the script and leaves it again
local ROLL, SAFE, LATE = 0.07, 0.13, 0.015
local lengths = { { "1/2", 0.5 }, { "1 BEAT", 1 }, { "2 BEATS", 2 }, { "1 BAR", 4 }, { "2 BARS", 8 }, { "4 BARS", 16 } }
local autos = { { "Off", 0 }, { "1 bar", 4 }, { "2 bars", 8 }, { "4 bars", 16 }, { "8 bars", 32 } }
-- rate of the main layer, rate and level of the second one, how closed the filter is
local modes = {
  { name = "DREAM", rate = 0.5, second = 1, amount = 0.35, tone = 0.45 },
  { name = "BACKWARDS", rate = -1, second = -0.5, amount = 0.4, tone = 0.8 },
  { name = "PIECES", rate = 1, second = 2, amount = 0.25, tone = 1 },
  { name = "LOOP", rate = 1, second = 0.5, amount = 0, tone = 1 },
}
local ahead, region, moment = nil, 1, nil   -- moment: { from, length } while one is held
local wave, place, fade, playing = {}, 0, 1, false
local job, pieces_job, fade_job, dirty = nil, nil, nil, true

local function names(list)
  local out = {}
  for i, item in ipairs(list) do out[i] = item[1] or item.name end
  return out
end

local function mode() return modes[params:get("mode")] end

local function apply_sound()
  local level = params:get("level") / 100 * fade
  local cutoff = 200 * (90 ^ (params:get("tone") / 100 * mode().tone))
  for v = 3, 6 do
    local main = v <= 4
    softcut.level(v, moment and level * (main and 1 or mode().amount) or 0)
    softcut.post_filter_fc(v, cutoff)
    softcut.rate(v, main and mode().rate or mode().second)
  end
end

local function stop_jobs()
  if pieces_job then clock.cancel(pieces_job); pieces_job = nil end
  if fade_job then clock.cancel(fade_job); fade_job = nil end
end

local function let_go()
  stop_jobs()
  moment, wave = nil, {}
  apply_sound()
  dirty = true
end

-- Pieces jump around inside the moment on the sixteenths.
local function pieces()
  while true do
    clock.sleep(clock.get_beat_sec() / 4 * ({ 1, 1, 1, 2, 3 })[math.random(5)])
    if moment and params:get("mode") == 3 then
      local slot = moment.from + math.random(0, 15) / 16 * moment.length
      for v = 3, 4 do softcut.position(v, slot) end
    end
  end
end

local function fading()
  while moment do
    clock.sleep(0.25)
    local seconds = params:get("fade")
    if seconds > 0 then
      fade = fade * 0.001 ^ (0.25 / seconds)                -- 60 dB in that time
      if fade < 0.002 then let_go(); return end
      apply_sound()
    end
  end
end

local function catch()
  local length = math.min(10, lengths[params:get("length")][2] * clock.get_beat_sec())
  local now = RING_START + (util.time() + (ahead or 0) - RING_START) % RING
  local from = now - SAFE - length                      -- the very newest sound is still on its way into the memory
  region = 3 - region
  local to = REGIONS[region]
  local source, target, left = from - ROLL, to - ROLL, length + 2 * ROLL
  if source < RING_START then                           -- the moment began before the memory went round
    local early = math.min(left, RING_START - source)
    softcut.buffer_copy_stereo(source + RING, target, early, 0)
    source, target, left = RING_START, target + early, left - early
  end
  if left > 0 then softcut.buffer_copy_stereo(source, target, left, 0) end
  stop_jobs()
  moment, fade = { from = to, length = length }, 1
  for v = 3, 6 do
    softcut.loop_start(v, to); softcut.loop_end(v, to + length)
    local backwards = (v <= 4 and mode().rate or mode().second) < 0
    softcut.position(v, backwards and to + length - 0.02 or to + (SAFE + LATE) % length)   -- in time with what just played
    softcut.play(v, 1)
  end
  apply_sound()
  clock.run(function() clock.sleep(0.1); softcut.render_buffer(1, to, length, 62) end)
  pieces_job = clock.run(pieces)
  fade_job = clock.run(fading)
  dirty = true
end

function init()
  math.randomseed(math.floor(util.time() * 1000))
  params:add_option("mode", "Mode", names(modes), 1)
  params:add_option("length", "Length", names(lengths), 4)
  params:add_number("tone", "Tone", 0, 100, 75, function(param) return param:get() .. "%" end)
  params:add_number("level", "Level", 0, 100, 80, function(param) return param:get() .. "%" end)
  params:add_number("fade", "Fades in", 0, 120, 0, function(param) return param:get() == 0 and "Never" or param:get() .. " s" end)
  params:add_option("auto", "Catch every", names(autos), 4)
  for _, id in ipairs({ "tone", "level" }) do params:set_action(id, function() apply_sound(); dirty = true end) end
  for _, id in ipairs({ "length", "fade", "auto" }) do params:set_action(id, function() dirty = true end) end
  params:set_action("mode", function() apply_sound(); dirty = true end)

  audio.level_adc_cut(1)
  softcut.buffer_clear()
  for v = 1, 6 do
    local left = v % 2 == 1
    softcut.enable(v, 1)
    softcut.buffer(v, left and 1 or 2)
    softcut.pan(v, v <= 2 and 0 or left and -0.8 or 0.8)
    softcut.level(v, 0)
    softcut.loop(v, 1)
    softcut.rate(v, 1)
    softcut.fade_time(v, v <= 2 and 0.005 or 0.03)
    softcut.level_slew_time(v, 0.15)
    if v <= 2 then
      softcut.level_input_cut(v, v, 1)
      softcut.loop_start(v, RING_START); softcut.loop_end(v, RING_START + RING)
      softcut.position(v, RING_START)
      softcut.rec_level(v, 1); softcut.pre_level(v, 0)
      softcut.play(v, 1); softcut.rec(v, 1)
    else
      softcut.rate_slew_time(v, v <= 4 and 0.05 or 0.2)
      softcut.post_filter_dry(v, 0); softcut.post_filter_lp(v, 1); softcut.post_filter_rq(v, 1.4)
    end
  end
  softcut.voice_sync(2, 1, 0)
  softcut.phase_quant(1, 0.02); softcut.phase_quant(3, 0.05)
  softcut.event_phase(function(voice, position)
    if voice == 1 then
      -- Reports of the recording position come late by a changing amount. The earliest ones are right, so follow those.
      local difference = position - util.time()
      if not ahead then ahead = difference end
      local off = (difference - ahead + RING / 2) % RING - RING / 2
      ahead = ahead + (off > 0 and off or off * 0.01)
    elseif voice == 3 and moment then place = util.clamp((position - moment.from) / moment.length, 0, 1); dirty = true end
  end)
  softcut.event_render(function(_, _, _, samples)
    local peak = 0.02
    for i, sample in ipairs(samples) do wave[i] = math.abs(sample); peak = math.max(peak, wave[i]) end
    for i = 1, #wave do wave[i] = wave[i] / peak end
    dirty = true
  end)
  softcut.poll_start_phase()

  seq.configure(function(on, first_on_edge)
    if job then clock.cancel(job); job = nil end
    playing, dirty = on, true
    if not on then return end
    job = clock.run(function()
      while seq.is_playing() do
        local every = autos[params:get("auto")][2]
        seq.sync(every > 0 and every or 4)
        if autos[params:get("auto")][2] > 0 then catch() end
      end
    end)
  end)
  clock.run(function() while true do clock.sleep(1 / 20); if dirty then redraw() end end end)
  redraw()
end

function key(n, z)
  if z == 0 then return end
  if n == 1 then let_go()
  elseif n == 2 then catch()
  elseif n == 3 then params:set("mode", params:get("mode") % #modes + 1) end
  dirty = true
end

local knobs = { "length", "tone", "level" }
function enc(n, delta) params:delta(knobs[n], n == 1 and delta or delta * 2) end
function enc_reset(n) params:set(knobs[n], ({ 4, 75, 80 })[n]) end

function redraw()
  dirty = false
  screen.clear()
  screen.level(15); screen.move(2, 9); screen.text("AFTERGLOW")
  screen.level(8); screen.move(126, 9)
  screen.text_right(moment and mode().name or "K2 TO CATCH")
  if moment then
    for i = 1, 62 do
      local size = 1 + (wave[i] or 0) * 30 * math.max(0.15, fade)
      local distance = math.abs((i - 1) / 61 - place)
      screen.level(distance < 0.02 and 15 or math.max(2, math.floor(9 - distance * 12)))
      screen.rect(2 + (i - 1) * 2, 30 - size / 2, 1, size); screen.fill()
    end
  else
    screen.level(3)
    for i = 0, 30 do screen.rect(2 + i * 4, 30, 2, 1); screen.fill() end
  end
  screen.level(12); screen.move(2, 55); screen.text(lengths[params:get("length")][1] .. "  TONE " .. params:get("tone"))
  screen.move(126, 55)
  screen.text_right(playing and autos[params:get("auto")][2] > 0 and "EVERY " .. autos[params:get("auto")][1]:upper() or "LEVEL " .. params:get("level"))
  screen.level(8); screen.move(2, 63); screen.text("K1 LET GO  K2 CATCH  K3 " .. modes[params:get("mode") % #modes + 1].name)
  screen.update()
end

function cleanup() softcut.poll_stop_phase() end

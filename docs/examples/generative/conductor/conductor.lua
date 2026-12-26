-- Conductor · one chord, four players. Bass, pad, arp and melody share your chord, each on its own track or synth.
-- Give T2, T3 and T4 a sound, play a chord and the band starts. Tap a row to mute it. Outputs are in Parameters.
--
-- E1 player   E2 what it plays   E3 how busy
-- K1 stop and clear   K2 mute   K3 new ideas
local run4 = require "run4"
local seq = assert(run4.sequencer, "Conductor needs RUN4 2.0 Script Play")
local STEP, BAR = 1 / 4, 16                       -- sixteenths
local ROW, TOP = 11, 12
local names = { "C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B" }
local players = {
  { name = "BASS", id = "bass", output = 2, busy = 60, styles = { "Root", "Pulse", "Octaves", "Push", "Walk" }, style = 4 },
  { name = "PAD", id = "pad", output = 1, busy = 50, styles = { "Hold", "Stabs", "Rolled", "Offbeat" }, style = 1 },
  { name = "ARP", id = "arp", output = 3, busy = 70, styles = { "Up", "Down", "Up Down", "Random" }, style = 3 },
  { name = "MELODY", id = "lead", output = 4, busy = 45, styles = { "Sing", "Answer", "High" }, style = 1 },
}
local port_names = { "This track", "Track 2", "Track 3", "Track 4", "TÓLF", "Kit" }
local change_on = { { "Now", 1 }, { "Beat", 4 }, { "Bar", 16 } }

local held, order, chord, waiting = {}, {}, {}, nil
local voices, selected, step = {}, 1, -1
local playing, job, dirty, fresh = false, nil, true, false
local dice = {}                                   -- one fixed throw for each player and step, so a phrase comes back

local function get(player, what) return params:get(player.id .. "_" .. what) end

local function port_name(output)
  if output <= 6 then return port_names[output] end
  local port = midi.vports[output]
  return port and port.connected and port.name or "Not connected"
end

local function throw_dice()
  for i = 1, #players do
    dice[i] = {}
    for s = 0, 2 * BAR - 1 do dice[i][s] = { math.random(), math.random() } end
  end
end

-- ---- voices: the newest note owns a pitch, so two players on one track cannot cut each other's release ---------------
local function stop(voice)
  if voices[voice.key] ~= voice then return end
  voices[voice.key] = nil
  midi.connect(voice.port):note_off(voice.note, 0, voice.channel)
end

local function silence(player)
  local sounding = {}
  for _, voice in pairs(voices) do if not player or voice.player == player then sounding[#sounding + 1] = voice end end
  for _, voice in ipairs(sounding) do stop(voice) end
end

local function start(player, note, velocity, steps, late)
  note = util.clamp(note, 0, 127)
  local port, channel = get(player, "out"), get(player, "ch")
  local function play()
    local voice = { port = port, channel = channel, note = note, player = player, key = port .. ":" .. channel .. ":" .. note }
    if voices[voice.key] then stop(voices[voice.key]) end
    voices[voice.key] = voice
    midi.connect(port):note_on(note, util.clamp(math.floor(velocity + math.random(-4, 4)), 1, 127), channel)
    player.lit = 5
    if steps then clock.run(function() clock.sleep(steps * STEP * clock.get_beat_sec() * 0.92); stop(voice) end) end
  end
  if not late then play(); return end
  clock.run(function() clock.sleep(late); if playing and get(player, "on") == 1 then play() end end)
end

-- ---- the chord --------------------------------------------------------------------------------------------------------
-- A note of the chord near a centre. Close to where the last chord was, so the pad moves by small steps.
local function near(note, centre)
  return centre - 6 + (note - centre + 6) % 12
end

local function voicing(centre)
  local seen, out = {}, {}
  for _, note in ipairs(chord) do
    local placed = near(note, centre)
    if not seen[placed] then seen[placed] = true; out[#out + 1] = placed end
  end
  table.sort(out)
  return out
end

local function chord_text(list)
  local out = {}
  for i, note in ipairs(list) do out[i] = names[note % 12 + 1] .. (note // 12 - 1) end
  return table.concat(out, " ")
end

local offsets = { C = 0, D = 2, E = 4, F = 5, G = 7, A = 9, B = 11 }
local function read_chord(text)
  local list, seen = {}, {}
  for letter, sign, octave in text:gmatch("([A-Ga-g])([#b]?)(%-?%d+)") do
    local note = offsets[letter:upper()] + (sign == "#" and 1 or sign == "b" and -1 or 0) + 12 * (tonumber(octave) + 1)
    if note >= 0 and note <= 127 and not seen[note] and #list < 10 then seen[note] = true; list[#list + 1] = note end
  end
  table.sort(list)
  return list
end

-- ---- the four players ---------------------------------------------------------------------------------------------------
local function busy(player, index, s) return dice[index][s][1] * 100 < get(player, "busy") end

local function play_bass(player, index, s, now)
  local style, beat = get(player, "style"), s % BAR
  local root = near(chord[1], 40)
  local fifth
  for _, note in ipairs(chord) do if (note - chord[1]) % 12 == 7 or (note - chord[1]) % 12 == 6 then fifth = near(note, 43) end end
  if style == 1 then
    if beat == 0 or now then start(player, root, 100, BAR - beat) end
  elseif style == 2 then
    if s % 2 == 0 and (s % 4 == 0 or busy(player, index, s)) then start(player, root, s % 4 == 0 and 100 or 84, 1.5) end
  elseif style == 3 then
    if s % 2 == 0 and (s % 4 == 0 or busy(player, index, s)) then start(player, root + (s % 4 == 2 and 12 or 0), s % 4 == 0 and 100 or 88, 1.5) end
  elseif style == 4 then
    local hits = { [0] = 3, [3] = 3, [6] = 2, [8] = 3, [11] = 3, [14] = 2 }
    if hits[beat] and (beat == 0 or beat == 6 or busy(player, index, s)) then start(player, beat == 14 and (fifth or root) or root, beat == 0 and 104 or 90, hits[beat]) end
  elseif s % 4 == 0 then
    local line = voicing(40)
    start(player, beat == 0 and root or line[(beat // 4 + s // BAR) % #line + 1], beat == 0 and 100 or 88, 3.5)
  end
end

local function play_pad(player, index, s, now)
  local style, notes = get(player, "style"), voicing(60)
  if style == 1 then
    if now or s == 0 then silence(player); for _, note in ipairs(notes) do start(player, note, 74) end end
  elseif style == 2 then
    local hits = { [0] = true, [3] = true, [6] = true, [10] = true, [12] = true }
    if hits[s % BAR] and (s % BAR == 0 or busy(player, index, s)) then for _, note in ipairs(notes) do start(player, note, 84, 1) end end
  elseif style == 3 then
    if now or s % BAR == 0 then
      silence(player)
      for i, note in ipairs(notes) do start(player, note, 70 + i * 3, nil, i > 1 and (i - 1) * 0.045 or nil) end
    end
  elseif s % 4 == 2 and (s % 8 == 2 or busy(player, index, s)) then
    for _, note in ipairs(notes) do start(player, note, 78, 1.5) end
  end
end

local function play_arp(player, index, s)
  if s % 4 ~= 0 and not busy(player, index, s) then return end
  local notes = voicing(66)
  local count = #notes
  for i = 1, count do notes[#notes + 1] = notes[i] + 12 end
  local style, at = get(player, "style"), s % #notes
  if style == 2 then at = #notes - 1 - at
  elseif style == 3 then local turn = math.max(1, 2 * #notes - 2); at = s % turn; if at >= #notes then at = turn - at end
  elseif style == 4 then at = math.floor(dice[index][s][2] * #notes) end
  start(player, notes[at + 1], s % 4 == 0 and 88 or 70, 0.8)
end

local function play_lead(player, index, s)
  local style = get(player, "style")
  if style == 2 and s % BAR < 8 then return end                          -- leaves you the first half of the bar
  local strong = s % 4 == 0
  if not (s % 2 == 0 and dice[index][s][1] * (strong and 100 or 160) < get(player, "busy")) then return end
  local notes = voicing(style == 3 and 84 or 74)
  local pick = notes[math.floor(dice[index][s][2] * #notes) + 1]
  local rest = 2
  while rest < 6 and dice[index][(s + rest) % (2 * BAR)][1] * 160 >= get(player, "busy") do rest = rest + 2 end
  silence(player)
  start(player, pick, strong and 92 or 80, rest)
end

local parts = { play_bass, play_pad, play_arp, play_lead }

local function play_step()
  step = (step + 1) % (2 * BAR)
  if waiting and (step % change_on[params:get("change")][2] == 0 or #chord == 0) then
    chord, waiting, fresh = waiting, nil, true
    silence()
  end
  if #chord == 0 then return end
  local now = fresh
  fresh = false
  for i, player in ipairs(players) do
    if get(player, "on") == 1 then parts[i](player, i, step, now or player.entering); player.entering = nil end
  end
end

function init()
  math.randomseed(math.floor(util.time() * 1000))
  throw_dice()
  params:add_text("chord", "Chord", "")
  params:add_option("change", "Chord changes on", { "Now", "Beat", "Bar" }, 2)
  for _, player in ipairs(players) do
    local id = player.id
    params:add_separator(id .. "_title", player.name)
    params:add_binary(id .. "_on", "Plays", "toggle", 1)
    params:add_number(id .. "_out", "Output", 1, 16, player.output, function(param) return port_name(param:get()) end)
    params:add_number(id .. "_ch", "Channel", 1, 16, 1)
    params:add_option(id .. "_style", "Style", player.styles, player.style)
    params:add_number(id .. "_busy", "Busy", 0, 100, player.busy, function(param) return param:get() .. "%" end)
    params:set_action(id .. "_on", function(on) silence(player); player.entering = on == 1; dirty = true end)
    for _, what in ipairs({ "_out", "_ch", "_style" }) do
      params:set_action(id .. what, function() silence(player); player.entering, dirty = true, true end)
    end
    params:set_action(id .. "_busy", function() dirty = true end)
  end
  params:set_action("chord", function(text)
    waiting, dirty = read_chord(text), true
    if #waiting == 0 then waiting, chord = nil, {}; silence() elseif not playing then chord = waiting end
  end)

  -- Keys pressed together or while others are held make the chord. It stays when you let go.
  midi.connect(1).event = function(bytes)
    local event = midi.to_msg(bytes)
    if event.type == "note_on" and event.vel > 0 then
      if next(held) == nil then order = {} end
      held[event.note] = true
      order[#order + 1] = event.note
      params:set("chord", chord_text(read_chord(chord_text(order))))
      if not seq.is_playing() then seq.set_playing(true) end
    elseif event.type == "note_off" or event.type == "note_on" then held[event.note] = nil end
  end

  seq.configure(function(on, first_on_edge)
    if job then clock.cancel(job); job = nil end
    playing, step, fresh, dirty = on, -1, true, true
    silence()
    if not on then return end
    job = clock.run(function()
      while seq.is_playing() do
        if not first_on_edge then seq.sync(STEP) end
        first_on_edge = false
        play_step()
      end
    end)
  end)
  clock.run(function() while true do clock.sleep(1 / 20); if playing or dirty then redraw() end end end)
  redraw()
end

function screen.touch(phase, _, _, y)
  if phase ~= "down" or y < TOP - 2 or y > TOP + 4 * ROW then return end
  selected = util.clamp(math.floor((y - TOP) / ROW) + 1, 1, 4)
  local id = players[selected].id .. "_on"
  params:set(id, 1 - params:get(id))
end

function key(n, z)
  if z == 0 then return end
  if n == 1 then held = {}; params:set("chord", ""); seq.set_playing(false)
  elseif n == 2 then local id = players[selected].id .. "_on"; params:set(id, 1 - params:get(id))
  elseif n == 3 then throw_dice() end
  dirty = true
end

function enc(n, delta)
  if n == 1 then selected = util.clamp(selected + (delta > 0 and 1 or -1), 1, 4)
  elseif n == 2 then params:delta(players[selected].id .. "_style", delta)
  else params:delta(players[selected].id .. "_busy", delta * 5) end
  dirty = true
end
function enc_reset(n)
  local player = players[selected]
  if n == 2 then params:set(player.id .. "_style", player.style) elseif n == 3 then params:set(player.id .. "_busy", player.busy) end
end

function redraw()
  dirty = false
  screen.clear()
  local shown = {}
  for i, note in ipairs(waiting or chord) do if i <= 7 then shown[i] = names[note % 12 + 1] end end
  screen.level(15); screen.move(2, 8); screen.text(#shown > 0 and table.concat(shown, " ") or "PLAY A CHORD")
  if playing and step >= 0 then for i = 0, 7 do screen.level(i == step // 4 and 15 or i % 4 == 0 and 5 or 2); screen.rect(94 + i * 4, 3, 3, 3); screen.fill() end end
  for i, player in ipairs(players) do
    local y, on, chosen = TOP + (i - 1) * ROW, get(player, "on") == 1, i == selected
    screen.level(chosen and 3 or 1); screen.rect(0, y, 128, ROW - 1); screen.fill()
    screen.level((player.lit or 0) > 0 and 15 or on and 6 or 2); screen.rect(2, y + 3, 4, 4); screen.fill()
    screen.level(on and (chosen and 15 or 11) or 4); screen.move(10, y + 7); screen.text(player.name)
    screen.move(47, y + 7); screen.text(on and player.styles[get(player, "style")]:upper() or "MUTED")
    screen.level(on and 7 or 3); screen.move(126, y + 7); screen.text_right(port_name(get(player, "out")):upper():sub(1, 10))
    player.lit = math.max(0, (player.lit or 0) - 1)
  end
  screen.level(8); screen.move(2, 63); screen.text("K1 CLEAR  K2 MUTE  K3 NEW")
  screen.move(126, 63); screen.text_right(get(players[selected], "busy") .. "%")
  screen.update()
end

function cleanup() silence() end

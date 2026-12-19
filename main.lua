-- Xact servo monitor widget for FrSky Ethos (compact, 3 columns, with warnings)
--
--   Voltage        Current        Temperature
--   lowest now     highest now    highest now      <- sensor name   (rows 1-2)
--   value          value          value
--   lowest ever    highest ever   highest ever     <- sensor name   (rows 3-4)
--   value          value          value
--
-- Warnings (yellow) and alarms (red) replace rows 1-2 of a column:
--   "!NAME"  an alert is active right now
--   "*NAME"  an alert happened earlier since the widget was loaded (latched)
--
-- Servos are found by their Application ID only (the Physical ID is ignored):
--   Application IDs 0x6800 .. 0x680F  ->  up to 16 servos
-- (for example channel 1: 6801, channel 2: 6802, ...)

------------------------------------------------------------
-- SETTINGS
------------------------------------------------------------
local APPID_BASE  = 0x6800   -- first Application ID used by Xact servos
local APPID_COUNT = 16       -- 0x6800 .. 0x680F
local RESCAN_SECS = 3        -- retry looking for sensors every N seconds
local SCAN_STEP   = 2        -- sensor lookups per wakeup (lower = gentler)
local SUB_MAX     = 7        -- sub-IDs 0..SUB_MAX are tried for each servo
local PROBE_SUBS   = 2        -- first pass: only sub-IDs 0..PROBE_SUBS-1 of every Application ID are tried
local START_DELAY = 2        -- seconds to wait after loading before the first lookup
local LOST_TIMEOUT = 30       -- s without ANY value change = telemetry lost (only used if the radio cannot report sensor state)
local SHORT_NAMES = true     -- show only the first word of the sensor name ("S7THR Volt" -> "S7THR")
local DEBUG_PRINT = false    -- print found sensors to the console/simulator log
local LATCH_ALERTS = true    -- keep showing an alert after it has gone away
local USE_TINTS    = true    -- coloured column backgrounds (false = plain, theme colours)
local THEME_MODE   = "auto"  -- "auto" (ask the radio), "dark" or "light": picks the tint palette

-- Telemetry timing. Sensors hold their last value until the next update, and
-- the update rate can be slow or irregular (data rate setting / servo firmware).
-- UPDATE_SECS = slowest normal update interval of each sensor type. A voltage
-- condition must be seen in V_SAMPLES updates and a current condition in
-- C_SAMPLES updates (the hold times above are used when they are longer).
local UPDATE_SECS = { volt = 2, amp = 1, temp = 10 }   -- new servo firmware: 0.5 Hz, 1 Hz, 0.1 Hz (older firmware: all 1)
local V_SAMPLES   = 2
local C_SAMPLES   = 4
local C_HOLD_MIN   = math.max(1, math.ceil(C_SAMPLES * UPDATE_SECS.amp))   -- shortest hold time that makes sense
local MIN_REDRAW  = 0.25     -- seconds, at most one screen redraw per this time

-- Voltage: a servo's gap to the best servo is learned during the first
-- BASE_SECS seconds; a warning/alarm is raised when the gap GROWS by this much.
local BASE_SECS     = 60     -- seconds used to learn each servo's normal voltage gap
local V_WARN        = 0.2    -- V, gap growth for a warning
local V_ALARM       = 0.3    -- V, gap growth for an alarm
local GAP_ABS_ALARM = 0.5    -- V, alarm if a servo is this far below the best one, whatever its baseline
local V_HOLD        = 2      -- seconds the condition must last
local V_STEP        = 0.1    -- voltage resolution of the telemetry (baseline is rounded to this)

-- Current: DEFAULTS only. Warning level, alarm level and hold time can be set
-- per model on the widget's configuration page (they are saved in the model).
local DEF_C_WARN  = 0.2      -- A  (unloaded servos on the ground read 0.0 A at rest)
local DEF_C_ALARM = 0.4      -- A
local DEF_C_HOLD  = 4        -- seconds

-- Temperature (always evaluated in degrees C)
local T_WARN_ABS  = 60       -- C absolute warning
local T_ALARM_ABS = 70       -- C absolute alarm
local RISE_WARN   = 8        -- C rise within 60 s -> warning
local RISE_ALARM  = 12       -- C rise within 60 s -> alarm
local T_HOLD      = 2        -- seconds
local RISE_FROM   = 50       -- C, the rise check only applies at or above this temperature
------------------------------------------------------------

local EPS = 0.001
local V_HOLD_EFF = math.max(V_HOLD, V_SAMPLES * UPDATE_SECS.volt)
local RISE_STEP  = 10        -- seconds between temperature samples for the rise check
local RISE_SLOTS = 6         -- RISE_STEP * RISE_SLOTS = 60 s window

-- Texts: built-in English, overridden by i18n/en.lua and then by the file for the
-- language selected in Ethos (i18n/<locale>.lua). Missing texts fall back to English.
local TEXT_DEFAULT = {
  current_warning = "Current warning",
  current_alarm   = "Current alarm",
  current_hold    = "Current hold time",
  unit_ampere     = " A",
  unit_seconds    = " s",
  note_tenths     = "Note: current values are in 0.1 A units",
  no_sensors      = "No Xact sensors",
  reset           = "Reset",
}

local I18N_PATHS = { "i18n/", "scripts/xactmon/i18n/", "/scripts/xactmon/i18n/" }
local textCache, textCacheLocale = nil, nil

local function loadTextFile(name)
  for _, dir in ipairs(I18N_PATHS) do
    local ok, chunk = pcall(loadfile, dir .. name .. ".lua")
    if ok and chunk then
      local ok2, t = pcall(chunk)
      if ok2 and type(t) == "table" then return t end
    end
  end
  return nil
end

local function overlay(target, source)
  if source then
    for k, v in pairs(source) do
      if type(v) == "string" then target[k] = v end
    end
  end
end

-- loaded once shortly after the widget starts (see wakeup), and when the menu or the
-- configuration page is opened; never while drawing
local function texts()
  local locale = "en"
  if system.getLocale then
    local l = system.getLocale()
    if type(l) == "string" and l ~= "" then locale = l:lower() end
  end
  if textCache and textCacheLocale == locale then return textCache end

  local t = {}
  overlay(t, TEXT_DEFAULT)
  overlay(t, loadTextFile("en"))
  if locale ~= "en" then
    local base = locale:match("^(%a+)")            -- "pt-br" -> "pt"
    local own = loadTextFile(locale)
    if own == nil and base and base ~= locale then own = loadTextFile(base) end
    overlay(t, own)
  end
  textCache, textCacheLocale = t, locale
  return t
end

local KINDS = { "volt", "amp", "temp" }

local function classify(src)
  local u = src:unit()
  if u == UNIT_VOLT then return "volt" end
  if u == UNIT_AMPERE then return "amp" end
  if u == UNIT_CELSIUS or u == UNIT_FAHRENHEIT then return "temp" end
  return nil
end

-- A servo's state (created when its first sensor is found)
local function newServo(idx)
  return { idx = idx, nm = {}, tr = {}, ti = 1, tn = 0, gapSum = 0, gapN = 0,
           kinds = {}, nk = 0, lv = { 0, 0, 0 }, ms = { 0, 0, 0 } }
end

-- Look up one sensor: Application ID = APPID_BASE + idx - 1, sub-ID k (documented
-- lookup). Only the Application ID is used to recognise a servo; the Physical ID
-- is ignored. Returns true if the radio knows a sensor with that ID.
local function probe(widget, idx, k)
  local appId = APPID_BASE + idx - 1
  local src = system.getSource({ category = CATEGORY_TELEMETRY_SENSOR,
                                 appId = appId, subId = k })
  if src == nil or src:appId() ~= appId then return false end
  local name = src:name()
  if name and not widget.seen[name] then
    local kind = classify(src)
    if kind then
      widget.seen[name] = true
      local sv = widget.srv[idx]
      if sv == nil then
        sv = newServo(idx)
        widget.srv[idx] = sv
        widget.srvList[#widget.srvList + 1] = sv
      end
      if not sv.kinds[kind] then sv.kinds[kind] = true; sv.nk = sv.nk + 1 end
      local entry = { src = src, kind = kind, srv = sv, name = name, hasState = (src.state ~= nil) }
      if kind == "temp" then
        entry.isF = (src:unit() == UNIT_FAHRENHEIT)
        entry.unit = src:stringUnit()
      end
      widget.sensors[#widget.sensors + 1] = entry
      sv.nm[kind] = name
      -- honour the number of decimals configured in the sensor
      if src.decimals then
        local dec = src:decimals()
        if type(dec) == "number" and dec >= 0 and dec <= 3 then
          widget.fmt[kind] = "%." .. math.floor(dec) .. "f"
        end
      end
      widget.found = widget.found + 1
      if DEBUG_PRINT then
        print(string.format("Xact: %s  app=%04X sub=%d kind=%s", name, appId, k, kind))
      end
    end
  end
  return true
end

-- Finding the sensors takes a couple of lookups per wakeup so the radio is never
-- overloaded, in two passes:
--   pass 1: sub-IDs 0..PROBE_SUBS-1 of all 16 Application IDs (finds which servos exist)
--   pass 2: the remaining sub-IDs, only for Application IDs that answered in pass 1,
--           and only until a voltage, a current and a temperature sensor are found.
-- If pass 1 finds nothing at all, pass 2 covers every Application ID.
local function scanStep(widget)
  for _ = 1, SCAN_STEP do
    if widget.phase == 1 then
      local pos = widget.scanPos
      if pos >= APPID_COUNT * PROBE_SUBS then
        local list = {}
        for idx = 1, APPID_COUNT do
          if widget.hit[idx] then list[#list + 1] = idx end
        end
        if #list == 0 then
          for idx = 1, APPID_COUNT do list[idx] = idx end
        end
        widget.list, widget.li, widget.ls = list, 1, PROBE_SUBS
        widget.phase = 2
      else
        widget.scanPos = pos + 1
        local idx = math.floor(pos / PROBE_SUBS) + 1
        if probe(widget, idx, pos % PROBE_SUBS) then widget.hit[idx] = true end
      end
    else
      local idx = widget.list[widget.li]
      if idx == nil then
        widget.scanning = false
        widget.lastScan = os.clock()
        return
      end
      local sv = widget.srv[idx]
      if widget.ls > SUB_MAX or (sv ~= nil and sv.nk >= 3) then
        widget.li = widget.li + 1          -- next servo
        widget.ls = PROBE_SUBS
      else
        local k = widget.ls
        widget.ls = k + 1
        probe(widget, idx, k)
      end
    end
  end
end

local function create()
  return {
    sensors = {}, found = 0, srv = {}, srvList = {},
    cWarn = math.floor(DEF_C_WARN * 10 + 0.5), cAlarm = math.floor(DEF_C_ALARM * 10 + 0.5), cHold = DEF_C_HOLD,
    fmt = { volt = "%.1f", amp = "%.1f", temp = "%.0f" },   -- used if the sensor does not tell
    lastScan = -100, scanning = false, scanPos = 0, seen = {}, phase = 1, hit = {},
    startAt = os.clock() + START_DELAY,
    lastChange = os.clock(),
    -- current extreme sensor of each kind
    vName = nil, vVal = nil,
    aName = nil, aVal = nil,
    tName = nil, tVal = nil, tUnit = "",
    -- extremes over time
    mnVName = nil, mnVVal = nil,
    mxAName = nil, mxAVal = nil,
    mxTName = nil, mxTVal = nil,
    -- alerts per column (1 = voltage, 2 = current, 3 = temperature)
    liveN = { 0, 0, 0 }, liveL = { 0, 0, 0 }, liveV = { 0, 0, 0 },
    latN  = { 0, 0, 0 }, latL  = { 0, 0, 0 }, latV  = { 0, 0, 0 },
    shownFound = -1,
    dirty = false, lastDraw = -100,
    -- font cache
    fw = 0, fh = 0,
  }
end

-- true once `cond` has been continuously true for `secs` seconds
local function hold(s, key, cond, now, secs)
  if cond then
    local t0 = s[key]
    if t0 == nil then s[key] = now; t0 = now end
    return now - t0 >= secs
  end
  s[key] = nil
  return false
end

local function level(alarm, warn)
  if alarm then return 2 end
  if warn then return 1 end
  return 0
end

-- Evaluate warnings/alarms for every servo. Returns true if the display must change.
local function evaluate(widget, now)
  local srv = widget.srv
  local changed = false

  -- current limits from the widget configuration (the alarm is never below the warning)
  local cWarn  = widget.cWarn / 10
  local cAlarm = math.max(widget.cAlarm, widget.cWarn) / 10
  local cHold  = math.max(widget.cHold, C_SAMPLES * UPDATE_SECS.amp)

  local list = widget.srvList
  local count = #list

  local vmax = nil
  for i = 1, count do
    local v = list[i].v
    if v and (vmax == nil or v > vmax) then vmax = v end
  end

  for i = 1, count do
    local s = list[i]

    -- voltage: growth of the gap to the best servo
    local lvV, mV = 0, 0
    if s.v and vmax then
      local gap = vmax - s.v
      if s.bt == nil then s.bt = now end
      if s.base == nil then
        s.gapSum = s.gapSum + gap
        s.gapN = s.gapN + 1
        if now - s.bt >= BASE_SECS then
          s.base = math.floor(s.gapSum / s.gapN / V_STEP + 0.5) * V_STEP
        end
      end
      local growth = 0
      if s.base then growth = gap - s.base end
      local alarm = hold(s, "hVA", growth >= V_ALARM - EPS or gap >= GAP_ABS_ALARM - EPS, now, V_HOLD_EFF)
      local warn  = hold(s, "hVW", growth >= V_WARN - EPS, now, V_HOLD_EFF)
      lvV = level(alarm, warn)
      mV = growth
    else
      hold(s, "hVA", false, now, 0)
      hold(s, "hVW", false, now, 0)
    end

    -- current: fixed levels held for a while
    local lvC, mC = 0, 0
    if s.c then
      local alarm = hold(s, "hCA", s.c >= cAlarm - EPS, now, cHold)
      local warn  = hold(s, "hCW", s.c >= cWarn - EPS, now, cHold)
      lvC = level(alarm, warn)
      mC = s.c
    else
      hold(s, "hCA", false, now, 0)
      hold(s, "hCW", false, now, 0)
    end

    -- temperature: absolute limits and rise within the last 60 s
    local lvT, mT = 0, 0
    if s.t then
      if s.lastPush == nil or now - s.lastPush >= RISE_STEP then
        if s.tn >= RISE_SLOTS then s.rise = s.t - s.tr[s.ti] end
        s.tr[s.ti] = s.t
        s.ti = s.ti % RISE_SLOTS + 1
        if s.tn < RISE_SLOTS then s.tn = s.tn + 1 end
        s.lastPush = now
      end
      local rise = s.rise or 0
      local fast = s.t >= RISE_FROM      -- a quick rise only counts once the servo is hot
      local alarm = hold(s, "hTA", s.t >= T_ALARM_ABS or (fast and rise >= RISE_ALARM - EPS), now, T_HOLD)
      local warn  = hold(s, "hTW", s.t >= T_WARN_ABS or (fast and rise >= RISE_WARN - EPS), now, T_HOLD)
      lvT = level(alarm, warn)
      mT = s.t
    else
      hold(s, "hTA", false, now, 0)
      hold(s, "hTW", false, now, 0)
      -- no data (telemetry off): forget the temperature history
      s.tn, s.ti, s.lastPush, s.rise = 0, 1, nil, nil
    end

    s.lv[1], s.lv[2], s.lv[3] = lvV, lvC, lvT
    s.ms[1], s.ms[2], s.ms[3] = mV, mC, mT
  end

  -- worst servo per column
  for c = 1, 3 do
    local bestN, bestL, bestM = 0, 0, -1
    for i = 1, count do
      local s = list[i]
      local l = s.lv[c]
      if l > 0 and (l > bestL or (l == bestL and s.ms[c] > bestM)) then
        bestN, bestL, bestM = s.idx, l, s.ms[c]
      end
    end
    local val = 0
    if bestN > 0 then
      local s = srv[bestN]
      if c == 1 then val = s.v elseif c == 2 then val = s.c else val = s.tRaw end
    end
    if bestN ~= widget.liveN[c] or bestL ~= widget.liveL[c] or val ~= widget.liveV[c] then
      widget.liveN[c], widget.liveL[c], widget.liveV[c] = bestN, bestL, val
      changed = true
    end
    if LATCH_ALERTS and bestL > widget.latL[c] then
      widget.latN[c], widget.latL[c], widget.latV[c] = bestN, bestL, val
      changed = true
    end
  end

  return changed
end

local function wakeup(widget)
  local now = os.clock()

  -- give telemetry a moment to settle after the widget is loaded
  if now < widget.startAt then return end

  -- translated texts, read once (until then the built-in English is used)
  if textCache == nil then
    texts()
    widget.dirty = true
  end

  if widget.scanning then
    scanStep(widget)
  elseif widget.found == 0 and now - widget.lastScan > RESCAN_SECS then
    widget.scanning = true
    widget.scanPos = 0
    widget.phase = 1
    widget.hit = {}
    widget.sensors = {}
    widget.seen = {}
  end

  local srvList = widget.srvList
  for i = 1, #srvList do
    local s = srvList[i]
    s.v, s.c, s.t, s.tRaw = nil, nil, nil, nil
  end

  local vName, vVal, aName, aVal, tName, tVal = nil, nil, nil, nil, nil, nil
  local tUnit = widget.tUnit

  -- Telemetry on/off: use the sensor state when the radio reports it, otherwise
  -- treat "no value changed anywhere for LOST_TIMEOUT seconds" as lost.
  local stale = (now - widget.lastChange) > LOST_TIMEOUT
  local anyChange = false
  for _, e in ipairs(widget.sensors) do
    local v = e.src:value()
    if e.hasState then
      if e.src:state() == false then v = nil end
    else
      if v ~= e.last then e.last = v; anyChange = true end
      if stale then v = nil end
    end
    if v ~= nil then
      local s = e.srv
      if e.kind == "volt" then
        s.v = v
        if vVal == nil or v < vVal then vVal = v; vName = e.name end
      elseif e.kind == "amp" then
        s.c = v
        if aVal == nil or v > aVal then aVal = v; aName = e.name end
      else
        s.tRaw = v
        if e.isF then s.t = (v - 32) * 5 / 9 else s.t = v end
        if tVal == nil or v > tVal then tVal = v; tName = e.name; tUnit = e.unit end
      end
    end
  end

  if anyChange then widget.lastChange = now end

  local changed = false

  if widget.found ~= widget.shownFound then
    widget.shownFound = widget.found
    changed = true
  end

  if vName ~= widget.vName or vVal ~= widget.vVal
     or aName ~= widget.aName or aVal ~= widget.aVal
     or tName ~= widget.tName or tVal ~= widget.tVal then
    widget.vName, widget.vVal = vName, vVal
    widget.aName, widget.aVal = aName, aVal
    widget.tName, widget.tVal, widget.tUnit = tName, tVal, tUnit
    changed = true
  end

  -- extremes over time
  if vVal and (widget.mnVVal == nil or vVal < widget.mnVVal) then
    widget.mnVVal, widget.mnVName = vVal, vName; changed = true
  end
  if aVal and (widget.mxAVal == nil or aVal > widget.mxAVal) then
    widget.mxAVal, widget.mxAName = aVal, aName; changed = true
  end
  if tVal and (widget.mxTVal == nil or tVal > widget.mxTVal) then
    widget.mxTVal, widget.mxTName = tVal, tName; changed = true
  end

  -- warnings and alarms
  if not widget.scanning and widget.found > 0 then
    if evaluate(widget, now) then changed = true end
  end

  -- redraw at most every MIN_REDRAW seconds (protects against bursts of updates)
  if changed then widget.dirty = true end
  if widget.dirty and now - widget.lastDraw >= MIN_REDRAW then
    widget.dirty = false
    widget.lastDraw = now
    lcd.invalidate()
  end
end

------------------------------------------------------------
-- Drawing
------------------------------------------------------------
local FONT_CANDIDATES = { FONT_STD, FONT_S, FONT_XS, FONT_XXS }  -- biggest first

-- share of the widget height used by each row
local R1, R2, R3 = 0.20, 0.34, 0.19      -- name now, value now, name ever (row 4 gets the rest)

local function textHeight(font)
  lcd.font(font)
  local _, th = lcd.getTextSize("0")
  return th
end

-- biggest font whose height fits into rowH pixels
local function bestFont(rowH)
  local pick = FONT_CANDIDATES[#FONT_CANDIDATES]
  for _, f in ipairs(FONT_CANDIDATES) do
    if textHeight(f) <= rowH then pick = f; break end
  end
  return pick
end

local function pickFonts(widget, w, h)
  if widget.fw == w and widget.fh == h then return end
  widget.fSmall = bestFont(h * R3)
  widget.fBig   = bestFont(h * R2)
  widget.hSmall = textHeight(widget.fSmall)
  widget.hBig   = textHeight(widget.fBig)
  widget.fw, widget.fh = w, h
end

local function isDark()
  if THEME_MODE == "dark" then return true end
  if THEME_MODE == "light" then return false end
  if lcd.darkMode then return lcd.darkMode() end
  return true
end

local function makePalette(dark)
  local rgb = lcd.RGB
  local p = {}
  if dark then
    p.now  = { rgb(32, 48, 80), rgb(32, 64, 48), rgb(82, 54, 32) }
    p.ever = { rgb(22, 32, 54), rgb(22, 44, 34), rgb(56, 38, 22) }
    p.text = rgb(235, 235, 235)
    p.dim  = rgb(150, 155, 165)
  else
    p.now  = { rgb(200, 218, 248), rgb(200, 236, 212), rgb(250, 224, 196) }
    p.ever = { rgb(222, 233, 251), rgb(222, 244, 230), rgb(252, 236, 220) }
    p.text = rgb(15, 15, 20)
    p.dim  = rgb(95, 100, 110)
  end
  p.strip     = { rgb(70, 130, 255), rgb(60, 200, 110), rgb(255, 150, 50) }
  p.warn      = rgb(255, 190, 0)
  p.warnText  = rgb(20, 20, 20)
  p.alarm     = rgb(220, 30, 30)
  p.alarmText = rgb(255, 255, 255)
  return p
end

local function shorten(name)
  if name == nil then return "--" end
  if SHORT_NAMES then return name:match("^(%S+)") or name end
  return name
end

-- cut text until it fits into maxW pixels (font must already be set)
local function fit(text, maxW)
  while #text > 1 and lcd.getTextSize(text) > maxW do
    text = text:sub(1, #text - 1)
  end
  return text
end

local function fmtVal(val, fmt, unit)
  if val == nil then return "--" end
  return string.format(fmt, val) .. unit
end

local function useThemeText()
  if THEME_DEFAULT_COLOR then lcd.color(lcd.themeColor(THEME_DEFAULT_COLOR)) end
end

local function paint(widget)
  local w, h = lcd.getWindowSize()

  if widget.found == 0 then
    useThemeText()
    lcd.font(FONT_CANDIDATES[#FONT_CANDIDATES - 1] or FONT_CANDIDATES[1])
    local msg = (textCache or TEXT_DEFAULT).no_sensors
    lcd.drawText(w / 2, h / 2 - 8, fit(msg, w - 4), CENTERED)
    return
  end

  pickFonts(widget, w, h)

  local dark = isDark()
  if widget.pal == nil or widget.palDark ~= dark then
    widget.pal = makePalette(dark)
    widget.palDark = dark
  end
  local pal = widget.pal

  local rowName, rowVal, rowEvName = h * R1, h * R2, h * R3
  local nowH = math.floor(rowName + rowVal)       -- rows 1-2 ("now" band)
  local rowEvVal = h - nowH - rowEvName            -- row 4
  local stripH = math.max(2, math.floor(h * 0.04))
  local tri = (lcd.drawFilledTriangle ~= nil)

  local cols = {
    { widget.vName,   widget.vVal,   widget.mnVName, widget.mnVVal, false },
    { widget.aName,   widget.aVal,   widget.mxAName, widget.mxAVal, true },
    { widget.tName,   widget.tVal,   widget.mxTName, widget.mxTVal, true },
  }

  for c = 1, 3 do
    local col = cols[c]
    local kind = KINDS[c]
    local fmt = widget.fmt[kind]
    local unit = "V"
    if c == 2 then unit = "A" elseif c == 3 then unit = widget.tUnit end
    local x0 = math.floor((c - 1) * w / 3) + 1
    local cw = math.floor(c * w / 3) - math.floor((c - 1) * w / 3) - 2
    local cx = x0 + math.floor(cw / 2)
    local maxW = cw - 2

    -- upper rows: the alert that is active right now, otherwise the live extreme
    local nameTxt = shorten(col[1])
    local valTxt = fmtVal(col[2], fmt, unit)
    local al = widget.liveL[c]
    if al > 0 then
      nameTxt = shorten(widget.srv[widget.liveN[c]].nm[kind])
      valTxt = fmtVal(widget.liveV[c], fmt, unit)
    end

    -- lower rows: a latched alert (worse than what is active now) or the extreme over time
    local ll = widget.latL[c]
    local showLat = (ll > 0 and ll > al)
    local evName = shorten(col[3])
    local evVal = fmtVal(col[4], fmt, unit)
    if showLat then
      evName = shorten(widget.srv[widget.latN[c]].nm[kind])
      evVal = fmtVal(widget.latV[c], fmt, unit)
    end

    -- backgrounds
    local textCol = pal.text
    if al == 2 then
      lcd.color(pal.alarm); lcd.drawFilledRectangle(x0, 0, cw, nowH); textCol = pal.alarmText
    elseif al == 1 then
      lcd.color(pal.warn); lcd.drawFilledRectangle(x0, 0, cw, nowH); textCol = pal.warnText
    elseif USE_TINTS then
      lcd.color(pal.now[c]); lcd.drawFilledRectangle(x0, 0, cw, nowH)
    end
    local lowCol = pal.dim
    if showLat then
      if ll == 2 then
        lcd.color(pal.alarm); lowCol = pal.alarmText
      else
        lcd.color(pal.warn); lowCol = pal.warnText
      end
      lcd.drawFilledRectangle(x0, nowH, cw, h - nowH)
    elseif USE_TINTS then
      lcd.color(pal.ever[c]); lcd.drawFilledRectangle(x0, nowH, cw, h - nowH)
    end
    if USE_TINTS then
      lcd.color(pal.strip[c]); lcd.drawFilledRectangle(x0, 0, cw, stripH)
    end

    -- row 1: name, row 2: value
    if USE_TINTS or al > 0 then lcd.color(textCol) else useThemeText() end
    lcd.font(widget.fSmall)
    lcd.drawText(cx, math.floor(stripH + (rowName - stripH - widget.hSmall) / 2),
      fit(nameTxt, maxW), CENTERED)
    lcd.font(widget.fBig)
    lcd.drawText(cx, math.floor(rowName + (rowVal - widget.hBig) / 2),
      fit(valTxt, maxW), CENTERED)

    -- row 3: marker (triangle, or "!" for a latched alert) + name
    local function lowText()
      if USE_TINTS or showLat then lcd.color(lowCol) else useThemeText() end
    end
    lowText()
    lcd.font(widget.fSmall)
    local y3 = nowH
    local ty = math.floor(y3 + (rowEvName - widget.hSmall) / 2)
    if showLat or tri then
      local s = math.max(4, math.floor(widget.hSmall * 0.5))
      if showLat then s = lcd.getTextSize("!") end
      evName = fit(evName, maxW - s - 3)
      local tw = lcd.getTextSize(evName)
      local xs = cx - math.floor((s + 3 + tw) / 2)
      if showLat then
        lcd.drawText(xs, ty, "!")
      else
        local ym = math.floor(y3 + rowEvName / 2)
        local hs = math.floor(s / 2)
        if USE_TINTS then lcd.color(pal.strip[c]) end
        if col[5] then   -- maximum: triangle pointing up
          lcd.drawFilledTriangle(xs, ym + hs, xs + s, ym + hs, xs + hs, ym - hs)
        else             -- minimum: triangle pointing down
          lcd.drawFilledTriangle(xs, ym - hs, xs + s, ym - hs, xs + hs, ym + hs)
        end
        lowText()
      end
      lcd.drawText(xs + s + 3, ty, evName)
    else
      local mark = col[5] and ">" or "<"
      lcd.drawText(cx, ty, fit(mark .. evName, maxW), CENTERED)
    end

    -- row 4: value
    lcd.drawText(cx, math.floor(nowH + rowEvName + (rowEvVal - widget.hSmall) / 2),
      fit(evVal, maxW), CENTERED)
  end
end

-- Context menu entry "Reset": forget the latched warnings and alarms
local function resetLatched(widget)
  for c = 1, 3 do
    widget.latN[c], widget.latL[c], widget.latV[c] = 0, 0, 0
  end
  widget.dirty = true          -- redraw on the next wakeup
end

local function menu(widget)
  return {
    { texts().reset, function() resetLatched(widget) end },
  }
end

------------------------------------------------------------
-- Configuration page (saved per model)
------------------------------------------------------------
local function clampInt(v, default, lo, hi)
  if type(v) ~= "number" then return default end
  return math.min(hi, math.max(lo, math.floor(v + 0.5)))
end

local function configure(widget)
  local T = texts()

  -- current values are kept as integers: tenths of an ampere, seconds
  local function addNumber(label, key, lo, hi, default, suffix, tenths)
    local canDecimals = false
    local line = form.addLine(label)
    local field = form.addNumberField(line, nil, lo, hi,
      function() return widget[key] end,
      function(v) widget[key] = v end)
    if field then
      if tenths and field.decimals then
        field:decimals(1)
        canDecimals = true
      end
      if field.default then field:default(default) end
      if suffix and field.suffix then field:suffix(suffix) end
    end
    return canDecimals
  end

  local ok1 = addNumber(T.current_warning, "cWarn", 1, 200, math.floor(DEF_C_WARN * 10 + 0.5), T.unit_ampere, true)
  local ok2 = addNumber(T.current_alarm, "cAlarm", 1, 200, math.floor(DEF_C_ALARM * 10 + 0.5), T.unit_ampere, true)
  addNumber(T.current_hold, "cHold", C_HOLD_MIN, 60, DEF_C_HOLD, T.unit_seconds, false)
  if not (ok1 and ok2) then
    form.addLine(T.note_tenths)
  end
end

local function read(widget)
  widget.cWarn  = clampInt(storage.read("cWarn"),  widget.cWarn,  1, 200)
  widget.cAlarm = clampInt(storage.read("cAlarm"), widget.cAlarm, 1, 200)
  widget.cHold  = clampInt(storage.read("cHold"),  widget.cHold,  C_HOLD_MIN, 60)
end

local function write(widget)
  storage.write("cWarn", widget.cWarn)
  storage.write("cAlarm", widget.cAlarm)
  storage.write("cHold", widget.cHold)
end

local function init()
  system.registerWidget({
    key = "xactmon",
    name = "Xact servo monitor",
    create = create,
    wakeup = wakeup,
    paint = paint,
    menu = menu,
    configure = configure,
    read = read,
    write = write,
  })
end

return { init = init }

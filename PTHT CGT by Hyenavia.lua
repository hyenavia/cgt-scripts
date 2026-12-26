-- =============================================================================
-- PTHT CGT by Hyenavia (2-Account Vertical MRAY + Take UWS + Dual Webhook)
-- Platform : CreativeGrowtopia | Lua 5.4 API v1.55 Preview | UI.Window
-- Author   : Hyenavia
-- Storage  : Per-account JSON via LoadTextFile / SaveTextFile / DeleteTextFile
--            Prefix "ptht_" keeps files isolated when launched from a Loader.
-- =============================================================================

local APP = {
  name    = "PTHT CGT",
  author  = "Hyenavia",
  version = "1.55 Preview",
  prefix  = "ptht_",
}

local WEBHOOK_IMAGE_URL  = "https://raw.githubusercontent.com/hyenavia/cgt-scripts/main/assets/hyenavia-banner.png"
local WEBHOOK_THUMB_URL  = "https://raw.githubusercontent.com/hyenavia/cgt-scripts/main/assets/mallow-mascot.png"
local WEBHOOK_AVATAR_URL = "https://raw.githubusercontent.com/hyenavia/cgt-scripts/main/assets/hyenavia-mallow-avatar.jpg"
local WEBHOOK_USERNAME   = "PTHT CGT — Hyenavia × Mallow"

local WIN = "ptht_cgt_hyenavia"

-- Item IDs
local UWS_ID      = 12600
local MAGPLANT_ID = 5638
local REMOTE_ID   = 5640
local PUNCH_ID    = 18
local CLOVER_ID   = 528
local SONG_ID     = 1056
local ARROZ_ID    = 4604

-- Option Lists
local ROLES       = { "acc1", "acc2" }
local ROLE_LABELS = { "Acc 1: Main (PT + UWS + HT)", "Acc 2: Helper (PT Only)" }
local ROLE_INDEX  = { acc1 = 1, acc2 = 2 }

local UWS_SOURCES       = { "drop", "vend_pull", "vend_buy" }
local UWS_SOURCE_LABELS = { "Dropped Item (GetObjectList)", "Vending (Pull Stock)", "Vending (Buy Stock)" }
local UWS_SOURCE_INDEX  = { drop = 1, vend_pull = 2, vend_buy = 3 }

local UWS_LOCS       = { "same", "diff" }
local UWS_LOC_LABELS = { "Same World (PTHT World)", "Different World (Warp & Return)" }
local UWS_LOC_INDEX  = { same = 1, diff = 2 }

local CONS = {
  { key = "ConsumeClover",    id = CLOVER_ID, name = "Clover", full = "Lucky Clover" },
  { key = "ConsumeSongpyeon", id = SONG_ID,   name = "Song",   full = "Songpyeon" },
  { key = "ConsumeArroz",     id = ARROZ_ID,  name = "Arroz",  full = "Arroz Con Pollo" },
}

-- =============================================================================
-- DEFAULT CONFIG SCHEMA
-- =============================================================================
local Cfg = {
  -- Core PTHT
  Role               = "acc1",
  SeedID             = 15461,
  MagBG              = 284,
  PlantY             = 0,
  UseMRAY            = true,
  TotalPTHT          = 0,
  StartCount         = 0,
  MissTree           = 1000,
  Acc2StartPct       = 75,
  AutoRespawn        = true,
  AutoExitOnDone     = true,
  UseGhostFly        = true,

  -- Take UWS (Acc 1 Only)
  EnableTakeUws      = false,
  UwsSource          = "vend_pull",
  UwsLocation        = "same",
  UwsWorld           = "",
  VendX              = 0,
  VendY              = 0,
  MinUwsTrigger      = 1,
  TakeDelayMs        = 1000,
  UwsBuyAmount       = 250,
  DropToggleGhost    = true,

  -- Delays & Cheats (Manual Remote Only, No Auto Convert Gems)
  DelayPlantMs       = 50,
  DelayHarvestMs     = 200,
  DelayPathMs        = 50,
  DelayLongPathMs    = 300,
  DelayBeforeUwsMs   = 2000,
  DelayAfterUwsMs    = 10000,
  DelayEnterWorldMs  = 10000,
  AutoBuyCheats      = true,
  AutoBuff           = true,
  NoGemsDrop         = true,
  AntiSpam           = true,
  ConsumeClover      = false,
  ConsumeSongpyeon   = false,
  ConsumeArroz       = false,

  -- Reconnect & Safety (Auto-locks to world on START)
  AutoReconnect      = true,
  PauseAllMagEmpty   = true,
  StopOnUwsEmpty     = true,
  UwsGuard           = true,

  -- Dual Webhook (Acc 1 Only)
  EnableWebhook      = false,
  StatusWebhookUrl   = "",
  EventWebhookUrl    = "",
  DiscordID          = "",
  WebhookEveryCycles = 1,
  PostEventEveryCycle = true,
  AlertOnDone        = true,
  AlertOnEmpty       = true,
  AlertOnReconnect   = true,
}

local Defaults = {}
local CFG_KEYS = {}
for k, v in pairs(Cfg) do
  Defaults[k] = v
  CFG_KEYS[#CFG_KEYS + 1] = k
end
table.sort(CFG_KEYS)

local HAS_STORAGE   = (type(LoadTextFile) == "function"
                   and type(SaveTextFile) == "function"
                   and type(DeleteTextFile) == "function")
local HAS_RUNTHREAD = (type(RunThread) == "function")

-- =============================================================================
-- RUNTIME STATE & CACHE
-- =============================================================================
local S = {
  userID          = "0",
  loadedUID       = "",
  name            = "Unknown",
  profileLabel    = "memory",
  statusMsgID     = "",
  dirtySaveAt     = nil,

  running         = false,
  pausedMagEmpty  = false,
  phase           = "Idle",
  progress        = 0,
  progressText    = "Idle",
  sessionWorld    = "",
  wasInWorld      = false,
  picking         = nil, -- nil | "VEND"

  startTime       = 0,
  initGems        = 0,
  cycles          = 0,
  cycleStartAt    = 0,
  cycleDurations  = {},
  lastCycleDur    = 0,

  mags            = {},
  magIdx          = 1,
  emptyMagCount   = 0,
  magEmpty        = false,
  remoteGot       = false,
  needRemote      = true,
  takingRemote    = false,
  takingUws       = false,
  missedCount     = 0,

  farmSlots       = {},
  plantSeq        = {},
  harvestSeq      = {},
  plantY          = 0,
  startY          = 0,
  plantX          = 0,
  worldW          = 0,
  worldH          = 0,
  totalSlots      = 0,
  emptyCount      = 0,
  readyCount      = 0,
  growCount       = 0,

  acc1Mode        = "PLANT", -- "PLANT" | "HARVEST"
  cheaterExp      = 0,
  buffExp         = {},
  needBuyCheats   = false,
  cheatsApplied   = false,
  lastStatusChk   = 0,

  frozenUntil     = 0,
  suppressProfTil = 0,
  joinReq         = false,
  lastJoin        = -1e9,
  reconnTry       = 0,
  kickTimes       = {},
  uwsAlertSent    = false,
  magAlertSent    = false,
  lastUI          = 0,

  -- UI action flags (executed on main worker thread)
  reqStart        = false,
  reqStop         = false,
  reqDetect       = false,
  reqScanMags     = false,
  reqTestTakeUws  = false,
  reqTestStatusWH = false,
  reqTestEventWH  = false,
  reqClearWhMsg   = false,
  reqSave         = false,
  reqReload       = false,
  reqSaveDef      = false,
  reqReset        = false,
}

local Cache = {
  world  = nil, worldT = -1e9,
  gems   = 0,   gemsT  = -1e9,
  inv    = {},  invT   = -1e9,
}

local Store, WH, UIApp = {}, {}, {}
local Bound, Buttons, uidSeq = {}, {}, 0

-- =============================================================================
-- HELPERS
-- =============================================================================
local function toint(v)
  return math.floor(tonumber(v) or 0)
end

local function clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

local function nowMs()
  if type(GetTimeMs) == "function" then
    local ok, v = pcall(GetTimeMs)
    if ok and type(v) == "number" then return v end
  end
  if os and type(os.clock) == "function" then
    return math.floor(os.clock() * 1000)
  end
  return 0
end

local function nowSec()
  if os and type(os.time) == "function" then
    local ok, t = pcall(os.time)
    if ok and type(t) == "number" then return t end
  end
  return math.floor(nowMs() / 1000)
end

local function utcIsoNow()
  if not os or type(os.date) ~= "function" then return nil end
  local ok, s = pcall(os.date, "!%Y-%m-%dT%H:%M:%SZ")
  return (ok and type(s) == "string") and s or nil
end

local function fmtTime(sec)
  sec = math.max(0, math.floor(tonumber(sec) or 0))
  local d = math.floor(sec / 86400)
  local h = math.floor((sec % 86400) / 3600)
  local m = math.floor((sec % 3600) / 60)
  local s = sec % 60
  if d > 0 then return string.format("%dd %dh %dm", d, h, m) end
  if h > 0 then return string.format("%dh %02dm %02ds", h, m, s) end
  return string.format("%02dm %02ds", m, s)
end

local function fmtNum(n)
  local s = tostring(math.floor(tonumber(n) or 0))
  local sign = ""
  if s:sub(1, 1) == "-" then sign, s = "-", s:sub(2) end
  local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  if out:sub(1, 1) == "," then out = out:sub(2) end
  return sign .. out
end

local function stripColors(str)
  local s = tostring(str or "")
  s = s:gsub("``", ""):gsub("`.", "")
  return s
end

local function itemName(id)
  id = toint(id)
  if id <= 0 then return "None" end
  if type(GetItemInfo) == "function" then
    local ok, info = pcall(GetItemInfo, id)
    if ok and type(info) == "table" and info.name and info.name ~= "" then
      return info.name
    end
  end
  return "Item #" .. id
end

local function say(msg)
  local line = "`0[`9PTHT`0] " .. tostring(msg or "")
  if type(LogToConsole) == "function" then
    pcall(LogToConsole, line)
  end
end

local function overlay(msg)
  if type(SendVariantList) == "function" then
    pcall(SendVariantList, { [0] = "OnTextOverlay", [1] = tostring(msg or "") })
  end
end

local function suppressProfile(ms)
  S.suppressProfTil = math.max(S.suppressProfTil, nowMs() + (ms or 3000))
end

local function isProfileDialog(s)
  return s:find("Account Details", 1, true) ~= nil
      or s:find("Wrench Customization", 1, true) ~= nil
      or s:find("Black Backpack", 1, true) ~= nil
      or s:find("Card Battle Level", 1, true) ~= nil
      or s:find("backpack slots.", 1, true) ~= nil
end

local function sleepWait(ms, checkRunning)
  local rem = math.max(0, toint(ms))
  while rem > 0 do
    if checkRunning and not S.running then return false end
    local chunk = math.min(rem, 100)
    Sleep(chunk)
    rem = rem - chunk
  end
  return not (checkRunning and not S.running)
end

local function rawPkt(p)
  pcall(SendPacketRaw, false, {
    type      = p.type or 0,
    flags     = p.flags or 0,
    value     = p.value or 0,
    x         = p.x or 0,
    y         = p.y or 0,
    px        = p.px or 0,
    py        = p.py or 0,
    extrasize = 0,
  })
end

local function worldInfo(force)
  local t = nowMs()
  if force or (t - Cache.worldT) >= 600 then
    Cache.worldT = t
    local ok, w = pcall(GetWorld)
    Cache.world = (ok and type(w) == "table" and w.name and w.name ~= "") and w or nil
  end
  return Cache.world
end

local function inWorld()
  return worldInfo(false) ~= nil
end

local function getGems(force)
  local t = nowMs()
  if force or (t - Cache.gemsT) >= 500 then
    Cache.gemsT = t
    if type(GetPlayerInfo) == "function" then
      local ok, info = pcall(GetPlayerInfo)
      if ok and type(info) == "table" and info.gems then
        Cache.gems = math.floor(tonumber(info.gems) or 0)
      end
    end
  end
  return Cache.gems
end

local function invCount(id, force)
  local t = nowMs()
  if force or (t - Cache.invT) >= 300 then
    Cache.invT = t
    local m = {}
    local ok, list = pcall(GetInventory)
    if ok and type(list) == "table" then
      for _, it in ipairs(list) do
        m[it.id] = (m[it.id] or 0) + (it.amount or 0)
      end
    end
    Cache.inv = m
  end
  return Cache.inv[id] or 0
end

local function myPos()
  local ok, me = pcall(GetLocal)
  if ok and type(me) == "table" and me.netid ~= -1 and me.pos then
    return math.floor((me.pos.x + 10) / 32), math.floor((me.pos.y + 15) / 32)
  end
  return nil, nil
end

local function updateIdentity()
  local ok, me = pcall(GetLocal)
  if not ok or type(me) ~= "table" or me.netid == -1 then return false end
  local uid = tostring(me.userid or me.userID or "0")
  if uid == "0" or uid == "-1" then return false end
  local nm = stripColors(me.name or "Unknown"):gsub("%s*%(%d+%)", ""):gsub("^%s+", ""):gsub("%s+$", "")
  if nm == "" then nm = "Unknown" end
  local changed = (uid ~= S.userID)
  S.userID = uid
  S.name = nm
  return changed
end

local function avgCycleSec()
  local n = #S.cycleDurations
  if n == 0 then return 0 end
  local sum = 0
  for _, v in ipairs(S.cycleDurations) do sum = sum + v end
  return sum / n
end

local function recordCycleDuration(sec)
  if sec <= 0 then return end
  S.lastCycleDur = sec
  S.cycleDurations[#S.cycleDurations + 1] = sec
  if #S.cycleDurations > 20 then
    table.remove(S.cycleDurations, 1)
  end
end

local function etaText()
  if Cfg.TotalPTHT <= 0 then return "∞" end
  local rem = math.max(0, Cfg.TotalPTHT - S.cycles)
  if rem == 0 then return "0m" end
  local avg = avgCycleSec()
  if avg <= 0 then return "--" end
  return "~" .. fmtTime(rem * avg)
end

local function setProgress(frac, text)
  S.progress = clamp(tonumber(frac) or 0, 0, 1)
  S.progressText = tostring(text or "")
end

-- =============================================================================
-- MOVEMENT, GHOST FLY & WORLD ACTIONS
-- =============================================================================
local function setGhostFly(on)
  if on and not Cfg.UseGhostFly then return end
  pcall(EditToggle, "Ghost Fly", on and true or false)
end

local function fPath(x, y, faceLeft)
  pcall(SetLocalPos, x * 32, y * 32)
  pcall(Client.SetLocalState, { facesLeft = faceLeft and true or false })
  rawPkt({
    type  = 0,
    flags = faceLeft and 48 or 32,
    x     = x * 32,
    y     = y * 32,
  })
end

local function tPath(x, y, delay, faceLeft)
  while S.running and inWorld() and nowMs() < S.frozenUntil do
    S.phase = "Anticheat/Frozen wait..."
    if not sleepWait(500, true) then return false end
  end
  local sx, sy = myPos()
  if not sx then return false end

  local distY = y - sy
  if distY > 5 or distY < -5 then
    local step = (distY > 0) and 5 or -5
    local steps = math.floor(distY / step)
    for _ = 1, steps do
      if not S.running or not inWorld() then return false end
      if nowMs() < S.frozenUntil then return false end
      sy = sy + step
      fPath(sx, sy, faceLeft)
      if not sleepWait(Cfg.DelayLongPathMs, true) then return false end
    end
  end

  local distX = x - sx
  if distX > 5 or distX < -5 then
    local step = (distX > 0) and 5 or -5
    local steps = math.floor(distX / step)
    for _ = 1, steps do
      if not S.running or not inWorld() then return false end
      if nowMs() < S.frozenUntil then return false end
      sx = sx + step
      fPath(sx, sy, faceLeft)
      if not sleepWait(Cfg.DelayLongPathMs, true) then return false end
    end
  end

  fPath(x, y, faceLeft)
  return sleepWait(delay or Cfg.DelayPathMs, true)
end

local function findTP(x, y, value, actionDelay, faceLeft)
  if not tPath(x, y, Cfg.DelayPathMs, faceLeft) then return false end
  rawPkt({
    type  = 3,
    flags = faceLeft and 48 or 32,
    value = value,
    x     = x * 32,
    y     = y * 32,
    px    = x,
    py    = y,
  })
  return sleepWait(actionDelay, true)
end

local function joinWorld(rawTarget, waitMs)
  local full = tostring(rawTarget or ""):gsub("%s+", ""):upper()
  if full == "" then return false end
  local base = full:match("^([^:]+)") or full
  local now = nowMs()
  if (now - S.lastJoin) < 6000 then
    if not sleepWait(6000 - (now - S.lastJoin), S.running) then return false end
  end
  S.lastJoin = nowMs()
  SendPacket(3, "action|join_request\nname|" .. full .. "|\ninvitedWorld|0\n")
  local limit = math.max(3000, toint(waitMs) or Cfg.DelayEnterWorldMs)
  local elapsed = 0
  while elapsed < limit do
    if not sleepWait(250, S.running) then return false end
    elapsed = elapsed + 250
    local cur = worldInfo(true)
    if cur and cur.name and cur.name:upper() == base then
      if full:find(":", 1, true) then
        sleepWait(1500, S.running)
      else
        sleepWait(800, S.running)
      end
      return true
    end
  end
  local cur = worldInfo(true)
  return cur ~= nil and cur.name ~= nil and cur.name:upper() == base
end

local function exitWorld()
  SendPacket(3, "action|join_request\nname|EXIT\ninvitedWorld|0\n")
  sleepWait(1500, false)
end

local function respawnPlayer()
  if not Cfg.AutoRespawn or not S.running or not inWorld() then return true end
  S.phase = "Respawning..."
  SendPacket(2, "action|respawn\n")
  return sleepWait(4000, true)
end

-- =============================================================================
-- PURE LUA 5.4 JSON MODULE (No utf8 / require / load)
-- =============================================================================
local Json = {}

local JSON_ESC = {
  ['"']  = '\\"',
  ['\\'] = '\\\\',
  ['\b'] = '\\b',
  ['\f'] = '\\f',
  ['\n'] = '\\n',
  ['\r'] = '\\r',
  ['\t'] = '\\t',
}

local function codepointToUtf8(cp)
  if cp <= 0x7F then
    return string.char(cp)
  elseif cp <= 0x7FF then
    return string.char(0xC0 | (cp >> 6), 0x80 | (cp & 0x3F))
  elseif cp <= 0xFFFF then
    return string.char(0xE0 | (cp >> 12), 0x80 | ((cp >> 6) & 0x3F), 0x80 | (cp & 0x3F))
  elseif cp <= 0x10FFFF then
    return string.char(0xF0 | (cp >> 18), 0x80 | ((cp >> 12) & 0x3F), 0x80 | ((cp >> 6) & 0x3F), 0x80 | (cp & 0x3F))
  end
  return "?"
end

local function jsonEscapeStr(s)
  return '"' .. s:gsub('[%z\1-\31\\"]', function(c)
    return JSON_ESC[c] or string.format("\\u%04x", string.byte(c))
  end) .. '"'
end

local function isDenseArray(t)
  local count, maxIdx = 0, 0
  for k in pairs(t) do
    if type(k) ~= "number" or math.type(k) ~= "integer" or k < 1 then
      return false, 0
    end
    count = count + 1
    if k > maxIdx then maxIdx = k end
  end
  if maxIdx ~= count then return false, 0 end
  return true, maxIdx
end

local function encodeVal(v, pretty, depth, seen)
  local tv = type(v)
  if tv == "nil" then
    return "null"
  elseif tv == "boolean" then
    return v and "true" or "false"
  elseif tv == "number" then
    if v ~= v or v == math.huge or v == -math.huge then return "0" end
    if math.type(v) == "integer" then return string.format("%d", v) end
    return tostring(v)
  elseif tv == "string" then
    return jsonEscapeStr(v)
  elseif tv == "table" then
    if seen[v] then error("circular reference in JSON encode") end
    seen[v] = true
    local isArr, n = isDenseArray(v)
    local nl = pretty and "\n" or ""
    local ind = pretty and string.rep("  ", depth + 1) or ""
    local indClose = pretty and string.rep("  ", depth) or ""
    local sep = pretty and ",\n" or ","
    local colon = pretty and ": " or ":"
    local parts = {}
    if isArr then
      if n == 0 then
        seen[v] = nil
        return "[]"
      end
      for i = 1, n do
        parts[#parts + 1] = ind .. encodeVal(v[i], pretty, depth + 1, seen)
      end
      seen[v] = nil
      return "[" .. nl .. table.concat(parts, sep) .. nl .. indClose .. "]"
    else
      local keys = {}
      for k in pairs(v) do
        if type(k) == "string" then keys[#keys + 1] = k end
      end
      table.sort(keys)
      if #keys == 0 then
        seen[v] = nil
        return "{}"
      end
      for _, k in ipairs(keys) do
        parts[#parts + 1] = ind .. jsonEscapeStr(k) .. colon .. encodeVal(v[k], pretty, depth + 1, seen)
      end
      seen[v] = nil
      return "{" .. nl .. table.concat(parts, sep) .. nl .. indClose .. "}"
    end
  end
  return "null"
end

function Json.encode(v, pretty)
  return encodeVal(v, pretty == true, 0, {})
end

function Json.decode(str)
  if type(str) ~= "string" then return nil, "not a string" end
  local len = #str
  local pos = 1

  local function skipWs()
    while pos <= len do
      local b = str:byte(pos)
      if b == 32 or b == 9 or b == 10 or b == 13 then
        pos = pos + 1
      else
        break
      end
    end
  end

  local parseValue

  local function parseString()
    pos = pos + 1
    local out = {}
    while pos <= len do
      local b = str:byte(pos)
      if b == 34 then
        pos = pos + 1
        return table.concat(out)
      elseif b == 92 then
        pos = pos + 1
        local esc = str:byte(pos)
        if esc == 34 then out[#out + 1] = '"'
        elseif esc == 92 then out[#out + 1] = '\\'
        elseif esc == 47 then out[#out + 1] = '/'
        elseif esc == 98 then out[#out + 1] = '\b'
        elseif esc == 102 then out[#out + 1] = '\f'
        elseif esc == 110 then out[#out + 1] = '\n'
        elseif esc == 114 then out[#out + 1] = '\r'
        elseif esc == 116 then out[#out + 1] = '\t'
        elseif esc == 117 then
          local hex = str:sub(pos + 1, pos + 4)
          local cp = tonumber(hex, 16)
          if not cp then return nil, "bad unicode escape" end
          out[#out + 1] = codepointToUtf8(cp)
          pos = pos + 4
        else
          return nil, "bad escape"
        end
        pos = pos + 1
      else
        local s = pos
        while pos <= len do
          local nb = str:byte(pos)
          if nb == 34 or nb == 92 then break end
          pos = pos + 1
        end
        out[#out + 1] = str:sub(s, pos - 1)
      end
    end
    return nil, "unterminated string"
  end

  local function parseNumber()
    local s = pos
    if str:byte(pos) == 45 then pos = pos + 1 end
    while pos <= len do
      local b = str:byte(pos)
      if b >= 48 and b <= 57 then pos = pos + 1 else break end
    end
    if pos <= len and str:byte(pos) == 46 then
      pos = pos + 1
      while pos <= len do
        local b = str:byte(pos)
        if b >= 48 and b <= 57 then pos = pos + 1 else break end
      end
    end
    if pos <= len then
      local b = str:byte(pos)
      if b == 101 or b == 69 then
        pos = pos + 1
        local sb = str:byte(pos)
        if sb == 43 or sb == 45 then pos = pos + 1 end
        while pos <= len do
          local nb = str:byte(pos)
          if nb >= 48 and nb <= 57 then pos = pos + 1 else break end
        end
      end
    end
    local num = tonumber(str:sub(s, pos - 1))
    if not num then return nil, "invalid number" end
    return num
  end

  local function parseArray()
    pos = pos + 1
    local arr = {}
    skipWs()
    if str:byte(pos) == 93 then
      pos = pos + 1
      return arr
    end
    while true do
      skipWs()
      local val, err = parseValue()
      if err then return nil, err end
      arr[#arr + 1] = val
      skipWs()
      local b = str:byte(pos)
      if b == 44 then
        pos = pos + 1
      elseif b == 93 then
        pos = pos + 1
        return arr
      else
        return nil, "expected ',' or ']'"
      end
    end
  end

  local function parseObject()
    pos = pos + 1
    local obj = {}
    skipWs()
    if str:byte(pos) == 125 then
      pos = pos + 1
      return obj
    end
    while true do
      skipWs()
      if str:byte(pos) ~= 34 then return nil, "expected string key" end
      local key, err = parseString()
      if err then return nil, err end
      skipWs()
      if str:byte(pos) ~= 58 then return nil, "expected ':'" end
      pos = pos + 1
      skipWs()
      local val
      val, err = parseValue()
      if err then return nil, err end
      obj[key] = val
      skipWs()
      local b = str:byte(pos)
      if b == 44 then
        pos = pos + 1
      elseif b == 125 then
        pos = pos + 1
        return obj
      else
        return nil, "expected ',' or '}'"
      end
    end
  end

  parseValue = function()
    skipWs()
    local b = str:byte(pos)
    if not b then return nil, "unexpected EOF" end
    if b == 34 then return parseString()
    elseif b == 123 then return parseObject()
    elseif b == 91 then return parseArray()
    elseif b == 116 and str:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
    elseif b == 102 and str:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
    elseif b == 110 and str:sub(pos, pos + 3) == "null" then pos = pos + 4; return nil
    elseif b == 45 or (b >= 48 and b <= 57) then return parseNumber()
    end
    return nil, "unexpected token at " .. pos
  end

  local val, err = parseValue()
  if err then return nil, err end
  return val
end

-- =============================================================================
-- CONFIG NORMALIZATION & PER-ACCOUNT JSON STORAGE
-- =============================================================================
local function normalizeCfg()
  if not ROLE_INDEX[Cfg.Role] then Cfg.Role = "acc1" end
  if not UWS_SOURCE_INDEX[Cfg.UwsSource] then Cfg.UwsSource = "vend_pull" end
  if not UWS_LOC_INDEX[Cfg.UwsLocation] then Cfg.UwsLocation = "same" end

  Cfg.SeedID            = math.max(0, toint(Cfg.SeedID))
  Cfg.MagBG             = math.max(0, toint(Cfg.MagBG))
  Cfg.PlantY            = clamp(toint(Cfg.PlantY), 0, 210)
  Cfg.TotalPTHT         = math.max(0, toint(Cfg.TotalPTHT))
  Cfg.StartCount        = math.max(0, toint(Cfg.StartCount))
  Cfg.MissTree          = clamp(toint(Cfg.MissTree), 0, 20000)
  Cfg.Acc2StartPct      = clamp(toint(Cfg.Acc2StartPct), 50, 100)

  Cfg.UwsWorld          = tostring(Cfg.UwsWorld or ""):gsub("%s+", ""):upper()
  Cfg.VendX             = clamp(toint(Cfg.VendX), 0, 210)
  Cfg.VendY             = clamp(toint(Cfg.VendY), 0, 210)
  Cfg.MinUwsTrigger     = clamp(toint(Cfg.MinUwsTrigger), 1, 250)
  Cfg.TakeDelayMs       = clamp(toint(Cfg.TakeDelayMs), 100, 15000)
  Cfg.UwsBuyAmount      = clamp(toint(Cfg.UwsBuyAmount), 1, 250)

  Cfg.DelayPlantMs      = clamp(toint(Cfg.DelayPlantMs), 10, 5000)
  Cfg.DelayHarvestMs    = clamp(toint(Cfg.DelayHarvestMs), 20, 5000)
  Cfg.DelayPathMs       = clamp(toint(Cfg.DelayPathMs), 10, 5000)
  Cfg.DelayLongPathMs   = clamp(toint(Cfg.DelayLongPathMs), 20, 5000)
  Cfg.DelayBeforeUwsMs  = clamp(toint(Cfg.DelayBeforeUwsMs), 0, 30000)
  Cfg.DelayAfterUwsMs   = clamp(toint(Cfg.DelayAfterUwsMs), 500, 60000)
  Cfg.DelayEnterWorldMs = clamp(toint(Cfg.DelayEnterWorldMs), 2000, 30000)

  Cfg.StatusWebhookUrl  = tostring(Cfg.StatusWebhookUrl or ""):gsub("%s+", "")
  Cfg.EventWebhookUrl   = tostring(Cfg.EventWebhookUrl or ""):gsub("%s+", "")
  Cfg.DiscordID         = tostring(Cfg.DiscordID or ""):gsub("%D", "")
  Cfg.WebhookEveryCycles = clamp(toint(Cfg.WebhookEveryCycles), 1, 100)
end

local function mergeConfig(tbl)
  if type(tbl) ~= "table" then return end
  for _, k in ipairs(CFG_KEYS) do
    local v = tbl[k]
    local d = Defaults[k]
    if v ~= nil then
      if type(d) == "boolean" then
        Cfg[k] = (v == true or v == 1 or v == "true")
      elseif type(d) == "number" then
        local n = tonumber(v)
        if n then Cfg[k] = math.floor(n) end
      elseif type(d) == "string" then
        Cfg[k] = tostring(v)
      end
    end
  end
end

function Store.cfgName(uid)     return APP.prefix .. "cfg_" .. tostring(uid) end
function Store.defaultName()    return APP.prefix .. "cfg_default" end
function Store.whName(uid)      return APP.prefix .. "wh_" .. tostring(uid) end

function Store.applyState(st)
  if type(st) ~= "table" then return end
  if type(st.cheaterExp) == "number" and st.cheaterExp > 1000000000 then
    S.cheaterExp = math.floor(st.cheaterExp)
  end
  if type(st.buffExp) == "table" then
    S.buffExp = {}
    for k, v in pairs(st.buffExp) do
      local id, ts = tonumber(k), tonumber(v)
      if id and ts and ts > 1000000000 then
        S.buffExp[math.floor(id)] = math.floor(ts)
      end
    end
  end
end

function Store.buildPayload(uid, includeState)
  local cfgTbl = {}
  for _, k in ipairs(CFG_KEYS) do cfgTbl[k] = Cfg[k] end
  local doc = {
    schema  = 1,
    script  = APP.name,
    version = APP.version,
    userID  = tostring(uid or "0"),
    config  = cfgTbl,
  }
  if includeState then
    local buffMap = {}
    for id, ts in pairs(S.buffExp) do
      if type(ts) == "number" and ts > 1000000000 then
        buffMap[tostring(id)] = math.floor(ts)
      end
    end
    doc.state = {
      cheaterExp = (type(S.cheaterExp) == "number" and S.cheaterExp > 1000000000) and math.floor(S.cheaterExp) or 0,
      buffExp    = buffMap,
    }
  end
  return Json.encode(doc, true)
end

function Store.markDirty(delayMs)
  S.dirtySaveAt = nowMs() + (delayMs or 600)
end

function Store.saveStatusMsgID(id)
  S.statusMsgID = tostring(id or "")
  if HAS_STORAGE and S.userID ~= "0" and S.userID ~= "-1" then
    if S.statusMsgID == "" then
      pcall(DeleteTextFile, Store.whName(S.userID))
    else
      pcall(SaveTextFile, Store.whName(S.userID), S.statusMsgID)
    end
  end
end

function Store.loadProfile(uid)
  uid = tostring(uid or "0")
  S.loadedUID = uid
  S.cheaterExp = 0
  S.buffExp = {}
  mergeConfig(Defaults)

  if not HAS_STORAGE then
    S.profileLabel = "memory (no storage API)"
    normalizeCfg()
    return
  end

  local defRaw = LoadTextFile(Store.defaultName())
  if defRaw and defRaw ~= "" then
    local ok, doc = pcall(Json.decode, defRaw)
    if ok and type(doc) == "table" and type(doc.config) == "table" then
      mergeConfig(doc.config)
    end
  end

  if uid ~= "0" and uid ~= "-1" then
    local raw = LoadTextFile(Store.cfgName(uid))
    if raw and raw ~= "" then
      local ok, doc = pcall(Json.decode, raw)
      if ok and type(doc) == "table" and type(doc.config) == "table" then
        mergeConfig(doc.config)
        Store.applyState(doc.state)
        S.profileLabel = Store.cfgName(uid)
      else
        S.profileLabel = "default (bad json)"
      end
    else
      S.profileLabel = Store.cfgName(uid) .. " (new)"
    end

    local savedMsg = LoadTextFile(Store.whName(uid))
    if savedMsg and savedMsg:match("^%s*(%d+)%s*$") then
      S.statusMsgID = savedMsg:match("^%s*(%d+)%s*$")
    else
      S.statusMsgID = ""
    end
  else
    S.profileLabel = "guest"
    S.statusMsgID = ""
  end

  normalizeCfg()
  S.dirtySaveAt = nil
end

function Store.saveProfile(quiet)
  if not HAS_STORAGE or S.userID == "0" or S.userID == "-1" then
    if not quiet then say("`4Cannot save profile: storage unavailable or guest UID") end
    return false
  end
  local ok = pcall(SaveTextFile, Store.cfgName(S.userID), Store.buildPayload(S.userID, true))
  if ok then
    S.dirtySaveAt = nil
    S.profileLabel = Store.cfgName(S.userID)
    if not quiet then say("`2Saved " .. S.profileLabel) end
    return true
  end
  if not quiet then say("`4Failed to save " .. Store.cfgName(S.userID)) end
  return false
end

function Store.saveDefault(quiet)
  if not HAS_STORAGE then return false end
  local ok = pcall(SaveTextFile, Store.defaultName(), Store.buildPayload("default", false))
  if ok and not quiet then say("`2Saved default template (" .. Store.defaultName() .. ")") end
  return ok
end

function Store.resetProfile()
  mergeConfig(Defaults)
  normalizeCfg()
  S.cheaterExp = 0
  S.buffExp = {}
  if HAS_STORAGE and S.userID ~= "0" and S.userID ~= "-1" then
    pcall(DeleteTextFile, Store.cfgName(S.userID))
  end
  Store.saveStatusMsgID("")
  S.dirtySaveAt = nil
  say("`9Profile reset to defaults")
end

function Store.flushIfDue(force)
  if not S.dirtySaveAt then return end
  if force or nowMs() >= S.dirtySaveAt then
    Store.saveProfile(true)
  end
end

-- =============================================================================
-- DISCORD DUAL WEBHOOKS (Acc 1 Only | Status Live PATCH + Compact Event POST)
-- =============================================================================
local EMOJI = {
  arroz       = "<:arroz:1586024787363369010>",
  builder     = "<:builder:1586025169011605695>",
  checkmark   = "<:checkmark:1586025254256640120>",
  clover      = "<:clover:1586025772823482498>",
  consumable  = "<:consumable:1586031299074855093>",
  gems        = "<:gems:1586025599112319128>",
  load        = "<:load:1586025876636573909>",
  magplant    = "<:magplant:1586025803588833292>",
  pass        = "<:pass:1586149505047208100>",
  profile     = "<:profile:1586025371260817438>",
  profiles    = "<:profiles:1586025305133420658>",
  song        = "<:song:1586025953853706260>",
  timer       = "<:timer:1586025043526287550>",
  uws         = "<:uws:1586084965018243092>",
  warn        = "<:warn:1586025567419900074>",
  wrench      = "<:wrench:1586025917396811968>",
}

local EVENT_ICONS = {
  ["PTHT DONE"]        = EMOJI.checkmark,
  ["CYCLE DONE"]       = EMOJI.uws,
  ["MAGPLANT EMPTY"]   = EMOJI.magplant,
  ["UWS EMPTY"]        = EMOJI.uws,
  ["TAKE UWS OK"]      = EMOJI.uws,
  ["TAKE UWS FAILED"]  = EMOJI.warn,
  ["DISCONNECTED"]     = EMOJI.load,
  ["RECONNECTED"]      = EMOJI.checkmark,
  ["CHEATS DISABLED"]  = EMOJI.warn,
  ["SCRIPT STARTED"]   = EMOJI.builder,
  ["SCRIPT STOPPED"]   = EMOJI.warn,
  ["TEST ALERT"]       = EMOJI.wrench,
}

local EVENT_PING = {
  ["PTHT DONE"]        = true,
  ["MAGPLANT EMPTY"]   = true,
  ["UWS EMPTY"]        = true,
  ["TAKE UWS FAILED"]  = true,
  ["DISCONNECTED"]     = true,
  ["CHEATS DISABLED"]  = true,
}

local DOT     = " \u{00B7} "
local BUL_ON  = "\u{25CF}"
local BUL_OFF = "\u{25CB}"

function WH.magGauge(idx, total)
  idx = math.max(0, toint(idx))
  total = math.max(0, toint(total))
  if total == 0 then return "0/0" end
  if total <= 8 then
    local filled = clamp(idx, 0, total)
    return string.rep(BUL_ON, filled) .. string.rep(BUL_OFF, total - filled) .. " " .. idx .. "/" .. total
  end
  return idx .. "/" .. total
end

function WH.consChip(icon, label, enabled, qty, expTs)
  if not enabled then
    return icon .. " " .. label .. " `OFF`"
  end
  local n = math.max(0, toint(qty))
  local out = icon .. " " .. label .. " `" .. n .. "`"
  if type(expTs) == "number" and expTs > nowSec() then
    out = out .. " (<t:" .. math.floor(expTs) .. ":R>)"
  end
  return out
end

function WH.quoteLines(text)
  local s = tostring(text or "")
  if s == "" then return "" end
  return "> " .. s:gsub("\n", "\n> ")
end

function WH.statusStyle()
  if S.pausedMagEmpty then
    return 15774258, EMOJI.magplant, "PAUSED (MAG EMPTY)"
  end
  if not S.running then
    if S.startTime == 0 and S.phase == "Idle" then
      return 5793266, EMOJI.builder, "IDLE"
    end
    return 15548997, EMOJI.warn, "STOPPED"
  end
  if S.phase:find("^Reconnect") then
    return 15774258, EMOJI.load, "RECONNECTING"
  end
  if S.takingUws then
    return 15774258, EMOJI.load, "TAKE UWS"
  end
  return 5763719, EMOJI.checkmark, "RUNNING"
end

function WH.cheaterStampText(now)
  if type(S.cheaterExp) == "number" and S.cheaterExp > 1000000000 then
    if S.cheaterExp > now then
      return EMOJI.pass .. " Cheater <t:" .. math.floor(S.cheaterExp) .. ":R>"
    else
      return EMOJI.pass .. " Cheater `EXPIRED` " .. EMOJI.warn
    end
  end
  return EMOJI.pass .. " Cheater `Unknown` (/status)"
end

function WH.sendStatus(forceNew, syncVerbose, reasonText)
  if Cfg.Role ~= "acc1" then
    if syncVerbose then say("`9Webhook hanya aktif untuk Acc 1 (Main)") end
    return false
  end
  local rawUrl = tostring(Cfg.StatusWebhookUrl or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if not Cfg.EnableWebhook or rawUrl == "" then
    if syncVerbose then say("`4Status Webhook is disabled or URL is empty") end
    return false
  end
  if type(MakeRequest) ~= "function" then
    if syncVerbose then say("`4MakeRequest API unavailable") end
    return false
  end

  if S.statusMsgID == "" and HAS_STORAGE and S.userID ~= "0" and S.userID ~= "-1" then
    local saved = LoadTextFile(Store.whName(S.userID))
    if saved and saved:match("^%s*(%d+)%s*$") then
      S.statusMsgID = saved:match("^%s*(%d+)%s*$")
    end
  end

  local now = nowSec()
  local rt = S.startTime > 0 and (now - S.startTime) or 0
  local gems = getGems(true)
  local uws = invCount(UWS_ID, true)
  local wn = (S.sessionWorld ~= "" and S.sessionWorld) or (worldInfo(false) and worldInfo(false).name or "Lobby")
  local cycleText = (Cfg.TotalPTHT > 0) and (S.cycles .. "/" .. Cfg.TotalPTHT) or (S.cycles .. "/∞")
  local avg = avgCycleSec()
  local avgStr = avg > 0 and fmtTime(avg) or "--"
  local color, statusIcon, statusLabel = WH.statusStyle()

  local hasUnix = (os and type(os.time) == "function" and now > 1000000000)
  local subline
  if hasUnix and S.startTime > 1000000000 then
    subline = "-# Started <t:" .. S.startTime .. ":R>" .. DOT .. "Live PATCH every " .. Cfg.WebhookEveryCycles .. " cycle" .. (Cfg.WebhookEveryCycles > 1 and "s" or "")
  else
    subline = "-# Live PATCH every " .. Cfg.WebhookEveryCycles .. " cycle" .. (Cfg.WebhookEveryCycles > 1 and "s" or "")
  end

  local mg = WH.magGauge(S.magIdx, #S.mags)
  local desc = subline .. "\n\n"
    .. "> " .. EMOJI.uws .. " **" .. cycleText .. "** `ETA " .. etaText() .. "`" .. DOT
    .. EMOJI.gems .. " **" .. fmtNum(gems) .. "** `Avg " .. avgStr .. "`\n"
    .. "> " .. EMOJI.magplant .. " **" .. mg .. "**" .. DOT
    .. EMOJI.profiles .. " **2 Acc Vertical MRAY** `Acc 2 @ " .. Cfg.Acc2StartPct .. "%`"

  local srcShort = (Cfg.UwsSource == "drop" and "Drop") or (Cfg.UwsSource == "vend_pull" and "Vend Pull") or "Vend Buy"
  local locShort = (Cfg.UwsLocation == "same") and "SAME" or (Cfg.UwsWorld ~= "" and Cfg.UwsWorld or "UNSET")
  local takeLine = Cfg.EnableTakeUws and ("Auto " .. srcShort .. DOT .. "`" .. locShort .. "`") or "`Disabled`"

  local consLine =
    WH.consChip(EMOJI.clover, "Clover", Cfg.ConsumeClover, invCount(CLOVER_ID), S.buffExp[CLOVER_ID]) .. DOT ..
    WH.consChip(EMOJI.song, "Song", Cfg.ConsumeSongpyeon, invCount(SONG_ID), S.buffExp[SONG_ID]) .. DOT ..
    WH.consChip(EMOJI.arroz, "Arroz", Cfg.ConsumeArroz, invCount(ARROZ_ID), S.buffExp[ARROZ_ID])

  local engineLine =
    "**Vertical " .. (Cfg.UseMRAY and "MRAY" or "Step 1") .. "**" .. DOT ..
    "2-Pass Harvest" .. DOT ..
    "Manual Remote" .. DOT ..
    "Auto Respawn `" .. (Cfg.AutoRespawn and "ON" or "OFF") .. "`\n" ..
    WH.cheaterStampText(now)

  local titleSuffix = reasonText and tostring(reasonText) or S.phase
  local embed = {
    author = { name = APP.name .. DOT .. APP.author },
    title = statusIcon .. " " .. wn .. DOT .. titleSuffix,
    description = desc,
    color = color,
    fields = {
      { name = EMOJI.profile .. " Account",       value = "**" .. S.name .. "**\nUID `" .. S.userID .. "`" .. DOT .. "Acc 1 Main", inline = true },
      { name = EMOJI.magplant .. " Magplant",     value = "`" .. mg .. "`\nBG `" .. Cfg.MagBG .. "`" .. DOT .. "Seed `" .. Cfg.SeedID .. "`", inline = true },
      { name = EMOJI.timer .. " Runtime",         value = "`" .. fmtTime(rt) .. "`\n" .. statusLabel, inline = true },
      { name = EMOJI.uws .. " UWS & Take UWS",    value = EMOJI.uws .. " `" .. fmtNum(uws) .. " pcs`\n" .. takeLine, inline = true },
      { name = EMOJI.consumable .. " Consumables", value = consLine, inline = true },
      { name = EMOJI.wrench .. " Engine & Cheater", value = engineLine, inline = false },
    },
    footer = {
      text = APP.name .. " v" .. APP.version .. DOT .. "Live PATCH (Every " .. Cfg.WebhookEveryCycles .. " Cycle)",
    },
  }
  local iso = utcIsoNow()
  if iso then embed.timestamp = iso end
  embed.image = { url = WEBHOOK_IMAGE_URL }
  embed.thumbnail = { url = WEBHOOK_THUMB_URL }

  local patchPayload = Json.encode({ embeds = { embed } }, false)
  local postPayload  = Json.encode({
    username   = WEBHOOK_USERNAME,
    avatar_url = WEBHOOK_AVATAR_URL,
    embeds     = { embed },
  }, false)

  local baseUrl = rawUrl:gsub("%?.*$", ""):gsub("/+$", "")
  local msgID = tostring(S.statusMsgID or "")
  local whFile = Store.whName(S.userID)
  local forceNewBool = (forceNew == true)
  local canSave = (HAS_STORAGE and S.userID ~= "0" and S.userID ~= "-1")

  if not syncVerbose and HAS_RUNTHREAD then
    local queued = RunThread(function()
      local hdr = {
        ["Content-Type"] = "application/json",
        ["User-Agent"]   = "Mozilla/5.0",
      }
      if msgID ~= "" and not forceNewBool then
        local ok, r = pcall(MakeRequest, baseUrl .. "/messages/" .. msgID, "PATCH", hdr, patchPayload, 10000)
        if ok and r and not r.error and (tonumber(r.status) or 0) >= 200 and (tonumber(r.status) or 0) < 300 then
          return
        end
        if ok and r and tonumber(r.status) == 404 then
          msgID = ""
        else
          return
        end
      end
      local ok, r = pcall(MakeRequest, baseUrl .. "?wait=true", "POST", hdr, postPayload, 10000)
      if ok and r and not r.error and (tonumber(r.status) or 0) >= 200 and (tonumber(r.status) or 0) < 300 and r.content then
        local id = r.content:match('"id"%s*:%s*"(%d+)"')
        if id and canSave then
          pcall(SaveTextFile, whFile, id)
        end
      end
    end, "PTHT WH Status")
    if queued then return true end
  end

  local headers = {
    ["Content-Type"] = "application/json",
    ["User-Agent"]   = "Mozilla/5.0",
  }
  if msgID ~= "" and not forceNewBool then
    local ok, r = pcall(MakeRequest, baseUrl .. "/messages/" .. msgID, "PATCH", headers, patchPayload, 10000)
    if ok and r and not r.error and (tonumber(r.status) or 0) >= 200 and (tonumber(r.status) or 0) < 300 then
      return true
    end
    if ok and r and tonumber(r.status) == 404 then
      Store.saveStatusMsgID("")
    else
      if syncVerbose then
        say("`4Status PATCH failed: status=" .. tostring(ok and r and r.status or "err"))
      end
      return false
    end
  end

  local ok, r = pcall(MakeRequest, baseUrl .. "?wait=true", "POST", headers, postPayload, 10000)
  if ok and r and not r.error and (tonumber(r.status) or 0) >= 200 and (tonumber(r.status) or 0) < 300 and r.content then
    local id = r.content:match('"id"%s*:%s*"(%d+)"')
    if id then Store.saveStatusMsgID(id) end
    return true
  end
  if syncVerbose then
    say("`4Status POST failed: status=" .. tostring(ok and r and r.status or "err"))
  end
  return false
end

-- Event Webhook (Compact POST: NO embed.image and NO embed.thumbnail)
function WH.sendEvent(title, desc, color, syncVerbose)
  if Cfg.Role ~= "acc1" then
    if syncVerbose then say("`9Webhook hanya aktif untuk Acc 1 (Main)") end
    return false
  end
  local url = tostring(Cfg.EventWebhookUrl or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if url == "" then
    url = tostring(Cfg.StatusWebhookUrl or ""):gsub("^%s+", ""):gsub("%s+$", "")
  end
  if not Cfg.EnableWebhook or url == "" then
    if syncVerbose then say("`4Event Webhook is disabled or URL is empty") end
    return false
  end
  if type(MakeRequest) ~= "function" then
    if syncVerbose then say("`4MakeRequest API unavailable") end
    return false
  end

  local did = tostring(Cfg.DiscordID or ""):gsub("%D", "")
  local titleStr = tostring(title or "EVENT")
  local isAlert = (EVENT_PING[titleStr] == true)
  local mention = (did ~= "" and isAlert) and ("<@" .. did .. ">") or ""
  local icon = EVENT_ICONS[titleStr] or EMOJI.warn
  local wn = (S.sessionWorld ~= "" and S.sessionWorld) or (worldInfo(false) and worldInfo(false).name or "Lobby")

  local embed = {
    author = { name = APP.name .. DOT .. (isAlert and "Event Alert" or "Event Log") },
    title = icon .. " " .. titleStr,
    description = WH.quoteLines(desc),
    color = tonumber(color) or 15774258,
    fields = {
      { name = EMOJI.profile .. " Account", value = "**" .. S.name .. "** (`" .. S.userID .. "`)", inline = true },
      { name = EMOJI.magplant .. " World",  value = "`" .. wn .. "`" .. DOT .. "Phase: " .. S.phase, inline = true },
    },
    footer = {
      text = "Made by " .. APP.author .. DOT .. APP.name .. " v" .. APP.version,
    },
  }
  local iso = utcIsoNow()
  if iso then embed.timestamp = iso end

  local payloadTbl = {
    username   = WEBHOOK_USERNAME,
    avatar_url = WEBHOOK_AVATAR_URL,
    embeds     = { embed },
  }
  if mention ~= "" then payloadTbl.content = mention end
  local body = Json.encode(payloadTbl, false)

  if not syncVerbose and HAS_RUNTHREAD then
    local queued = RunThread(function()
      local hdr = {
        ["Content-Type"] = "application/json",
        ["User-Agent"]   = "Mozilla/5.0",
      }
      pcall(MakeRequest, url, "POST", hdr, body, 10000)
    end, "PTHT WH Event")
    if queued then return true end
  end

  local headers = {
    ["Content-Type"] = "application/json",
    ["User-Agent"]   = "Mozilla/5.0",
  }
  local ok, r = pcall(MakeRequest, url, "POST", headers, body, 10000)
  if ok and r and not r.error and (tonumber(r.status) or 0) >= 200 and (tonumber(r.status) or 0) < 300 then
    return true
  end
  if syncVerbose then
    say("`4Event POST failed: status=" .. tostring(ok and r and r.status or "err"))
  end
  return false
end

-- =============================================================================
-- CHEATS & CONSUMABLES (Manual Remote ONLY: check_autoremote|0)
-- =============================================================================
local function buyCheats()
  if not Cfg.AutoBuyCheats then return false end
  suppressProfile(3500)
  SendPacket(2, "action|dialog_return\ndialog_name|buycheat\ndialog_name|cheats\nbuttonClicked|1\n")
  return true
end

local function applyCheats()
  if not S.running then return end
  S.cheatsApplied = true
  suppressProfile(3500)
  SendPacket(2, "action|dialog_return\ndialog_name|cheats\n" ..
    "check_autofarm|0\ncheck_bfg|0\n" ..
    "check_autobuff|" .. (Cfg.AutoBuff and 1 or 0) .. "\n" ..
    "check_autoremote|0\n" ..
    "check_gems|" .. (Cfg.NoGemsDrop and 1 or 0) .. "\n" ..
    "check_lonely|0\ncheck_ignoreo|0\ncheck_ignoref|0")
end

local function ensureCheats()
  if S.needBuyCheats then
    S.needBuyCheats = false
    buyCheats()
    sleepWait(600, true)
    S.cheatsApplied = false
  end
  if not S.cheatsApplied then
    applyCheats()
    sleepWait(250, true)
  end
end

local function checkStatusBuffs()
  if not inWorld() then return end
  S.lastStatusChk = nowSec()
  suppressProfile(2500)
  SendPacket(2, "action|input\n|text|/status")
end

local function consumeBuffsIfNeeded()
  if Cfg.Role ~= "acc1" or not S.running or not inWorld() then return end
  local mx, my = myPos()
  if not mx then return end
  local now = nowSec()
  for _, c in ipairs(CONS) do
    if Cfg[c.key] then
      local exp = tonumber(S.buffExp[c.id]) or 0
      if (not Cfg.AutoBuff or exp <= now) and invCount(c.id, true) > 0 then
        rawPkt({
          type  = 3,
          flags = 32,
          value = c.id,
          x     = mx * 32,
          y     = my * 32,
          px    = mx,
          py    = my,
        })
        sleepWait(250, true)
      end
    end
  end
end

-- =============================================================================
-- WORLD SCANNER, AUTO-DETECT & VERTICAL MRAY SEQUENCES
-- =============================================================================
local function scanMagplants(bg)
  local w = worldInfo(true)
  if not w then return {} end
  local list = {}
  local step = 50
  for cy = 0, w.height - 1, step do
    for cx = 0, w.width - 1, step do
      local cw = math.min(step, w.width - cx)
      local ch = math.min(step, w.height - cy)
      local ok, tiles = pcall(Client.GetTiles, cx, cy, cw, ch)
      if ok and type(tiles) == "table" then
        for _, t in ipairs(tiles) do
          if t.fg == MAGPLANT_ID and t.bg == bg then
            list[#list + 1] = { x = t.x, y = t.y }
          end
        end
      end
      Sleep(0)
    end
  end
  table.sort(list, function(a, b)
    if a.y ~= b.y then return a.y < b.y end
    return a.x < b.x
  end)
  return list
end

local function tileAt(x, y)
  local ok, t = pcall(GetTile, x, y)
  if ok and type(t) == "table" then return t end
  return nil
end

local function buildSequences(w, stepX, startY, plantY, plantX)
  local farmSlots = {}
  local plantSeq  = {}
  local harvestSeq = {}

  -- Build farm slot map (every MRAY/step column)
  for x = 0, plantX, stepX do
    for y = startY, plantY, 2 do
      local cur = tileAt(x, y)
      local below = tileAt(x, y + 1)
      local fg = (cur and cur.fg) or -1
      local gfg = (below and below.fg) or -1
      if gfg ~= 0 and (fg == 0 or fg == Cfg.SeedID) then
        farmSlots[#farmSlots + 1] = { x = x, y = y }
      end
    end
  end

  -- Build vertical zig-zag plant sequence:
  -- Acc 1: L -> R (0 -> plantX) | Acc 2: R -> L (plantX -> 0)
  local isAcc1 = (Cfg.Role == "acc1")
  local pStart = isAcc1 and 0 or plantX
  local pEnd   = isAcc1 and plantX or 0
  local pStep  = isAcc1 and stepX or -stepX
  local bandToggle = 0

  for x = pStart, pEnd, pStep do
    local goDown = (bandToggle % 2 == 0)
    bandToggle = bandToggle + 1
    if not isAcc1 then goDown = not goDown end
    local y1, y2, yStep
    if goDown then
      y1, y2, yStep = startY, plantY, 2
    else
      y1, y2, yStep = plantY, startY, -2
    end
    for y = y1, y2, yStep do
      local below = tileAt(x, y + 1)
      if below and below.fg ~= 0 then
        plantSeq[#plantSeq + 1] = { x = x, y = y }
      end
    end
  end

  -- Build 2-pass vertical harvest sequence R -> L (Acc 1 only)
  for x = plantX, 0, -stepX do
    for _ = 1, 2 do
      for y = plantY, startY, -2 do
        local below = tileAt(x, y + 1)
        if below and below.fg ~= 0 then
          harvestSeq[#harvestSeq + 1] = { x = x, y = y }
        end
      end
    end
  end

  return farmSlots, plantSeq, harvestSeq
end

local function detectWorldLayout(autoSeed)
  local w = worldInfo(true)
  if not w then
    say("`4Join a world first")
    return false
  end
  S.worldW = w.width
  S.worldH = w.height

  -- Resolve step & rightmost column
  local stepX = Cfg.UseMRAY and 10 or 1
  local plantX = math.max(0, w.width - stepX)

  -- Resolve PlantY (0 = auto scan bottom-most platform row)
  local plantY = Cfg.PlantY
  if plantY <= 0 or plantY >= w.height - 1 then
    local foundY = w.height - 2
    local sampleX = math.min(20, w.width - 1)
    for y = w.height - 2, 1, -1 do
      local cur = tileAt(sampleX, y)
      local below = tileAt(sampleX, y + 1)
      if cur and below and below.fg ~= 0 and (cur.fg == 0 or cur.fg == Cfg.SeedID) then
        foundY = y
        break
      end
    end
    plantY = foundY
  end

  -- Parity check against reference tile
  local refX = math.min(20, w.width - 1)
  local refY = (plantY % 2 == 0) and math.min(20, w.height - 1) or math.min(21, w.height - 1)
  local refTile = tileAt(refX, refY)
  if refTile and refTile.fg ~= 0 and refTile.fg ~= Cfg.SeedID and plantY > 0 then
    plantY = plantY - 1
  end

  local startY = (plantY % 2 == 0) and 0 or 1

  -- Optional auto-detect SeedID from world trees
  if autoSeed or Cfg.SeedID <= 0 then
    local counts = {}
    for x = 0, w.width - 1, math.max(1, stepX) do
      for y = startY, plantY, 2 do
        local t = tileAt(x, y)
        local b = tileAt(x, y + 1)
        if t and b and b.fg ~= 0 and t.fg > 0 then
          counts[t.fg] = (counts[t.fg] or 0) + 1
        end
      end
    end
    local bestId, bestCnt = Cfg.SeedID, 0
    for id, cnt in pairs(counts) do
      if cnt > bestCnt then bestId, bestCnt = id, cnt end
    end
    if bestCnt > 0 and bestId > 0 then
      Cfg.SeedID = bestId
      Store.markDirty(300)
    end
  end

  S.plantY = plantY
  S.startY = startY
  S.plantX = plantX
  S.farmSlots, S.plantSeq, S.harvestSeq = buildSequences(w, stepX, startY, plantY, plantX)
  S.totalSlots = #S.farmSlots

  S.mags = scanMagplants(Cfg.MagBG)
  if S.magIdx < 1 or S.magIdx > #S.mags then S.magIdx = 1 end

  say(string.format("`2Detect OK: %dx%d | PlantY=%d (%s) | Seed=%d | Slots=%d | Mags=%d",
    w.width, w.height, plantY, (startY == 0 and "even" or "odd"), Cfg.SeedID, S.totalSlots, #S.mags))
  return true
end

local function scanWorldMetrics()
  local empty, grow, ready = 0, 0, 0
  for _, pos in ipairs(S.farmSlots) do
    local t = tileAt(pos.x, pos.y)
    local fg = (t and t.fg) or -1
    if fg == 0 then
      empty = empty + 1
    elseif fg == Cfg.SeedID then
      local prog = (t and t.extra and t.extra.progress) or 0
      if prog >= 1 then
        ready = ready + 1
      else
        grow = grow + 1
      end
    end
  end
  S.emptyCount = empty
  S.growCount  = grow
  S.readyCount = ready
  return empty, grow, ready
end

-- =============================================================================
-- MANUAL MAGPLANT REMOTE PICKER (100% Manual, Hybrid Empty Detection)
-- =============================================================================
local function takeMagRemote()
  if #S.mags == 0 then
    S.mags = scanMagplants(Cfg.MagBG)
    if #S.mags == 0 then
      say("`4No Magplants found for BG " .. Cfg.MagBG)
      return false
    end
  end
  local mp = S.mags[S.magIdx]
  if not mp then
    S.magIdx = 1
    mp = S.mags[1]
  end

  S.remoteGot = false
  S.takingRemote = true
  S.magEmpty = false
  S.phase = string.format("Remote Mag #%d/%d", S.magIdx, #S.mags)

  local standY = math.max(0, mp.y - 1)
  if not tPath(mp.x, standY, Cfg.DelayPathMs, false) then
    S.takingRemote = false
    return false
  end
  sleepWait(200, true)
  rawPkt({
    type  = 3,
    flags = 32,
    value = 32,
    px    = mp.x,
    py    = mp.y,
    x     = mp.x * 32,
    y     = mp.y * 32,
  })
  sleepWait(250, true)
  SendPacket(2, "action|dialog_return\ndialog_name|magplant_edit\nx|" .. mp.x .. "|\ny|" .. mp.y .. "|\nbuttonClicked|getRemote\n\n")

  local t0 = nowMs()
  while S.running and not S.remoteGot and (nowMs() - t0) < 4000 do
    if not sleepWait(100, true) then break end
  end
  S.takingRemote = false
  if S.remoteGot then
    S.needRemote = false
    S.missedCount = 0
    return true
  end
  return false
end

local function rotateMagplant()
  if #S.mags == 0 then return false end
  S.magEmpty = false
  S.missedCount = 0
  S.emptyMagCount = S.emptyMagCount + 1

  if S.emptyMagCount >= #S.mags and Cfg.PauseAllMagEmpty then
    S.pausedMagEmpty = true
    S.phase = "Paused (All Mags Empty)"
    setProgress(0, "Paused: All Mags Empty")
    say("`4All " .. #S.mags .. " Magplants empty — paused!")
    if Cfg.Role == "acc1" and Cfg.AlertOnEmpty and not S.magAlertSent then
      S.magAlertSent = true
      WH.sendEvent("MAGPLANT EMPTY",
        "All **" .. #S.mags .. " Magplants** (BG `" .. Cfg.MagBG .. "`) are depleted.\nManual remote picker found no remaining stock. Bot paused.",
        15774258, false)
      WH.sendStatus(false, false, "Paused (Mag Empty)")
    end
    return false
  end

  S.magIdx = (S.magIdx < #S.mags) and (S.magIdx + 1) or 1
  S.needRemote = true
  say("`9Switching to Magplant #" .. S.magIdx .. "/" .. #S.mags)
  return takeMagRemote()
end

-- =============================================================================
-- TAKE UWS ROUTINE (Acc 1 Only | Drop / Vending Pull / Vending Buy)
-- =============================================================================
local function findNearestDroppedItem(itemId)
  local okMe, me = pcall(GetLocal)
  if not okMe or type(me) ~= "table" or not me.pos then return nil end
  local okObjs, objs = pcall(Client.GetObjects)
  if not okObjs or type(objs) ~= "table" then return nil end
  local best, bestDist = nil, math.huge
  local px, py = me.pos.x, me.pos.y
  for _, o in ipairs(objs) do
    if o.id == itemId and o.pos then
      local dx, dy = o.pos.x - px, o.pos.y - py
      local d = dx * dx + dy * dy
      if d < bestDist then
        bestDist = d
        best = o
      end
    end
  end
  return best
end

local function takeUwsRoutine(manualTest)
  if Cfg.Role ~= "acc1" then return false end
  if not manualTest and (not Cfg.EnableTakeUws or invCount(UWS_ID, true) >= Cfg.MinUwsTrigger) then
    return true
  end

  local before = invCount(UWS_ID, true)
  local homeWorld = S.sessionWorld
  local warped = false

  S.takingUws = true
  S.phase = "Take UWS"
  setProgress(0.3, "Taking UWS...")

  if Cfg.UwsLocation == "diff" then
    if Cfg.UwsWorld == "" then
      S.takingUws = false
      say("`4Take UWS: UWS World is empty!")
      return false
    end
    S.phase = "Warp -> " .. Cfg.UwsWorld
    if not joinWorld(Cfg.UwsWorld, Cfg.DelayEnterWorldMs) then
      S.takingUws = false
      if Cfg.AlertOnEmpty then
        WH.sendEvent("TAKE UWS FAILED", "Failed to enter UWS world `" .. Cfg.UwsWorld .. "`.", 15548997, false)
      end
      return false
    end
    warped = true
  end

  local okTake = false
  if Cfg.UwsSource == "drop" then
    local obj = findNearestDroppedItem(UWS_ID)
    if obj and obj.pos then
      local ox = math.floor(obj.pos.x / 32)
      local oy = math.floor(obj.pos.y / 32)
      S.phase = "Take UWS (Drop)"
      setProgress(0.6, "Collecting Dropped UWS...")
      if tPath(ox, oy, Cfg.TakeDelayMs, false) then
        if Cfg.DropToggleGhost then
          SendPacket(2, "action|input\n|text|/ghost")
          sleepWait(Cfg.TakeDelayMs, false)
          SendPacket(2, "action|input\n|text|/ghost")
          sleepWait(400, false)
        else
          sleepWait(Cfg.TakeDelayMs, false)
        end
        okTake = invCount(UWS_ID, true) > before
      end
    else
      say("`4Take UWS: No dropped UWS found in world!")
    end
  else
    local vx, vy = Cfg.VendX, Cfg.VendY
    S.phase = (Cfg.UwsSource == "vend_pull") and "Take UWS (Pull)" or "Take UWS (Buy)"
    setProgress(0.6, "Vending UWS (" .. vx .. ", " .. vy .. ")...")
    if tPath(vx, vy, 300, false) then
      rawPkt({ type = 3, flags = 32, value = 32, px = vx, py = vy, x = vx * 32, y = vy * 32 })
      sleepWait(250, false)
      if Cfg.UwsSource == "vend_pull" then
        SendPacket(2, "action|dialog_return\ndialog_name|vend_edit\nx|" .. vx .. "|\ny|" .. vy .. "|\nbuttonClicked|pullstock\n\n")
      else
        SendPacket(2, "action|dialog_return\ndialog_name|vend_buyconfirm|\nx|" .. vx .. "|\ny|" .. vy .. "|\nbuyamount|" .. Cfg.UwsBuyAmount .. "|\n")
      end
      sleepWait(Cfg.TakeDelayMs, false)
      okTake = invCount(UWS_ID, true) > before
    end
  end

  if warped and homeWorld ~= "" then
    S.phase = "Return -> " .. homeWorld
    setProgress(0.85, "Returning to " .. homeWorld .. "...")
    joinWorld(homeWorld, Cfg.DelayEnterWorldMs)
  end

  if S.running then
    setGhostFly(true)
    applyCheats()
    S.needRemote = true
  end

  S.takingUws = false
  local gained = math.max(0, invCount(UWS_ID, true) - before)
  if okTake and gained > 0 then
    S.uwsAlertSent = false
    say("`2Take UWS OK: +" .. gained .. " UWS")
    WH.sendEvent("TAKE UWS OK",
      "Refilled **+" .. gained .. " UWS** via `" .. Cfg.UwsSource .. "` (" ..
      ((Cfg.UwsLocation == "same") and "Same World" or Cfg.UwsWorld) .. ").\nReturned & re-taking Magplant remote.",
      5793266, false)
    return true
  end

  say("`4Take UWS failed or no stock remaining")
  if Cfg.AlertOnEmpty then
    WH.sendEvent("TAKE UWS FAILED",
      "Could not refill UWS via `" .. Cfg.UwsSource .. "` (" ..
      ((Cfg.UwsLocation == "same") and "Same World" or Cfg.UwsWorld) .. ").",
      15548997, false)
  end
  return false
end

-- =============================================================================
-- CORE PTHT ENGINE (Acc 1: PT+UWS+2-Pass HT | Acc 2: Chase-Overlap PT Only)
-- =============================================================================
local function missLimit()
  return Cfg.UseMRAY and math.floor(Cfg.MissTree / 10) or Cfg.MissTree
end

local function onCycleCompleted()
  local now = nowSec()
  local dur = (S.cycleStartAt > 0) and (now - S.cycleStartAt) or 0
  S.cycleStartAt = now
  recordCycleDuration(dur)

  S.cycles = S.cycles + 1
  local cycleText = (Cfg.TotalPTHT > 0) and (S.cycles .. "/" .. Cfg.TotalPTHT) or (S.cycles .. "/∞")
  say("`2Cycle " .. cycleText .. " done in " .. fmtTime(dur))

  if Cfg.Role == "acc1" and Cfg.EnableWebhook then
    if (S.cycles % Cfg.WebhookEveryCycles) == 0 then
      WH.sendStatus(false, false, "Cycle " .. cycleText .. " Done")
    end
    if Cfg.PostEventEveryCycle then
      local avgStr = avgCycleSec() > 0 and fmtTime(avgCycleSec()) or "--"
      WH.sendEvent("CYCLE DONE",
        "Cycle **" .. cycleText .. "** completed in `" .. fmtTime(dur) .. "` (Avg `" .. avgStr .. "`).\n" ..
        "UWS: `" .. invCount(UWS_ID, true) .. " pcs` · Gems: `" .. fmtNum(getGems(true)) .. "` · Mag: `" .. WH.magGauge(S.magIdx, #S.mags) .. "`",
        5793266, false)
    end
  end

  if Cfg.TotalPTHT > 0 and S.cycles >= Cfg.TotalPTHT then
    say("`2Target PTHT " .. S.cycles .. "x completed!")
    overlay("`2PTHT " .. S.cycles .. "x DONE!")
    if Cfg.Role == "acc1" and Cfg.AlertOnDone then
      WH.sendEvent("PTHT DONE",
        "Target **" .. S.cycles .. " / " .. Cfg.TotalPTHT .. " cycles** completed in `" .. S.sessionWorld .. "`.\n" ..
        "Runtime: `" .. fmtTime(now - S.startTime) .. "`" .. (Cfg.AutoExitOnDone and " · Exiting world." or ""),
        5763719, false)
      WH.sendStatus(false, false, "Target Done")
    end
    S.running = false
    setGhostFly(false)
    S.phase = "Done (" .. S.cycles .. "x)"
    setProgress(1, "Done: " .. S.cycles .. " cycles")
    if Cfg.AutoExitOnDone then
      exitWorld()
    end
  end
end

local function stepAcc1()
  if S.pausedMagEmpty then
    sleepWait(1000, true)
    return
  end
  ensureCheats()

  if S.lastStatusChk == 0 or (nowSec() - S.lastStatusChk) >= 300 then
    checkStatusBuffs()
  end

  if S.needRemote then
    if not takeMagRemote() then
      if S.magEmpty then rotateMagplant() end
      sleepWait(500, true)
      return
    end
  end

  if S.acc1Mode == "PLANT" then
    respawnPlayer()
    local total = #S.plantSeq
    S.phase = "Planting L→R"
    for i, pos in ipairs(S.plantSeq) do
      if not S.running or not inWorld() then return end
      if S.magEmpty then
        rotateMagplant()
        return
      end
      local t = tileAt(pos.x, pos.y)
      if t and t.fg == 0 then
        findTP(pos.x, pos.y, REMOTE_ID, Cfg.DelayPlantMs, false)
        -- Hybrid fallback check for empty Magplant
        local stepX = Cfg.UseMRAY and 10 or 1
        local prevX = pos.x - stepX
        if prevX >= 0 then
          local pt = tileAt(prevX, pos.y)
          if pt and pt.fg ~= Cfg.SeedID then
            S.missedCount = S.missedCount + 1
          else
            S.missedCount = 0
          end
        end
        if S.missedCount >= 200 then
          S.magEmpty = true
          rotateMagplant()
          return
        end
      end
      if (i % 10) == 0 or i == total then
        setProgress(total > 0 and (i / total) or 0, string.format("Planting L→R: %d%% | ETA %s", total > 0 and math.floor((i / total) * 100) or 0, etaText()))
      end
    end

    if not S.running or not inWorld() then return end
    local empty, _, ready = scanWorldMetrics()
    local lim = missLimit()
    if empty <= lim then
      if Cfg.UwsGuard and ready > 0 then
        say("`9UWS Guard: trees already ready (" .. ready .. "), skipping UWS -> Harvest")
        S.acc1Mode = "HARVEST"
        return
      end

      -- Check & refill UWS if needed
      if invCount(UWS_ID, true) < Cfg.MinUwsTrigger and Cfg.EnableTakeUws then
        takeUwsRoutine(false)
        if not S.running or not inWorld() then return end
      end

      if invCount(UWS_ID, true) <= 0 then
        if Cfg.StopOnUwsEmpty then
          S.running = false
          setGhostFly(false)
          S.phase = "Stopped (UWS 0)"
          setProgress(0, "Stopped: UWS Empty")
          say("`4Stopped: UWS stock is 0!")
          if Cfg.AlertOnEmpty and not S.uwsAlertSent then
            S.uwsAlertSent = true
            WH.sendEvent("UWS EMPTY",
              "Ultra World Spray stock is **0 pcs**.\nTake UWS is disabled or found no remaining stock. Bot stopped.",
              15548997, false)
            WH.sendStatus(false, false, "Stopped (UWS 0)")
          end
          return
        else
          sleepWait(3000, true)
          return
        end
      end

      S.phase = "Using UWS..."
      setProgress(1, "Using Ultra World Spray...")
      sleepWait(Cfg.DelayBeforeUwsMs, true)
      if not S.running or not inWorld() then return end
      SendPacket(2, "action|dialog_return\ndialog_name|ultraworldspray")
      say("`2Ultra World Spray activated!")
      sleepWait(Cfg.DelayAfterUwsMs, true)
      applyCheats()
      consumeBuffsIfNeeded()
      S.acc1Mode = "HARVEST"
    else
      say("`9Re-planting remaining empty tiles: " .. empty .. " (limit " .. lim .. ")")
      sleepWait(1000, true)
    end
  else
    -- HARVEST MODE (Vertical R -> L, 2-Pass per column)
    respawnPlayer()
    consumeBuffsIfNeeded()
    local total = #S.harvestSeq
    S.phase = "Harvesting R→L (2-Pass)"
    for i, pos in ipairs(S.harvestSeq) do
      if not S.running or not inWorld() then return end
      local t = tileAt(pos.x, pos.y)
      if t and t.fg == Cfg.SeedID and t.extra and t.extra.progress >= 1 then
        findTP(pos.x, pos.y, PUNCH_ID, Cfg.DelayHarvestMs, true)
      end
      if (i % 15) == 0 or i == total then
        setProgress(total > 0 and (i / total) or 0, string.format("Harvesting R→L: %d%% | ETA %s", total > 0 and math.floor((i / total) * 100) or 0, etaText()))
      end
    end

    if not S.running or not inWorld() then return end
    local _, _, ready = scanWorldMetrics()
    if ready == 0 then
      S.emptyMagCount = 0
      onCycleCompleted()
      S.acc1Mode = "PLANT"
    else
      say("`9Re-harvesting remaining ready trees: " .. ready)
      sleepWait(1000, true)
    end
  end
end

local function stepAcc2()
  if S.pausedMagEmpty then
    sleepWait(1000, true)
    return
  end
  ensureCheats()

  if S.needRemote then
    if not takeMagRemote() then
      if S.magEmpty then rotateMagplant() end
      sleepWait(500, true)
      return
    end
  end

  local empty, _, ready = scanWorldMetrics()
  local totalSlots = math.max(1, S.totalSlots)
  local harvestedPct = math.floor(((totalSlots - ready) / totalSlots) * 100)
  local lim = missLimit()

  -- Wait until harvest hits Acc2StartPct (default 75% / 3/4 world)
  if ready > 0 and harvestedPct < Cfg.Acc2StartPct then
    S.phase = string.format("Waiting Harvest %d%% / %d%%", harvestedPct, Cfg.Acc2StartPct)
    setProgress(clamp(harvestedPct / Cfg.Acc2StartPct, 0, 1), S.phase)
    sleepWait(1000, true)
    return
  end

  if empty <= lim and ready == 0 then
    S.phase = "Waiting UWS..."
    setProgress(1, "Waiting UWS (Acc 1)...")
    sleepWait(1500, true)
    return
  end

  -- Plant R -> L (chase behind Acc 1 harvest)
  local total = #S.plantSeq
  S.phase = "Planting R→L (Helper)"
  for i, pos in ipairs(S.plantSeq) do
    if not S.running or not inWorld() then return end
    if S.magEmpty then
      rotateMagplant()
      return
    end
    local t = tileAt(pos.x, pos.y)
    if t and t.fg == 0 then
      findTP(pos.x, pos.y, REMOTE_ID, Cfg.DelayPlantMs, true)
      local stepX = Cfg.UseMRAY and 10 or 1
      local prevX = pos.x + stepX
      if prevX <= S.plantX then
        local pt = tileAt(prevX, pos.y)
        if pt and pt.fg ~= Cfg.SeedID then
          S.missedCount = S.missedCount + 1
        else
          S.missedCount = 0
        end
      end
      if S.missedCount >= 200 then
        S.magEmpty = true
        rotateMagplant()
        return
      end
    end
    if (i % 10) == 0 or i == total then
      setProgress(total > 0 and (i / total) or 0, string.format("Planting R→L: %d%%", total > 0 and math.floor((i / total) * 100) or 0))
    end
  end
  sleepWait(500, true)
end

-- =============================================================================
-- HOOKS (Lightweight — NO Sleep / MakeRequest / RunThread / File I/O)
-- =============================================================================
local function parseModSec(str)
  local days  = tonumber(str:match("(%d+)%s*days?"))  or 0
  local hours = tonumber(str:match("(%d+)%s*hours?")) or 0
  local mins  = tonumber(str:match("(%d+)%s*mins?"))  or 0
  local secs  = tonumber(str:match("(%d+)%s*secs?"))  or 0
  return days * 86400 + hours * 3600 + mins * 60 + secs
end

local function parseBuffConsoleLine(raw)
  local clean = tostring(raw or ""):gsub("`.", "")
  if clean == "" then return end
  local now = nowSec()
  local hasUnix = (os and type(os.time) == "function" and now > 1000000000)
  for line in clean:gmatch("[^\r\n]+") do
    local low = line:lower()
    local ids = nil
    if low:find("food: breaking gems", 1, true) then
      ids = { ARROZ_ID }
    elseif low:find("lucky!", 1, true) then
      ids = {}
      if Cfg.ConsumeSongpyeon then ids[#ids + 1] = SONG_ID end
      if Cfg.ConsumeClover then ids[#ids + 1] = CLOVER_ID end
    elseif low:find("cheater", 1, true) and hasUnix and low:find("left", 1, true) then
      local sec = parseModSec(low)
      if sec > 0 then
        S.cheaterExp = now + sec
        Store.markDirty(1500)
      end
    end
    if ids and #ids > 0 then
      if low:find("mod removed", 1, true) then
        for _, id in ipairs(ids) do S.buffExp[id] = nil end
        Store.markDirty(1500)
      elseif hasUnix and low:find("left", 1, true) then
        local sec = parseModSec(low)
        if sec > 0 then
          local exp = now + sec
          for _, id in ipairs(ids) do S.buffExp[id] = exp end
          Store.markDirty(1500)
        end
      end
    end
  end
end

local function onVariant(var)
  local ev, v1, v2 = var[0], var[1], var[2]
  local s1 = type(v1) == "string" and v1 or nil

  if ev == "OnSDBroadcast" then
    if Cfg.AntiSpam then return true end
  elseif ev == "OnTalkBubble" and type(v2) == "string" then
    if v2:find("MAGPLANT 5000 Remote", 1, true) then
      S.remoteGot = true
      return true
    end
    if S.running and not S.takingRemote and v2:find("MAGPLANT 5000 is empty", 1, true) then
      S.magEmpty = true
      return true
    end
  elseif ev == "OnDialogRequest" and s1 then
    if s1:find("MAGPLANT 5000", 1, true) then
      if S.running and not S.takingRemote and s1:find("currently empty", 1, true) then
        S.magEmpty = true
      end
      if S.running then return true end
    end
    if nowMs() < S.suppressProfTil and isProfileDialog(s1) then
      return true
    end
  elseif ev == "OnConsoleMessage" and s1 then
    parseBuffConsoleLine(s1)
    local low = s1:lower()
    if s1:find("Your body has turned to ice", 1, true) or s1:find("Frozen mod", 1, true) then
      S.frozenUntil = nowMs() + 31000
    elseif s1:find("moving way too fast", 1, true) then
      S.frozenUntil = math.max(S.frozenUntil, nowMs() + 3000)
    end
    if low:find("cheater", 1, true) and (low:find("expired", 1, true) or low:find("don't have", 1, true)) then
      S.cheaterExp = 0
      if Cfg.AutoBuyCheats then S.needBuyCheats = true end
    end
    if Cfg.AutoReconnect and S.running and not S.takingUws then
      if s1:find("Where would you like to go", 1, true) then
        S.joinReq = true
      elseif low:find("you have been kicked", 1, true) or low:find("connection lost", 1, true) then
        S.kickTimes[#S.kickTimes + 1] = nowSec()
        S.joinReq = true
      end
    end
    if Cfg.AntiSpam then
      if s1:find("Xenonite", 1, true) or s1:find("** from", 1, true) or s1:find("Where would you like to go", 1, true) then
        return true
      end
    end
  end
  return false
end

local function onRaw(pkt)
  if not S.picking then return false end
  if pkt.type == 3 and pkt.value == 32 then
    local x, y = toint(pkt.px), toint(pkt.py)
    if S.picking == "VEND" then
      Cfg.VendX, Cfg.VendY = x, y
      S.picking = nil
      Store.markDirty(300)
      say("`2Vending position set -> (" .. x .. ", " .. y .. ")")
      overlay("`2Vend: (" .. x .. ", " .. y .. ")")
      return true
    end
  end
  return false
end

local function onWorldChanged(current, _previous)
  Cache.worldT = -1e9
  if S.running and not S.takingUws then
    if not current or current == "" then
      S.joinReq = true
    elseif S.sessionWorld ~= "" and current:upper() ~= S.sessionWorld then
      S.joinReq = true
    end
  end
end

-- =============================================================================
-- GUI (UI.Window — 4 Tabs: PTHT | Take UWS | Delays & Safety | Webhook & Profile)
-- =============================================================================
local function nid(prefix)
  uidSeq = uidSeq + 1
  return prefix .. "_" .. uidSeq
end

local function refreshUI()
  local dirtyTag = S.dirtySaveAt and " *" or ""
  local isAcc1 = (Cfg.Role == "acc1")
  local wn = (S.sessionWorld ~= "" and S.sessionWorld) or (worldInfo(false) and worldInfo(false).name or "Lobby")
  local cycleText = (Cfg.TotalPTHT > 0) and (S.cycles .. "/" .. Cfg.TotalPTHT) or (S.cycles .. "/∞")
  local avgStr = avgCycleSec() > 0 and fmtTime(avgCycleSec()) or "--"

  pcall(UI.Set, "ui_meta", { text = S.name .. " (" .. S.userID .. ") | " .. (isAcc1 and "ACC 1 MAIN" or "ACC 2 HELPER") .. " | " .. (S.running and "RUNNING" or "STOPPED") .. dirtyTag })
  pcall(UI.Set, "ui_phase", { text = S.phase .. " | " .. wn .. " | Cycle " .. cycleText })
  pcall(UI.Set, "ui_prog", { value = S.progress, text = S.progressText })
  pcall(UI.Set, "ui_stock", { text = string.format("Mag %d/%d | UWS: %d | Gems: %s | Avg: %s", S.magIdx, #S.mags, invCount(UWS_ID, false), fmtNum(getGems(false)), avgStr) })
  pcall(UI.Set, "ui_detect", { text = string.format("Seed: %s (%d) | %dx%d | %d slots | %s", itemName(Cfg.SeedID), Cfg.SeedID, S.worldW, S.worldH, S.totalSlots, Cfg.UseMRAY and "Vertical MRAY" or "Vertical Step 1") })
  pcall(UI.Set, "ui_locked_world", { text = "Locked World: " .. (S.sessionWorld ~= "" and S.sessionWorld or "(Auto on START)") })
  pcall(UI.Set, "ui_vend_xy", { text = string.format("Vend Position: (%d, %d)", Cfg.VendX, Cfg.VendY) })
  pcall(UI.Set, "ui_acc2_lbl", { text = string.format("Acc 2 Start @ Harvest: %d%%%s", Cfg.Acc2StartPct, Cfg.Acc2StartPct == 75 and " (3/4 World)" or (Cfg.Acc2StartPct == 100 and " (Wait Full)" or "")) })

  local whTag = isAcc1 and ((S.statusMsgID ~= "" and ("MsgID: " .. S.statusMsgID)) or "MsgID: (new on send)") or "Acc 1 Only"
  pcall(UI.Set, "ui_profile_info", { text = "File: " .. S.profileLabel .. " | " .. whTag })
  pcall(UI.Set, "ui_credit", { text = "Made by " .. APP.author .. " | v" .. APP.version .. " | " .. S.profileLabel })
end

function UIApp.syncFromCfg()
  for id, b in pairs(Bound) do
    if b.kind == "bool" then
      pcall(UI.Set, id, { value = Cfg[b.key] and true or false })
    elseif b.kind == "combo_role" then
      pcall(UI.Set, id, { value = ROLE_INDEX[Cfg.Role] or 1 })
    elseif b.kind == "combo_uws_src" then
      pcall(UI.Set, id, { value = UWS_SOURCE_INDEX[Cfg.UwsSource] or 2 })
    elseif b.kind == "combo_uws_loc" then
      pcall(UI.Set, id, { value = UWS_LOC_INDEX[Cfg.UwsLocation] or 1 })
    elseif b.kind == "slider_int" then
      pcall(UI.Set, id, { value = tonumber(Cfg[b.key]) or 75 })
    else
      pcall(UI.Set, id, { value = tostring(Cfg[b.key] or "") })
    end
  end
  refreshUI()
end

function UIApp.build()
  UI.Clear()
  Bound, Buttons, uidSeq = {}, {}, 0

  UI.Window(WIN, { title = APP.name .. " by " .. APP.author .. " (v1.55)", width = 445, height = 540 })

  UI.Text("ui_meta", { parent = WIN, text = S.name .. " (" .. S.userID .. ") | STOPPED" })
  UI.Text("ui_phase", { parent = WIN, text = "Idle | Lobby | Cycle 0/0" })
  UI.Progress("ui_prog", { parent = WIN, value = 0, text = "Idle" })
  UI.Text("ui_stock", { parent = WIN, text = "Mag 1/0 | UWS: 0 | Gems: 0 | Avg: --" })

  UI.Combo("cb_role", {
    parent = WIN,
    text   = "Role",
    items  = table.concat(ROLE_LABELS, "|"),
    value  = ROLE_INDEX[Cfg.Role] or 1,
    width  = 240,
  })
  Bound["cb_role"] = { key = "Role", kind = "combo_role" }

  local function btn(id, label, fn, same)
    if same then UI.SameLine(nid("sl")) end
    UI.Button(id, { text = label })
    Buttons[id] = fn
  end

  local function check(key, label, same)
    if same then UI.SameLine(nid("sl")) end
    local id = "ck_" .. key
    UI.Checkbox(id, { text = label, value = Cfg[key] and true or false })
    Bound[id] = { key = key, kind = "bool" }
  end

  local function field(key, label, kind, w)
    local id = "in_" .. key
    local inputW = w or (kind == "int" and 95 or (kind == "str_upper" and 165 or 220))
    UI.Input(id, { text = label, value = tostring(Cfg[key] or ""), width = inputW })
    Bound[id] = { key = key, kind = kind }
  end

  UI.Button("b_start", { parent = WIN, text = " START " })
  Buttons["b_start"] = function() S.reqStart = true end
  UI.SameLine(nid("sl"), { parent = WIN })
  UI.Button("b_stop", { parent = WIN, text = " STOP  " })
  Buttons["b_stop"] = function() S.reqStop = true end
  UI.SameLine(nid("sl"), { parent = WIN })
  UI.Button("b_detect", { parent = WIN, text = "Auto-Detect" })
  Buttons["b_detect"] = function() S.reqDetect = true end
  UI.SameLine(nid("sl"), { parent = WIN })
  UI.Button("b_scanmag", { parent = WIN, text = "Scan Mags" })
  Buttons["b_scanmag"] = function() S.reqScanMags = true end

  UI.Separator(nid("sep"), { parent = WIN })

  if UI.BeginTabBar("ptht_tabs", { parent = WIN }) then
    -- TAB 1: PTHT
    if UI.BeginTabItem("tab_ptht", { text = "PTHT" }) then
      UI.Text("ui_detect", { text = "Seed: - | 0x0 | 0 slots | Vertical MRAY" })
      field("SeedID",     "Seed ID", "int")
      field("MagBG",      "Magplant BG", "int")
      field("PlantY",     "Plant Y (0=Auto)", "int", 70)
      btn("b_my_planty",  "My Pos", function()
        local _, y = myPos()
        if y then
          Cfg.PlantY = math.max(0, y)
          Store.markDirty(300)
          UIApp.syncFromCfg()
          say("`2PlantY set -> " .. Cfg.PlantY)
        else
          overlay("`4Join a world first")
        end
      end, true)
      check("UseMRAY",    "Use MRAY (Step 10, MissTree/10)")
      field("TotalPTHT",  "Total PTHT (0=Inf)", "int")
      field("StartCount", "Start Count", "int")
      field("MissTree",   "Miss Tree", "int")
      UI.Text("ui_acc2_lbl", { text = string.format("Acc 2 Start @ Harvest: %d%% (3/4 World)", Cfg.Acc2StartPct) })
      UI.Slider("sl_acc2_pct", { min = 50, max = 100, value = Cfg.Acc2StartPct, width = 260 })
      Bound["sl_acc2_pct"] = { key = "Acc2StartPct", kind = "slider_int" }
      check("AutoRespawn",    "Auto Respawn (Before PT/HT)")
      check("AutoExitOnDone", "Auto Exit on Done")
      check("UseGhostFly",    "Use Ghost Fly")
      UI.EndTabItem()
    end

    -- TAB 2: TAKE UWS (Acc 1 Only)
    if UI.BeginTabItem("tab_takeuws", { text = "Take UWS" }) then
      UI.Text("ui_takeuws_note", { text = "Active for Acc 1 (Main) only." })
      check("EnableTakeUws", "Enable Auto Take UWS")
      UI.Combo("cb_uws_src", {
        text  = "UWS Source",
        items = table.concat(UWS_SOURCE_LABELS, "|"),
        value = UWS_SOURCE_INDEX[Cfg.UwsSource] or 2,
        width = 215,
      })
      Bound["cb_uws_src"] = { key = "UwsSource", kind = "combo_uws_src" }
      UI.Combo("cb_uws_loc", {
        text  = "UWS Location",
        items = table.concat(UWS_LOC_LABELS, "|"),
        value = UWS_LOC_INDEX[Cfg.UwsLocation] or 1,
        width = 215,
      })
      Bound["cb_uws_loc"] = { key = "UwsLocation", kind = "combo_uws_loc" }
      field("UwsWorld", "UWS World (WORLD:DOOR)", "str_upper")
      UI.Text("ui_vend_xy", { text = string.format("Vend Position: (%d, %d)", Cfg.VendX, Cfg.VendY) })
      btn("b_vend_wrench", "Wrench", function() S.picking = "VEND"; overlay("`6Wrench target Vending tile") end, true)
      btn("b_vend_mypos",  "My Pos", function()
        local x, y = myPos()
        if x then
          Cfg.VendX, Cfg.VendY = math.max(0, x), math.max(0, y)
          Store.markDirty(300)
          UIApp.syncFromCfg()
          say("`2Vend position set -> (" .. Cfg.VendX .. ", " .. Cfg.VendY .. ")")
        else
          overlay("`4Join a world first")
        end
      end, true)
      field("MinUwsTrigger", "Min UWS Trigger", "int")
      field("TakeDelayMs",   "Take Delay (ms)", "int")
      field("UwsBuyAmount",  "Buy Amount (Vend)", "int")
      check("DropToggleGhost", "Toggle /ghost on Drop Pickup")
      btn("b_test_takeuws", "Test Take UWS Now", function() S.reqTestTakeUws = true end)
      UI.EndTabItem()
    end

    -- TAB 3: DELAYS & SAFETY (No Auto Remote, No Target World/Door ID)
    if UI.BeginTabItem("tab_delays", { text = "Delays & Safety" }) then
      field("DelayPlantMs",      "Plant Delay (ms)", "int")
      field("DelayHarvestMs",    "Harvest Delay (ms)", "int")
      field("DelayPathMs",       "Path Delay (ms)", "int")
      field("DelayLongPathMs",   "Long Path (ms)", "int")
      field("DelayBeforeUwsMs",  "Before UWS (ms)", "int")
      field("DelayAfterUwsMs",   "After UWS (ms)", "int")
      field("DelayEnterWorldMs", "Enter World (ms)", "int")

      local function applyPreset(label, p, h, pa, lp)
        Cfg.DelayPlantMs, Cfg.DelayHarvestMs = p, h
        Cfg.DelayPathMs, Cfg.DelayLongPathMs = pa, lp
        normalizeCfg()
        Store.markDirty(300)
        UIApp.syncFromCfg()
        say(string.format("`2Delay Preset [%s] -> %d/%d/%d/%d ms", label, p, h, pa, lp))
      end
      btn("bp_safe",  "Safe 80/250/80/400",  function() applyPreset("Safe", 80, 250, 80, 400) end)
      btn("bp_fast",  "Fast 50/200/50/300",  function() applyPreset("Fast", 50, 200, 50, 300) end, true)
      btn("bp_turbo", "Turbo 30/160/35/220", function() applyPreset("Turbo", 30, 160, 35, 220) end)

      UI.Separator(nid("sep"))
      check("AutoBuyCheats", "Auto Buy Cheats")
      check("AutoBuff",      "Auto Buff", true)
      check("NoGemsDrop",    "No Gems Drop")
      check("AntiSpam",      "Anti-Spam SDB/Console", true)
      UI.Text("ui_manual_note", { text = "Pick Remote Manual 100% (check_autoremote=0)." })

      UI.Separator(nid("sep"))
      check("ConsumeClover",    "Clover (528)")
      check("ConsumeSongpyeon", "Song (1056)", true)
      check("ConsumeArroz",     "Arroz (4604)", true)

      UI.Separator(nid("sep"))
      UI.Text("ui_locked_world", { text = "Locked World: (Auto on START)" })
      check("AutoReconnect",    "Auto-Reconnect")
      check("PauseAllMagEmpty", "Pause if All Mags Empty")
      check("StopOnUwsEmpty",   "Stop if UWS = 0 & Take UWS Off/Empty")
      check("UwsGuard",         "UWS Guard (Anti Double-UWS)")
      UI.EndTabItem()
    end

    -- TAB 4: WEBHOOK & PROFILE (Webhook Acc 1 Only)
    if UI.BeginTabItem("tab_wh", { text = "Webhook & Profile" }) then
      UI.Text("ui_profile_info", { text = "File: " .. S.profileLabel .. " | MsgID: (new on send)" })
      btn("b_save",    "Save Now",     function() S.reqSave = true end)
      btn("b_reload",  "Reload",       function() S.reqReload = true end, true)
      btn("b_savedef", "Save Default", function() S.reqSaveDef = true end, true)
      btn("b_reset",   "Reset",        function() S.reqReset = true end, true)

      UI.Separator(nid("sep"))
      UI.Text("ui_wh_note", { text = "Dual Webhook active for Acc 1 (Main) only." })
      check("EnableWebhook",       "Enable Webhook (Acc 1 Only)")
      field("StatusWebhookUrl",    "Status Webhook URL", "str", 235)
      field("EventWebhookUrl",     "Event Webhook URL", "str", 235)
      field("DiscordID",           "Discord ID (Ping)", "str", 190)
      field("WebhookEveryCycles",  "Update Every (Cycles)", "int", 75)
      check("PostEventEveryCycle", "Post Event Every Cycle")
      check("AlertOnDone",         "Alert on Done")
      check("AlertOnEmpty",        "Alert on UWS / Mag Empty", true)
      check("AlertOnReconnect",    "Alert on Reconnect")
      btn("b_test_st",  "Test Status",    function() S.reqTestStatusWH = true end)
      btn("b_test_ev",  "Test Event",     function() S.reqTestEventWH = true end, true)
      btn("b_clear_wh", "New Status Msg", function() S.reqClearWhMsg = true end, true)
      UI.EndTabItem()
    end

    UI.EndTabBar()
  end

  UI.Separator(nid("sep"), { parent = WIN })
  UI.Text("ui_credit", { parent = WIN, text = "Made by " .. APP.author .. " | v" .. APP.version .. " | " .. S.profileLabel })
end

local function onUI(id, event, value)
  if event == "click" and Buttons[id] then
    Buttons[id]()
    return
  end
  local b = Bound[id]
  if not b or event == "close" then return end
  local snap = UI.Get(id)
  local val = snap and snap.value
  if val == nil then val = value end

  if b.kind == "bool" then
    Cfg[b.key] = (val == true or val == 1 or val == "1" or val == "true")
  elseif b.kind == "combo_role" then
    Cfg.Role = ROLES[clamp(toint(val), 1, #ROLES)] or "acc1"
  elseif b.kind == "combo_uws_src" then
    Cfg.UwsSource = UWS_SOURCES[clamp(toint(val), 1, #UWS_SOURCES)] or "vend_pull"
  elseif b.kind == "combo_uws_loc" then
    Cfg.UwsLocation = UWS_LOCS[clamp(toint(val), 1, #UWS_LOCS)] or "same"
  elseif b.kind == "slider_int" or b.kind == "int" then
    local n = tonumber(val)
    if n then Cfg[b.key] = math.floor(n) end
  elseif b.kind == "str_upper" then
    Cfg[b.key] = tostring(val or ""):gsub("%s+", ""):upper()
  else
    local newVal = tostring(val or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if b.key == "StatusWebhookUrl" and newVal ~= Cfg.StatusWebhookUrl then
      Store.saveStatusMsgID("")
    end
    Cfg[b.key] = newVal
  end

  normalizeCfg()
  Store.markDirty(600)
  refreshUI()
end

-- =============================================================================
-- BOOTSTRAP & MAIN LOOP
-- =============================================================================
updateIdentity()
Store.loadProfile(S.userID)
say("`2" .. APP.name .. " v" .. APP.version .. " - Made by " .. APP.author .. " [" .. S.profileLabel .. "]")
UIApp.build()
refreshUI()

Script.On("OnVariant", "ptht_var", onVariant)
Script.On("OnSendPacketRaw", "ptht_raw", onRaw)
Script.On("OnWorldChanged", "ptht_world", onWorldChanged)
Script.On("OnUI", "ptht_ui", onUI)

while true do
  if updateIdentity() then
    Store.loadProfile(S.userID)
    UIApp.syncFromCfg()
    say("`2Loaded JSON profile for UserID " .. S.userID)
  end

  if S.reqDetect then
    S.reqDetect = false
    detectWorldLayout(true)
    refreshUI()
  end

  if S.reqScanMags then
    S.reqScanMags = false
    S.mags = scanMagplants(Cfg.MagBG)
    S.magIdx = 1
    S.emptyMagCount = 0
    S.pausedMagEmpty = false
    S.magAlertSent = false
    say("`2Scanned Magplants (BG " .. Cfg.MagBG .. "): " .. #S.mags)
    refreshUI()
  end

  if S.reqStart then
    S.reqStart = false
    if not S.running then
      if not inWorld() then
        say("`4Join a world first.")
      else
        local w = worldInfo(true)
        S.sessionWorld = (w and w.name) and w.name:upper() or ""
        S.wasInWorld = true
        detectWorldLayout(false)
        S.running = true
        S.pausedMagEmpty = false
        S.startTime = nowSec()
        S.cycleStartAt = nowSec()
        S.cycles = Cfg.StartCount
        S.cycleDurations = {}
        S.initGems = getGems(true)
        S.magIdx = 1
        S.emptyMagCount = 0
        S.magEmpty = false
        S.needRemote = true
        S.missedCount = 0
        S.acc1Mode = "PLANT"
        S.cheatsApplied = false
        S.needBuyCheats = false
        S.joinReq = false
        S.reconnTry = 0
        S.kickTimes = {}
        S.uwsAlertSent = false
        S.magAlertSent = false
        S.lastStatusChk = 0
        S.phase = "Starting (" .. (Cfg.Role == "acc1" and "Acc 1 Main" or "Acc 2 Helper") .. ")"
        setGhostFly(true)
        say("`2Started " .. APP.name .. " [" .. Cfg.Role .. "] locked to " .. S.sessionWorld)
        overlay("`2PTHT started")
        if Cfg.Role == "acc1" and Cfg.EnableWebhook then
          WH.sendStatus(false, false, "Started")
          WH.sendEvent("SCRIPT STARTED", "Locked world: `" .. S.sessionWorld .. "` · Role: `Acc 1 Main`", 5793266, false)
        end
        refreshUI()
      end
    end
  end

  if S.reqStop then
    S.reqStop = false
    if S.running or S.pausedMagEmpty then
      S.running = false
      S.pausedMagEmpty = false
      setGhostFly(false)
      Store.flushIfDue(true)
      S.phase = "Stopped"
      setProgress(0, "Stopped")
      say("`4Stopped")
      overlay("`4PTHT stopped")
      if Cfg.Role == "acc1" and Cfg.EnableWebhook then
        WH.sendStatus(false, false, "Stopped")
        WH.sendEvent("SCRIPT STOPPED", "Stopped manually at cycle **" .. S.cycles .. "**.", 15548997, false)
      end
      refreshUI()
    end
  end

  if S.reqTestTakeUws then
    S.reqTestTakeUws = false
    if Cfg.Role == "acc1" then
      if S.sessionWorld == "" and inWorld() then
        S.sessionWorld = worldInfo(true).name:upper()
      end
      takeUwsRoutine(true)
    else
      say("`9Take UWS is active for Acc 1 (Main) only")
    end
    refreshUI()
  end

  if S.reqTestStatusWH then
    S.reqTestStatusWH = false
    WH.sendStatus(false, true, "Test Status")
    refreshUI()
  end

  if S.reqTestEventWH then
    S.reqTestEventWH = false
    WH.sendEvent("TEST ALERT", "Test Event Webhook from **" .. APP.name .. "** v" .. APP.version .. ".", 5793266, true)
    refreshUI()
  end

  if S.reqClearWhMsg then
    S.reqClearWhMsg = false
    Store.saveStatusMsgID("")
    say("`9Cleared status message ID — next send creates a new message")
    refreshUI()
  end

  if S.reqSave then
    S.reqSave = false
    Store.saveProfile(false)
    refreshUI()
  end

  if S.reqReload then
    S.reqReload = false
    Store.loadProfile(S.userID)
    UIApp.syncFromCfg()
    say("`2Reloaded " .. S.profileLabel)
  end

  if S.reqSaveDef then
    S.reqSaveDef = false
    Store.saveDefault(false)
    refreshUI()
  end

  if S.reqReset then
    S.reqReset = false
    Store.resetProfile()
    UIApp.syncFromCfg()
  end

  -- Auto-Reconnect (auto-locked to S.sessionWorld)
  if S.running and Cfg.AutoReconnect and not S.takingUws then
    local curSec = nowSec()
    local recent = {}
    for _, ts in ipairs(S.kickTimes) do
      if (curSec - ts) <= 120 then recent[#recent + 1] = ts end
    end
    S.kickTimes = recent
    if #S.kickTimes >= 3 then
      S.kickTimes = {}
      S.phase = "Kick rest (60s)"
      say("`9Kicked 3x in 2m — resting 60s")
      refreshUI()
      sleepWait(60000, true)
    end

    if (not inWorld() or S.joinReq) and S.sessionWorld ~= "" then
      S.joinReq = false
      S.cheatsApplied = false
      if S.wasInWorld then
        S.wasInWorld = false
        say("`9Disconnected — reconnecting to " .. S.sessionWorld)
        if Cfg.Role == "acc1" and Cfg.AlertOnReconnect then
          WH.sendEvent("DISCONNECTED", "Lost connection. Reconnecting to `" .. S.sessionWorld .. "`...", 15774258, false)
        end
      end
      S.reconnTry = S.reconnTry + 1
      local backoff = (S.reconnTry == 1 and 15000) or (S.reconnTry == 2 and 20000) or 30000
      S.phase = "Reconnect (" .. math.floor(backoff / 1000) .. "s)"
      setProgress(0, S.phase)
      refreshUI()
      if sleepWait(backoff, true) and joinWorld(S.sessionWorld, Cfg.DelayEnterWorldMs) then
        S.wasInWorld = true
        S.reconnTry = 0
        S.needRemote = true
        setGhostFly(true)
        detectWorldLayout(false)
        say("`2Reconnected to " .. S.sessionWorld)
        if Cfg.Role == "acc1" and Cfg.AlertOnReconnect then
          WH.sendEvent("RECONNECTED", "Rejoined `" .. S.sessionWorld .. "` and resumed.", 5763719, false)
        end
      end
    elseif inWorld() then
      S.wasInWorld = true
    end
  end

  if S.running and inWorld() then
    if nowMs() < S.frozenUntil then
      S.phase = "Anticheat/Frozen wait..."
      sleepWait(500, true)
    elseif Cfg.Role == "acc1" then
      stepAcc1()
    else
      stepAcc2()
    end
  end

  Store.flushIfDue(false)
  if (nowMs() - S.lastUI) >= 1000 then
    S.lastUI = nowMs()
    refreshUI()
  end

  Sleep(100)
end

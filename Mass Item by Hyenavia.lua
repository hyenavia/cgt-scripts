-- =============================================================================
-- Mass Item by Hyenavia (PTHT <-> PNB Rotation & 2-Mag Auto Splice, No UWS)
-- Platform : CreativeGrowtopia | Lua 5.4 API v1.55 Preview | UI.Window
-- Author   : Hyenavia
-- Storage  : Per-account JSON via LoadTextFile / SaveTextFile / DeleteTextFile
--            Prefix "mass_" keeps files isolated when launched from a Loader.
-- =============================================================================

local APP = {
  name    = "Mass Item",
  author  = "Hyenavia",
  version = "1.55 Preview",
  prefix  = "mass_",
}

local WEBHOOK_IMAGE_URL  = "https://raw.githubusercontent.com/hyenavia/cgt-scripts/main/assets/hyenavia-banner.png"
local WEBHOOK_THUMB_URL  = "https://raw.githubusercontent.com/hyenavia/cgt-scripts/main/assets/mallow-mascot.png"
local WEBHOOK_AVATAR_URL = "https://raw.githubusercontent.com/hyenavia/cgt-scripts/main/assets/hyenavia-mallow-avatar.jpg"
local WEBHOOK_USERNAME   = "Mass Item — Hyenavia × Mallow"

local WIN = "mass_item_hyenavia_cgt"

local MODES       = { "rotasi", "splice" }
local MODE_LABELS = { "PTHT <-> PNB (Farm Seed)", "Splice + Harvest (2 Mag)" }
local MODE_INDEX  = { rotasi = 1, splice = 2 }

local CONVERT_MODES  = { "off", "wl", "dl", "bgl_tax" }
local CONVERT_LABELS = { "Off", "Auto Buy WL (0% Tax)", "DL Only (0% Tax)", "BGL + Tax (GT)" }
local CONVERT_INDEX  = { off = 1, wl = 2, dl = 3, bgl_tax = 4 }

-- =============================================================================
-- DEFAULT CONFIG SCHEMA
-- =============================================================================
local Cfg = {
  Mode               = "rotasi",

  SeedID             = 117,
  PlatformID         = 0,
  MagBgPtht          = 8208,
  MagBgSplice2       = 200,
  StepX              = 10,
  PlantY             = 0,
  MinReadyHarvest    = 1,
  DelayPlantMs       = 120,
  DelayHarvestMs     = 150,
  DelayPathMs        = 150,
  DelayLongPathMs    = 200,

  MagBgPnb           = 284,
  PnbX               = 0,
  PnbY               = 0,
  TelX               = 0,
  TelY               = 0,
  WalkDelay          = 150,

  AutoBuyCheats      = true,
  AutoRemote         = true,
  AutoBuff           = true,
  NoGemsDrop         = true,

  ConvertMode        = "off",
  TriggerWLGems      = 20000,
  TriggerDLGems      = 200000,
  TriggerBGLGems     = 22000000,

  SuckBgems          = false,
  SuckThreshold      = 100000,
  SuckCooldownMs     = 6000,

  AutoReconnect      = true,
  TargetWorld        = "",

  EnableWebhook      = false,
  WebhookUrl         = "",
  WebhookIntervalMin = 5,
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
-- RUNTIME STATE
-- =============================================================================
local S = {
  userID               = "0",
  loadedUID            = "",
  name                 = "Unknown",
  statusMsgID          = "",
  profileLabel         = "memory",
  dirtySaveAt          = nil,

  running              = false,
  phase                = "Idle",
  subMode              = "PTHT", -- "PTHT" | "PNB" | "SPLICE"
  sessionWorld         = "",
  picking              = nil,    -- "PNB" | "TEL"

  startTime            = 0,
  initGems             = 0,
  lastGems             = 0,
  earnedGems           = 0,
  plantedCount         = 0,
  splicedCount         = 0,
  harvestCount         = 0,
  cycles               = 0,
  readyTrees           = 0,
  bGemID               = 0,
  bgemsSucked          = 0,

  pthtMags             = {},
  pthtMagIdx           = 1,
  splice2Mags          = {},
  splice2MagIdx        = 1,
  pnbMags              = {},
  pnbMagIdx            = 1,
  magCache             = {},
  magDbgLogged         = false,
  initPthtStock        = nil,
  initSplice2Stock     = nil,
  initPnbStock         = nil,

  pthtMagEmpty         = false,
  pnbMagEmpty          = false,
  takingRemote         = false,
  remoteGot            = false,
  cheatOn              = false,
  pthtCheatsOn         = false,
  needBuyCheats        = false,
  cheatVerifyAt        = 0,
  verifyStartGems      = 0,
  cheatRecoverTry      = 0,
  suppressProfileUntil = 0,
  lastSuck             = -1e9,
  suckBase             = 0,
  lastConvert          = 0,
  lastBankDep          = 0,
  lastWebhookAt        = -1e9,
  frozenUntil          = 0,

  joinReq              = false,
  wasInWorld           = false,
  reconnTry            = 0,
  kickTimes            = {},
  lastJoin             = -1e9,
  lastUI               = 0,

  reqStart             = false,
  reqStop              = false,
  reqScan              = false,
  reqScanTel           = false,
  reqTestWH            = false,
  reqClearWhMsg        = false,
  reqSave              = false,
  reqReload            = false,
  reqSaveDef           = false,
  reqReset             = false,
}

local Cache = {
  worldT = -1e9, world = nil,
  invT   = -1e9, inv   = {},
  gemsT  = -1e9, gems  = 0,
}

-- =============================================================================
-- HELPERS
-- =============================================================================
local function toint(v)
  return math.floor(tonumber(v) or 0)
end

local function clamp(v, lo, hi)
  v = tonumber(v) or lo
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

local function nowMs()
  if Script and type(Script.GetTime) == "function" then
    return Script.GetTime()
  end
  if os and type(os.time) == "function" then
    return os.time() * 1000
  end
  return 0
end

local function nowSec()
  if os and type(os.time) == "function" then
    return os.time()
  end
  return math.floor(nowMs() / 1000)
end

local function utcIsoNow()
  if not (os and type(os.time) == "function") then return nil end
  local t = os.time()
  if type(t) ~= "number" or t <= 0 then return nil end
  local days = math.floor(t / 86400)
  local rem  = t - days * 86400
  local hh   = math.floor(rem / 3600)
  local mm   = math.floor((rem % 3600) / 60)
  local ss   = math.floor(rem % 60)
  local z    = days + 719468
  local era  = math.floor((z >= 0 and z or (z - 146096)) / 146097)
  local doe  = z - era * 146097
  local yoe  = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
  local y    = yoe + era * 400
  local doy  = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
  local mp   = math.floor((5 * doy + 2) / 153)
  local d    = doy - math.floor((153 * mp + 2) / 5) + 1
  local m    = mp + (mp < 10 and 3 or -9)
  if m <= 2 then y = y + 1 end
  return string.format("%04d-%02d-%02dT%02d:%02d:%02dZ", y, m, d, hh, mm, ss)
end

local function fmtTime(sec)
  sec = math.max(0, math.floor(tonumber(sec) or 0))
  local h = math.floor(sec / 3600)
  local m = math.floor((sec % 3600) / 60)
  local s = sec % 60
  if h > 0 then return string.format("%dh %02dm %02ds", h, m, s) end
  return string.format("%dm %02ds", m, s)
end

local function fmtNum(n)
  local s = tostring(math.floor(tonumber(n) or 0))
  while true do
    local nextS, k = s:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
    s = nextS
    if k == 0 then break end
  end
  return s
end

local function stripColors(str)
  local cleaned = tostring(str or ""):gsub("`(%S)", "")
  cleaned = cleaned:gsub("``", ""):gsub("~~", "")
  return cleaned
end

local function itemName(id)
  local n = toint(id)
  if n <= 0 then return "None" end
  local ok, info = pcall(GetItemInfo, n)
  if ok and type(info) == "table" and info.id and info.id > 0 and info.name and info.name ~= "" then
    return info.name
  end
  return "Invalid ID"
end

local function say(msg)
  local text = tostring(msg)
  pcall(LogToConsole, "`6[Mass]`0 " .. text)
  local clean = stripColors(text)
  if clean ~= "" then
    pcall(Log, "[Mass Item] " .. clean)
  end
end

local function overlay(msg)
  pcall(SendVariantList, { [0] = "OnTextOverlay", [1] = tostring(msg) })
end

local function suppressProfile(ms)
  S.suppressProfileUntil = math.max(S.suppressProfileUntil, nowMs() + (ms or 3500))
end

local function isProfileDialog(s)
  return s:find("end_dialog|popup", 1, true) ~= nil
      or s:find("Personalize Player Profile", 1, true) ~= nil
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
  return (not checkRunning) or S.running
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
    local ok, info = pcall(GetPlayerInfo)
    if ok and type(info) == "table" and info.gems then
      Cache.gems = math.floor(tonumber(info.gems) or 0)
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

local function objCount(itemId)
  local okO, objs = pcall(Client.GetObjects)
  if not okO or type(objs) ~= "table" then return 0 end
  local total = 0
  for _, o in ipairs(objs) do
    if o.id == itemId then total = total + (o.amount or 0) end
  end
  return total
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
  S.userID, S.name = uid, nm
  return changed
end

-- =============================================================================
-- NAVIGATION & RECONNECT
-- =============================================================================
local function walkGhost(tx, ty)
  if not S.running or not inWorld() then return false end
  local sx, sy = myPos()
  if not sx then return false end
  if sx == tx and sy == ty then return true end
  local delay = clamp(toint(Cfg.WalkDelay), 100, 1000)

  pcall(EditToggle, "Ghost Fly", true)
  local cx, cy, rb = sx, sy, 0
  while cx ~= tx or cy ~= ty do
    if not S.running or not inWorld() then
      pcall(EditToggle, "Ghost Fly", false)
      return false
    end
    if cy ~= ty then
      cy = cy + ((ty > cy) and 1 or -1)
    elseif cx ~= tx then
      cx = cx + ((tx > cx) and 1 or -1)
    end
    rawPkt({ type = 3, flags = 1, value = 0, px = cx, py = cy, x = cx * 32, y = cy * 32 })
    pcall(SetLocalPos, cx * 32, cy * 32)
    if not sleepWait(delay, true) then
      pcall(EditToggle, "Ghost Fly", false)
      return false
    end
    local nx, ny = myPos()
    if nx and (math.abs(nx - cx) > 2 or math.abs(ny - cy) > 2) then
      rb = rb + 1
      cx, cy = nx, ny
      if rb >= 3 then
        pcall(EditToggle, "Ghost Fly", false)
        return false
      end
    end
  end
  pcall(EditToggle, "Ghost Fly", false)
  return true
end

local function moveToTile(tx, ty)
  if not S.running or not inWorld() then return false end
  local sx, sy = myPos()
  if not sx then return false end
  if sx == tx and sy == ty then return true end

  local okChk, hasPath = pcall(CheckPath, tx, ty)
  if okChk and hasPath then
    pcall(FindPath, tx, ty)
    local t0 = nowMs()
    while S.running and (nowMs() - t0) < 4000 do
      local cx, cy = myPos()
      if cx and cx == tx and cy == ty then return true end
      if not sleepWait(150, true) then return false end
    end
  end

  return walkGhost(tx, ty)
end

local function fPath(x, y)
  pcall(SetLocalPos, x * 32, y * 32)
  pcall(Client.SetLocalState, { facesLeft = false })
  rawPkt({ type = 0, flags = 32, x = x * 32, y = y * 32 })
end

local function tPath(x, y, delay)
  while S.running and inWorld() and nowMs() < S.frozenUntil do
    S.phase = "Anticheat/Frozen wait..."
    if not sleepWait(500, true) then return false end
  end
  local sx, sy = myPos()
  if not sx then return false end
  local distY = y - sy
  if distY > 2 or distY < -2 then
    local step = (distY > 0) and 2 or -2
    for _ = 1, math.floor(distY / step) do
      if not S.running or not inWorld() then return false end
      if nowMs() < S.frozenUntil then
        S.phase = "Anticheat/Frozen wait..."
        return false
      end
      sy = sy + step
      fPath(sx, sy)
      if not sleepWait(Cfg.DelayLongPathMs, true) then return false end
    end
  end
  local distX = x - sx
  if distX > 2 or distX < -2 then
    local step = (distX > 0) and 2 or -2
    for _ = 1, math.floor(distX / step) do
      if not S.running or not inWorld() then return false end
      if nowMs() < S.frozenUntil then
        S.phase = "Anticheat/Frozen wait..."
        return false
      end
      sx = sx + step
      fPath(sx, sy)
      if not sleepWait(Cfg.DelayLongPathMs, true) then return false end
    end
  end
  fPath(x, y)
  return sleepWait(delay or Cfg.DelayPathMs, true)
end

local function findTP(x, y, value, actionDelay)
  if not tPath(x, y, Cfg.DelayPathMs) then return false end
  rawPkt({
    type  = 3,
    flags = 32,
    value = value,
    x     = x * 32,
    y     = y * 32,
    px    = x,
    py    = y,
  })
  return sleepWait(actionDelay, true)
end

local function joinWorld(world, waitMs)
  if not world or world == "" then return false end
  local now = nowMs()
  if (now - S.lastJoin) < 6000 then
    if not sleepWait(6000 - (now - S.lastJoin), S.running) then return false end
  end
  S.lastJoin = nowMs()
  SendPacket(3, "action|join_request\nname|" .. world .. "|\ninvitedWorld|0")
  local limit = waitMs or 7000
  local elapsed = 0
  while elapsed < limit do
    if not sleepWait(250, S.running) then return false end
    elapsed = elapsed + 250
    local w = worldInfo(true)
    if w and w.name and w.name:upper() == world:upper() then
      return true
    end
  end
  local w = worldInfo(true)
  return w ~= nil and w.name:upper() == world:upper()
end

local function respawnPlayer()
  if not S.running or not inWorld() then return false end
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
    local out = {}
    if isArr and n > 0 then
      for i = 1, n do
        out[i] = ind .. encodeVal(v[i], pretty, depth + 1, seen)
      end
      seen[v] = nil
      return "[" .. nl .. table.concat(out, sep) .. nl .. indClose .. "]"
    end
    local keys = {}
    for k in pairs(v) do
      if type(k) == "string" then keys[#keys + 1] = k end
    end
    table.sort(keys)
    if #keys == 0 then
      seen[v] = nil
      return isArr and "[]" or "{}"
    end
    for i, k in ipairs(keys) do
      out[i] = ind .. jsonEscapeStr(k) .. colon .. encodeVal(v[k], pretty, depth + 1, seen)
    end
    seen[v] = nil
    return "{" .. nl .. table.concat(out, sep) .. nl .. indClose .. "}"
  end
  error("unsupported JSON type: " .. tv)
end

function Json.encode(value, pretty)
  return encodeVal(value, pretty == true, 0, {})
end

function Json.decode(str)
  if type(str) ~= "string" then return false, "expected string" end
  local len, pos = #str, 1

  local function skipWs()
    local _, e = str:find("^[ \t\r\n]*", pos)
    if e then pos = e + 1 end
  end

  local parseValue

  local function parseString()
    pos = pos + 1
    local chunks = {}
    while pos <= len do
      local c = str:sub(pos, pos)
      if c == '"' then
        pos = pos + 1
        return table.concat(chunks)
      elseif c == "\\" then
        pos = pos + 1
        local e = str:sub(pos, pos)
        if e == '"' or e == "\\" or e == "/" then chunks[#chunks + 1] = e; pos = pos + 1
        elseif e == "b" then chunks[#chunks + 1] = "\b"; pos = pos + 1
        elseif e == "f" then chunks[#chunks + 1] = "\f"; pos = pos + 1
        elseif e == "n" then chunks[#chunks + 1] = "\n"; pos = pos + 1
        elseif e == "r" then chunks[#chunks + 1] = "\r"; pos = pos + 1
        elseif e == "t" then chunks[#chunks + 1] = "\t"; pos = pos + 1
        elseif e == "u" then
          local hex = str:sub(pos + 1, pos + 4)
          local cp = tonumber(hex, 16)
          if #hex ~= 4 or not cp then error("invalid unicode escape at " .. pos) end
          pos = pos + 5
          if cp >= 0xD800 and cp <= 0xDBFF and str:sub(pos, pos + 1) == "\\u" then
            local lowHex = str:sub(pos + 2, pos + 5)
            local low = tonumber(lowHex, 16)
            if #lowHex == 4 and low and low >= 0xDC00 and low <= 0xDFFF then
              cp = 0x10000 + ((cp - 0xD800) << 10) + (low - 0xDC00)
              pos = pos + 6
            end
          end
          chunks[#chunks + 1] = codepointToUtf8(cp)
        else
          error("invalid escape \\" .. e .. " at " .. pos)
        end
      else
        local b = string.byte(c)
        if b < 0x20 then error("unescaped control char at " .. pos) end
        local nextEsc = str:find('["\\]', pos)
        local endPos = nextEsc and (nextEsc - 1) or len
        chunks[#chunks + 1] = str:sub(pos, endPos)
        pos = endPos + 1
      end
    end
    error("unterminated string")
  end

  local function parseNumber()
    local s, e = str:find("^%-?%d+%.?%d*[eE]?[%+%-]?%d*", pos)
    if not s then error("invalid number at " .. pos) end
    local num = tonumber(str:sub(s, e))
    if not num then error("invalid number at " .. pos) end
    pos = e + 1
    return num
  end

  local function parseArray()
    pos = pos + 1
    local arr = {}
    skipWs()
    if str:sub(pos, pos) == "]" then pos = pos + 1; return arr end
    local idx = 1
    while true do
      arr[idx] = parseValue()
      idx = idx + 1
      skipWs()
      local c = str:sub(pos, pos)
      if c == "]" then pos = pos + 1; return arr
      elseif c == "," then pos = pos + 1; skipWs()
      else error("expected ',' or ']' at " .. pos) end
    end
  end

  local function parseObject()
    pos = pos + 1
    local obj = {}
    skipWs()
    if str:sub(pos, pos) == "}" then pos = pos + 1; return obj end
    while true do
      if str:sub(pos, pos) ~= '"' then error("expected string key at " .. pos) end
      local key = parseString()
      skipWs()
      if str:sub(pos, pos) ~= ":" then error("expected ':' at " .. pos) end
      pos = pos + 1
      obj[key] = parseValue()
      skipWs()
      local c = str:sub(pos, pos)
      if c == "}" then pos = pos + 1; return obj
      elseif c == "," then pos = pos + 1; skipWs()
      else error("expected ',' or '}' at " .. pos) end
    end
  end

  parseValue = function()
    skipWs()
    if pos > len then error("unexpected end of JSON") end
    local c = str:sub(pos, pos)
    if c == '"' then return parseString()
    elseif c == "{" then return parseObject()
    elseif c == "[" then return parseArray()
    elseif c == "t" and str:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
    elseif c == "f" and str:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
    elseif c == "n" and str:sub(pos, pos + 3) == "null" then pos = pos + 4; return nil
    elseif c == "-" or (c >= "0" and c <= "9") then return parseNumber()
    end
    error("unexpected character '" .. c .. "' at " .. pos)
  end

  return pcall(function()
    local res = parseValue()
    skipWs()
    if pos <= len then error("trailing data at " .. pos) end
    return res
  end)
end

-- =============================================================================
-- PER-ACCOUNT JSON STORAGE
-- =============================================================================
local Store = {}

function Store.cfgName(uid)
  local key = tostring(uid or "0")
  if key == "0" or key == "-1" or key == "" then
    return APP.prefix .. "cfg_default"
  end
  return APP.prefix .. "cfg_" .. key
end

function Store.whName(uid)
  local key = tostring(uid or "0")
  if key == "0" or key == "-1" or key == "" then
    return APP.prefix .. "wh_default"
  end
  return APP.prefix .. "wh_" .. key
end

function Store.saveStatusMsgID(id)
  local clean = tostring(id or ""):match("^(%d+)$") or ""
  S.statusMsgID = clean
  if not HAS_STORAGE or S.userID == "0" or S.userID == "-1" then return end
  local fname = Store.whName(S.userID)
  if clean == "" then
    pcall(DeleteTextFile, fname)
  else
    pcall(SaveTextFile, fname, clean)
  end
end

local function normalizeCfg()
  if not MODE_INDEX[Cfg.Mode] then Cfg.Mode = "rotasi" end
  if not CONVERT_INDEX[Cfg.ConvertMode] then Cfg.ConvertMode = "off" end
  Cfg.SeedID             = math.max(1, toint(Cfg.SeedID))
  Cfg.PlatformID         = math.max(0, toint(Cfg.PlatformID))
  Cfg.MagBgPtht          = math.max(0, toint(Cfg.MagBgPtht))
  Cfg.MagBgSplice2       = math.max(0, toint(Cfg.MagBgSplice2))
  Cfg.StepX              = clamp(toint(Cfg.StepX), 1, 20)
  Cfg.PlantY             = clamp(toint(Cfg.PlantY), 0, 250)
  Cfg.MinReadyHarvest    = clamp(toint(Cfg.MinReadyHarvest), 1, 50000)
  Cfg.DelayPlantMs       = clamp(toint(Cfg.DelayPlantMs), 50, 2000)
  Cfg.DelayHarvestMs     = clamp(toint(Cfg.DelayHarvestMs), 50, 2000)
  Cfg.DelayPathMs        = clamp(toint(Cfg.DelayPathMs), 80, 1000)
  Cfg.DelayLongPathMs    = clamp(toint(Cfg.DelayLongPathMs), 120, 1000)
  Cfg.MagBgPnb           = math.max(0, toint(Cfg.MagBgPnb))
  Cfg.PnbX               = math.max(0, toint(Cfg.PnbX))
  Cfg.PnbY               = math.max(0, toint(Cfg.PnbY))
  Cfg.TelX               = math.max(0, toint(Cfg.TelX))
  Cfg.TelY               = math.max(0, toint(Cfg.TelY))
  Cfg.WalkDelay          = clamp(toint(Cfg.WalkDelay), 100, 1000)
  Cfg.TriggerWLGems      = math.max(1, toint(Cfg.TriggerWLGems))
  Cfg.TriggerDLGems      = math.max(1, toint(Cfg.TriggerDLGems))
  Cfg.TriggerBGLGems     = math.max(1, toint(Cfg.TriggerBGLGems))
  Cfg.SuckThreshold      = math.max(1, toint(Cfg.SuckThreshold))
  Cfg.SuckCooldownMs     = clamp(toint(Cfg.SuckCooldownMs), 1000, 300000)
  Cfg.TargetWorld        = tostring(Cfg.TargetWorld or ""):gsub("%s+", ""):upper()
  Cfg.WebhookUrl         = tostring(Cfg.WebhookUrl or ""):gsub("^%s+", ""):gsub("%s+$", "")
  Cfg.WebhookIntervalMin = clamp(toint(Cfg.WebhookIntervalMin), 1, 60)
end

local function mergeConfig(tbl)
  if type(tbl) ~= "table" then return end
  for k, def in pairs(Defaults) do
    local v = tbl[k]
    if v ~= nil and type(v) == type(def) then Cfg[k] = v end
  end
end

function Store.buildPayload(uid)
  local cfgTbl = {}
  for _, k in ipairs(CFG_KEYS) do cfgTbl[k] = Cfg[k] end
  return Json.encode({ version = 1, userID = tostring(uid or "0"), config = cfgTbl }, true)
end

function Store.markDirty(delayMs)
  S.dirtySaveAt = nowMs() + (delayMs or 600)
end

function Store.loadProfile(uid)
  local key = tostring(uid or "0")
  for k, v in pairs(Defaults) do Cfg[k] = v end
  S.statusMsgID = ""
  S.dirtySaveAt = nil
  if HAS_STORAGE then
    local defRaw = LoadTextFile(APP.prefix .. "cfg_default")
    if defRaw and defRaw ~= "" then
      local ok, data = Json.decode(defRaw)
      if ok and type(data) == "table" then
        mergeConfig(type(data.config) == "table" and data.config or data)
      end
    end
    if key ~= "0" and key ~= "-1" then
      local raw = LoadTextFile(Store.cfgName(key))
      if raw and raw ~= "" then
        local ok, data = Json.decode(raw)
        if ok and type(data) == "table" then
          mergeConfig(type(data.config) == "table" and data.config or data)
        end
      end
      local wh = LoadTextFile(Store.whName(key))
      if wh and wh:match("^%s*(%d+)%s*$") then
        S.statusMsgID = wh:match("^%s*(%d+)%s*$")
      end
    end
  end
  normalizeCfg()
  S.loadedUID = key
  S.profileLabel = HAS_STORAGE and (Store.cfgName(key) .. ".txt") or "memory (no storage)"
  return true
end

function Store.saveProfile(quiet)
  if not HAS_STORAGE then
    if not quiet then say("`4Storage API unavailable (need v1.55)") end
    return false
  end
  normalizeCfg()
  local fname = Store.cfgName(S.userID)
  local ok, err = SaveTextFile(fname, Store.buildPayload(S.userID))
  S.dirtySaveAt = nil
  if not quiet then
    if ok then
      say("`2Saved JSON: " .. fname .. ".txt")
      overlay("`2Saved " .. fname .. ".txt")
    else
      say("`4Save failed: " .. tostring(err))
    end
  end
  return ok
end

function Store.saveDefault(quiet)
  if not HAS_STORAGE then
    if not quiet then say("`4Storage API unavailable (need v1.55)") end
    return false
  end
  normalizeCfg()
  local fname = APP.prefix .. "cfg_default"
  local ok, err = SaveTextFile(fname, Store.buildPayload("default"))
  if not quiet then
    if ok then
      say("`2Saved global default: " .. fname .. ".txt")
      overlay("`2Saved " .. fname .. ".txt")
    else
      say("`4Save default failed: " .. tostring(err))
    end
  end
  return ok
end

function Store.resetProfile()
  if HAS_STORAGE then
    if S.userID ~= "0" and S.userID ~= "-1" then
      pcall(DeleteTextFile, Store.cfgName(S.userID))
      pcall(DeleteTextFile, Store.whName(S.userID))
    else
      pcall(DeleteTextFile, APP.prefix .. "cfg_default")
    end
  end
  Store.loadProfile(S.userID)
  say("`9Profile reset to defaults (" .. S.profileLabel .. ")")
  overlay("`9Profile reset")
end

function Store.flushIfDue(force)
  if not HAS_STORAGE or not S.dirtySaveAt then return end
  if force or nowMs() >= S.dirtySaveAt then Store.saveProfile(true) end
end

local function parseMagDialog(raw)
  local mx = tonumber(raw:match("embed_data|x|(%d+)"))
  local my = tonumber(raw:match("embed_data|y|(%d+)"))
  if not mx or not my then return end
  local clean = stripColors(raw)
  if clean:lower():find("currently empty", 1, true) then
    S.magCache[mx .. "," .. my] = { count = 0, name = "Empty" }
    return
  end
  local cntStr, nm = clean:match("currently has%s+([%d,]+)%s+([^|\r\n]+?)%s+stored")
  if not cntStr then cntStr, nm = clean:match("has%s+([%d,]+)%s+([^|\r\n]+?)%s+stored") end
  if not cntStr then cntStr, nm = clean:match("([%d,]+)%s+([A-Za-z][^|\r\n]+?)%s+stored") end
  if not cntStr then cntStr, nm = clean:match("Stock:?%s*([%d,]+)%s*([^|\r\n]*)") end
  if cntStr then
    local c = toint(cntStr:gsub(",", ""))
    local itemNm = (nm or ""):gsub("^%s+", ""):gsub("%s+$", "")
    S.magCache[mx .. "," .. my] = { count = c, name = (itemNm ~= "" and itemNm or "Item") }
  elseif not S.magDbgLogged then
    S.magDbgLogged = true
    say("`7[DBG Mag] " .. clean:gsub("[\r\n]+", " | "):sub(1, 220))
  end
end

local function summarizeMags(list)
  if type(list) ~= "table" or #list == 0 then
    return nil, "No Mag"
  end
  local known, total, nm = 0, 0, "Empty"
  for _, mp in ipairs(list) do
    local entry = S.magCache[mp.x .. "," .. mp.y]
    if entry then
      known = known + 1
      total = total + toint(entry.count)
      if entry.name and entry.name ~= "" and entry.name ~= "Empty" and nm == "Empty" then
        nm = entry.name
      end
    end
  end
  if known == 0 then
    return nil, "Not read yet"
  end
  return total, nm
end

-- =============================================================================
-- DISCORD WEBHOOK (Live PATCH + Locked Assets)
-- =============================================================================
local WH = {}

function WH.sendStatus(forceNew, syncVerbose)
  local url = tostring(Cfg.WebhookUrl or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if (not syncVerbose and not Cfg.EnableWebhook) or url == "" then
    if syncVerbose then say("`4Webhook URL is empty") end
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

  local w = worldInfo(false)
  local wn = (w and w.name) or "Lobby"
  local elapsed = (S.startTime > 0) and math.max(0, nowSec() - S.startTime) or 0
  local curGems = getGems(true)
  local profit = (S.startTime > 0) and (curGems - S.initGems) or 0

  local function formatStockLine(label, list, initKey)
    local cnt, nm = summarizeMags(list)
    if cnt == nil then
      return string.format("%s: `-` (wrench to sync)", label)
    end
    if S[initKey] == nil then
      S[initKey] = cnt
    end
    local diff = cnt - S[initKey]
    return string.format("%s: `%s` (`%s%s`) — %s",
      label, fmtNum(cnt), (diff >= 0 and "+" or ""), fmtNum(diff), nm)
  end

  local stockLines = {
    formatStockLine("PTHT", S.pthtMags, "initPthtStock"),
    formatStockLine("PNB",  S.pnbMags,  "initPnbStock"),
  }
  if #S.splice2Mags > 0 then
    stockLines[#stockLines + 1] = formatStockLine("Splice2", S.splice2Mags, "initSplice2Stock")
  end

  local embed = {
    author = { name = APP.name .. " | " .. APP.author },
    title  = "MASS ITEM STATUS",
    color  = (S.subMode == "PNB") and 15158332 or 3447003,
    fields = {
      {
        name   = "Account",
        value  = "**" .. S.name .. "** (`" .. S.userID .. "`)\nWorld: `" .. wn .. "`\nMode: `" .. Cfg.Mode .. "` (`" .. S.subMode .. "`)",
        inline = false,
      },
      {
        name   = "Farm Stats",
        value  = string.format("Planted: `%d` | Spliced: `%d`\nHarvested: `%d` | Cycles: `%d`\nReady Now: `%d`",
          S.plantedCount, S.splicedCount, S.harvestCount, S.cycles, S.readyTrees),
        inline = true,
      },
      {
        name   = "Gems & Locks",
        value  = string.format("Gems: `%s` (`%s%s`)\nDL: `%d` | BGL: `%d` | BLK: `%d`\nBGems Sucked: `%s`",
          fmtNum(curGems), (profit >= 0 and "+" or ""), fmtNum(profit),
          invCount(1796, false), invCount(7188, false), invCount(11550, false), fmtNum(S.bgemsSucked)),
        inline = true,
      },
      {
        name   = "Magplant Stock",
        value  = table.concat(stockLines, "\n"),
        inline = false,
      },
      {
        name   = "Magplants & Phase",
        value  = string.format("PTHT: `%d/%d` | S2: `%d/%d` | PNB: `%d/%d`\n`%s` | Runtime: `%s`",
          S.pthtMagIdx, #S.pthtMags, S.splice2MagIdx, #S.splice2Mags, S.pnbMagIdx, #S.pnbMags,
          S.phase, fmtTime(elapsed)),
        inline = false,
      },
    },
    footer    = { text = APP.name .. " v" .. APP.version .. " | Live PATCH" },
    image     = { url = WEBHOOK_IMAGE_URL },
    thumbnail = { url = WEBHOOK_THUMB_URL },
  }

  local iso = utcIsoNow()
  if iso then embed.timestamp = iso end

  local patchPayload = Json.encode({ embeds = { embed } }, false)
  local postPayload  = Json.encode({
    username   = WEBHOOK_USERNAME,
    avatar_url = WEBHOOK_AVATAR_URL,
    embeds     = { embed },
  }, false)
  local baseUrl = url:gsub("%?.*$", ""):gsub("/+$", "")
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
    end, "Mass Item WH Status")
    if queued then return true end
  end

  local hdr = {
    ["Content-Type"] = "application/json",
    ["User-Agent"]   = "Mozilla/5.0",
  }
  if msgID ~= "" and not forceNewBool then
    local ok, r = pcall(MakeRequest, baseUrl .. "/messages/" .. msgID, "PATCH", hdr, patchPayload, 10000)
    if ok and r and not r.error and (tonumber(r.status) or 0) >= 200 and (tonumber(r.status) or 0) < 300 then
      if syncVerbose then say("`2Webhook status updated (PATCH)") end
      return true
    end
    if ok and r and tonumber(r.status) == 404 then
      Store.saveStatusMsgID("")
    else
      if syncVerbose then
        say("`4Webhook PATCH failed: status=" .. tostring(ok and r and r.status or "err")
          .. " " .. tostring(ok and r and r.errorMessage or r):sub(1, 100))
      end
      return false
    end
  end

  local ok, r = pcall(MakeRequest, baseUrl .. "?wait=true", "POST", hdr, postPayload, 10000)
  if ok and r and not r.error and (tonumber(r.status) or 0) >= 200 and (tonumber(r.status) or 0) < 300 and r.content then
    local id = r.content:match('"id"%s*:%s*"(%d+)"')
    if id then Store.saveStatusMsgID(id) end
    if syncVerbose then say("`2Webhook status posted (POST)") end
    return true
  end
  if syncVerbose then
    say("`4Webhook POST failed: status=" .. tostring(ok and r and r.status or "err")
      .. " " .. tostring(ok and r and r.errorMessage or r):sub(1, 100))
  end
  return false
end

-- =============================================================================
-- MULTI-MAGPLANT BG SCANNER & TELEPHONE SCANNER
-- =============================================================================
local function scanMagByBg(bgId)
  local w = worldInfo(true)
  if not w or bgId <= 0 then return {} end
  local list = {}
  local step = 50
  for cy = 0, w.height - 1, step do
    for cx = 0, w.width - 1, step do
      local cw = math.min(step, w.width - cx)
      local ch = math.min(step, w.height - cy)
      local ok, tiles = pcall(Client.GetTiles, cx, cy, cw, ch)
      if ok and type(tiles) == "table" then
        for _, t in ipairs(tiles) do
          if t.fg == 5638 and t.bg == bgId then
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

local function scanNearestTelephone()
  local w = worldInfo(true)
  local px, py = myPos()
  if not w or not px then return false end
  local bestX, bestY, bestDist2 = nil, nil, math.huge
  local step = 50
  for cy = 0, w.height - 1, step do
    for cx = 0, w.width - 1, step do
      local cw = math.min(step, w.width - cx)
      local ch = math.min(step, w.height - cy)
      local ok, tiles = pcall(Client.GetTiles, cx, cy, cw, ch)
      if ok and type(tiles) == "table" then
        for _, t in ipairs(tiles) do
          if t.fg == 3898 then
            local dx, dy = t.x - px, t.y - py
            local d2 = dx * dx + dy * dy
            if d2 < bestDist2 then
              bestDist2 = d2
              bestX, bestY = t.x, t.y
            end
          end
        end
      end
      Sleep(0)
    end
  end
  if bestX then
    Cfg.TelX, Cfg.TelY = bestX, bestY
    Store.markDirty(300)
    say("`2Telephone found -> (" .. bestX .. ", " .. bestY .. ")")
    return true
  end
  say("`4No Telephone (3898) found.")
  return false
end

local function scanAllMags()
  local w = worldInfo(true)
  if not w then
    say("`4Join a world first to scan.")
    return false
  end
  S.pthtMags = scanMagByBg(Cfg.MagBgPtht)
  S.splice2Mags = scanMagByBg(Cfg.MagBgSplice2)
  S.pnbMags = scanMagByBg(Cfg.MagBgPnb)
  S.pthtMagIdx = 1
  S.splice2MagIdx = 1
  S.pnbMagIdx = 1
  if S.bGemID == 0 then
    local okI, info = pcall(GetItemInfo, "Black Gems")
    if okI and info and info.id then S.bGemID = info.id end
  end
  if Cfg.TelX == 0 and Cfg.TelY == 0 then
    scanNearestTelephone()
  end
  say(string.format("`2Scan OK | PTHT: %d (BG %d) | Splice2: %d (BG %d) | PNB: %d (BG %d)",
    #S.pthtMags, Cfg.MagBgPtht, #S.splice2Mags, Cfg.MagBgSplice2, #S.pnbMags, Cfg.MagBgPnb))
  return true
end

-- =============================================================================
-- PNB CGT LOGIC (Cheats, Convert 0% Tax, Suck BGems)
-- =============================================================================
local function buyCheats()
  if not Cfg.AutoBuyCheats then return false end
  suppressProfile(3500)
  SendPacket(2, "action|dialog_return\ndialog_name|buycheat\ndialog_name|cheats\nbuttonClicked|1\n")
  return true
end

local function cheatOn()
  if not S.running then return end
  S.cheatOn = true
  S.pthtCheatsOn = false
  S.cheatVerifyAt = nowMs() + 4500
  S.verifyStartGems = getGems(true)
  suppressProfile(3500)
  SendPacket(2, "action|dialog_return\ndialog_name|cheats\n" ..
    "check_autofarm|1\ncheck_bfg|1\n" ..
    "check_autobuff|" .. (Cfg.AutoBuff and 1 or 0) .. "\n" ..
    "check_autoremote|" .. (Cfg.AutoRemote and 1 or 0) .. "\n" ..
    "check_gems|" .. (Cfg.NoGemsDrop and 1 or 0) .. "\n" ..
    "check_lonely|0\ncheck_ignoreo|0\ncheck_ignoref|0")
end

local function cheatPthtOn()
  if not S.running then return end
  S.cheatOn = false
  S.pthtCheatsOn = true
  suppressProfile(3500)
  SendPacket(2, "action|dialog_return\ndialog_name|cheats\n" ..
    "check_autofarm|0\ncheck_bfg|0\n" ..
    "check_autobuff|" .. (Cfg.AutoBuff and 1 or 0) .. "\n" ..
    "check_autoremote|" .. (Cfg.AutoRemote and 1 or 0) .. "\n" ..
    "check_gems|" .. (Cfg.NoGemsDrop and 1 or 0) .. "\n" ..
    "check_lonely|0\ncheck_ignoreo|0\ncheck_ignoref|0")
end

local function ensurePthtCheats()
  if S.needBuyCheats then
    S.needBuyCheats = false
    buyCheats()
    sleepWait(500, true)
    S.pthtCheatsOn = false
  end
  if not S.pthtCheatsOn then
    cheatPthtOn()
    sleepWait(200, true)
  end
end

local function cheatOff()
  S.cheatOn = false
  S.pthtCheatsOn = false
  S.cheatVerifyAt = 0
  S.cheatRecoverTry = 0
  suppressProfile(3500)
  SendPacket(2, "action|dialog_return\ndialog_name|cheats\n" ..
    "check_autofarm|0\ncheck_bfg|0\n" ..
    "check_autobuff|0\ncheck_autoremote|0\n" ..
    "check_gems|0\n" ..
    "check_lonely|0\ncheck_ignoreo|0\ncheck_ignoref|0")
end

local function suckBGems(force)
  if not force and not Cfg.SuckBgems then return end
  local t = nowMs()
  if not force and (t - S.lastSuck) < Cfg.SuckCooldownMs then return end
  if not inWorld() then return end
  local known = S.bGemID > 0
  local cnt = known and objCount(S.bGemID) or -1
  if not force then
    if known and cnt < Cfg.SuckThreshold then return end
    if known and S.suckBase > 0 and cnt >= S.suckBase and (t - S.lastSuck) < Cfg.SuckCooldownMs * 3 then return end
  end
  S.lastSuck, S.suckBase = t, math.max(cnt, 0)
  if cnt > 0 then S.bgemsSucked = S.bgemsSucked + cnt end
  suppressProfile(3500)
  local ok, me = pcall(GetLocal)
  local nid = (ok and type(me) == "table" and me.netid ~= -1) and toint(me.netid) or nil
  SendPacket(2, "action|dialog_return\ndialog_name|popup\n" ..
    (nid and ("netID|" .. nid .. "|\n") or "") .. "buttonClicked|bgem_suckall\n")
  say("`2Suck BGems (" .. (known and fmtNum(cnt) or "timer") .. ")")
end

local function bankDeposit(amt)
  if amt <= 0 then return end
  suppressProfile(3500)
  SendPacket(2, "action|dialog_return\ndialog_name|bank_deposit\nbgl_count|" .. toint(amt))
  S.lastBankDep = nowMs()
  say("`2Bank Deposit: " .. amt .. " BGL")
end

local function autoConvert()
  if Cfg.ConvertMode == "off" then return end
  local t = nowMs()
  if (t - S.lastConvert) < 2000 then return end
  S.lastConvert = t

  local gems = getGems(true)
  local wl, dl, bgl, blk = invCount(242, true), invCount(1796, true), invCount(7188, true), invCount(11550, true)
  local telSet = (Cfg.TelX > 0 or Cfg.TelY > 0)
  local tel = "action|dialog_return\ndialog_name|telephone\nnum|53785|\nx|" .. Cfg.TelX .. "|\ny|" .. Cfg.TelY .. "|\nbuttonClicked|"

  if gems > S.lastGems then S.earnedGems = S.earnedGems + (gems - S.lastGems) end
  S.lastGems = gems

  if blk >= 250 and bgl >= 100 and (t - S.lastBankDep) > 10000 then
    bankDeposit(bgl)
    return
  end

  if wl >= 100 and dl < 250 then
    rawPkt({ type = 10, value = 242 })
    return
  elseif dl >= 100 and bgl < 240 and telSet then
    SendPacket(2, tel .. "bglconvert")
    return
  elseif bgl >= 100 and blk < 250 then
    suppressProfile(3500)
    SendPacket(2, "action|dialog_return\ndialog_name|info_box\nbuttonClicked|make_bgl")
    return
  end

  if Cfg.ConvertMode == "wl" then
    if gems >= Cfg.TriggerWLGems and wl < 100 then
      SendPacket(2, "action|buy\nitem|buy_worldlockpack")
    end
  elseif Cfg.ConvertMode == "dl" then
    if gems >= Cfg.TriggerDLGems and dl < 100 and telSet then
      SendPacket(2, tel .. "dlconvert")
    end
  elseif Cfg.ConvertMode == "bgl_tax" then
    if gems >= Cfg.TriggerBGLGems and bgl < 240 and telSet then
      SendPacket(2, tel .. "bglconvert2")
    end
  end
end

-- =============================================================================
-- PTHT & SPLICE LOGIC (Reference PlantY Parity, Flags 32, No UWS)
-- =============================================================================
local function resolvePlantBounds(w)
  local plantY = (Cfg.PlantY > 0 and Cfg.PlantY < w.height) and Cfg.PlantY or math.max(1, w.height - 2)
  local refX = math.min(20, math.max(0, w.width - 1))
  local refY = math.min((plantY % 2 == 0) and 20 or 21, math.max(0, w.height - 1))
  local okRef, refTile = pcall(GetTile, refX, refY)
  if okRef and refTile and not (refTile.fg == 0 or refTile.fg == Cfg.SeedID) then
    plantY = math.max(0, plantY - 1)
  end
  local startY = (plantY % 2 == 0) and 0 or 1
  return startY, plantY
end

local function isTreeReady(tile)
  return tile and type(tile.extra) == "table" and tile.extra.ready == true
end

local function isGrowingTree(tile)
  if not tile or type(tile.extra) ~= "table" then return false end
  if tile.extra.ready == true then return false end
  if Cfg.Mode == "splice" then
    return tile.extra.seedid ~= nil or tile.extra.growth ~= nil
  end
  return tile.fg == Cfg.SeedID
end

local function isPlantableAbove(x, y, worldH)
  if y + 1 >= worldH then return false end
  local okB, below = pcall(GetTile, x, y + 1)
  if not okB or not below then return false end
  if Cfg.PlatformID > 0 then
    return below.fg == Cfg.PlatformID
  end
  return below.fg ~= 0
end

local function takeRemoteFromList(list, idx, label)
  local mp = list[idx]
  if not mp then
    say("`4No " .. label .. " available (index " .. idx .. "/" .. #list .. ")")
    return false
  end
  S.remoteGot = false
  S.takingRemote = true
  S.phase = string.format("Remote %s #%d", label, idx)
  local standY = math.max(0, mp.y - 1)
  if not tPath(mp.x, standY, Cfg.DelayPathMs) then
    S.takingRemote = false
    return false
  end
  sleepWait(200, true)
  rawPkt({ type = 3, flags = 32, value = 32, px = mp.x, py = mp.y, x = mp.x * 32, y = mp.y * 32 })
  sleepWait(250, true)
  SendPacket(2,
    "action|dialog_return\ndialog_name|magplant_edit\nx|" .. mp.x .. "|\ny|" .. mp.y .. "|\nbuttonClicked|getRemote\n\n")
  local t0 = nowMs()
  while S.running and not S.remoteGot and (nowMs() - t0) < 4000 do
    if not sleepWait(100, true) then break end
  end
  S.takingRemote = false
  return S.remoteGot
end

local function collectReadyTrees(w)
  local list = {}
  local unready = 0
  local startY, plantY = resolvePlantBounds(w)
  for x = 0, w.width - 1 do
    local band = math.floor(x / math.max(1, Cfg.StepX))
    local descending = (band % 2 == 0)
    local y1, y2, yStep = startY, plantY, 2
    if descending then y1, y2, yStep = plantY, startY, -2 end
    for y = y1, y2, yStep do
      local okT, tile = pcall(GetTile, x, y)
      if okT and isTreeReady(tile) then
        if Cfg.Mode == "splice" or tile.fg == Cfg.SeedID then
          if Cfg.PlatformID <= 0 or isPlantableAbove(x, y, w.height) then
            list[#list + 1] = { x = x, y = y }
          end
        end
      elseif okT and isGrowingTree(tile) then
        unready = unready + 1
      end
    end
    Sleep(0)
  end
  S.readyTrees = #list
  return list, unready
end

local function harvestReady(list)
  if #list == 0 then return 0 end
  local w = worldInfo(false)
  if not w then return 0 end
  local done = 0
  pcall(EditToggle, "Ghost Fly", true)
  S.phase = "Harvesting (" .. #list .. ")"
  for _, pos in ipairs(list) do
    if not S.running or not inWorld() then break end
    local okT, cur = pcall(GetTile, pos.x, pos.y)
    if okT and isTreeReady(cur) then
      if tPath(pos.x, pos.y, Cfg.DelayPathMs) then
        local ok2, cur2 = pcall(GetTile, pos.x, pos.y)
        if ok2 and isTreeReady(cur2) and (Cfg.Mode == "splice" or cur2.fg == Cfg.SeedID) then
          local safe = true
          if Cfg.PlatformID > 0 then
            local maxDx = math.min(Cfg.StepX - 1, w.width - 1 - pos.x)
            for dx = 0, maxDx do
              local okS, sTile = pcall(GetTile, pos.x + dx, pos.y)
              if okS and sTile and sTile.fg == Cfg.PlatformID then
                safe = false
                break
              end
            end
          end
          if safe then
            rawPkt({
              type  = 3,
              flags = 32,
              value = 18,
              x     = pos.x * 32,
              y     = pos.y * 32,
              px    = pos.x,
              py    = pos.y,
            })
            sleepWait(Cfg.DelayHarvestMs, true)
            S.harvestCount = S.harvestCount + 1
            done = done + 1
          end
        end
      end
    end
  end
  if done > 0 then
    S.cycles = S.cycles + 1
    say("`2Harvested " .. done .. " tree(s)")
    respawnPlayer()
  end
  return done
end

local function plantEmptyColumn(x, startY, plantY, descending, wWidth, wHeight)
  local planted = 0
  local y1, y2, yStep = startY, plantY, 2
  if descending then y1, y2, yStep = plantY, startY, -2 end
  S.phase = "Planting X=" .. x
  local maxDx = math.min(Cfg.StepX - 1, wWidth - 1 - x)
  for y = y1, y2, yStep do
    if not S.running or not inWorld() or S.pthtMagEmpty then break end
    for dx = 0, maxDx do
      local tx = x + dx
      local okT, tile = pcall(GetTile, tx, y)
      if okT and tile and tile.fg == 0 and isPlantableAbove(tx, y, wHeight) then
        if findTP(tx, y, 5640, Cfg.DelayPlantMs) then
          S.plantedCount = S.plantedCount + 1
          planted = planted + 1
        end
        break
      end
    end
  end
  return planted
end

local function spliceColumn(x, startY, plantY, descending, wWidth)
  local spliced = 0
  local y1, y2, yStep = startY, plantY, 2
  if descending then y1, y2, yStep = plantY, startY, -2 end
  S.phase = "Splice S2 X=" .. x
  local maxDx = math.min(Cfg.StepX - 1, wWidth - 1 - x)
  for y = y1, y2, yStep do
    if not S.running or not inWorld() or S.pthtMagEmpty then break end
    for dx = 0, maxDx do
      local tx = x + dx
      local okT, tile = pcall(GetTile, tx, y)
      if okT and tile and tile.fg == Cfg.SeedID then
        if findTP(tx, y, 5640, Cfg.DelayPlantMs) then
          S.splicedCount = S.splicedCount + 1
          spliced = spliced + 1
        end
        break
      end
    end
  end
  return spliced
end

local function stepSpliceMode()
  local w = worldInfo(false)
  if not w then return end
  ensurePthtCheats()
  local startY, plantY = resolvePlantBounds(w)

  local ready, unready = collectReadyTrees(w)
  if #ready >= Cfg.MinReadyHarvest then
    harvestReady(ready)
    return
  end

  if #S.pthtMags == 0 or #S.splice2Mags == 0 then
    scanAllMags()
  end

  local didWork = false
  local maxColX = math.max(0, w.width - Cfg.StepX)

  -- Pass 1: tanam semua Seed 1 dari Mag 1
  local hasAnyEmpty = false
  for x = 0, maxColX, Cfg.StepX do
    local maxDx = math.min(Cfg.StepX - 1, w.width - 1 - x)
    for y = plantY, startY, -2 do
      for dx = 0, maxDx do
        local tx = x + dx
        local okT, tile = pcall(GetTile, tx, y)
        if okT and tile and tile.fg == 0 and isPlantableAbove(tx, y, w.height) then
          hasAnyEmpty = true
          break
        end
      end
      if hasAnyEmpty then break end
    end
    if hasAnyEmpty then break end
  end

  if hasAnyEmpty and S.pthtMagIdx <= #S.pthtMags then
    S.pthtMagEmpty = false
    S.phase = "Splice: Remote S1"
    if takeRemoteFromList(S.pthtMags, S.pthtMagIdx, "PTHT/S1") then
      pcall(EditToggle, "Ghost Fly", true)
      local pTotal, colIdx = 0, 0
      for x = 0, maxColX, Cfg.StepX do
        if not S.running or not inWorld() or S.pthtMagEmpty then break end
        local descending = (colIdx % 2 == 0)
        colIdx = colIdx + 1
        pTotal = pTotal + plantEmptyColumn(x, startY, plantY, descending, w.width, w.height)
      end
      if S.pthtMagEmpty then
        S.pthtMagEmpty = false
        if S.pthtMagIdx < #S.pthtMags then
          S.pthtMagIdx = S.pthtMagIdx + 1
          say("`6Seed1 Mag empty -> next #" .. S.pthtMagIdx)
        end
      end
      if pTotal > 0 and S.running and inWorld() then
        didWork = true
        respawnPlayer()
      end
    end
  end

  -- Pass 2: splice semua Seed 2 dari Mag 2
  local hasAnySeed1 = false
  if S.running and inWorld() then
    for x = 0, maxColX, Cfg.StepX do
      local maxDx = math.min(Cfg.StepX - 1, w.width - 1 - x)
      for y = plantY, startY, -2 do
        for dx = 0, maxDx do
          local tx = x + dx
          local okT, tile = pcall(GetTile, tx, y)
          if okT and tile and tile.fg == Cfg.SeedID then
            hasAnySeed1 = true
            break
          end
        end
        if hasAnySeed1 then break end
      end
      if hasAnySeed1 then break end
    end
  end

  if hasAnySeed1 and S.running and inWorld() and S.splice2MagIdx <= #S.splice2Mags then
    S.pthtMagEmpty = false
    S.phase = "Splice: Remote S2"
    if takeRemoteFromList(S.splice2Mags, S.splice2MagIdx, "Splice2") then
      pcall(EditToggle, "Ghost Fly", true)
      local sTotal, colIdx = 0, 0
      for x = 0, maxColX, Cfg.StepX do
        if not S.running or not inWorld() or S.pthtMagEmpty then break end
        local descending = (colIdx % 2 == 0)
        colIdx = colIdx + 1
        sTotal = sTotal + spliceColumn(x, startY, plantY, descending, w.width)
      end
      if S.pthtMagEmpty then
        S.pthtMagEmpty = false
        if S.splice2MagIdx < #S.splice2Mags then
          S.splice2MagIdx = S.splice2MagIdx + 1
          say("`6Seed2 Mag empty -> next #" .. S.splice2MagIdx)
        end
      end
      if sTotal > 0 and S.running and inWorld() then
        didWork = true
        respawnPlayer()
      end
    end
  end

  if not didWork then
    if #ready > 0 and unready == 0 then
      harvestReady(ready)
      return
    end
    S.phase = "Waiting trees (" .. S.readyTrees .. "/" .. Cfg.MinReadyHarvest .. ")"
    sleepWait(3000, true)
  end
end

local function stepRotasiMode()
  local w = worldInfo(false)
  if not w then return end

  if S.subMode == "PTHT" then
    if S.pthtMagEmpty then
      S.pthtMagEmpty = false
      if S.pthtMagIdx < #S.pthtMags then
        S.pthtMagIdx = S.pthtMagIdx + 1
        say("`6PTHT Mag empty -> next #" .. S.pthtMagIdx)
        return
      end
      S.pthtMagIdx = 1
      S.subMode = "PNB"
      say("`6All PTHT Mags empty -> switching to PNB")
      return
    end

    ensurePthtCheats()
    local ready, unready = collectReadyTrees(w)
    if #ready >= Cfg.MinReadyHarvest then
      harvestReady(ready)
      return
    end

    if #S.pthtMags == 0 then
      S.pthtMags = scanMagByBg(Cfg.MagBgPtht)
      S.pthtMagIdx = 1
    end
    if not takeRemoteFromList(S.pthtMags, S.pthtMagIdx, "PTHT") then
      if S.pthtMagIdx < #S.pthtMags then
        S.pthtMagIdx = S.pthtMagIdx + 1
      else
        S.subMode = "PNB"
        say("`6No PTHT Mag ready -> switching to PNB")
      end
      return
    end

    local startY, plantY = resolvePlantBounds(w)
    pcall(EditToggle, "Ghost Fly", true)
    local planted = 0
    local colIdx = 0
    for x = 0, math.max(0, w.width - Cfg.StepX), Cfg.StepX do
      if not S.running or not inWorld() or S.pthtMagEmpty then break end
      local descending = (colIdx % 2 == 0)
      colIdx = colIdx + 1
      planted = planted + plantEmptyColumn(x, startY, plantY, descending, w.width, w.height)
    end
    if planted > 0 and S.running and inWorld() then
      respawnPlayer()
    elseif planted == 0 and not S.pthtMagEmpty then
      if #ready > 0 and unready == 0 then
        harvestReady(ready)
      else
        S.phase = "Waiting trees (" .. S.readyTrees .. "/" .. Cfg.MinReadyHarvest .. ")"
        sleepWait(3000, true)
      end
    end
  elseif S.subMode == "PNB" then
    if S.pnbMagEmpty then
      cheatOff()
      S.pnbMagEmpty = false
      if S.pnbMagIdx < #S.pnbMags then
        S.pnbMagIdx = S.pnbMagIdx + 1
        say("`6PNB Mag empty -> next #" .. S.pnbMagIdx)
        return
      end
      S.pnbMagIdx = 1
      S.subMode = "PTHT"
      say("`6All PNB Mags empty -> switching back to PTHT")
      return
    end

    if S.needBuyCheats then
      S.needBuyCheats = false
      buyCheats()
      sleepWait(800, true)
      if S.cheatOn and S.running then
        cheatOn()
      end
    end

    if not S.cheatOn then
      pcall(EditToggle, "Ghost Fly", false)
      if #S.pnbMags == 0 then
        S.pnbMags = scanMagByBg(Cfg.MagBgPnb)
        S.pnbMagIdx = 1
      end
      if not takeRemoteFromList(S.pnbMags, S.pnbMagIdx, "PNB") then
        if S.pnbMagIdx < #S.pnbMags then
          S.pnbMagIdx = S.pnbMagIdx + 1
        else
          S.subMode = "PTHT"
          say("`6No PNB Mag ready -> returning to PTHT")
          sleepWait(2000, true)
        end
        return
      end
      if Cfg.PnbX > 0 or Cfg.PnbY > 0 then
        moveToTile(Cfg.PnbX, Cfg.PnbY)
      end
      pcall(SetItemSelected, 18)
      if not sleepWait(700, true) then return end
      S.cheatRecoverTry = 0
      cheatOn()
      S.phase = "PNB Active"
      say("`2PNB started")
    end

    if S.cheatOn and S.cheatVerifyAt > 0 and nowMs() >= S.cheatVerifyAt then
      S.cheatVerifyAt = 0
      if getGems(true) ~= S.verifyStartGems then
        S.cheatRecoverTry = 0
      elseif S.cheatRecoverTry < 3 then
        S.cheatRecoverTry = S.cheatRecoverTry + 1
        pcall(SetItemSelected, 18)
        if Cfg.AutoBuyCheats and S.cheatRecoverTry >= 2 then
          buyCheats()
          sleepWait(800, true)
        end
        if S.running then
          cheatOn()
          say("`9PNB retry cheats (" .. S.cheatRecoverTry .. "/3)")
        end
      end
    end

    autoConvert()
    suckBGems(false)
    sleepWait(500, true)
  end
end

-- =============================================================================
-- HOOKS (Lightweight - NO Sleep / File I/O / RunThread)
-- =============================================================================
local function onVariant(var)
  local ev, v1, v2 = var[0], var[1], var[2]
  if ev == "OnDialogRequest" and type(v1) == "string" and v1:find("MAGPLANT 5000", 1, true) then
    parseMagDialog(v1)
    if not S.running then return false end
    if not S.takingRemote and v1:find("currently empty", 1, true) then
      if S.subMode == "PNB" then
        S.pnbMagEmpty = true
      else
        S.pthtMagEmpty = true
      end
    end
    return true
  end
  if not S.running then return false end

  if ev == "OnTalkBubble" and type(v2) == "string" then
    if v2:find("MAGPLANT 5000 Remote", 1, true) then
      S.remoteGot = true
      return true
    end
    if not S.takingRemote and v2:find("MAGPLANT 5000 is empty", 1, true) then
      if S.subMode == "PNB" then
        S.pnbMagEmpty = true
      else
        S.pthtMagEmpty = true
      end
      return true
    end
  elseif ev == "OnDialogRequest" and type(v1) == "string" then
    if v1:find("Telephone", 1, true) and (Cfg.ConvertMode == "dl" or Cfg.ConvertMode == "bgl_tax") then
      return true
    end
    if nowMs() < S.suppressProfileUntil and isProfileDialog(v1) then
      return true
    end
  elseif ev == "OnConsoleMessage" and type(v1) == "string" then
    local low = v1:lower()
    if v1:find("Your body has turned to ice", 1, true) or v1:find("Frozen mod", 1, true) then
      S.frozenUntil = nowMs() + 31000
    elseif v1:find("moving way too fast", 1, true) then
      S.frozenUntil = math.max(S.frozenUntil, nowMs() + 3000)
    end
    if low:find("cheater", 1, true) and (low:find("expired", 1, true) or low:find("don't have", 1, true)) and Cfg.AutoBuyCheats then
      S.needBuyCheats = true
    end
    if Cfg.AutoReconnect then
      if v1:find("Where would you like to go", 1, true) then
        S.joinReq = true
      elseif low:find("you have been kicked", 1, true) or low:find("connection lost", 1, true) then
        S.kickTimes[#S.kickTimes + 1] = nowSec()
        S.joinReq = true
      end
    end
  end

  return false
end

local function onRaw(pkt)
  if S.picking and pkt.type == 3 and pkt.value == 32 then
    local tx, ty = math.max(0, toint(pkt.px)), math.max(0, toint(pkt.py))
    if S.picking == "PNB" then
      Cfg.PnbX, Cfg.PnbY = tx, ty
      say("`2PNB Position set -> (" .. tx .. ", " .. ty .. ")")
    elseif S.picking == "TEL" then
      Cfg.TelX, Cfg.TelY = tx, ty
      say("`2Telephone set -> (" .. tx .. ", " .. ty .. ")")
    end
    overlay("`2Set " .. S.picking .. ": " .. tx .. ", " .. ty)
    S.picking = nil
    Store.markDirty(300)
    return true
  end
  return false
end

local function onWorldChanged(current, _previous)
  Cache.worldT = -1e9
  if (not current or current == "") and S.running and Cfg.AutoReconnect then
    S.joinReq = true
    S.cheatOn = false
    S.pthtCheatsOn = false
    S.cheatVerifyAt = 0
    S.cheatRecoverTry = 0
  end
end

-- =============================================================================
-- GUI (UI.Window - 4 Tabs: PTHT & Splice | PNB | Position | Webhook & Profile)
-- =============================================================================
local UIApp = {}
local Bound, Buttons, uid = {}, {}, 0

local function nid(prefix)
  uid = uid + 1
  return prefix .. "_" .. uid
end

local function refreshUI()
  local dirtyTag = S.dirtySaveAt and " *" or ""
  local w = worldInfo(false)
  local wn = (w and w.name) or "Lobby"
  pcall(UI.Set, "ui_meta", { text = S.name .. " (" .. S.userID .. ") | " .. (S.running and "RUNNING" or "STOPPED") .. dirtyTag })
  pcall(UI.Set, "ui_live", { text = string.format("%s | %s | %s", S.phase, wn, S.subMode) })
  pcall(UI.Set, "ui_stats", {
    text = string.format("Plant: %d | Splice: %d | Harvest: %d | Cycles: %d | Ready: %d",
      S.plantedCount, S.splicedCount, S.harvestCount, S.cycles, S.readyTrees),
  })
  pcall(UI.Set, "ui_names", {
    text = string.format("Seed: %s | Plat: %s", itemName(Cfg.SeedID), Cfg.PlatformID > 0 and itemName(Cfg.PlatformID) or "Any Ground"),
  })
  pcall(UI.Set, "ui_mags", {
    text = string.format("Mags | PTHT: %d/%d | S2: %d/%d | PNB: %d/%d",
      S.pthtMagIdx, #S.pthtMags, S.splice2MagIdx, #S.splice2Mags, S.pnbMagIdx, #S.pnbMags),
  })
  pcall(UI.Set, "ui_pnb_xy", { text = string.format("PNB : (%d, %d)", Cfg.PnbX, Cfg.PnbY) })
  pcall(UI.Set, "ui_tel_xy", { text = string.format("Tel : (%d, %d)", Cfg.TelX, Cfg.TelY) })
  local whTag = (S.statusMsgID ~= "" and ("MsgID: " .. S.statusMsgID)) or "MsgID: (new on send)"
  pcall(UI.Set, "ui_profile_info", { text = "File: " .. S.profileLabel .. " | " .. whTag })
  pcall(UI.Set, "ui_credit", { text = "Made by " .. APP.author .. " | v" .. APP.version .. " | " .. S.profileLabel })
end

function UIApp.syncFromCfg()
  for id, b in pairs(Bound) do
    if b.kind == "bool" then
      pcall(UI.Set, id, { value = Cfg[b.key] and true or false })
    elseif b.kind == "combo_mode" then
      pcall(UI.Set, id, { value = MODE_INDEX[Cfg.Mode] or 1 })
    elseif b.kind == "combo_conv" then
      pcall(UI.Set, id, { value = CONVERT_INDEX[Cfg.ConvertMode] or 1 })
    else
      pcall(UI.Set, id, { value = tostring(Cfg[b.key] or "") })
    end
  end
  refreshUI()
end

function UIApp.build()
  UI.Clear()
  Bound, Buttons, uid = {}, {}, 0

  UI.Window(WIN, { title = APP.name .. " by " .. APP.author .. " (v1.55)", width = 420, height = 515 })

  UI.Text("ui_meta", { parent = WIN, text = S.name .. " (" .. S.userID .. ") | STOPPED" })
  UI.Text("ui_live", { parent = WIN, text = "Idle | Lobby | PTHT" })
  UI.Text("ui_mags", { parent = WIN, text = "Mags | PTHT: 1/0 | S2: 1/0 | PNB: 1/0" })

  UI.Combo("cb_mode", {
    parent = WIN,
    text   = "Mode",
    items  = table.concat(MODE_LABELS, "|"),
    value  = MODE_INDEX[Cfg.Mode] or 1,
  })
  Bound["cb_mode"] = { key = "Mode", kind = "combo_mode" }

  local function btn(id, label, fn, same)
    if same then UI.SameLine(nid("sl")) end
    UI.Button(id, { text = label })
    Buttons[id] = fn
  end

  UI.Button("b_start", { parent = WIN, text = "  START  " })
  Buttons["b_start"] = function() S.reqStart = true end
  UI.SameLine(nid("sl"), { parent = WIN })
  UI.Button("b_stop", { parent = WIN, text = "  STOP   " })
  Buttons["b_stop"] = function() S.reqStop = true end
  UI.SameLine(nid("sl"), { parent = WIN })
  UI.Button("b_scan", { parent = WIN, text = "Scan Mags" })
  Buttons["b_scan"] = function() S.reqScan = true end

  UI.Separator(nid("sep"), { parent = WIN })

  local function check(key, label, same)
    if same then UI.SameLine(nid("sl")) end
    local id = "ck_" .. key
    UI.Checkbox(id, { text = label, value = Cfg[key] and true or false })
    Bound[id] = { key = key, kind = "bool" }
  end

  local function field(key, label, kind, w)
    local id = "in_" .. key
    local inputW = w or (kind == "int" and 95 or (kind == "str_upper" and 150 or 200))
    UI.Input(id, { text = label, value = tostring(Cfg[key] or ""), width = inputW })
    Bound[id] = { key = key, kind = kind }
  end

  if UI.BeginTabBar("mass_tabs", { parent = WIN }) then
    if UI.BeginTabItem("tab_farm", { text = "PTHT & Splice" }) then
      UI.Text("ui_stats", { text = "Plant: 0 | Splice: 0 | Harvest: 0 | Cycles: 0 | Ready: 0" })
      UI.Text("ui_names", { text = "Seed: - | Plat: Any Ground" })
      field("SeedID",          "Seed ID (PTHT/S1)", "int")
      field("PlatformID",      "Platform ID (0=Any)", "int")
      field("MagBgPtht",       "Mag BG (PTHT/S1)", "int")
      field("MagBgSplice2",    "Mag BG (Splice S2)", "int")
      field("StepX",           "Step X (10=MRay)", "int")
      field("PlantY",          "Plant Y (0=Auto)", "int")
      btn("bp_planty", "My Pos", function()
        local _, y = myPos()
        if y then
          Cfg.PlantY = math.max(0, y)
          Store.markDirty(300)
          UIApp.syncFromCfg()
          say("`2PlantY set -> " .. Cfg.PlantY)
          overlay("`2PlantY: " .. Cfg.PlantY)
        else
          overlay("`4Join a world first")
        end
      end, true)
      field("MinReadyHarvest", "Min Ready Harvest", "int")
      field("DelayPlantMs",    "Plant Delay (ms)", "int")
      field("DelayHarvestMs",  "Harvest Delay (ms)", "int")
      field("DelayPathMs",     "Path Delay (ms)", "int")
      field("DelayLongPathMs", "Long Path (ms)", "int")
      UI.Separator(nid("sep"))
      UI.Text("ui_delay_hint", { text = "Delay Preset (Plant/Harv/Path/Long):" })
      local function applyPreset(label, p, h, pa, lp)
        Cfg.DelayPlantMs = p
        Cfg.DelayHarvestMs = h
        Cfg.DelayPathMs = pa
        Cfg.DelayLongPathMs = lp
        normalizeCfg()
        Store.markDirty(300)
        UIApp.syncFromCfg()
        say(string.format("`2Delay Preset [%s] -> %d/%d/%d/%d ms", label, p, h, pa, lp))
        overlay("`2Preset: " .. label)
      end
      btn("bp_pre_fast", "Fast 60/80/120/160", function() applyPreset("Fast", 60, 80, 120, 160) end)
      btn("bp_pre_safe", "Safe 80/100/150/200", function() applyPreset("Safe", 80, 100, 150, 200) end, true)
      btn("bp_pre_max",  "Max 50/70/100/140", function() applyPreset("Max", 50, 70, 100, 140) end)
      UI.EndTabItem()
    end

    if UI.BeginTabItem("tab_pnb", { text = "PNB" }) then
      field("MagBgPnb", "PNB Mag BG", "int")
      UI.Combo("cb_conv", {
        text  = "Auto Convert",
        items = table.concat(CONVERT_LABELS, "|"),
        value = CONVERT_INDEX[Cfg.ConvertMode] or 1,
        width = 200,
      })
      Bound["cb_conv"] = { key = "ConvertMode", kind = "combo_conv" }
      check("AutoBuyCheats", "Auto Buy Cheats")
      check("AutoRemote",    "Auto Remote", true)
      check("AutoBuff",      "Auto Buff")
      check("NoGemsDrop",    "No Gems Drop", true)
      UI.Separator(nid("sep"))
      check("SuckBgems",      "Suck Black Gems")
      field("SuckThreshold",  "Suck Threshold", "int")
      field("SuckCooldownMs", "Suck Cooldown (ms)", "int")
      UI.EndTabItem()
    end

    if UI.BeginTabItem("tab_pos", { text = "Position" }) then
      UI.Text("ui_pnb_xy", { text = string.format("PNB : (%d, %d)", Cfg.PnbX, Cfg.PnbY) })
      btn("bw_pnb", "Wrench", function() S.picking = "PNB"; overlay("`6Wrench PNB tile") end, true)
      btn("bp_pnb", "My Pos", function()
        local x, y = myPos()
        if x then
          Cfg.PnbX, Cfg.PnbY = math.max(0, x), math.max(0, y)
          Store.markDirty(300)
          UIApp.syncFromCfg()
          say("`2PNB Position set -> (" .. Cfg.PnbX .. ", " .. Cfg.PnbY .. ")")
        else
          overlay("`4Join a world first")
        end
      end, true)
      UI.Text("ui_tel_xy", { text = string.format("Tel : (%d, %d)", Cfg.TelX, Cfg.TelY) })
      btn("bw_tel", "Wrench", function() S.picking = "TEL"; overlay("`6Wrench Telephone tile") end, true)
      btn("bs_tel", "Scan Tel", function() S.reqScanTel = true end, true)
      UI.Separator(nid("sep"))
      check("AutoReconnect", "Auto-Reconnect")
      field("TargetWorld", "Reconnect World", "str_upper")
      field("WalkDelay",   "Walk Delay (ms)", "int")
      UI.EndTabItem()
    end

    if UI.BeginTabItem("tab_wh", { text = "Webhook & Profile" }) then
      UI.Text("ui_profile_info", { text = "File: " .. S.profileLabel .. " | MsgID: (new on send)" })
      btn("b_save",    "Save Now",     function() S.reqSave = true end)
      btn("b_reload",  "Reload",       function() S.reqReload = true end, true)
      btn("b_savedef", "Save Default", function() S.reqSaveDef = true end, true)
      btn("b_reset",   "Reset",        function() S.reqReset = true end, true)
      UI.Separator(nid("sep"))
      check("EnableWebhook",      "Enable Webhook (Live PATCH)")
      field("WebhookUrl",         "Webhook URL", "str", 230)
      field("WebhookIntervalMin", "Interval (min)", "int")
      btn("b_test_wh",  "Test Webhook",   function() S.reqTestWH = true end)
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
  elseif b.kind == "combo_mode" then
    Cfg.Mode = MODES[clamp(toint(val), 1, #MODES)] or "rotasi"
  elseif b.kind == "combo_conv" then
    Cfg.ConvertMode = CONVERT_MODES[clamp(toint(val), 1, #CONVERT_MODES)] or "off"
  elseif b.kind == "int" then
    local n = tonumber(val)
    if n then Cfg[b.key] = math.floor(n) end
  elseif b.kind == "str_upper" then
    Cfg[b.key] = tostring(val or ""):gsub("%s+", ""):upper()
  else
    local newVal = tostring(val or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if b.key == "WebhookUrl" and newVal ~= Cfg.WebhookUrl then
      S.statusMsgID = ""
      S.reqClearWhMsg = true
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

Script.On("OnVariant", "mass_var", onVariant)
Script.On("OnSendPacketRaw", "mass_raw", onRaw)
Script.On("OnWorldChanged", "mass_world", onWorldChanged)
Script.On("OnUI", "mass_ui", onUI)

while true do
  if updateIdentity() then
    Store.loadProfile(S.userID)
    UIApp.syncFromCfg()
    say("`2Loaded JSON profile for UserID " .. S.userID)
  end

  if S.reqScan then
    S.reqScan = false
    scanAllMags()
    refreshUI()
  end

  if S.reqScanTel then
    S.reqScanTel = false
    scanNearestTelephone()
    refreshUI()
  end

  if S.reqStart then
    S.reqStart = false
    if not S.running then
      if not inWorld() then
        say("`4Join a world first.")
      else
        local w = worldInfo(true)
        if w and w.name then
          S.sessionWorld = w.name:upper()
          S.wasInWorld = true
        end
        scanAllMags()
        S.initPthtStock = select(1, summarizeMags(S.pthtMags))
        S.initSplice2Stock = select(1, summarizeMags(S.splice2Mags))
        S.initPnbStock = select(1, summarizeMags(S.pnbMags))
        S.magDbgLogged = false
        S.running = true
        S.startTime = nowSec()
        S.initGems = getGems(true)
        S.lastGems = S.initGems
        S.lastWebhookAt = nowMs()
        S.pthtMagEmpty = false
        S.pnbMagEmpty = false
        S.cheatOn = false
        S.pthtCheatsOn = false
        S.needBuyCheats = false
        S.cheatVerifyAt = 0
        S.cheatRecoverTry = 0
        S.joinReq = false
        S.reconnTry = 0
        S.kickTimes = {}
        S.subMode = (Cfg.Mode == "splice") and "SPLICE" or "PTHT"
        S.phase = "Starting (" .. S.subMode .. ")"
        say("`2Started Mass Item [" .. Cfg.Mode .. "] (no UWS)")
        overlay("`2Mass Item started")
        if Cfg.EnableWebhook then WH.sendStatus(false, false) end
        refreshUI()
      end
    end
  end

  if S.reqStop then
    S.reqStop = false
    if S.running then
      S.running = false
      cheatOff()
      pcall(EditToggle, "Ghost Fly", false)
      Store.flushIfDue(true)
      S.phase = "Stopped"
      say("`4Stopped")
      overlay("`4Mass Item stopped")
      if Cfg.EnableWebhook then WH.sendStatus(false, false) end
      refreshUI()
    end
  end

  if S.reqTestWH then
    S.reqTestWH = false
    WH.sendStatus(false, true)
    refreshUI()
  end

  if S.reqClearWhMsg then
    S.reqClearWhMsg = false
    Store.saveStatusMsgID("")
    say("`9Cleared webhook message ID (next send posts a new message)")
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
    overlay("`2Reloaded profile")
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

  if S.running and Cfg.AutoReconnect then
    local curSec = nowSec()
    local recent = {}
    for _, ts in ipairs(S.kickTimes) do
      if (curSec - ts) <= 120 then recent[#recent + 1] = ts end
    end
    S.kickTimes = recent
    if #S.kickTimes >= 3 then
      S.kickTimes = {}
      S.phase = "Kick rest (60s)"
      say("`9Kicked 3x in 2m - resting 60s")
      refreshUI()
      sleepWait(60000, true)
    end

    local targetWorld = (Cfg.TargetWorld ~= "" and Cfg.TargetWorld) or S.sessionWorld
    if (not inWorld() or S.joinReq) and targetWorld ~= "" then
      S.joinReq = false
      S.cheatOn = false
      S.pthtCheatsOn = false
      S.cheatVerifyAt = 0
      S.cheatRecoverTry = 0
      if S.wasInWorld then
        S.wasInWorld = false
        say("`9Disconnected - reconnecting to " .. targetWorld)
      end
      S.reconnTry = S.reconnTry + 1
      local backoff = (S.reconnTry == 1 and 15000) or (S.reconnTry == 2 and 20000) or 30000
      S.phase = "Reconnect (" .. (backoff / 1000) .. "s)"
      refreshUI()
      if sleepWait(backoff, true) and joinWorld(targetWorld, 8000) then
        S.wasInWorld = true
        S.reconnTry = 0
        scanAllMags()
        say("`2Reconnected to " .. targetWorld)
      end
    elseif inWorld() then
      S.wasInWorld = true
    end
  end

  if S.running and inWorld() then
    if nowMs() < S.frozenUntil then
      S.phase = "Anticheat/Frozen wait..."
      sleepWait(500, true)
    elseif Cfg.Mode == "splice" then
      stepSpliceMode()
    else
      stepRotasiMode()
    end

    if Cfg.EnableWebhook and (nowMs() - S.lastWebhookAt) >= (Cfg.WebhookIntervalMin * 60000) then
      S.lastWebhookAt = nowMs()
      WH.sendStatus(false, false)
    end
  end

  Store.flushIfDue(false)
  if (nowMs() - S.lastUI) >= 1000 then
    S.lastUI = nowMs()
    refreshUI()
  end

  Sleep(100)
end

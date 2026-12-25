-- =============================================================================
-- PNB CGT by Hyenavia (Personal Private BFG)
-- Platform : CreativeGrowtopia | Lua 5.4 API v1.55 Preview | UI.Window
-- Author   : Hyenavia
-- Storage  : Per-account JSON via LoadTextFile / SaveTextFile / DeleteTextFile
--            Prefix "pnb_" keeps files isolated when launched from a Loader.
-- =============================================================================

local APP = {
  name    = "PNB CGT",
  author  = "Hyenavia",
  version = "1.55 Preview",
  prefix  = "pnb_",
}

local WEBHOOK_IMAGE_URL  = "https://raw.githubusercontent.com/hyenavia/cgt-scripts/main/assets/hyenavia-banner.png"
local WEBHOOK_THUMB_URL  = "https://raw.githubusercontent.com/hyenavia/cgt-scripts/main/assets/mallow-mascot.png"
local WEBHOOK_AVATAR_URL = "https://raw.githubusercontent.com/hyenavia/cgt-scripts/main/assets/hyenavia-mallow-avatar.jpg"
local WEBHOOK_USERNAME   = "PNB — Hyenavia × Mallow"

-- =============================================================================
-- DEFAULT CONFIG SCHEMA
-- =============================================================================
local Cfg = {
  -- Magplant & Tile positions
  BackgroundID     = 284,
  WalkDelay        = 150,
  PnbX             = 0,
  PnbY             = 0,
  TelX             = 0,
  TelY             = 0,
  DonoX            = 0,
  DonoY            = 0,

  -- Private BFG modes
  VerticalPNB      = false,
  MirrorPNB        = false,
  AutoRemote       = true,
  EmptyWaitSec     = 60,
  AutoBuyCheats    = true,
  NoGemsDrop       = true,
  SuckBgems        = false,
  SuckThreshold    = 100000,
  SuckCooldown     = 6000,
  WorldOverlay     = true,
  AutoClaimKit     = true,

  -- Consumables
  ConsumeArroz     = true,
  ConsumeClover    = false,
  ConsumeSongpyeon = true,
  ConsumeEggs      = true,
  TakeConsumable   = true,
  AutoBuff         = true,
  WorldConsume     = "",
  MinStock         = 5,
  DelayTake        = 1000,

  -- Auto Convert ("off" | "wl" | "dl" | "bgl_tax")
  ConvertMode      = "wl",
  TriggerWLGems    = 20000,
  TriggerDLGems    = 200000,
  TriggerBGLGems   = 22000000,

  -- Auto Put BGL -> Donation Box
  AutoPutBGL       = true,
  DonoWorld        = "",
  DonoTriggerBGL   = 51,
  DonoAmount       = 50, -- 0 = put all

  -- Dual Discord Webhooks (Status PATCH + Event POST)
  EnableWebhook    = true,
  StatusWebhookUrl = "",
  EventWebhookUrl  = "",
  DiscordID        = "",
  WebhookInterval  = 300, -- 5 minutes
}

local Defaults = {}
local CFG_KEYS = {}
for k, v in pairs(Cfg) do
  Defaults[k] = v
  CFG_KEYS[#CFG_KEYS + 1] = k
end
table.sort(CFG_KEYS)

-- Fallback seed values when no JSON file exists yet (no secrets/URLs here)
local SeedProfiles = {
  ["default"] = {
    WalkDelay       = 150,
    AutoRemote      = true,
    AutoBuyCheats   = true,
    NoGemsDrop      = true,
    SuckBgems       = false,
    WorldOverlay    = true,
    AutoClaimKit    = true,
    TakeConsumable  = true,
    AutoBuff        = true,
    ConvertMode     = "wl",
    AutoPutBGL      = true,
    EnableWebhook   = true,
    EventWebhookUrl = "",
    DiscordID       = "",
    WebhookInterval = 300,
  },
}

local CONS = {
  { key = "ConsumeArroz",     id = 4604, name = "Arroz",  full = "Arroz Con Pollo" },
  { key = "ConsumeClover",    id = 528,  name = "Clover", full = "Lucky Clover" },
  { key = "ConsumeSongpyeon", id = 1056, name = "Song",   full = "Songpyeon" },
  { key = "ConsumeEggs",      id = 1474, name = "Eggs",   full = "Eggs Benedict" },
}

local KIT_LEVELS = {
  5, 10, 15, 20, 25, 30, 35, 40, 45, 50,
  55, 60, 65, 70, 75, 80, 85, 90, 95, 100,
  110, 120, 130, 140, 150, 160, 170, 180, 190, 200, 250,
}

local CONVERT_MODES  = { "off", "wl", "dl", "bgl_tax" }
local CONVERT_LABELS = { "Off", "Auto Buy WL (0% Tax)", "DL Only (0% Tax)", "BGL + Tax (GT)" }
local CONVERT_INDEX  = { off = 1, wl = 2, dl = 3, bgl_tax = 4 }

local HAS_STORAGE = (type(LoadTextFile) == "function"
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
  worldName            = "",
  picking              = nil, -- "PNB" | "TEL" | "DONO"

  reqStart             = false,
  reqScan              = false,
  reqSuck              = false,
  reqClaimKit          = false,
  reqPutBGL            = false,
  reqTestWH            = false,
  reqSave              = false,
  reqReload            = false,
  reqSaveDef           = false,
  reqReset             = false,
  reqClearWhMsg        = false,

  mag                  = {},
  magIdx               = 1,
  scanWorld            = nil,
  scanBG               = nil,

  getRemote            = false,
  cheatOn              = false,
  pendingOn            = false,
  walkOffSent          = false,

  firstEmpty           = nil,
  lastEmpty            = 0,
  intentOffUntil       = 0,
  cheatReenableAt      = 0,
  cheatRecoverTry      = 0,
  lastCheatOnAt        = 0,
  cheatVerifyAt        = 0,
  verifyStartGems      = 0,
  cheaterExp           = 0,
  needBuyCheats        = false,
  needStatusSync       = false,

  wrenchFor            = nil,
  wrenchTry            = 0,
  pathTry              = 0,

  lastSuck             = -1e9,
  suckBase             = 0,
  lastConvert          = 0,
  lastBankDep          = 0,
  donoCooldown         = 0,
  lastJoin             = -1e9,

  suppressKit          = false,
  suppressProfileUntil = 0,
  suppressDonoUntil    = 0,
  manualWrenchUntil    = 0,
  kitSeen              = false,
  kitTargets           = {},
  kitLocked            = false,
  kitFull              = false,
  kitLvlUp             = false,
  kitSkipLv            = {},
  kitSkipMon           = "",
  lastKitMonth         = "",
  lastKitRun           = 0,
  lastKitChk           = 0,

  lowWarned            = {},
  buffExp              = {},
  lastLowChk           = 0,
  lastWH               = 0,
  lastUI               = 0,

  overlayDirty         = true,
  overlayGen           = -1,
  overlaySig           = "",
  overlayCleared       = true,

  joinReq              = false,
  wasInWorld           = false,
  reconnTry            = 0,
  kickTimes            = {},

  startTime            = 0,
  initGems             = 0,
  lastGems             = 0,
  earnedGems           = 0,
  startDL              = 0,
  movedOutDL           = 0,

  bGemID               = 0,
  pGemID               = 0,
  iGemID               = 0,
}

local Cache = {
  invT = -1e9, inv = {},
  objT = -1e9, obj = {},
  worldT = -1e9, world = nil,
  gemsT = -1e9, gems = 0,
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
  return Script.GetTime() or 0
end

local function nowSec()
  if os and type(os.time) == "function" then
    return os.time()
  end
  return math.floor(nowMs() / 1000)
end

-- Pure-Lua UTC YYYY-MM from os.time() (CGT sandbox has no os.date)
local function currentMonthKey()
  if os and type(os.time) == "function" then
    local z = math.floor(os.time() / 86400) + 719468
    local era = math.floor((z >= 0 and z or (z - 146096)) / 146097)
    local doe = z - era * 146097
    local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
    local y = yoe + era * 400
    local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
    local mp = math.floor((5 * doy + 2) / 153)
    local m = mp + (mp < 10 and 3 or -9)
    if m <= 2 then y = y + 1 end
    return string.format("%04d-%02d", y, m)
  end
  return "session"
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

local function fmtNum(n)
  local s = tostring(math.floor(tonumber(n) or 0))
  while true do
    local nextS, k = s:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
    s = nextS
    if k == 0 then break end
  end
  return s
end

local function fmtTime(sec)
  sec = math.max(0, math.floor(tonumber(sec) or 0))
  local d = math.floor(sec / 86400)
  local h = math.floor((sec % 86400) / 3600)
  local m = math.floor((sec % 3600) / 60)
  local s = sec % 60
  if d > 0 then return string.format("%dd %02dh %02dm", d, h, m) end
  if h > 0 then return string.format("%dh %02dm %02ds", h, m, s) end
  return string.format("%dm %02ds", m, s)
end

local function padR(s, w)
  s = tostring(s or "")
  if #s >= w then return s end
  return s .. string.rep(" ", w - #s)
end

local function say(msg)
  LogToConsole("`9[PNB]`0 " .. tostring(msg))
end

local function overlay(msg)
  pcall(SendVariantList, { [0] = "OnTextOverlay", [1] = tostring(msg) })
end

-- SendPacketRaw uses 'flags' (state is not a flags alias in CGT)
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

local function myPos()
  local ok, me = pcall(GetLocal)
  if ok and type(me) == "table" and me.netid ~= -1 and me.pos then
    return math.floor((me.pos.x + 8) / 32), math.floor((me.pos.y + 8) / 32)
  end
  return nil, nil
end

local function updateIdentity()
  local ok, me = pcall(GetLocal)
  if not ok or type(me) ~= "table" or me.netid == -1 then return false end
  local uid = tostring(me.userid or me.userID or "0")
  if uid == "0" or uid == "-1" then return false end
  local nm = tostring(me.name or "Unknown"):gsub("`.", ""):gsub("%s*%(%d+%)", ""):gsub("^%s+", ""):gsub("%s+$", "")
  if nm == "" then nm = "Unknown" end
  local changed = (uid ~= S.userID)
  S.userID, S.name = uid, nm
  return changed
end

local function invCount(id, force)
  local t = nowMs()
  if force or (t - Cache.invT) >= 400 then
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

local function objCount(id, force)
  if not id or id <= 0 then return 0 end
  local t = nowMs()
  if force or (t - Cache.objT) >= 2500 then
    Cache.objT = t
    local m = {}
    local ok, list = pcall(Client.GetObjects)
    if ok and type(list) == "table" then
      for _, o in ipairs(list) do
        m[o.id] = (m[o.id] or 0) + (o.amount or 0)
      end
    end
    Cache.obj = m
  end
  return Cache.obj[id] or 0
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

local function detectGemIDs()
  local function find(names)
    for _, n in ipairs(names) do
      local ok, info = pcall(GetItemInfo, n)
      if ok and type(info) == "table" and info.id and info.id > 0 then return info.id end
    end
    return 0
  end
  S.pGemID = find({ "Pink Gemstone", "Pink Gems", "Pink Gem" })
  S.bGemID = find({ "Black Gems", "Black Gem", "Black Gemstone" })
  S.iGemID = find({ "Infinity Gems", "Infinity Gem", "Infinity Gemstone" })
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
    return string.char(
      0xC0 | (cp >> 6),
      0x80 | (cp & 0x3F)
    )
  elseif cp <= 0xFFFF then
    return string.char(
      0xE0 | (cp >> 12),
      0x80 | ((cp >> 6) & 0x3F),
      0x80 | (cp & 0x3F)
    )
  elseif cp <= 0x10FFFF then
    return string.char(
      0xF0 | (cp >> 18),
      0x80 | ((cp >> 12) & 0x3F),
      0x80 | ((cp >> 6) & 0x3F),
      0x80 | (cp & 0x3F)
    )
  end
  return "?"
end

local function jsonEscapeStr(s)
  return '"' .. s:gsub('[%z\1-\31\\"]', function(c)
    return JSON_ESC[c] or string.format("\\u%04x", string.byte(c))
  end) .. '"'
end

local function isDenseArray(t)
  local count = 0
  local maxIdx = 0
  for k in pairs(t) do
    if type(k) ~= "number" or math.type(k) ~= "integer" or k < 1 then
      return false, 0
    end
    count = count + 1
    if k > maxIdx then maxIdx = k end
  end
  if maxIdx ~= count then
    return false, 0
  end
  return true, maxIdx
end

local function encodeVal(v, pretty, depth, seen)
  local tv = type(v)
  if tv == "nil" then
    return "null"
  elseif tv == "boolean" then
    return v and "true" or "false"
  elseif tv == "number" then
    if v ~= v or v == math.huge or v == -math.huge then
      return "0"
    end
    if math.type(v) == "integer" then
      return string.format("%d", v)
    end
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
      if type(k) == "string" then
        keys[#keys + 1] = k
      end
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
  local len = #str
  local pos = 1

  local function skipWs()
    local _, e = str:find("^[ \t\r\n]*", pos)
    if e then pos = e + 1 end
  end

  local parseValue

  local function parseString()
    pos = pos + 1 -- skip opening '"'
    local chunks = {}
    while pos <= len do
      local c = str:sub(pos, pos)
      if c == '"' then
        pos = pos + 1
        return table.concat(chunks)
      elseif c == "\\" then
        pos = pos + 1
        local e = str:sub(pos, pos)
        if e == '"' or e == "\\" or e == "/" then
          chunks[#chunks + 1] = e
          pos = pos + 1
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
    pos = pos + 1 -- skip '['
    local arr = {}
    skipWs()
    if str:sub(pos, pos) == "]" then
      pos = pos + 1
      return arr
    end
    local idx = 1
    while true do
      arr[idx] = parseValue()
      idx = idx + 1
      skipWs()
      local c = str:sub(pos, pos)
      if c == "]" then
        pos = pos + 1
        return arr
      elseif c == "," then
        pos = pos + 1
        skipWs()
      else
        error("expected ',' or ']' at " .. pos)
      end
    end
  end

  local function parseObject()
    pos = pos + 1 -- skip '{'
    local obj = {}
    skipWs()
    if str:sub(pos, pos) == "}" then
      pos = pos + 1
      return obj
    end
    while true do
      if str:sub(pos, pos) ~= '"' then
        error("expected string key at " .. pos)
      end
      local key = parseString()
      skipWs()
      if str:sub(pos, pos) ~= ":" then
        error("expected ':' at " .. pos)
      end
      pos = pos + 1
      obj[key] = parseValue()
      skipWs()
      local c = str:sub(pos, pos)
      if c == "}" then
        pos = pos + 1
        return obj
      elseif c == "," then
        pos = pos + 1
        skipWs()
      else
        error("expected ',' or '}' at " .. pos)
      end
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
-- PER-ACCOUNT JSON STORAGE (Callback-Safe, Multi-Instance & Loader-Ready)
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

local function mergeConfig(tbl)
  if type(tbl) ~= "table" then return end
  for k, val in pairs(tbl) do
    local def = Defaults[k]
    if def ~= nil then
      local t = type(def)
      if t == "boolean" then
        Cfg[k] = (val == true or val == 1 or val == "1" or val == "true")
      elseif t == "number" then
        local n = tonumber(val)
        if n then Cfg[k] = n end
      else
        Cfg[k] = tostring(val or "")
      end
    end
  end
end

local function normalizeCfg()
  Cfg.BackgroundID    = math.max(0, toint(Cfg.BackgroundID))
  Cfg.WalkDelay       = clamp(toint(Cfg.WalkDelay), 100, 1000)
  Cfg.EmptyWaitSec    = clamp(toint(Cfg.EmptyWaitSec), 10, 600)
  Cfg.SuckThreshold   = math.max(0, toint(Cfg.SuckThreshold))
  Cfg.SuckCooldown    = clamp(toint(Cfg.SuckCooldown), 1000, 120000)
  Cfg.MinStock        = math.max(1, toint(Cfg.MinStock))
  Cfg.DelayTake       = clamp(toint(Cfg.DelayTake), 200, 10000)
  Cfg.DonoTriggerBGL  = clamp(toint(Cfg.DonoTriggerBGL), 1, 240)
  Cfg.DonoAmount      = clamp(toint(Cfg.DonoAmount), 0, 240)
  Cfg.TriggerWLGems   = math.max(20000, toint(Cfg.TriggerWLGems))
  Cfg.WebhookInterval = clamp(toint(Cfg.WebhookInterval), 15, 3600)
  Cfg.WorldConsume    = tostring(Cfg.WorldConsume or ""):gsub("%s+", ""):upper()
  Cfg.DonoWorld       = tostring(Cfg.DonoWorld or ""):gsub("%s+", ""):upper()
  Cfg.StatusWebhookUrl = tostring(Cfg.StatusWebhookUrl or ""):gsub("%s+", "")
  Cfg.EventWebhookUrl  = tostring(Cfg.EventWebhookUrl or ""):gsub("%s+", "")
  Cfg.DiscordID        = tostring(Cfg.DiscordID or ""):gsub("%D", "")
  if not CONVERT_INDEX[Cfg.ConvertMode] then
    Cfg.ConvertMode = "wl"
  end
end

local function parseLegacyKv(content)
  local map = {}
  local any = false
  for line in content:gmatch("[^\r\n]+") do
    local k, val = line:match("^([^=]+)=(.*)$")
    if k and Defaults[k] ~= nil then
      map[k] = val
      any = true
    end
  end
  return any and map or nil
end

local function applyStateTable(st)
  if type(st) ~= "table" then return end
  if type(st.lastKitMonth) == "string" then S.lastKitMonth = st.lastKitMonth end
  if type(st.kitSkipMon) == "string" then S.kitSkipMon = st.kitSkipMon end
  if type(st.kitSkipLv) == "table" then
    S.kitSkipLv = {}
    for _, lv in ipairs(st.kitSkipLv) do
      local n = tonumber(lv)
      if n then S.kitSkipLv[math.floor(n)] = true end
    end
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
  if type(st.cheaterExp) == "number" and st.cheaterExp > 1000000000 then
    S.cheaterExp = math.floor(st.cheaterExp)
  end
end

function Store.buildPayload(uid, includeState)
  local cfgTbl = {}
  for _, k in ipairs(CFG_KEYS) do
    cfgTbl[k] = Cfg[k]
  end
  local doc = {
    version = 1,
    userID  = tostring(uid or "0"),
    config  = cfgTbl,
  }
  if includeState then
    local skipArr = {}
    for lv, flag in pairs(S.kitSkipLv) do
      if flag then skipArr[#skipArr + 1] = lv end
    end
    table.sort(skipArr)
    local buffMap = {}
    for id, ts in pairs(S.buffExp) do
      if type(ts) == "number" and ts > 1000000000 then
        buffMap[tostring(id)] = math.floor(ts)
      end
    end
    doc.state = {
      lastKitMonth = tostring(S.lastKitMonth or ""),
      kitSkipMon   = tostring(S.kitSkipMon or ""),
      kitSkipLv    = skipArr,
      buffExp      = buffMap,
      cheaterExp   = (type(S.cheaterExp) == "number" and S.cheaterExp > 1000000000) and math.floor(S.cheaterExp) or 0,
    }
  end
  return Json.encode(doc, true)
end

-- Must ONLY be called from main worker thread (never inside callbacks or lock())
function Store.markDirty(delayMs)
  S.dirtySaveAt = nowMs() + (delayMs or 600)
end

function Store.loadProfile(uid)
  local key = tostring(uid or "0")
  for k, v in pairs(Defaults) do Cfg[k] = v end
  S.statusMsgID  = ""
  S.lastKitMonth = ""
  S.kitSkipMon   = ""
  S.kitSkipLv    = {}
  S.buffExp      = {}
  S.cheaterExp   = 0
  S.dirtySaveAt  = nil
  S.scanBG       = nil
  S.overlayDirty = true

  -- 1. Seed default
  mergeConfig(SeedProfiles["default"])

  -- 2. Shared global JSON default
  local migrated = false
  if HAS_STORAGE then
    local defRaw = LoadTextFile(APP.prefix .. "cfg_default")
    if defRaw and defRaw ~= "" then
      local ok, data = Json.decode(defRaw)
      if ok and type(data) == "table" then
        mergeConfig(type(data.config) == "table" and data.config or data)
      end
    end
  end

  -- 3. Per-account seed & JSON file (with legacy cfg_<uid> migration)
  if key ~= "0" and key ~= "-1" then
    mergeConfig(SeedProfiles[key])
    if HAS_STORAGE then
      local raw = LoadTextFile(Store.cfgName(key))
      local jsonStateMsg = nil
      if raw and raw ~= "" then
        local ok, data = Json.decode(raw)
        if ok and type(data) == "table" then
          mergeConfig(type(data.config) == "table" and data.config or data)
          applyStateTable(data.state)
          if type(data.state) == "table" and type(data.state.statusMsgID) == "string" then
            jsonStateMsg = data.state.statusMsgID
          end
        end
      else
        -- Legacy auto-migration fallback from cfg_<uid>.txt
        local legacy = LoadTextFile("cfg_" .. key)
        if legacy and legacy ~= "" then
          local trimmed = legacy:match("^%s*(.*)$") or ""
          if trimmed:sub(1, 1) == "{" then
            local ok, data = Json.decode(legacy)
            if ok and type(data) == "table" then
              mergeConfig(type(data.config) == "table" and data.config or data)
              applyStateTable(data.state)
              migrated = true
            end
          else
            local kv = parseLegacyKv(legacy)
            if kv then
              mergeConfig(kv)
              migrated = true
            end
          end
        end
      end

      -- Load Discord status message ID from isolated file
      local wh = LoadTextFile(Store.whName(key))
      if wh and wh:match("^%s*(%d+)%s*$") then
        S.statusMsgID = wh:match("^%s*(%d+)%s*$")
      else
        local oldWh = LoadTextFile("wh_msg_" .. key)
        if oldWh and oldWh:match("^%s*(%d+)%s*$") then
          S.statusMsgID = oldWh:match("^%s*(%d+)%s*$")
          pcall(SaveTextFile, Store.whName(key), S.statusMsgID)
        elseif jsonStateMsg and jsonStateMsg:match("^%d+$") then
          S.statusMsgID = jsonStateMsg
          pcall(SaveTextFile, Store.whName(key), S.statusMsgID)
        end
      end
    end
  end

  normalizeCfg()
  S.loadedUID = key
  S.profileLabel = HAS_STORAGE and (Store.cfgName(key) .. ".txt") or "memory (no storage)"
  if migrated then
    Store.markDirty(300)
    say("`2Migrated legacy cfg_" .. key .. ".txt -> " .. S.profileLabel)
  end
  return true
end

function Store.saveProfile(quiet)
  if not HAS_STORAGE then
    if not quiet then say("`4Storage API unavailable (need v1.55)") end
    return false
  end
  normalizeCfg()
  local fname = Store.cfgName(S.userID)
  local ok, err = SaveTextFile(fname, Store.buildPayload(S.userID, S.userID ~= "0"))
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
  local ok, err = SaveTextFile(fname, Store.buildPayload("default", false))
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
  if force or nowMs() >= S.dirtySaveAt then
    Store.saveProfile(true)
  end
end

-- =============================================================================
-- DISCORD DUAL WEBHOOKS (Async via RunThread + Json.encode)
-- =============================================================================
local EMOJI = {
  arroz       = "<:arroz:1586024787363369010>",
  bgems       = "<:bgems:1586024951486353469>",
  builder     = "<:builder:1586025169011605695>",
  checkmark   = "<:checkmark:1586025254256640120>",
  clover      = "<:clover:1586025772823482498>",
  consumable  = "<:consumable:1586031299074855093>",
  donation    = "<:donation:1586025126569189551>",
  eggs        = "<:eggs:1586025507890270359>",
  gems        = "<:gems:1586025599112319128>",
  load        = "<:load:1586025876636573909>",
  magplant    = "<:magplant:1586025803588833292>",
  pgems       = "<:pgems:1586025842327425084>",
  profile     = "<:profile:1586025371260817438>",
  profiles    = "<:profiles:1586025305133420658>",
  purple_gems = "<:purple_gems:1586025689897762877>",
  song        = "<:song:1586025953853706260>",
  timer       = "<:timer:1586025043526287550>",
  warn        = "<:warn:1586025567419900074>",
  wrench      = "<:wrench:1586025917396811968>",
  bgl         = "<a:bgl:1586029138580471929>",
  blgl        = "<a:blgl:1586029106250911815>",
  dl          = "<a:dl:1586029162685272084>",
  wl          = "<a:wl:1586029237582692524>",
  igems       = "<a:igems:1586030933361041529>",
  uws         = "<:uws:1586084965018243092>",
  pass        = "<:pass:1586149505047208100>",
}

local EVENT_ICONS = {
  ["SCRIPT STARTED"]       = EMOJI.builder,
  ["SCRIPT STOPPED"]       = EMOJI.warn,
  ["BANK DEPOSIT"]         = EMOJI.bgl,
  ["DONATION BOX"]         = EMOJI.donation,
  ["DONATION ERROR"]       = EMOJI.warn,
  ["DONATION FAILED"]      = EMOJI.warn,
  ["CONSUMABLE MISSING"]   = EMOJI.consumable,
  ["LOW CONSUMABLE STOCK"] = EMOJI.warn,
  ["KIT LEVEL CLAIMED"]    = EMOJI.profiles,
  ["KICK COOLDOWN"]        = EMOJI.timer,
  ["DISCONNECTED"]         = EMOJI.load,
  ["RECONNECTED"]          = EMOJI.checkmark,
  ["MAGPLANT EMPTY"]       = EMOJI.magplant,
  ["CHEATS DISABLED"]      = EMOJI.warn,
  ["CHEATS RENEWED"]       = EMOJI.pass,
  ["TEST ALERT"]           = EMOJI.wrench,
}

local EVENT_PING = {
  ["MAGPLANT EMPTY"]       = true,
  ["CHEATS DISABLED"]      = true,
  ["DONATION ERROR"]       = true,
  ["DONATION FAILED"]      = true,
  ["CONSUMABLE MISSING"]   = true,
  ["LOW CONSUMABLE STOCK"] = true,
  ["KICK COOLDOWN"]        = true,
  ["DISCONNECTED"]         = true,
}

local DOT     = " \u{00B7} "
local BUL_ON  = "\u{25CF}"
local BUL_OFF = "\u{25CB}"
local APPROX  = "\u{2248}"

local WH = {}

function WH.convertLabel()
  return CONVERT_LABELS[CONVERT_INDEX[Cfg.ConvertMode] or 1] or "Off"
end

function WH.calcLocksEarned()
  local blk = invCount(11550, false)
  local bgl = invCount(7188, false)
  local dl  = invCount(1796, false)
  local wl  = invCount(242, false)
  if S.startTime == 0 then
    return "+0.0 DL", "0.00 DL/m", blk, bgl, dl, wl
  end
  local curDL = blk * 10000 + bgl * 100 + dl + (wl / 100)
  local eDL = math.max(0, (curDL + S.movedOutDL) - S.startDL)
  local rt = S.startTime > 0 and (nowSec() - S.startTime) or 0
  local rate = rt > 0 and (eDL / (rt / 60)) or 0
  local eBGL = math.floor(eDL / 100)
  local earnStr = (eBGL > 0)
    and string.format("+%d BGL %d DL", eBGL, math.floor(eDL % 100))
    or string.format("+%.1f DL", eDL)
  local rateStr = (rate >= 100)
    and string.format("%.2f BGL/m", rate / 100)
    or string.format("%.2f DL/m", rate)
  return earnStr, rateStr, blk, bgl, dl, wl
end

function WH.fmtMovedOut()
  local total = math.max(0, math.floor(tonumber(S.movedOutDL) or 0))
  local bgl = math.floor(total / 100)
  local dl = total % 100
  if bgl > 0 and dl > 0 then
    return bgl .. " BGL " .. dl .. " DL"
  elseif bgl > 0 then
    return bgl .. " BGL"
  elseif dl > 0 then
    return dl .. " DL"
  end
  return "0 BGL"
end

function WH.magGauge(idx, total)
  idx = math.max(0, toint(idx))
  total = math.max(0, toint(total))
  if total == 0 then
    return "0/0"
  end
  if total <= 8 then
    local filled = clamp(idx, 0, total)
    return string.rep(BUL_ON, filled) .. string.rep(BUL_OFF, total - filled) .. " " .. idx .. "/" .. total
  end
  return idx .. "/" .. total
end

function WH.calcDroppedWorth()
  local bg = objCount(S.bGemID)
  local pg = objCount(S.pGemID)
  local ig = objCount(S.iGemID)
  local rg = objCount(112)
  local totalGems = rg + (bg * 900) + (ig * 90000)
  local totalWL = math.floor(totalGems / 2000)
  local bgl = math.floor(totalWL / 10000)
  local dl  = math.floor((totalWL % 10000) / 100)
  local wl  = totalWL % 100
  local parts = {}
  if bgl > 0 then parts[#parts + 1] = EMOJI.bgl .. " `" .. bgl .. "`" end
  if dl > 0 or bgl > 0 then parts[#parts + 1] = EMOJI.dl .. " `" .. dl .. "`" end
  parts[#parts + 1] = EMOJI.wl .. " `" .. wl .. "`"
  local uws = math.floor(pg / 100)
  return bg, pg, ig, totalGems, table.concat(parts, " "), uws
end

function WH.consChip(icon, label, enabled, qty, expTs)
  if not enabled then
    return icon .. " " .. label .. " `OFF`", false
  end
  local n = math.max(0, toint(qty))
  local isLow = (n <= Cfg.MinStock)
  local out = icon .. " " .. label .. " `" .. n .. "`"
  if isLow then out = out .. " " .. EMOJI.warn end
  if type(expTs) == "number" and expTs > nowSec() then
    out = out .. " (<t:" .. math.floor(expTs) .. ":R>)"
  end
  return out, isLow
end

function WH.statusStyle(hasLowStock)
  if not S.running then
    if S.startTime == 0 and tostring(S.phase or "") == "Idle" then
      return 5793266, EMOJI.builder, "IDLE"
    end
    return 15548997, EMOJI.warn, "STOPPED"
  end
  local phase = tostring(S.phase or "")
  if phase:find("^Reconnect") then
    return 15774258, EMOJI.load, "RECONNECTING"
  end
  if phase:find("^Kick rest") then
    return 15774258, EMOJI.timer, "COOLDOWN"
  end
  if hasLowStock then
    return 15774258, EMOJI.warn, "LOW STOCK"
  end
  return 5763719, EMOJI.checkmark, "RUNNING"
end

function WH.quoteLines(text)
  local s = tostring(text or "")
  if s == "" then return "" end
  return "> " .. s:gsub("\n", "\n> ")
end

function WH.sendStatus(forceNew, syncVerbose)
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

  local gems = getGems(true)
  local earnStr, rateStr, blk, bgl, dl, wl = WH.calcLocksEarned()
  local now = nowSec()
  local rt = S.startTime > 0 and (now - S.startTime) or 0
  local initG = S.startTime > 0 and S.initGems or gems
  local earnedG = S.startTime > 0 and math.max(0, S.earnedGems + math.max(0, gems - S.lastGems)) or 0
  local gpm = rt > 0 and math.floor((earnedG / rt) * 60) or 0
  local wn = (S.worldName ~= "" and S.worldName) or (worldInfo(false) and worldInfo(false).name or "Lobby")

  local cArroz, lowA = WH.consChip(EMOJI.arroz, "Arroz", Cfg.ConsumeArroz, invCount(4604), S.buffExp[4604])
  local cSong, lowS  = WH.consChip(EMOJI.song, "Song", Cfg.ConsumeSongpyeon, invCount(1056), S.buffExp[1056])
  local cEggs, lowE  = WH.consChip(EMOJI.eggs, "Eggs", Cfg.ConsumeEggs, invCount(1474), S.buffExp[1474])
  local cClov, lowC  = WH.consChip(EMOJI.clover, "Clover", Cfg.ConsumeClover, invCount(528), S.buffExp[528])
  local hasLowStock  = lowA or lowS or lowE or lowC
  local consLine     = cArroz .. DOT .. cSong .. "\n" .. cEggs .. DOT .. cClov

  local bgCnt, pgCnt, igCnt, dropGems, dropWorth, dropUws = WH.calcDroppedWorth()
  local dropVal = EMOJI.bgems .. " `" .. fmtNum(bgCnt) .. "`" .. DOT
    .. EMOJI.pgems .. " `" .. fmtNum(pgCnt) .. "`" .. DOT
    .. EMOJI.igems .. " `" .. fmtNum(igCnt) .. "`\n"
    .. EMOJI.gems .. " `" .. fmtNum(dropGems) .. "`" .. DOT
    .. APPROX .. " " .. dropWorth .. DOT .. EMOJI.uws .. " `" .. fmtNum(dropUws) .. "`"

  local color, statusIcon, statusLabel = WH.statusStyle(hasLowStock)
  local hasUnix = (os and type(os.time) == "function" and now > 1000000000)
  local subline
  if hasUnix and S.startTime > 1000000000 then
    if S.running then
      subline = "-# Started <t:" .. S.startTime .. ":R>" .. DOT .. "Next sync <t:" .. (now + Cfg.WebhookInterval) .. ":R>"
    else
      subline = "-# Started <t:" .. S.startTime .. ":R>" .. DOT .. "Sync paused"
    end
  else
    subline = "-# Session idle" .. DOT .. "Ready"
  end

  local modes = { Cfg.NoGemsDrop and "No Gems Drop" or "Drop Gems" }
  if Cfg.VerticalPNB then modes[#modes + 1] = "Vertical" end
  if Cfg.MirrorPNB then modes[#modes + 1] = "Mirror" end
  modes[#modes + 1] = "Private"
  local setupTags = table.concat(modes, DOT)
  local setupVal = "**" .. WH.convertLabel() .. "**" .. DOT .. setupTags
  if type(S.cheaterExp) == "number" and S.cheaterExp > 1000000000 then
    if S.cheaterExp > now then
      setupVal = setupVal .. "\n" .. EMOJI.pass .. " Cheater <t:" .. math.floor(S.cheaterExp) .. ":R>"
    else
      setupVal = setupVal .. "\n" .. EMOJI.pass .. " Cheater `EXPIRED` " .. EMOJI.warn
    end
  end

  local desc = subline .. "\n\n"
    .. "> " .. EMOJI.dl .. " **" .. earnStr .. "** `" .. rateStr .. "`" .. DOT
    .. EMOJI.gems .. " **" .. fmtNum(earnedG) .. "** `" .. fmtNum(gpm) .. "/m`\n"
    .. "> Init `" .. fmtNum(initG) .. "`" .. DOT .. "Now `" .. fmtNum(gems) .. "`" .. DOT
    .. EMOJI.donation .. " Moved `" .. WH.fmtMovedOut() .. "`"

  local embed = {
    author = { name = APP.name .. DOT .. APP.author },
    title = statusIcon .. " " .. wn .. DOT .. S.phase,
    description = desc,
    color = color,
    fields = {
      { name = EMOJI.profile .. " Account",       value = "**" .. S.name .. "**\nUID `" .. S.userID .. "`", inline = true },
      { name = EMOJI.magplant .. " Magplant",     value = "`" .. WH.magGauge(S.magIdx, #S.mag) .. "`\nBG `" .. Cfg.BackgroundID .. "`", inline = true },
      { name = EMOJI.timer .. " Runtime",         value = "`" .. fmtTime(rt) .. "`\n" .. statusLabel, inline = true },
      { name = EMOJI.bgl .. " Locks (Inv)",       value = EMOJI.blgl .. " `" .. blk .. "`" .. DOT .. EMOJI.bgl .. " `" .. bgl .. "`" .. DOT .. EMOJI.dl .. " `" .. dl .. "`" .. DOT .. EMOJI.wl .. " `" .. wl .. "`", inline = false },
      { name = EMOJI.purple_gems .. " World Dropped", value = dropVal, inline = false },
      { name = EMOJI.consumable .. " Consumables", value = consLine, inline = false },
      { name = EMOJI.wrench .. " Setup",          value = setupVal, inline = false },
    },
    footer = {
      text = APP.name .. " v" .. APP.version .. DOT .. "Live PATCH",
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
    end, "PNB WH Status")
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
        say("`4Status PATCH failed: status=" .. tostring(ok and r and r.status or "err") ..
          " " .. tostring(ok and r and r.errorMessage or r):sub(1, 100))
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
    say("`4Status POST failed: status=" .. tostring(ok and r and r.status or "err") ..
      " " .. tostring(ok and r and r.errorMessage or r):sub(1, 100))
  end
  return false
end

function WH.sendEvent(title, desc, color, syncVerbose)
  local url = tostring(Cfg.EventWebhookUrl or ""):gsub("^%s+", ""):gsub("%s+$", "")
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
  local wn = (S.worldName ~= "" and S.worldName) or (worldInfo(false) and worldInfo(false).name or "Lobby")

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
    end, "PNB WH Event")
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
    say("`4Event POST failed: status=" .. tostring(ok and r and r.status or "err") ..
      " " .. tostring(ok and r and r.errorMessage or r):sub(1, 100))
  end
  return false
end

-- =============================================================================
-- WORLD OVERLAY (Generation- & Dirty-Driven Render.Submit)
-- =============================================================================
local Overlay = {}

function Overlay.tick()
  if not Cfg.WorldOverlay then
    if not S.overlayCleared then
      pcall(Render.Clear)
      S.overlayCleared = true
      S.overlaySig = ""
    end
    return
  end

  local okV, v = pcall(Client.GetView)
  if not okV or not v or not v.inWorld then
    if not S.overlayCleared then
      pcall(Render.Clear)
      S.overlayCleared = true
      S.overlaySig = ""
    end
    return
  end

  local m = S.mag[S.magIdx]
  local mx, my = m and m.x or 0, m and m.y or 0
  local sig = table.concat({
    tostring(v.generation),
    Cfg.PnbX, Cfg.PnbY,
    Cfg.TelX, Cfg.TelY,
    Cfg.DonoX, Cfg.DonoY,
    mx, my,
  }, ",")

  if not S.overlayDirty and sig == S.overlaySig and v.generation == S.overlayGen then
    return
  end

  local shapes = {}
  local function box(tx, ty, r, g, b)
    if tx == 0 and ty == 0 then return end
    local x, y = tx * 32, ty * 32
    shapes[#shapes + 1] = {
      kind = "rect", x = x, y = y, x2 = x + 32, y2 = y + 32,
      r = r, g = g, b = b, a = 220, thickness = 2, filled = false, world = true, lifeMS = -1,
    }
    shapes[#shapes + 1] = {
      kind = "rect", x = x, y = y, x2 = x + 32, y2 = y + 32,
      r = r, g = g, b = b, a = 45, filled = true, world = true, lifeMS = -1,
    }
  end

  box(Cfg.PnbX, Cfg.PnbY, 94, 230, 108)
  box(Cfg.TelX, Cfg.TelY, 255, 212, 92)
  box(Cfg.DonoX, Cfg.DonoY, 197, 180, 232)
  if m then box(m.x, m.y, 255, 156, 92) end

  local okSub, published = pcall(Render.Submit, shapes, "world", nowMs(), v.generation)
  if okSub and published ~= false then
    S.overlayDirty   = false
    S.overlayGen     = v.generation
    S.overlaySig     = sig
    S.overlayCleared = (#shapes == 0)
  end
end

-- Forward declaration for refreshUI used inside sleepWait
local refreshUI = function() end

-- Responsive wait loop that keeps STOP, auto-save, overlay, and UI alive
local function sleepWait(ms, stopWhenNotRunning)
  local remaining = math.max(0, toint(ms))
  if remaining == 0 then
    Sleep(0)
    return not (stopWhenNotRunning and not S.running)
  end
  while remaining > 0 do
    if stopWhenNotRunning and not S.running then
      return false
    end
    local chunk = math.min(150, remaining)
    Sleep(chunk)
    remaining = remaining - chunk
    Store.flushIfDue(false)
    Overlay.tick()
    if (nowMs() - S.lastUI) >= 1000 then
      S.lastUI = nowMs()
      refreshUI()
    end
  end
  return not (stopWhenNotRunning and not S.running)
end

-- =============================================================================
-- NAVIGATION
-- =============================================================================
local Nav = {}

-- Direct 1-tile stepping (for Private BFG with Ghost ON)
function Nav.walkGhost(tx, ty, allowStopped)
  if not allowStopped and not S.running then return false end
  if not inWorld() then return false end
  local sx, sy = myPos()
  if not sx then return false end
  if sx == tx and sy == ty then return true end
  local delay = clamp(toint(Cfg.WalkDelay), 100, 1000)

  local cx, cy, rb = sx, sy, 0
  while cx ~= tx or cy ~= ty do
    if not allowStopped and not S.running then return false end
    if cy ~= ty then
      cy = cy + ((ty > cy) and 1 or -1)
    elseif cx ~= tx then
      cx = cx + ((tx > cx) and 1 or -1)
    end
    rawPkt({ type = 3, flags = 1, value = 0, px = cx, py = cy, x = cx * 32, y = cy * 32 })
    pcall(SetLocalPos, cx * 32, cy * 32)
    if not sleepWait(delay, not allowStopped) then return false end
    local px, py = myPos()
    if px ~= cx or py ~= cy then
      rb = rb + 1
      if not sleepWait(delay, not allowStopped) then return false end
      if rb >= 2 then return false end
      cx, cy = px or cx, py or cy
    else
      rb = 0
    end
  end
  return true
end

-- Collision- & hazard-aware movement (uses CheckPath before FindPath fallback)
function Nav.moveSafe(tx, ty, isPickedFn)
  pcall(EditToggle, "Ghost Fly", true)
  pcall(FlyPath, tx, ty, 160)
  local t0 = nowMs()
  while S.running and (nowMs() - t0) < 4500 do
    if isPickedFn and isPickedFn() then return true end
    local cx, cy = myPos()
    if cx and math.abs(cx - tx) <= 1 and math.abs(cy - ty) <= 1 then return true end
    if not sleepWait(200, true) then break end
  end
  if not S.running then
    local cx, cy = myPos()
    if cx and cy then pcall(FindPath, cx, cy) end
    return false
  end

  local okChk, hasPath = pcall(CheckPath, tx, ty)
  if okChk and hasPath then
    pcall(FindPath, tx, ty)
    local t1 = nowMs()
    while S.running and (nowMs() - t1) < 3000 do
      if isPickedFn and isPickedFn() then return true end
      local cx, cy = myPos()
      if cx and math.abs(cx - tx) <= 1 and math.abs(cy - ty) <= 1 then return true end
      if not sleepWait(200, true) then break end
    end
  end

  if not S.running then
    local cx, cy = myPos()
    if cx and cy then pcall(FindPath, cx, cy) end
  end
  return false
end

-- =============================================================================
-- GAME ACTIONS
-- =============================================================================
local Act = {}

function Act.scanMag(force)
  local w = worldInfo(true)
  if not w then return 0 end
  if not force and w.name == S.scanWorld and Cfg.BackgroundID == S.scanBG and #S.mag > 0 then
    if S.magIdx < 1 or S.magIdx > #S.mag then S.magIdx = 1 end
    return #S.mag
  end
  local list = {}
  local step = 50
  for cy = 0, w.height - 1, step do
    for cx = 0, w.width - 1, step do
      local cw = math.min(step, w.width - cx)
      local ch = math.min(step, w.height - cy)
      local ok, tiles = pcall(Client.GetTiles, cx, cy, cw, ch)
      if ok and type(tiles) == "table" then
        for _, t in ipairs(tiles) do
          if t.fg == 5638 and t.bg == Cfg.BackgroundID then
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
  S.mag, S.magIdx = list, 1
  S.scanWorld, S.scanBG = w.name, Cfg.BackgroundID
  S.overlayDirty = true
  say("`2Found " .. #S.mag .. " magplants (BG " .. Cfg.BackgroundID .. ")")
  return #S.mag
end

function Act.wrench(x, y, try)
  try = try or 1
  local px, py = x * 32, y * 32
  if try % 2 == 1 then
    local ok, me = pcall(GetLocal)
    if ok and type(me) == "table" and me.pos then px, py = me.pos.x, me.pos.y end
  end
  rawPkt({ type = 3, flags = (try % 3 == 0) and 48 or 32, value = 32, px = x, py = y, x = px, y = py })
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

function Act.buyCheats()
  if not Cfg.AutoBuyCheats then return false end
  suppressProfile(3500)
  SendPacket(2, "action|dialog_return\ndialog_name|buycheat\ndialog_name|cheats\nbuttonClicked|1\n")
  return true
end

function Act.cheatOn()
  if not S.running then return end
  S.lastCheatOnAt = nowMs()
  S.cheatReenableAt = 0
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

function Act.cheatOff()
  S.intentOffUntil = nowMs() + 4000
  S.cheatReenableAt = 0
  S.cheatVerifyAt = 0
  suppressProfile(3500)
  SendPacket(2, "action|dialog_return\ndialog_name|cheats\n" ..
    "check_autofarm|0\ncheck_bfg|0\n" ..
    "check_autobuff|0\ncheck_autoremote|0\n" ..
    "check_gems|0\n" ..
    "check_lonely|0\ncheck_ignoreo|0\ncheck_ignoref|0")
end

function Act.checkStatusBuffs()
  if not inWorld() then return end
  SendPacket(2, "action|input\n|text|/status")
end

function Act.joinWorld(world, waitMs)
  if not world or world == "" then return false end
  local now = nowMs()
  if (now - S.lastJoin) < 6000 then
    if not sleepWait(6000 - (now - S.lastJoin), S.running) then return false end
  end
  S.lastJoin = nowMs()
  SendPacket(3, "action|join_request\nname|" .. world .. "|\ninvitedWorld|0")
  sleepWait(waitMs or 7000, S.running)
  local w = worldInfo(true)
  return w ~= nil and w.name:upper() == world:upper()
end

function Act.suckBGems(force)
  if not force and not Cfg.SuckBgems then return end
  local t = nowMs()
  if not force and (t - S.lastSuck) < Cfg.SuckCooldown then return end
  if not inWorld() then return end
  local known = S.bGemID > 0
  local cnt = known and objCount(S.bGemID, force) or -1
  if not force then
    if known and cnt < Cfg.SuckThreshold then return end
    if known and S.suckBase > 0 and cnt >= S.suckBase and (t - S.lastSuck) < Cfg.SuckCooldown * 3 then return end
  end
  S.lastSuck, S.suckBase = t, math.max(cnt, 0)
  suppressProfile(3500)
  local ok, me = pcall(GetLocal)
  local nid = (ok and type(me) == "table" and me.netid ~= -1) and toint(me.netid) or nil
  SendPacket(2, "action|dialog_return\ndialog_name|popup\n" ..
    (nid and ("netID|" .. nid .. "|\n") or "") .. "buttonClicked|bgem_suckall\n")
  say("`2Suck BGems (" .. (known and fmtNum(cnt) or "timer") .. ")")
end

function Act.bankDeposit(amt)
  if amt <= 0 then return end
  suppressProfile(3500)
  SendPacket(2, "action|dialog_return\ndialog_name|bank_deposit\nbgl_count|" .. toint(amt))
  S.lastBankDep = nowMs()
  S.movedOutDL = S.movedOutDL + (toint(amt) * 100)
  say("`2Bank Deposit: " .. amt .. " BGL")
  WH.sendEvent("BANK DEPOSIT", "Deposited **" .. amt .. " BGL** to Bank (BLK full safety).", 3066993)
end

function Act.autoConvert()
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
    Act.bankDeposit(bgl)
    return
  end

  local holdDono = Cfg.AutoPutBGL and Cfg.DonoTriggerBGL >= 100 and bgl < math.min(Cfg.DonoTriggerBGL, 240)
  if wl >= 100 and dl < 250 then
    rawPkt({ type = 10, value = 242 })
    return
  elseif dl >= 100 and bgl < 240 and telSet then
    SendPacket(2, tel .. "bglconvert")
    return
  elseif bgl >= 100 and blk < 250 and not holdDono and (not Cfg.AutoPutBGL or bgl < Cfg.DonoTriggerBGL) then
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

function Act.putBGL(manual)
  local bgl = invCount(7188, true)
  local want = toint(Cfg.DonoAmount)
  local amt = (want <= 0) and bgl or math.min(bgl, want)
  if amt <= 0 then
    if manual then say("`4No BGL in inventory") end
    return false
  end
  if Cfg.DonoX == 0 and Cfg.DonoY == 0 then
    say("`4Set Donation Box tile first")
    overlay("`4Set Donation Box tile first")
    return false
  end

  local tw = (Cfg.DonoWorld ~= "" and Cfg.DonoWorld:upper()) or S.worldName
  local same = (worldInfo(false) and worldInfo(false).name:upper() == tw)
  S.phase = "Put BGL -> " .. tw
  Act.cheatOff()
  sleepWait(400, false)

  if not same and not Act.joinWorld(tw, 7000) then
    WH.sendEvent("DONATION ERROR", "Failed to join **" .. tw .. "**.", 15158332)
    if S.running then S.pendingOn, S.cheatOn = true, false end
    return false
  end

  local lx, ly = myPos()
  if (not same) or not lx or (math.abs(lx - Cfg.DonoX) + math.abs(ly - Cfg.DonoY) > 2) or (lx == Cfg.DonoX and ly == Cfg.DonoY) then
    if not Nav.walkGhost(Cfg.DonoX, Cfg.DonoY - 1, true) then
      Nav.walkGhost(Cfg.DonoX - 1, Cfg.DonoY, true)
    end
    sleepWait(350, false)
  end

  suppressProfile(3500)
  S.suppressDonoUntil = nowMs() + 3000
  Act.wrench(Cfg.DonoX, Cfg.DonoY, 1)
  sleepWait(400, false)
  SendPacket(2, "action|dialog_return\ndialog_name|donate_item\nx|" .. Cfg.DonoX .. "|\ny|" .. Cfg.DonoY ..
    "|\nitem|7188|\ndoncount|" .. amt .. "\noptNote|")
  sleepWait(900, false)
  local after = invCount(7188, true)
  local placed = math.max(0, bgl - after)
  if placed > 0 then
    S.movedOutDL = S.movedOutDL + (placed * 100)
    S.donoCooldown = nowMs() + 5000
    say("`2Put " .. placed .. " BGL -> " .. tw .. " (Left: " .. after .. ")")
    WH.sendEvent("DONATION BOX", "Deposited **" .. placed .. " BGL** to **" .. tw .. "** (" .. Cfg.DonoX .. ", " .. Cfg.DonoY .. ")\nRemaining: **" .. after .. " BGL**", 3447003)
  else
    S.donoCooldown = nowMs() + 60000
    say("`4Deposit failed (0 BGL placed). Cooldown 60s.")
    WH.sendEvent("DONATION FAILED", "0 BGL placed at **" .. tw .. "** (" .. Cfg.DonoX .. ", " .. Cfg.DonoY .. ").\nRetrying in 60s.", 15105570)
  end

  if not same and S.worldName ~= "" and S.running then
    Act.joinWorld(S.worldName, 7000)
  end
  if S.running then S.pendingOn, S.cheatOn = true, false end
  return true
end

function Act.takeConsumables()
  if not Cfg.TakeConsumable or not inWorld() then return false end
  local need = {}
  for _, c in ipairs(CONS) do
    if Cfg[c.key] and invCount(c.id, true) < Cfg.MinStock then
      need[#need + 1] = c
    end
  end
  if #need == 0 then return false end

  local curW = worldInfo(false).name
  local tw = (Cfg.WorldConsume ~= "" and Cfg.WorldConsume:upper()) or curW
  local same = (tw == curW:upper())
  S.phase = "Take Consumable"
  S.cheatOn, S.pendingOn = false, false
  Act.cheatOff()
  if not sleepWait(400, true) then return false end
  if not same then Act.joinWorld(tw, 7000) end

  local warned, tried = {}, {}
  for _, c in ipairs(need) do
    while S.running and invCount(c.id, true) < Cfg.MinStock do
      local w = worldInfo(true)
      if not w or w.name:upper() ~= tw then
        Act.joinWorld(tw, 7000)
        tried = {}
      else
        local mx, my = myPos()
        local best, bestD = nil, math.huge
        local okO, objects = pcall(Client.GetObjects)
        if okO and type(objects) == "table" then
          for _, o in ipairs(objects) do
            if o.id == c.id and not tried[o.oid] then
              local ox, oy = math.floor((o.pos.x + 8) / 32), math.floor((o.pos.y + 8) / 32)
              local d = mx and (math.abs(ox - mx) + math.abs(oy - my)) or 0
              if d < bestD then bestD = d; best = { oid = o.oid, tx = ox, ty = oy } end
            end
          end
        end
        if best then
          local before = invCount(c.id, true)
          say("`9Found " .. c.name .. " at (" .. best.tx .. ", " .. best.ty .. ")")
          Nav.moveSafe(best.tx, best.ty, function() return invCount(c.id, true) > before end)
          if not sleepWait(Cfg.DelayTake, true) then break end
          local after = invCount(c.id, true)
          if after > before then
            say("`2Picked +" .. (after - before) .. " " .. c.name)
            tried = {}
          else
            tried[best.oid] = true
          end
        else
          if next(tried) ~= nil then
            tried = {}
            if not sleepWait(1500, true) then break end
          else
            local t = nowMs()
            if not warned[c.id] or (t - warned[c.id]) > 30000 then
              warned[c.id] = t
              say("`4Waiting for drop: " .. c.full .. " in " .. tw)
              WH.sendEvent("CONSUMABLE MISSING", "Waiting for **" .. c.full .. "** drop in **" .. tw .. "**.", 15105570)
            end
            if not sleepWait(2500, true) then break end
          end
        end
      end
    end
  end

  if not same and S.worldName ~= "" and S.running then Act.joinWorld(S.worldName, 7000) end
  if S.running then S.pendingOn, S.cheatOn = true, false end
  return true
end

local function isKitFullMsg(low)
  return low:find("inventory is full", 1, true)
      or low:find("backpack is full", 1, true)
      or low:find("can't hold", 1, true)
      or low:find("cannot hold", 1, true)
      or low:find("not enough space", 1, true)
      or low:find("don't have enough space", 1, true)
      or low:find("already have max", 1, true)
      or low:find("max amount", 1, true)
      or low:find("too many", 1, true)
end

function Act.claimKits(force)
  if not inWorld() then
    if force then overlay("`4Join a world first") end
    return
  end
  local month = currentMonthKey()
  if not force and S.lastKitMonth == month then return end
  if S.kitSkipMon ~= month then
    S.kitSkipMon = month
    S.kitSkipLv = {}
  end

  say("`9Checking Creative Kits (" .. month .. ")...")
  S.suppressKit = true
  S.kitSeen = false
  S.kitLocked = false
  S.kitFull = false
  S.kitTargets = {}
  S.lastKitRun = nowSec()

  SendPacket(2, "action|dialog_return\ndialog_name|kits\nbuttonClicked|kit_lv5\n\n")
  local t0 = nowMs()
  while not S.kitSeen and (nowMs() - t0) < 1500 do
    sleepWait(100, false)
  end

  local targets = (S.kitSeen and #S.kitTargets > 0) and S.kitTargets or KIT_LEVELS
  local count, skipped = 0, 0
  for _, lv in ipairs(targets) do
    if S.kitLocked then break end
    if not force and S.kitSkipLv[lv] then
      skipped = skipped + 1
    else
      S.kitFull = false
      SendPacket(2, "action|dialog_return\ndialog_name|kits\nbuttonClicked|kit_lv" .. lv .. "\n\n")
      sleepWait(160, false)
      SendPacket(2, "action|dialog_return\ndialog_name|kits\nkit|lv" .. lv .. "|\nbuttonClicked|claim\n\n")
      sleepWait(200, false)
      if S.kitLocked then
        break
      elseif S.kitFull then
        S.kitSkipLv[lv] = true
        skipped = skipped + 1
      else
        count = count + 1
      end
    end
  end

  S.suppressKit = false
  S.kitLocked = false
  S.kitFull = false
  S.lastKitMonth = month
  Store.markDirty(300)
  local msg = "Claimed " .. count .. " kit slot(s) for " .. month
  if skipped > 0 then msg = msg .. " (skipped " .. skipped .. " full)" end
  say("`2" .. msg)
  overlay("`2" .. msg)
  WH.sendEvent("KIT LEVEL CLAIMED", msg, 3066993)
end

-- =============================================================================
-- HOOKS (Lightweight - NO Sleep / MakeRequest / RunThread / File I/O)
-- =============================================================================
local function dialogAt(s, x, y)
  local dx = s:match("embed_data|x|(%-?%d+)") or s:match("\nx|(%-?%d+)")
  local dy = s:match("embed_data|y|(%-?%d+)") or s:match("\ny|(%-?%d+)")
  return dx and dy and tonumber(dx) == x and tonumber(dy) == y
end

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
      ids = { 4604 }
    elseif low:find("xp bonus", 1, true) then
      ids = { 1474 }
    elseif low:find("lucky!", 1, true) then
      ids = {}
      if Cfg.ConsumeSongpyeon then ids[#ids + 1] = 1056 end
      if Cfg.ConsumeClover then ids[#ids + 1] = 528 end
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
    return true
  elseif ev == "OnConsoleMessage" and s1 then
    parseBuffConsoleLine(s1)
    local clean = s1:gsub("`.", "")
    local low = clean:lower()
    if S.suppressKit and isKitFullMsg(low) then
      S.kitFull = true
      return true
    elseif clean:find("Where would you like to go", 1, true) then
      S.getRemote = false
      S.joinReq = true
    elseif low:find("you have been kicked", 1, true) or low:find("connection lost", 1, true) then
      S.kickTimes[#S.kickTimes + 1] = nowSec()
      S.getRemote = false
      S.joinReq = true
    elseif low:find("cheat enabled: auto-bfg", 1, true)
        or low:find("cheat enabled: autofarm", 1, true)
        or low:find("auto-bfg mod added", 1, true)
        or low:find("autofarm mod added", 1, true) then
      S.cheatVerifyAt = 0
      S.cheatRecoverTry = 0
      S.needBuyCheats = false
    elseif S.running and (low:find("don't have cheat", 1, true)
        or low:find("need to buy cheat", 1, true)
        or low:find("cheat expired", 1, true)
        or low:find("cheats expired", 1, true)) then
      S.needBuyCheats = true
      S.cheatVerifyAt = 0
      if S.cheatReenableAt == 0 then S.cheatReenableAt = nowMs() + 1000 end
    elseif S.running and S.getRemote and nowMs() > S.intentOffUntil
        and (low:find("cheat disabled: auto-bfg", 1, true)
          or low:find("cheat disabled: autofarm", 1, true)
          or low:find("cheater mod removed", 1, true)) then
      if S.cheatReenableAt == 0 and (nowMs() - S.lastCheatOnAt) >= 3000 then
        S.cheatReenableAt = nowMs() + 2500
      end
      if S.cheaterExp > 0 and nowSec() >= (S.cheaterExp - 60) then
        S.needBuyCheats = true
      end
    elseif (low:find("kit", 1, true) and (low:find("level", 1, true) or low:find("unlock", 1, true) or low:find("leveled", 1, true)))
        or low:find("new kit", 1, true) then
      S.kitLvlUp = true
    end
  elseif ev == "OnTalkBubble" and type(v2) == "string" then
    local bLow = v2:gsub("`.", ""):lower()
    if S.running and (bLow:find("don't have cheat", 1, true)
        or bLow:find("need to buy cheat", 1, true)
        or bLow:find("cheat expired", 1, true)
        or bLow:find("cheats expired", 1, true)) then
      S.needBuyCheats = true
      S.cheatVerifyAt = 0
      if S.cheatReenableAt == 0 then S.cheatReenableAt = nowMs() + 1000 end
    end
    if S.suppressKit then
      if isKitFullMsg(bLow) then
        S.kitFull = true
        return true
      elseif bLow:find("can't claim this kit", 1, true) or bLow:find("already claimed", 1, true) then
        if bLow:find("can't claim this kit", 1, true) then S.kitLocked = true end
        return true
      end
    end
    if not bLow:find("can't", 1, true) and not bLow:find("already", 1, true)
       and bLow:find("kit", 1, true) and (bLow:find("level", 1, true) or bLow:find("unlock", 1, true) or bLow:find("leveled", 1, true)) then
      S.kitLvlUp = true
    end
    if v2:find("You received a MAGPLANT 5000 Remote", 1, true) then
      S.getRemote = true
      S.pendingOn = true
      S.firstEmpty = nil
    elseif v2:find("The MAGPLANT 5000 is empty", 1, true) and S.running then
      if Cfg.AutoRemote then
        local t = nowMs()
        S.lastEmpty = t
        if not S.firstEmpty then S.firstEmpty = t end
      else
        S.getRemote = false
      end
    end
  elseif ev == "OnDialogRequest" and s1 then
    if S.running and Cfg.AutoBuyCheats and s1:find("buycheat", 1, true) then
      S.needBuyCheats = true
      S.cheatVerifyAt = 0
      if S.cheatReenableAt == 0 then S.cheatReenableAt = nowMs() + 800 end
      return true
    end
    if (S.running or nowMs() <= S.suppressProfileUntil) and nowMs() > S.manualWrenchUntil and isProfileDialog(s1) then
      return true
    end
    if nowMs() <= S.suppressDonoUntil and s1:find("donate_item", 1, true) then
      return true
    end
    if S.suppressKit then
      if s1:find("staticYellowFrame", 1, true) then
        local found = {}
        for lv in s1:gmatch("add_button_with_icon|kit_lv(%d+)|[^|]*|staticYellowFrame") do
          found[#found + 1] = tonumber(lv)
        end
        if #found > 0 then
          S.kitTargets = found
          S.kitSeen = true
        end
      end
      return true
    end
    if S.running and not S.getRemote then
      local cur = S.mag[S.magIdx]
      if cur and dialogAt(s1, cur.x, cur.y) then
        S.wrenchTry, S.pathTry = 0, 0
        if s1:find("ACTIVE", 1, true) then
          if s1:find("Seed", 1, true) then
            S.magIdx = (S.magIdx == #S.mag) and 1 or (S.magIdx + 1)
            S.overlayDirty = true
          else
            SendPacket(2, "action|dialog_return\ndialog_name|magplant_edit\nx|" .. cur.x .. "|\ny|" .. cur.y .. "|\nbuttonClicked|getRemote\n")
          end
        elseif s1:find("DISABLED", 1, true) or s1:find("The machine is disabled.", 1, true) then
          S.magIdx = (S.magIdx == #S.mag) and 1 or (S.magIdx + 1)
          S.overlayDirty = true
        end
        return true
      end
    end
  end
  return false
end

local function onSendPacket(_kind, text)
  if type(text) == "string" and text:find("action|wrench", 1, true) then
    S.manualWrenchUntil = nowMs() + 4000
  end
  return false
end

local function onRaw(pkt)
  if S.picking and pkt.type == 3 and pkt.value == 32 then
    local tx, ty = toint(pkt.px), toint(pkt.py)
    if S.picking == "PNB" then Cfg.PnbX, Cfg.PnbY = tx, ty
    elseif S.picking == "TEL" then Cfg.TelX, Cfg.TelY = tx, ty
    elseif S.picking == "DONO" then Cfg.DonoX, Cfg.DonoY = tx, ty end
    local tag = S.picking
    S.picking = nil
    S.overlayDirty = true
    Store.markDirty(300)
    say("`2Set " .. tag .. " -> (" .. tx .. ", " .. ty .. ")")
    overlay("`2" .. tag .. " set: " .. tx .. ", " .. ty)
    return true
  end
  return false
end

local function onWorldChanged(current, _previous)
  Cache.worldT = -1e9
  Cache.objT   = -1e9
  S.overlayDirty = true
  if (not current or current == "") and S.running then
    S.getRemote = false
    S.joinReq   = true
  end
end

-- =============================================================================
-- GUI (UI.Window - 4 Tabs: Farm | Consume | Bank | Profile)
-- =============================================================================
local UIApp = {}
local WIN = "pnb_hyenavia_cgt"
local Bound, Buttons, uid = {}, {}, 0

local function nid(prefix)
  uid = uid + 1
  return prefix .. "_" .. uid
end

refreshUI = function()
  local earnStr, rateStr = WH.calcLocksEarned()
  local dirtyTag = S.dirtySaveAt and " *" or ""
  pcall(UI.Set, "ui_meta", { text = S.name .. " (" .. S.userID .. ") | " .. (S.running and "RUNNING" or "STOPPED") .. dirtyTag })
  pcall(UI.Set, "ui_live", { text = S.phase .. " | Mag " .. S.magIdx .. "/" .. #S.mag .. " | " .. earnStr .. " (" .. rateStr .. ")" })
  pcall(UI.Set, "ui_pnb_xy",  { text = padR("PNB  : (" .. Cfg.PnbX  .. ", " .. Cfg.PnbY  .. ")", 20) })
  pcall(UI.Set, "ui_tel_xy",  { text = padR("TEL  : (" .. Cfg.TelX  .. ", " .. Cfg.TelY  .. ")", 20) })
  pcall(UI.Set, "ui_dono_xy", { text = padR("DONO : (" .. Cfg.DonoX .. ", " .. Cfg.DonoY .. ")", 20) })
  for i, c in ipairs(CONS) do
    pcall(UI.Set, "ck_cons_" .. i, { text = c.name .. " (" .. c.id .. ") [x" .. invCount(c.id, false) .. "]" })
  end
  local whTag = (S.statusMsgID ~= "") and ("MsgID: " .. S.statusMsgID) or "MsgID: (new on send)"
  pcall(UI.Set, "ui_profile_info", { text = "File: " .. S.profileLabel .. " | " .. whTag })
  pcall(UI.Set, "ui_credit", { text = "Made by " .. APP.author .. " | v" .. APP.version .. " | " .. S.profileLabel })
end

function UIApp.syncFromCfg()
  for id, b in pairs(Bound) do
    if b.kind == "bool" then
      pcall(UI.Set, id, { value = Cfg[b.key] and true or false })
    elseif b.kind == "combo_cv" then
      pcall(UI.Set, id, { value = CONVERT_INDEX[Cfg.ConvertMode] or 2 })
    else
      pcall(UI.Set, id, { value = tostring(Cfg[b.key] or "") })
    end
  end
  refreshUI()
end

function UIApp.build()
  UI.Clear()
  Bound, Buttons, uid = {}, {}, 0

  UI.Window(WIN, { title = APP.name .. " by " .. APP.author .. " (v1.55)", width = 445, height = 440 })

  UI.Text("ui_meta", { parent = WIN, text = S.name .. " (" .. S.userID .. ") | STOPPED" })
  UI.Text("ui_live", { parent = WIN, text = "Idle | Mag 1/0 | +0.0 DL (0.00 DL/m)" })

  local function btn(id, label, fn, same)
    if same then UI.SameLine(nid("sl")) end
    UI.Button(id, { text = label })
    Buttons[id] = fn
  end

  UI.Button("b_start", { parent = WIN, text = "  START  " })
  Buttons["b_start"] = function()
    if not S.running then S.reqStart = true else overlay("`9Already running") end
  end
  UI.SameLine(nid("sl"), { parent = WIN })
  UI.Button("b_stop", { parent = WIN, text = "  STOP   " })
  Buttons["b_stop"] = function()
    if S.running then
      S.running = false
      S.cheatOn, S.pendingOn = false, false
      S.phase = "Stopping"
      overlay("`4Stopping...")
    end
  end

  UI.Separator(nid("sep"), { parent = WIN })

  local function check(key, label, same)
    if same then UI.SameLine(nid("sl")) end
    local id = "ck_" .. key
    UI.Checkbox(id, { text = label, value = Cfg[key] and true or false })
    Bound[id] = { key = key, kind = "bool" }
  end

  local function field(key, label, kind)
    local id = "in_" .. key
    UI.Input(id, { text = label, value = tostring(Cfg[key] or "") })
    Bound[id] = { key = key, kind = kind }
  end

  if UI.BeginTabBar("pnb_tabs", { parent = WIN }) then
    -- Tab 1: Farm
    if UI.BeginTabItem("tab_farm", { text = "Farm" }) then
      field("BackgroundID", "Magplant BG ID", "int")
      field("WalkDelay",    "Walk Delay (ms)", "int")
      UI.Separator(nid("sep"))

      UI.Text("ui_pnb_xy",  { text = padR("PNB  : (" .. Cfg.PnbX  .. ", " .. Cfg.PnbY  .. ")", 20) })
      btn("bw_pnb", "Wrench", function() S.picking = "PNB"; overlay("`6Wrench PNB tile") end, true)
      btn("bp_pnb", "My Pos", function()
        local x, y = myPos()
        if x then Cfg.PnbX, Cfg.PnbY = x, y; S.overlayDirty = true; Store.markDirty(300); refreshUI() end
      end, true)

      UI.Text("ui_tel_xy",  { text = padR("TEL  : (" .. Cfg.TelX  .. ", " .. Cfg.TelY  .. ")", 20) })
      btn("bw_tel", "Wrench", function() S.picking = "TEL"; overlay("`6Wrench Telephone tile") end, true)
      btn("bp_tel", "My Pos", function()
        local x, y = myPos()
        if x then Cfg.TelX, Cfg.TelY = x, y; S.overlayDirty = true; Store.markDirty(300); refreshUI() end
      end, true)

      UI.Text("ui_dono_xy", { text = padR("DONO : (" .. Cfg.DonoX .. ", " .. Cfg.DonoY .. ")", 20) })
      btn("bw_dono", "Wrench", function() S.picking = "DONO"; overlay("`6Wrench Donation Box tile") end, true)
      btn("bp_dono", "My Pos", function()
        local x, y = myPos()
        if x then Cfg.DonoX, Cfg.DonoY = x, y; S.overlayDirty = true; Store.markDirty(300); refreshUI() end
      end, true)

      UI.Separator(nid("sep"))
      check("VerticalPNB",   padR("Vertical PNB", 15))
      check("MirrorPNB",     "Mirror PNB", true)
      check("AutoRemote",    padR("Auto Remote", 15))
      check("AutoBuyCheats", "Buy Cheats", true)
      check("NoGemsDrop",    padR("No Gems Drop", 15))
      check("SuckBgems",     "Suck BGems", true)
      check("WorldOverlay",  padR("World Overlay", 15))
      check("AutoClaimKit",  "Auto Claim Kit", true)

      UI.Separator(nid("sep"))
      btn("b_suck", "Suck Now", function() S.reqSuck = true end)
      btn("b_scan", "Scan Mag", function() S.reqScan = true end, true)
      btn("b_kits", "Claim Kits", function() S.reqClaimKit = true end, true)
      UI.EndTabItem()
    end

    -- Tab 2: Consume
    if UI.BeginTabItem("tab_cons", { text = "Consume" }) then
      for i, c in ipairs(CONS) do
        local id = "ck_cons_" .. i
        UI.Checkbox(id, { text = c.name .. " (" .. c.id .. ") [x" .. invCount(c.id, false) .. "]", value = Cfg[c.key] and true or false })
        Bound[id] = { key = c.key, kind = "bool" }
      end
      UI.Separator(nid("sep"))
      check("TakeConsumable", "Auto Take Drop")
      check("AutoBuff",       "Auto Buff", true)
      field("WorldConsume", "Consume World (blank=same)", "str_upper")
      field("MinStock",     "Min Stock Trigger", "int")
      field("DelayTake",    "Delay Take (ms)", "int")
      UI.EndTabItem()
    end

    -- Tab 3: Bank
    if UI.BeginTabItem("tab_bank", { text = "Bank" }) then
      UI.Combo("cb_cv", {
        text = "Auto Convert",
        items = table.concat(CONVERT_LABELS, "|"),
        value = CONVERT_INDEX[Cfg.ConvertMode] or 2,
      })
      Bound["cb_cv"] = { key = "ConvertMode", kind = "combo_cv" }
      field("TriggerWLGems",  "WL Trigger Gems (>=20k)", "int")
      check("AutoPutBGL", "Auto Put BGL -> Donation Box")
      field("DonoWorld",      "Dono World (blank=same)", "str_upper")
      field("DonoTriggerBGL", "When BGL >=", "int")
      field("DonoAmount",     "Put Amount (0=all)", "int")
      btn("b_put_now", "Put BGL Now", function() S.reqPutBGL = true end)
      UI.EndTabItem()
    end

    -- Tab 4: Profile (Per-Account JSON + Dual Webhooks)
    if UI.BeginTabItem("tab_profile", { text = "Profile" }) then
      UI.Text("ui_profile_info", { text = "File: " .. S.profileLabel .. " | MsgID: (new on send)" })
      btn("b_save",    "Save Now",     function() S.reqSave = true end)
      btn("b_reload",  "Reload",       function() S.reqReload = true end, true)
      btn("b_savedef", "Save Default", function() S.reqSaveDef = true end, true)
      btn("b_reset",   "Reset",        function() S.reqReset = true end, true)

      UI.Separator(nid("sep"))
      check("EnableWebhook", "Enable Webhooks (Async PATCH/POST)")
      field("StatusWebhookUrl", "Status URL (PATCH)", "str")
      field("EventWebhookUrl",  "Event URL (POST)", "str")
      field("DiscordID",        "Discord User ID", "str")
      field("WebhookInterval",  "Interval (sec)", "int")
      btn("b_test_wh",  "Test Webhooks",  function() S.reqTestWH = true end)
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
  elseif b.kind == "combo_cv" then
    Cfg.ConvertMode = CONVERT_MODES[clamp(toint(val), 1, #CONVERT_MODES)] or "wl"
  elseif b.kind == "int" then
    local n = tonumber(val)
    if n then
      Cfg[b.key] = math.floor(n)
      if b.key == "BackgroundID" then S.scanBG = nil end
      if b.key == "WalkDelay" then Cfg.WalkDelay = clamp(Cfg.WalkDelay, 100, 1000) end
      if b.key == "MinStock" then Cfg.MinStock = math.max(1, Cfg.MinStock) end
      if b.key == "DelayTake" then Cfg.DelayTake = clamp(Cfg.DelayTake, 200, 10000) end
      if b.key == "DonoTriggerBGL" then Cfg.DonoTriggerBGL = clamp(Cfg.DonoTriggerBGL, 1, 240) end
      if b.key == "DonoAmount" then Cfg.DonoAmount = clamp(Cfg.DonoAmount, 0, 240) end
      if b.key == "TriggerWLGems" then Cfg.TriggerWLGems = math.max(20000, Cfg.TriggerWLGems) end
      if b.key == "WebhookInterval" then Cfg.WebhookInterval = clamp(Cfg.WebhookInterval, 15, 3600) end
    end
  elseif b.kind == "str_upper" then
    Cfg[b.key] = tostring(val or ""):gsub("%s+", ""):upper()
  else
    local newVal = tostring(val or ""):gsub("%s+", "")
    if b.key == "StatusWebhookUrl" and newVal ~= Cfg.StatusWebhookUrl then
      S.statusMsgID = ""
      S.reqClearWhMsg = true
    end
    Cfg[b.key] = newVal
  end

  if b.key == "WorldOverlay" or b.key == "BackgroundID" then
    S.overlayDirty = true
  end
  Store.markDirty(600)
  refreshUI()
end

-- =============================================================================
-- SESSION STATE MACHINE
-- =============================================================================
local Session = {}

function Session.run()
  local w = worldInfo(true)
  if not w then
    overlay("`4Join a world first")
    return
  end
  S.worldName = w.name
  detectGemIDs()
  Act.scanMag(true)
  if #S.mag == 0 then
    overlay("`4No magplants found (BG " .. Cfg.BackgroundID .. ")")
    return
  end

  S.startTime  = nowSec()
  S.initGems   = getGems(true)
  S.lastGems   = S.initGems
  S.earnedGems = 0
  S.startDL    = invCount(11550, true) * 10000 + invCount(7188, true) * 100 + invCount(1796, true) + (invCount(242, true) / 100)
  S.movedOutDL = 0
  S.kickTimes  = {}
  S.reconnTry  = 0
  S.getRemote, S.cheatOn, S.pendingOn, S.walkOffSent = false, false, false, false
  S.firstEmpty, S.lastEmpty = nil, 0
  S.intentOffUntil, S.cheatReenableAt, S.cheatRecoverTry, S.lastCheatOnAt = 0, 0, 0, 0
  S.cheatVerifyAt, S.verifyStartGems, S.needBuyCheats, S.needStatusSync = 0, 0, false, false
  S.wrenchFor, S.wrenchTry, S.pathTry = nil, 0, 0
  S.wasInWorld = true
  S.overlayDirty = true
  S.phase = "Starting"

  pcall(SetItemSelected, 18)
  pcall(EditToggle, "Ghost Fly", true)
  if Act.buyCheats() then
    sleepWait(800, true)
  end
  if S.running and Cfg.AutoClaimKit then
    Act.claimKits(false)
    S.lastKitChk = nowSec()
  end

  Act.cheatOff()
  Act.checkStatusBuffs()
  sleepWait(500, true)
  WH.sendEvent("SCRIPT STARTED", "Session started with **" .. #S.mag .. " magplant(s)** (" .. WH.convertLabel() .. ").", 5763719)
  WH.sendStatus(false)
  S.lastWH = nowSec()

  while S.running do
    if not sleepWait(400, true) then break end

    -- Kick 3x in 2 minutes -> rest 60s then resume autonomously
    local curSec = nowSec()
    local recent = {}
    for _, ts in ipairs(S.kickTimes) do
      if (curSec - ts) <= 120 then recent[#recent + 1] = ts end
    end
    S.kickTimes = recent
    if #S.kickTimes >= 3 then
      S.kickTimes = {}
      S.phase = "Kick rest (60s)"
      say("`9Kicked 3x in 2m - resting 60s then resuming")
      WH.sendEvent("KICK COOLDOWN", "Kicked **3 times** within 2 minutes. Resting **60s** then resuming automatically.", 15105570)
      refreshUI()
      if not sleepWait(60000, true) then break end
    end

    -- Autonomous reconnect with safe backoff
    if not inWorld() or S.joinReq then
      S.joinReq = false
      if S.wasInWorld then
        S.wasInWorld = false
        S.getRemote, S.cheatOn, S.pendingOn = false, false, false
        WH.sendEvent("DISCONNECTED", "Left **" .. S.worldName .. "**. Reconnecting...", 15105570)
      end
      S.reconnTry = S.reconnTry + 1
      local backoff = (S.reconnTry == 1 and 15000) or (S.reconnTry == 2 and 20000) or (S.reconnTry == 3 and 30000) or 45000
      S.phase = "Reconnect (" .. (backoff / 1000) .. "s)"
      refreshUI()
      if sleepWait(backoff, true) and Act.joinWorld(S.worldName, 7000) then
        S.wasInWorld = true
        S.reconnTry = 0
        S.getRemote, S.cheatOn, S.pendingOn = false, false, false
        S.firstEmpty, S.wrenchTry, S.pathTry = nil, 0, 0
        pcall(EditToggle, "Ghost Fly", true)
        Act.scanMag(false)
        Act.checkStatusBuffs()
        WH.sendEvent("RECONNECTED", "Returned to **" .. S.worldName .. "** - resuming PNB.", 3066993)
      end
      goto continue
    end
    S.wasInWorld = true

    -- Empty remote guard
    if S.firstEmpty then
      local t = nowMs()
      if (t - S.lastEmpty) > 15000 then
        S.firstEmpty = nil
      elseif (t - S.firstEmpty) > Cfg.EmptyWaitSec * 1000 then
        S.firstEmpty = nil
        say("`4All magplants empty - stopping")
        WH.sendEvent("MAGPLANT EMPTY", "All magplants empty in **" .. S.worldName .. "**.", 15158332)
        S.running = false
        break
      end
    end

    if Act.takeConsumables() then goto continue end

    if Cfg.AutoPutBGL and nowMs() >= S.donoCooldown and invCount(7188, true) >= Cfg.DonoTriggerBGL then
      Act.putBGL(false)
      goto continue
    end

    if Cfg.EnableWebhook and (nowSec() - S.lastWH) >= Cfg.WebhookInterval then
      S.lastWH = nowSec()
      WH.sendStatus(false)
    end

    if Cfg.AutoClaimKit and S.kitLvlUp then
      S.kitLvlUp = false
      if (nowSec() - S.lastKitRun) >= 300 then Act.claimKits(true) end
    elseif Cfg.AutoClaimKit and (nowSec() - S.lastKitChk) >= 3600 then
      S.lastKitChk = nowSec()
      Act.claimKits(false)
    end

    if (nowSec() - S.lastLowChk) >= 30 then
      S.lastLowChk = nowSec()
      local warnThresh = math.max(5, Cfg.MinStock + 3)
      for _, c in ipairs(CONS) do
        if Cfg[c.key] then
          local qty = invCount(c.id, false)
          if qty > 0 and qty <= warnThresh then
            if not S.lowWarned[c.id] then
              S.lowWarned[c.id] = true
              say("`9Low stock: " .. c.full .. " (x" .. qty .. ")")
              WH.sendEvent("LOW CONSUMABLE STOCK", "**" .. c.full .. "** is running low (**x" .. qty .. "** left).", 15105570)
            end
          elseif qty > warnThresh then
            S.lowWarned[c.id] = false
          end
        end
      end
    end

    if not S.running then break end

    if S.getRemote then
      local lx, ly = myPos()
      if lx and (lx ~= Cfg.PnbX or ly ~= Cfg.PnbY) then
        if not S.walkOffSent then S.walkOffSent = true; Act.cheatOff() end
        S.phase = "To PNB"
        Nav.walkGhost(Cfg.PnbX, Cfg.PnbY, false)
        S.pendingOn, S.cheatOn = true, false
      else
        S.walkOffSent = false
        if S.pendingOn then
          S.pendingOn = false
          S.cheatOn = true
          if Cfg.VerticalPNB then
            rawPkt({ flags = 32, x = Cfg.PnbX * 32 - 1, y = Cfg.PnbY * 32 - 1, px = -1, py = -1 })
          elseif Cfg.MirrorPNB then
            rawPkt({ flags = 48, x = Cfg.PnbX * 32, y = Cfg.PnbY * 32, px = Cfg.PnbX, py = Cfg.PnbY })
          end
          sleepWait(700, true)
        end
        if S.cheatOn and S.running then
          S.cheatOn = false
          Act.cheatOn()
          S.phase = "PNB Active"
          say("`2PNB started at (" .. Cfg.PnbX .. ", " .. Cfg.PnbY .. ")")
        end
        if S.running and S.cheaterExp > 0 and nowSec() >= S.cheaterExp then
          S.cheaterExp = 0
          S.needBuyCheats = true
          if S.cheatReenableAt == 0 then S.cheatReenableAt = nowMs() + 1000 end
        end
        if S.running and S.cheatVerifyAt > 0 and nowMs() >= S.cheatVerifyAt then
          S.cheatVerifyAt = 0
          if getGems(true) ~= S.verifyStartGems then
            S.cheatRecoverTry = 0
            S.needBuyCheats = false
          else
            S.needBuyCheats = true
            S.cheatReenableAt = nowMs() + 500
          end
        end
        if S.running and S.needStatusSync and S.cheatVerifyAt == 0 and S.cheatReenableAt == 0 then
          S.needStatusSync = false
          Act.checkStatusBuffs()
        end
        if S.running and S.cheatReenableAt > 0 and nowMs() >= S.cheatReenableAt then
          S.cheatReenableAt = 0
          if S.cheatRecoverTry < 3 then
            S.cheatRecoverTry = S.cheatRecoverTry + 1
            local bought = false
            if Cfg.AutoBuyCheats and (S.needBuyCheats or S.cheatRecoverTry >= 2) then
              bought = Act.buyCheats()
              S.needBuyCheats = false
              sleepWait(1000, true)
            end
            if S.running then
              Act.cheatOn()
              if bought then
                S.needStatusSync = true
                say("`2Renewed cheats & resumed PNB (" .. S.cheatRecoverTry .. "/3)")
                WH.sendEvent("CHEATS RENEWED", "Auto-bought cheats and resumed PNB in **" .. S.worldName .. "**.", 5763719)
              else
                say("`9Cheats disabled unexpectedly - re-enabling (" .. S.cheatRecoverTry .. "/3)")
              end
            end
          elseif S.cheatRecoverTry == 3 then
            S.cheatRecoverTry = 4
            S.cheatVerifyAt = 0
            say("`4Cheats kept disabling (3x) - manual check needed")
            WH.sendEvent("CHEATS DISABLED", "Cheats failed to stay active after **3 retries** in **" .. S.worldName .. "**.", 15548997)
          end
        end
        if S.running then
          Act.suckBGems(false)
          Act.autoConvert()
        end
      end
    else
      local m = S.mag[S.magIdx]
      if m then
        if S.wrenchFor ~= S.magIdx then S.wrenchFor, S.wrenchTry, S.pathTry = S.magIdx, 0, 0 end
        if S.wrenchTry >= 8 or S.pathTry >= 6 then
          S.magIdx = (S.magIdx == #S.mag) and 1 or (S.magIdx + 1)
          S.wrenchFor, S.wrenchTry, S.pathTry = nil, 0, 0
          S.overlayDirty = true
        else
          S.phase = "Mag #" .. S.magIdx
          if Nav.walkGhost(m.x, m.y - 1, false) then
            S.wrenchTry = S.wrenchTry + 1
            suppressProfile(3500)
            Act.wrench(m.x, m.y, S.wrenchTry)
            sleepWait(1200, true)
          else
            S.pathTry = S.pathTry + 1
          end
        end
      end
    end

    ::continue::
  end

  -- Clean release & final save on STOP
  pcall(Act.cheatOff)
  local sx, sy = myPos()
  if sx and sy then pcall(FindPath, sx, sy) end
  pcall(Client.SetLocalState, { velocityX = 0, velocityY = 0 })
  pcall(EditToggle, "Ghost Fly", false)
  Store.flushIfDue(true)

  S.phase = "Stopped"
  WH.sendStatus(false)
  WH.sendEvent("SCRIPT STOPPED", "Runtime: **" .. fmtTime(nowSec() - S.startTime) .. "**", 15158332)
  say("`4Stopped")
  refreshUI()
end

-- =============================================================================
-- BOOTSTRAP
-- =============================================================================
updateIdentity()
Store.loadProfile(S.userID)
say("`2" .. APP.name .. " v" .. APP.version .. " - Made by " .. APP.author .. " [" .. S.profileLabel .. "]")
UIApp.build()

Script.On("OnVariant", "pnb_var", onVariant)
Script.On("OnSendPacket", "pnb_send", onSendPacket)
Script.On("OnSendPacketRaw", "pnb_raw", onRaw)
Script.On("OnWorldChanged", "pnb_world", onWorldChanged)
Script.On("OnUI", "pnb_ui", onUI)

-- Auto-enable Ghost Fly on execute (manual /ghost)
pcall(EditToggle, "Ghost Fly", true)

while true do
  if updateIdentity() then
    Store.loadProfile(S.userID)
    UIApp.syncFromCfg()
    say("`2Loaded JSON profile for UserID " .. S.userID)
  end

  if S.reqClearWhMsg then
    S.reqClearWhMsg = false
    Store.saveStatusMsgID("")
    say("`9Status message ID cleared (next send posts a new embed)")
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

  if S.reqScan then
    S.reqScan = false
    Act.scanMag(true)
    refreshUI()
    overlay("`2Found " .. #S.mag .. " magplants (BG " .. Cfg.BackgroundID .. ")")
  end

  if S.reqSuck then
    S.reqSuck = false
    Act.suckBGems(true)
  end

  if S.reqClaimKit then
    S.reqClaimKit = false
    Act.claimKits(true)
    refreshUI()
  end

  if S.reqPutBGL then
    S.reqPutBGL = false
    Act.putBGL(true)
    refreshUI()
  end

  if S.reqTestWH then
    S.reqTestWH = false
    if inWorld() then
      Act.checkStatusBuffs()
      Sleep(500)
    end
    local okS = WH.sendStatus(false, true)
    local okE = WH.sendEvent("TEST ALERT", "Dual webhook connection verified.", 3447003, true)
    if okS or okE then
      overlay("`2Webhook test: Status=" .. (okS and "OK" or "FAIL") .. " Event=" .. (okE and "OK" or "FAIL"))
    else
      overlay("`4Webhook test failed (see console)")
    end
    refreshUI()
  end

  if S.reqStart then
    S.reqStart = false
    if not S.running then
      S.running = true
      refreshUI()
      local okRun, errRun = pcall(Session.run)
      if not okRun then
        say("`4Session error: " .. tostring(errRun))
        pcall(Act.cheatOff)
        pcall(EditToggle, "Ghost Fly", false)
        Store.flushIfDue(true)
      end
      S.running = false
      refreshUI()
    end
  end

  Store.flushIfDue(false)
  Overlay.tick()
  if (nowMs() - S.lastUI) >= 1500 then
    S.lastUI = nowMs()
    refreshUI()
  end
  Sleep(250)
end

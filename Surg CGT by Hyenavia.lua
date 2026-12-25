-- =============================================================================
-- Surg CGT by Hyenavia (Surg-E On-Demand & Player Loop)
-- Platform : CreativeGrowtopia | Lua 5.4 API v1.55 Preview | UI.Window
-- Author   : Hyenavia
-- Storage  : Per-account JSON via LoadTextFile / SaveTextFile / DeleteTextFile
--            Prefix "surg_" keeps files isolated when launched from a Loader.
-- =============================================================================

local APP = {
  name    = "Surg CGT",
  author  = "Hyenavia",
  version = "1.55 Preview",
  prefix  = "surg_",
}

local WEBHOOK_IMAGE_URL  = "https://raw.githubusercontent.com/hyenavia/cgt-scripts/main/assets/hyenavia-banner.png"
local WEBHOOK_THUMB_URL  = "https://raw.githubusercontent.com/hyenavia/cgt-scripts/main/assets/mallow-mascot.png"
local WEBHOOK_AVATAR_URL = "https://raw.githubusercontent.com/hyenavia/cgt-scripts/main/assets/hyenavia-mallow-avatar.jpg"
local WEBHOOK_USERNAME   = "Surg — Hyenavia × Mallow"

local WIN = "surg_hyenavia_cgt"

local MODES       = { "on_demand", "player" }
local MODE_LABELS = { "Surg-E (On-Demand / No Loop)", "Player Loop" }
local MODE_INDEX  = { on_demand = 1, player = 2 }

local CURE_MODES  = { "off", "legal_briefs", "modage" }
local CURE_LABELS = { "Off", "Legal Briefs (3172)", "/modage (MVP+)" }
local CURE_INDEX  = { off = 1, legal_briefs = 2, modage = 3 }

local TOOLS = {
  ["Sponge"]      = "command_0",
  ["Scalpel"]     = "command_1",
  ["Anesthetic"]  = "command_2",
  ["Antiseptic"]  = "command_3",
  ["Antibiotics"] = "command_4",
  ["Splint"]      = "command_5",
  ["Stitches"]    = "command_6",
  ["Fix It!"]     = "command_7",
}

local TOOL_ORDER = {
  "Sponge",
  "Scalpel",
  "Anesthetic",
  "Antiseptic",
  "Antibiotics",
  "Splint",
  "Stitches",
  "Fix It!",
}

local TOOL_LIST = {
  { id = 1240, name = "Sponge" },
  { id = 1256, name = "Scalpel" },
  { id = 1266, name = "Anesthetic" },
  { id = 1262, name = "Antiseptic" },
  { id = 1264, name = "Antibiotics" },
  { id = 4314, name = "Splint" },
  { id = 1260, name = "Stitches" },
  { id = 1268, name = "Blood Bag" },
  { id = 1258, name = "Lab Kit" },
  { id = 1270, name = "Defib" },
}

local ITEM_IDS = {
  LEGAL_BRIEFS = 3172,
  THINGAMABOB  = 8284,
  HOLO_SIGN    = 2586,
}

-- =============================================================================
-- DEFAULT CONFIG SCHEMA
-- =============================================================================
local Cfg = {
  Mode               = "on_demand",
  ActionDelay        = 120,
  AutoPerformSurgery = true,
  AutoCloseRecovery  = true,
  MalpracticeCure    = "legal_briefs",
  ModageMinutes      = 60,
  TellPatientModage  = false,
  SurgeryTimeoutSec  = 20,
  WarpOnTimeout      = false,
  LogUnhandled       = false,

  AutoBuy            = true,
  MinTools           = 50,
  AutoTrash          = true,
  TrashAbove         = 240,
  TrashKeep          = 200,

  LockPos            = false,
  AutoReconnect      = true,
  LockWorld          = "",
  LockX              = 0,
  LockY              = 0,
  WalkDelay          = 150,

  StatsInterval      = 5,
  EnableWebhook      = false,
  WebhookUrl         = "",
  WebhookEveryN      = 50,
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
local function newToolUsage()
  local t = {}
  for _, name in ipairs(TOOL_ORDER) do
    t[name] = 0
  end
  return t
end

local S = {
  userID            = "0",
  loadedUID         = "",
  name              = "Unknown",
  statusMsgID       = "",
  profileLabel      = "memory",
  dirtySaveAt       = nil,

  running           = false,
  phase             = "Idle",
  inSurgery         = false,
  surgeryStartAt    = 0,
  lastStepAt        = 0,
  awaitingWarpReturn = false,
  reqReturnPosAt    = 0,

  patientID         = nil,
  patientUserID     = nil,
  patientName       = "",
  homeWorld         = "",
  homeX             = nil,
  homeY             = nil,
  sessionWorld      = "",
  pickingLock       = false,
  joinReq           = false,
  wasInWorld        = false,
  reconnTry         = 0,
  kickTimes         = {},
  lastJoin          = -1e9,
  lastLockChk       = -1e9,
  lastRefindAt      = -1e9,

  successCount      = 0,
  failCount         = 0,
  startTime         = 0,
  initGems          = 0,
  lastPrize         = "",
  toolUsage         = newToolUsage(),

  lastMalpracticeAt = -1e9,
  lastTellModageAt  = -1e9,
  lastWrenchAt      = -1e9,
  lastRestockAt     = -1e9,
  lastTrashAt       = -1e9,
  lastUI            = 0,

  reqStart          = false,
  reqStop           = false,
  reqResetStats     = false,
  reqClearTarget    = false,
  reqBuyNow         = false,
  reqTrashNow       = false,
  reqStats          = false,
  reqWebhook        = false,
  reqTestWH         = false,
  reqClearWhMsg     = false,
  reqMalpracticeCure = false,
  reqSave           = false,
  reqReload         = false,
  reqSaveDef        = false,
  reqReset          = false,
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
  return (Script and type(Script.GetTime) == "function" and Script.GetTime()) or 0
end

local function nowSec()
  if os and type(os.time) == "function" then
    return os.time()
  end
  return math.floor(nowMs() / 1000)
end

-- Pure-Lua UTC ISO-8601 from os.time() (CGT sandbox has no os.date)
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

local function stripColors(str)
  local cleaned = tostring(str or ""):gsub("`(%S)", "")
  cleaned = cleaned:gsub("``", ""):gsub("~~", "")
  return cleaned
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
  local h = math.floor(sec / 3600)
  local m = math.floor((sec % 3600) / 60)
  local s = sec % 60
  if h > 0 then return string.format("%dh %02dm %02ds", h, m, s) end
  return string.format("%dm %02ds", m, s)
end

local function say(msg)
  local text = tostring(msg)
  pcall(LogToConsole, "`9[Surg]`0 " .. text)
  local clean = stripColors(text)
  if clean ~= "" then
    pcall(Log, "[Surg CGT] " .. clean)
  end
end

local function overlay(msg)
  pcall(SendVariantList, { [0] = "OnTextOverlay", [1] = tostring(msg) })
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

local function calcStats()
  local total = S.successCount + S.failCount
  local rate = (total > 0) and ((S.successCount / total) * 100) or 0
  local elapsed = (S.startTime > 0) and math.max(0, nowSec() - S.startTime) or 0
  local perMin = (elapsed > 0) and (S.successCount / (elapsed / 60)) or 0
  return total, rate, elapsed, perMin
end

local function showStats()
  local total, rate, elapsed, perMin = calcStats()
  say("`2-----------------------------------------------")
  say(string.format("`wTotal: `7%d `w| OK: `2%d (%.1f%%) `w| Fail: `4%d", total, S.successCount, rate, S.failCount))
  say(string.format("`wTime: `7%s `w| Rate: `7%.1f surg/min", fmtTime(elapsed), perMin))
  if S.lastPrize ~= "" then
    say("`wLast Prize: `e" .. S.lastPrize)
  end
  local sorted = {}
  for _, name in ipairs(TOOL_ORDER) do
    local cnt = S.toolUsage[name] or 0
    if cnt > 0 then
      sorted[#sorted + 1] = { name = name, count = cnt }
    end
  end
  table.sort(sorted, function(a, b) return a.count > b.count end)
  if #sorted > 0 then
    local parts = {}
    for _, it in ipairs(sorted) do
      parts[#parts + 1] = it.name .. ":" .. it.count
    end
    say("`9Tools: `w" .. table.concat(parts, " | "))
  end
  say("`2-----------------------------------------------")
end

-- =============================================================================
-- FIFO ACTION QUEUE
-- =============================================================================
local Queue = {
  items = {},
  head  = 1,
  tail  = 0,
}

function Queue.push(action)
  Queue.tail = Queue.tail + 1
  Queue.items[Queue.tail] = action
end

function Queue.pop()
  if Queue.head > Queue.tail then return nil end
  local act = Queue.items[Queue.head]
  Queue.items[Queue.head] = nil
  Queue.head = Queue.head + 1
  if Queue.head > Queue.tail then
    Queue.head = 1
    Queue.tail = 0
  end
  return act
end

function Queue.clear()
  Queue.items = {}
  Queue.head  = 1
  Queue.tail  = 0
end

function Queue.len()
  return Queue.tail - Queue.head + 1
end

function Queue.hasType(kind)
  for i = Queue.head, Queue.tail do
    local a = Queue.items[i]
    if a and a.type == kind then return true end
  end
  return false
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
    pos = pos + 1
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
    pos = pos + 1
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
-- PER-ACCOUNT JSON STORAGE (Callback-Safe)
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
  if not MODE_INDEX[Cfg.Mode] then Cfg.Mode = "on_demand" end
  if not CURE_INDEX[Cfg.MalpracticeCure] then Cfg.MalpracticeCure = "legal_briefs" end
  Cfg.ActionDelay       = clamp(toint(Cfg.ActionDelay), 50, 2000)
  Cfg.ModageMinutes     = clamp(toint(Cfg.ModageMinutes), 1, 1440)
  Cfg.SurgeryTimeoutSec = clamp(toint(Cfg.SurgeryTimeoutSec), 5, 120)
  Cfg.MinTools          = clamp(toint(Cfg.MinTools), 1, 200)
  Cfg.TrashAbove        = clamp(toint(Cfg.TrashAbove), 50, 250)
  Cfg.TrashKeep         = clamp(toint(Cfg.TrashKeep), 1, 240)
  if Cfg.TrashKeep >= Cfg.TrashAbove then
    Cfg.TrashKeep = math.max(1, Cfg.TrashAbove - 1)
  end
  Cfg.StatsInterval = clamp(toint(Cfg.StatsInterval), 1, 1000)
  Cfg.WebhookEveryN = clamp(toint(Cfg.WebhookEveryN), 1, 1000)
  Cfg.WebhookUrl    = tostring(Cfg.WebhookUrl or ""):gsub("^%s+", ""):gsub("%s+$", "")
  Cfg.LockWorld     = tostring(Cfg.LockWorld or ""):gsub("%s+", ""):upper()
  Cfg.LockX         = math.max(0, toint(Cfg.LockX))
  Cfg.LockY         = math.max(0, toint(Cfg.LockY))
  Cfg.WalkDelay     = clamp(toint(Cfg.WalkDelay), 100, 1000)
end

local function mergeConfig(tbl)
  if type(tbl) ~= "table" then return end
  for k, def in pairs(Defaults) do
    local v = tbl[k]
    if v ~= nil and type(v) == type(def) then
      Cfg[k] = v
    end
  end
end

function Store.buildPayload(uid)
  local cfgTbl = {}
  for _, k in ipairs(CFG_KEYS) do
    cfgTbl[k] = Cfg[k]
  end
  return Json.encode({
    version = 1,
    userID  = tostring(uid or "0"),
    config  = cfgTbl,
  }, true)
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
  if force or nowMs() >= S.dirtySaveAt then
    Store.saveProfile(true)
  end
end

-- =============================================================================
-- DISCORD WEBHOOK (Async via RunThread from MainLoop)
-- =============================================================================
local WH = {}

local function generateToolSummary()
  local sorted = {}
  for _, name in ipairs(TOOL_ORDER) do
    if name ~= "Fix It!" then
      local cnt = S.toolUsage[name] or 0
      if cnt > 0 then
        sorted[#sorted + 1] = { name = name, count = cnt }
      end
    end
  end
  table.sort(sorted, function(a, b) return a.count > b.count end)
  if #sorted == 0 then return "None yet" end
  local parts = {}
  for _, it in ipairs(sorted) do
    parts[#parts + 1] = it.name .. ": `" .. it.count .. "`"
  end
  return table.concat(parts, " | ")
end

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

  local curGems = getGems(true)
  local earnedGems = (S.startTime > 0) and (curGems - S.initGems) or 0
  local total, rate, elapsed, perMin = calcStats()
  local w = worldInfo(false)
  local wn = (w and w.name) or "Lobby"
  local modeLabel = MODE_LABELS[MODE_INDEX[Cfg.Mode] or 1] or Cfg.Mode

  local embed = {
    author = { name = APP.name .. " | " .. APP.author },
    title  = "SURGERY BOT STATUS",
    color  = 3066993,
    fields = {
      {
        name   = "Account",
        value  = "**" .. S.name .. "** (`" .. S.userID .. "`)\nWorld: `" .. wn .. "`\nMode: " .. modeLabel,
        inline = false,
      },
      {
        name   = "Surgery Stats",
        value  = string.format("Total: `%d`\nSuccess: `%d` (%.1f%%)\nFailed: `%d`", total, S.successCount, rate, S.failCount),
        inline = true,
      },
      {
        name   = "Gems",
        value  = string.format("Start: `%s`\nNow: `%s`\nEarned: `%s`", fmtNum(S.initGems), fmtNum(curGems), fmtNum(earnedGems)),
        inline = true,
      },
      {
        name   = "Tool Usage",
        value  = generateToolSummary(),
        inline = false,
      },
      {
        name   = "Prizes",
        value  = string.format(
          "Last Prize: **%s**\nThingamabob: `%d` | Legal Briefs: `%d` | Holo Sign: `%d`",
          (S.lastPrize ~= "" and S.lastPrize or "None yet"),
          invCount(ITEM_IDS.THINGAMABOB, false),
          invCount(ITEM_IDS.LEGAL_BRIEFS, false),
          invCount(ITEM_IDS.HOLO_SIGN, false)
        ),
        inline = false,
      },
      {
        name   = "Runtime",
        value  = string.format("`%s` (%.1f surgeries/min)", fmtTime(elapsed), perMin),
        inline = false,
      },
    },
    footer = { text = APP.name .. " v" .. APP.version .. " | Live PATCH" },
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
    end, "Surg WH Status")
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
-- ACTION EXECUTION (MainLoop Only)
-- =============================================================================
local function buildPerformPacket(dialogText)
  local dlgName = dialogText:match("end_dialog|([^|\n]+)") or "popup"
  local parts = { "action|dialog_return", "dialog_name|" .. dlgName }
  local seen = {}
  for key, val in dialogText:gmatch("embed_data|([^|\n]+)|([^\n|]*)") do
    if not seen[key] then
      seen[key] = true
      parts[#parts + 1] = key .. "|" .. val .. "|"
    end
  end
  if not seen["netID"] and Cfg.Mode == "player" and S.patientID then
    parts[#parts + 1] = "netID|" .. tostring(S.patientID) .. "|"
  end
  parts[#parts + 1] = "buttonClicked|surgery"
  return table.concat(parts, "\n") .. "\n\n"
end

local function processNextAction()
  local act = Queue.pop()
  if not act then return false end

  if act.type == "TOOL" then
    local cmd = TOOLS[act.tool]
    if cmd then
      SendPacket(2, "action|dialog_return\ndialog_name|surgery\nbuttonClicked|" .. cmd .. "\n\n")
      local okMe, me = pcall(GetLocal)
      if okMe and type(me) == "table" and me.netid ~= -1 then
        pcall(SendVariantList, {
          [0] = "OnTalkBubble",
          [1] = me.netid,
          [2] = "`2[Surg] `wUsing: `e" .. act.tool,
        })
      end
    end
  elseif act.type == "START_SURGERY" then
    SendPacket(2, act.packet)
  elseif act.type == "CLOSE_RECOVERY" then
    SendPacket(2, "action|dialog_return\ndialog_name|popup\nnetID|" .. tostring(act.netid) .. "|\nbuttonClicked|chc0\n\n")
  elseif act.type == "BUY" then
    SendPacket(2, "action|buy\nitem|buy_surgkit")
  elseif act.type == "TRASH" then
    SendPacket(2, "action|dialog_return\ndialog_name|trash\nitem_trash|" .. tostring(act.id) .. "|\nitem_count|" .. tostring(act.count))
  elseif act.type == "WEAR" then
    pcall(SendPacketRaw, false, { type = 10, value = act.id, extrasize = 0 })
  elseif act.type == "MODAGE" then
    SendPacket(2, "action|input\n|text|/modage " .. tostring(act.minutes))
  elseif act.type == "CHAT" then
    SendPacket(2, "action|input\n|text|" .. tostring(act.text))
  elseif act.type == "WRENCH_PLAYER" then
    SendPacket(2, "action|wrench\n|netid|" .. tostring(act.netid))
  elseif act.type == "WARP" then
    SendPacket(2, "action|input\n|text|/warp " .. tostring(act.world))
  elseif act.type == "RETURN_POS" then
    if inWorld() and S.homeX and S.homeY then
      pcall(FindPath, S.homeX, S.homeY)
    end
  end

  return true
end

local function queueExcessTrash(forceLog)
  local queued = 0
  for _, it in ipairs(TOOL_LIST) do
    local count = invCount(it.id, false)
    if count >= Cfg.TrashAbove then
      local dropCount = count - Cfg.TrashKeep
      if dropCount > 0 then
        Queue.push({ type = "TRASH", id = it.id, count = dropCount })
        queued = queued + 1
      end
    end
  end
  if queued > 0 then
    say("`9Trashing excess tools (" .. queued .. " stack(s))")
  elseif forceLog then
    say("`9No excess tools to trash")
  end
  return queued > 0
end

local function needsRestock()
  for _, it in ipairs(TOOL_LIST) do
    if invCount(it.id, false) < Cfg.MinTools then
      return true
    end
  end
  return false
end

-- =============================================================================
-- HOOKS (Lightweight - NO Sleep / MakeRequest / RunThread / File I/O)
-- =============================================================================
local function triggerMalpractice()
  local t = nowMs()
  if (t - S.lastMalpracticeAt) < 2500 then return end
  S.lastMalpracticeAt = t
  S.inSurgery = false
  S.surgeryStartAt = 0
  S.failCount = S.failCount + 1
  S.phase = "Malpractice"
  if Cfg.MalpracticeCure ~= "off" then
    S.reqMalpracticeCure = true
  end
end

local function matchSurgeryTool(s1)
  local low = s1:lower()
  if s1:find("It is becoming", 1, true) or s1:find("You can't see", 1, true) then
    return "Sponge", false
  end
  if s1:find("Patient's fever", 1, true) then
    return "Antibiotics", false
  end
  if s1:find("Not sanitized", 1, true) or s1:find("Unclean", 1, true) or s1:find("Unsanitary", 1, true) then
    return "Antiseptic", false
  end
  if s1:find("Awake!", 1, true) then
    return "Anesthetic", false
  end
  if low:find("shattered", 1, true) or low:find("broken", 1, true) then
    return "Splint", false
  end
  if s1:find("losing", 1, true) then
    return "Stitches", false
  end
  local hasFixIt = s1:find("Fix It!", 1, true) ~= nil
  local incisionsZero = s1:find("Incisions: `30``", 1, true) ~= nil
  if hasFixIt and not incisionsZero then
    return "Stitches", false
  end
  if hasFixIt and incisionsZero then
    return "Fix It!", true
  end
  if s1:find("Unconscious", 1, true) and s1:find("Clean", 1, true) and not hasFixIt then
    return "Scalpel", false
  end
  return nil, false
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

local function myPos()
  local ok, me = pcall(GetLocal)
  if ok and type(me) == "table" and me.netid ~= -1 and me.pos then
    return math.floor((me.pos.x + 8) / 32), math.floor((me.pos.y + 8) / 32)
  end
  return nil, nil
end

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

local function moveToLockPos(tx, ty)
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

local function refindPatient()
  if not inWorld() then return false end
  local okList, list = pcall(Client.GetPlayers)
  if not okList or type(list) ~= "table" then return false end

  if S.patientUserID and S.patientUserID > 0 then
    for _, p in ipairs(list) do
      if p.userid == S.patientUserID and p.netid and p.netid > 0 then
        S.patientID = p.netid
        if p.name then S.patientName = stripColors(p.name) end
        say("`2Re-found patient: " .. S.patientName .. " (netID " .. S.patientID .. ")")
        return true
      end
    end
  end

  if S.patientName ~= "" then
    local targetLow = S.patientName:lower()
    for _, p in ipairs(list) do
      if p.name and stripColors(p.name):lower() == targetLow and p.netid and p.netid > 0 then
        S.patientID = p.netid
        if p.userid and p.userid > 0 then S.patientUserID = p.userid end
        say("`2Re-found patient: " .. S.patientName .. " (netID " .. S.patientID .. ")")
        return true
      end
    end
  end

  return false
end

local function onSendPacket(_kind, text)
  if type(text) ~= "string" then return false end
  local nid = text:match("action|wrench\n|netid|(%d+)")
  if nid then
    local idNum = tonumber(nid)
    if idNum then
      S.patientID = idNum
      local okP, p = pcall(GetPlayer, idNum)
      S.patientName = (okP and type(p) == "table" and p.name) and stripColors(p.name) or ("ID " .. idNum)
      S.patientUserID = (okP and type(p) == "table" and p.userid and p.userid > 0) and p.userid or nil
      local w = worldInfo(false)
      if w and w.name then S.homeWorld = w.name end
      local okMe, me = pcall(GetLocal)
      if okMe and type(me) == "table" and me.netid ~= -1 and me.pos then
        S.homeX = math.floor(me.pos.x / 32)
        S.homeY = math.floor(me.pos.y / 32)
      end
    end
  end
  return false
end

local function onRaw(pkt)
  if S.pickingLock and pkt.type == 3 and pkt.value == 32 then
    local tx, ty = toint(pkt.px), toint(pkt.py)
    Cfg.LockX = math.max(0, tx)
    Cfg.LockY = math.max(0, ty)
    Cfg.LockPos = true
    local w = worldInfo(false)
    if Cfg.LockWorld == "" and w and w.name then
      Cfg.LockWorld = w.name:upper()
    end
    S.pickingLock = false
    Store.markDirty(300)
    say("`2Lock Pos set -> (" .. Cfg.LockX .. ", " .. Cfg.LockY .. ")")
    overlay("`2Lock set: " .. Cfg.LockX .. ", " .. Cfg.LockY)
    return true
  end
  return false
end

local function onVariant(var)
  local ev, v1, v2 = var[0], var[1], var[2]

  if ev == "OnTalkBubble" and type(v2) == "string" then
    local clean = stripColors(v2)
    if not clean:find("[Surg]", 1, true) then
      local foundPrize = clean:match("received:?%s+1%s+([%w%s%-']+)") or clean:match("1%s+([%w%s%-']+)[!%.]")
      if foundPrize then
        foundPrize = foundPrize:gsub("^%s+", ""):gsub("%s+$", "")
        if foundPrize ~= "" and #foundPrize <= 48 then
          S.lastPrize = foundPrize
        end
      end
    end
  end

  if not S.running then return false end

  if ev == "OnDialogRequest" and type(v1) == "string" then
    if v1:find("`!Perform Surgery``", 1, true) then
      if Cfg.AutoPerformSurgery then
        Queue.push({ type = "START_SURGERY", packet = buildPerformPacket(v1) })
        S.inSurgery = true
        S.surgeryStartAt = nowSec()
        S.lastStepAt = nowMs()
        S.phase = "In Surgery"
        return true
      end
      return false
    end

    if v1:find("end_dialog|surgery", 1, true) then
      local tool, isFinish = matchSurgeryTool(v1)
      if tool then
        S.toolUsage[tool] = (S.toolUsage[tool] or 0) + 1
        Queue.push({ type = "TOOL", tool = tool })
        S.lastStepAt = nowMs()
        if isFinish then
          S.successCount = S.successCount + 1
          S.inSurgery = false
          S.surgeryStartAt = 0
          S.phase = (Cfg.Mode == "player") and "Next Cycle" or "Idle (Ready)"
          if S.successCount % Cfg.StatsInterval == 0 then
            S.reqStats = true
          end
          if Cfg.EnableWebhook and S.successCount % Cfg.WebhookEveryN == 0 then
            S.reqWebhook = true
          end
        else
          S.inSurgery = true
          if S.surgeryStartAt == 0 then S.surgeryStartAt = nowSec() end
          S.phase = "Surg: " .. tool
        end
        return true
      end
      if Cfg.LogUnhandled then
        local snippet = stripColors(v1):gsub("%s+", " "):sub(1, 220)
        say("`6[Unhandled] `w" .. snippet)
      end
      return false
    end

    if v1:find("Recovering", 1, true) then
      S.inSurgery = false
      S.surgeryStartAt = 0
      if Cfg.Mode == "player" then
        if Cfg.AutoCloseRecovery then
          local recNetID = tonumber(v1:match("embed_data|netID|(%d+)")) or S.patientID
          if recNetID then
            Queue.push({ type = "CLOSE_RECOVERY", netid = recNetID })
          end
        end
        if Cfg.TellPatientModage and (nowMs() - S.lastTellModageAt) >= 5000 then
          S.lastTellModageAt = nowMs()
          Queue.push({ type = "CHAT", text = "!reset" })
        end
        S.phase = "Next Cycle"
        return Cfg.AutoCloseRecovery
      end
      S.phase = "Idle (Ready)"
      return false
    end

    if v1:find("You aren't allowed to do surgery right now.", 1, true) then
      triggerMalpractice()
      return Cfg.MalpracticeCure ~= "off"
    end
  elseif ev == "OnConsoleMessage" and type(v1) == "string" then
    local low = v1:lower()
    if low:find("not allowed to perform surgery for a while", 1, true) then
      triggerMalpractice()
      return false
    end
    if low:find("mistake", 1, true) and S.inSurgery then
      S.failCount = S.failCount + 1
      S.inSurgery = false
      S.surgeryStartAt = 0
      S.phase = (Cfg.Mode == "player") and "Retry" or "Idle (Ready)"
      say("`4Surgery failed (mistake)")
      return false
    end
    if S.awaitingWarpReturn and v1:find("World Locked", 1, true) then
      S.awaitingWarpReturn = false
      S.reqReturnPosAt = nowMs() + 2000
      S.phase = "Returning Pos"
      return false
    end
    if Cfg.AutoReconnect then
      if v1:find("Where would you like to go", 1, true) then
        S.inSurgery = false
        S.surgeryStartAt = 0
        S.joinReq = true
      elseif low:find("you have been kicked", 1, true) or low:find("connection lost", 1, true) then
        S.inSurgery = false
        S.surgeryStartAt = 0
        S.kickTimes[#S.kickTimes + 1] = nowSec()
        S.joinReq = true
      end
    end
  end

  return false
end

local function onWorldChanged(current, _previous)
  Cache.worldT = -1e9
  S.inSurgery = false
  S.surgeryStartAt = 0
  if (not current or current == "") and S.running and Cfg.AutoReconnect then
    S.joinReq = true
  end
end

-- =============================================================================
-- GUI (UI.Window - 3 Tabs: Surgery | Tools & Stock | Webhook & Profile)
-- =============================================================================
local UIApp = {}
local Bound, Buttons, uid = {}, {}, 0

local function nid(prefix)
  uid = uid + 1
  return prefix .. "_" .. uid
end

local function refreshUI()
  local total, rate, _, perMin = calcStats()
  local dirtyTag = S.dirtySaveAt and " *" or ""
  local modeShort = (Cfg.Mode == "player") and "Player" or "On-Demand"
  local prizeTag = (S.lastPrize ~= "") and S.lastPrize or "None"
  local targetText = S.patientID and (S.patientName .. " (" .. S.patientID .. ")") or "None (wrench player 1x)"

  pcall(UI.Set, "ui_meta", { text = S.name .. " (" .. S.userID .. ") | " .. (S.running and "RUNNING" or "STOPPED") .. dirtyTag })
  pcall(UI.Set, "ui_live", { text = string.format("%s | %s | %d/%d (%.0f%%) | %.1f/m | %s", S.phase, modeShort, S.successCount, total, rate, perMin, prizeTag) })
  pcall(UI.Set, "ui_target", { text = "Target: " .. targetText })
  pcall(UI.Set, "ui_lock_xy", { text = string.format("Lock : (%d, %d)", Cfg.LockX, Cfg.LockY) })

  pcall(UI.Set, "ui_stk_1", { text = string.format("Sponge: %d | Scalpel: %d | Anesth: %d | Antisep: %d", invCount(1240), invCount(1256), invCount(1266), invCount(1262)) })
  pcall(UI.Set, "ui_stk_2", { text = string.format("Antibio: %d | Splint: %d | Stitch: %d | Blood: %d", invCount(1264), invCount(4314), invCount(1260), invCount(1268)) })
  pcall(UI.Set, "ui_stk_3", { text = string.format("LabKit: %d | Defib: %d | Legal Briefs: %d", invCount(1258), invCount(1270), invCount(ITEM_IDS.LEGAL_BRIEFS)) })

  local whTag = (S.statusMsgID ~= "") and ("MsgID: " .. S.statusMsgID) or "MsgID: (new on send)"
  pcall(UI.Set, "ui_profile_info", { text = "File: " .. S.profileLabel .. " | " .. whTag })
  pcall(UI.Set, "ui_credit", { text = "Made by " .. APP.author .. " | v" .. APP.version .. " | " .. S.profileLabel })
end

function UIApp.syncFromCfg()
  for id, b in pairs(Bound) do
    if b.kind == "bool" then
      pcall(UI.Set, id, { value = Cfg[b.key] and true or false })
    elseif b.kind == "combo_mode" then
      pcall(UI.Set, id, { value = MODE_INDEX[Cfg.Mode] or 1 })
    elseif b.kind == "combo_cure" then
      pcall(UI.Set, id, { value = CURE_INDEX[Cfg.MalpracticeCure] or 2 })
    else
      pcall(UI.Set, id, { value = tostring(Cfg[b.key] or "") })
    end
  end
  refreshUI()
end

function UIApp.build()
  UI.Clear()
  Bound, Buttons, uid = {}, {}, 0

  UI.Window(WIN, { title = APP.name .. " by " .. APP.author .. " (v1.55)", width = 430, height = 430 })

  UI.Text("ui_meta", { parent = WIN, text = S.name .. " (" .. S.userID .. ") | STOPPED" })
  UI.Text("ui_live", { parent = WIN, text = "Idle | On-Demand | 0/0 (0%) | 0.0/m | None" })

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
  UI.Button("b_rst_stats", { parent = WIN, text = "Reset Stats" })
  Buttons["b_rst_stats"] = function() S.reqResetStats = true end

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

  if UI.BeginTabBar("surg_tabs", { parent = WIN }) then
    -- Tab 1: Surgery
    if UI.BeginTabItem("tab_surg", { text = "Surgery" }) then
      UI.Combo("cb_mode", {
        text  = "Mode",
        items = table.concat(MODE_LABELS, "|"),
        value = MODE_INDEX[Cfg.Mode] or 1,
      })
      Bound["cb_mode"] = { key = "Mode", kind = "combo_mode" }

      UI.Text("ui_target", { text = "Target: None (wrench player 1x)" })
      btn("b_clr_tgt", "Clear Target", function() S.reqClearTarget = true end)

      UI.Separator(nid("sep"))
      field("ActionDelay", "Action Delay (ms)", "int")
      check("AutoPerformSurgery", "Auto-Click Perform Surgery")
      check("AutoCloseRecovery",  "Auto-Close Recovery", true)

      UI.Separator(nid("sep"))
      UI.Combo("cb_cure", {
        text  = "Malpractice Cure",
        items = table.concat(CURE_LABELS, "|"),
        value = CURE_INDEX[Cfg.MalpracticeCure] or 2,
      })
      Bound["cb_cure"] = { key = "MalpracticeCure", kind = "combo_cure" }
      field("ModageMinutes", "Modage Minutes", "int")
      check("TellPatientModage", "Tell Patient !reset (Player Loop)")

      UI.Separator(nid("sep"))
      field("SurgeryTimeoutSec", "Surgery Timeout (s, Player Loop)", "int")
      check("WarpOnTimeout", "Warp on Timeout")
      check("LogUnhandled",  "Log Unhandled Dialog", true)
      UI.EndTabItem()
    end

    -- Tab 2: Position
    if UI.BeginTabItem("tab_pos", { text = "Position" }) then
      field("LockWorld", "Lock World (blank=current)", "str_upper")
      UI.Text("ui_lock_xy", { text = string.format("Lock : (%d, %d)", Cfg.LockX, Cfg.LockY) })
      btn("bw_lock", "Wrench", function()
        S.pickingLock = true
        overlay("`6Wrench tile to lock position")
      end, true)
      btn("bp_lock", "My Pos", function()
        local x, y = myPos()
        if x then
          Cfg.LockX, Cfg.LockY = math.max(0, x), math.max(0, y)
          Cfg.LockPos = true
          local w = worldInfo(false)
          if Cfg.LockWorld == "" and w and w.name then
            Cfg.LockWorld = w.name:upper()
          end
          Store.markDirty(300)
          UIApp.syncFromCfg()
          say("`2Lock Pos set -> (" .. Cfg.LockX .. ", " .. Cfg.LockY .. ")")
        else
          overlay("`4Join a world first")
        end
      end, true)
      UI.Separator(nid("sep"))
      check("LockPos",       "Lock Position")
      check("AutoReconnect", "Auto-Reconnect", true)
      field("WalkDelay",     "Walk Delay (ms)", "int")
      UI.EndTabItem()
    end

    -- Tab 3: Tools & Stock
    if UI.BeginTabItem("tab_tools", { text = "Tools & Stock" }) then
      UI.Text("ui_stk_1", { text = "Sponge: 0 | Scalpel: 0 | Anesth: 0 | Antisep: 0" })
      UI.Text("ui_stk_2", { text = "Antibio: 0 | Splint: 0 | Stitch: 0 | Blood: 0" })
      UI.Text("ui_stk_3", { text = "LabKit: 0 | Defib: 0 | Legal Briefs: 0" })
      UI.Separator(nid("sep"))

      check("AutoBuy", "Auto-Buy Surgical Kit")
      field("MinTools", "Min Tools Threshold", "int")

      UI.Separator(nid("sep"))
      check("AutoTrash", "Auto-Trash Excess")
      field("TrashAbove", "Trash Above (>=)", "int")
      field("TrashKeep",  "Keep Amount", "int")

      UI.Separator(nid("sep"))
      btn("b_buy_now",   "Buy Kit Now",      function() S.reqBuyNow = true end)
      btn("b_trash_now", "Trash Excess Now", function() S.reqTrashNow = true end, true)
      UI.EndTabItem()
    end

    -- Tab 4: Webhook & Profile
    if UI.BeginTabItem("tab_wh", { text = "Webhook" }) then
      UI.Text("ui_profile_info", { text = "File: " .. S.profileLabel })
      btn("b_save",    "Save Now",     function() S.reqSave = true end)
      btn("b_reload",  "Reload",       function() S.reqReload = true end, true)
      btn("b_savedef", "Save Default", function() S.reqSaveDef = true end, true)
      btn("b_reset",   "Reset",        function() S.reqReset = true end, true)

      UI.Separator(nid("sep"))
      check("EnableWebhook", "Enable Webhook (Live PATCH)")
      field("WebhookUrl",    "Webhook URL (PATCH)", "str")
      field("WebhookEveryN", "Send Every N Surgeries", "int")
      field("StatsInterval", "Stats Log Every N", "int")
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
    Cfg.Mode = MODES[clamp(toint(val), 1, #MODES)] or "on_demand"
  elseif b.kind == "combo_cure" then
    Cfg.MalpracticeCure = CURE_MODES[clamp(toint(val), 1, #CURE_MODES)] or "legal_briefs"
  elseif b.kind == "int" then
    local n = tonumber(val)
    if n then
      Cfg[b.key] = math.floor(n)
    end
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

Script.On("OnVariant", "surg_var", onVariant)
Script.On("OnSendPacket", "surg_send", onSendPacket)
Script.On("OnSendPacketRaw", "surg_raw", onRaw)
Script.On("OnWorldChanged", "surg_world", onWorldChanged)
Script.On("OnUI", "surg_ui", onUI)

while true do
  if updateIdentity() then
    Store.loadProfile(S.userID)
    UIApp.syncFromCfg()
    say("`2Loaded JSON profile for UserID " .. S.userID)
  end

  if S.reqStart then
    S.reqStart = false
    if not S.running then
      S.running = true
      S.inSurgery = false
      S.surgeryStartAt = 0
      S.awaitingWarpReturn = false
      S.joinReq = false
      S.reconnTry = 0
      S.kickTimes = {}
      Queue.clear()
      if S.startTime == 0 then
        S.startTime = nowSec()
        S.initGems = getGems(true)
      end
      local w = worldInfo(true)
      if w and w.name then
        S.homeWorld = w.name
        S.sessionWorld = w.name:upper()
        S.wasInWorld = true
      else
        S.wasInWorld = false
      end
      local okMe, me = pcall(GetLocal)
      if okMe and type(me) == "table" and me.netid ~= -1 and me.pos then
        S.homeX = math.floor(me.pos.x / 32)
        S.homeY = math.floor(me.pos.y / 32)
      end
      S.phase = (Cfg.Mode == "player") and "Waiting Patient" or "Idle (Ready)"
      say("`2Started (" .. (MODE_LABELS[MODE_INDEX[Cfg.Mode] or 1] or Cfg.Mode) .. ")")
      overlay("`2Surg CGT started")
      if Cfg.EnableWebhook then WH.sendStatus(false, false) end
      refreshUI()
    end
  end

  if S.reqStop then
    S.reqStop = false
    if S.running then
      S.running = false
      S.inSurgery = false
      S.surgeryStartAt = 0
      S.awaitingWarpReturn = false
      S.joinReq = false
      Queue.clear()
      Store.flushIfDue(true)
      pcall(EditToggle, "Ghost Fly", false)
      S.phase = "Stopped"
      say("`4Stopped")
      overlay("`4Surg CGT stopped")
      if Cfg.EnableWebhook then WH.sendStatus(false, false) end
      refreshUI()
    end
  end

  if S.reqResetStats then
    S.reqResetStats = false
    S.successCount = 0
    S.failCount = 0
    S.lastPrize = ""
    S.toolUsage = newToolUsage()
    S.startTime = S.running and nowSec() or 0
    S.initGems = getGems(true)
    say("`9Statistics reset")
    refreshUI()
  end

  if S.reqClearTarget then
    S.reqClearTarget = false
    S.patientID = nil
    S.patientUserID = nil
    S.patientName = ""
    say("`9Target patient cleared")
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

  if S.reqBuyNow then
    S.reqBuyNow = false
    Queue.push({ type = "BUY" })
    say("`9Queued surgical kit purchase")
  end

  if S.reqTrashNow then
    S.reqTrashNow = false
    queueExcessTrash(true)
  end

  if S.reqClearWhMsg then
    S.reqClearWhMsg = false
    Store.saveStatusMsgID("")
    say("`9Status message ID cleared (next send posts a new embed)")
    refreshUI()
  end

  if S.reqTestWH then
    S.reqTestWH = false
    local okW = WH.sendStatus(false, true)
    overlay(okW and "`2Webhook test: OK" or "`4Webhook test: FAIL (see console)")
    refreshUI()
  end

  if S.reqMalpracticeCure then
    S.reqMalpracticeCure = false
    if Cfg.MalpracticeCure == "legal_briefs" then
      if invCount(ITEM_IDS.LEGAL_BRIEFS, true) > 0 then
        Queue.push({ type = "WEAR", id = ITEM_IDS.LEGAL_BRIEFS })
        say("`9Malpractice detected - using Legal Briefs (3172)")
      else
        say("`4Out of Legal Briefs (3172)!")
      end
    elseif Cfg.MalpracticeCure == "modage" then
      Queue.push({ type = "MODAGE", minutes = Cfg.ModageMinutes })
      say("`9Malpractice detected - running /modage " .. tostring(Cfg.ModageMinutes))
    end
  end

  if S.reqStats then
    S.reqStats = false
    showStats()
  end

  if S.reqWebhook then
    S.reqWebhook = false
    WH.sendStatus(false, false)
  end

  if S.reqReturnPosAt > 0 and nowMs() >= S.reqReturnPosAt then
    S.reqReturnPosAt = 0
    Queue.push({ type = "RETURN_POS" })
  end

  local didAction = processNextAction()

  if S.running and not S.inSurgery and Queue.len() == 0 and inWorld() then
    local t = nowMs()
    local trashed = false
    if Cfg.AutoTrash and (t - S.lastTrashAt) >= 800 then
      if queueExcessTrash(false) then
        S.lastTrashAt = t
        trashed = true
      end
    end
    if not trashed and Cfg.AutoBuy and (t - S.lastRestockAt) >= 600 then
      if needsRestock() then
        S.lastRestockAt = t
        Queue.push({ type = "BUY" })
        S.phase = "Restocking"
      end
    end
  end

  -- Auto-Reconnect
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

    local targetWorld = (Cfg.LockWorld ~= "" and Cfg.LockWorld:upper()) or S.sessionWorld
    if (not inWorld() or S.joinReq) and targetWorld ~= "" then
      S.joinReq = false
      S.inSurgery = false
      S.surgeryStartAt = 0
      if S.wasInWorld then
        S.wasInWorld = false
        say("`9Disconnected - reconnecting to " .. targetWorld)
      end
      S.reconnTry = S.reconnTry + 1
      local backoff = (S.reconnTry == 1 and 15000) or (S.reconnTry == 2 and 20000) or (S.reconnTry == 3 and 30000) or 45000
      S.phase = "Reconnect (" .. (backoff / 1000) .. "s)"
      refreshUI()
      if sleepWait(backoff, true) and joinWorld(targetWorld, 7000) then
        S.wasInWorld = true
        S.reconnTry = 0
        S.phase = (Cfg.Mode == "player") and "Waiting Patient" or "Idle (Ready)"
        say("`2Reconnected to " .. targetWorld)
        if Cfg.LockPos and (Cfg.LockX > 0 or Cfg.LockY > 0) then
          moveToLockPos(Cfg.LockX, Cfg.LockY)
        end
        if Cfg.Mode == "player" then
          refindPatient()
        end
      end
    elseif inWorld() then
      S.wasInWorld = true
    end
  end

  -- Lock Position check
  if S.running and Cfg.LockPos and not S.inSurgery and Queue.len() == 0 and inWorld() and (Cfg.LockX > 0 or Cfg.LockY > 0) then
    local t = nowMs()
    if (t - S.lastLockChk) >= 1200 then
      S.lastLockChk = t
      local cx, cy = myPos()
      if cx and (cx ~= Cfg.LockX or cy ~= Cfg.LockY) then
        S.phase = "Returning Lock"
        moveToLockPos(Cfg.LockX, Cfg.LockY)
        if S.running then
          S.phase = (Cfg.Mode == "player") and "Waiting Patient" or "Idle (Ready)"
        end
      end
    end
  end

  if S.running and Cfg.Mode == "player" then
    if S.inSurgery and S.surgeryStartAt > 0 and (nowSec() - S.surgeryStartAt) >= Cfg.SurgeryTimeoutSec then
      local elapsed = nowSec() - S.surgeryStartAt
      say("`4Surgery timeout (" .. elapsed .. "s)")
      S.inSurgery = false
      S.surgeryStartAt = 0
      Queue.clear()
      if Cfg.WarpOnTimeout and S.homeWorld ~= "" then
        S.awaitingWarpReturn = true
        Queue.push({ type = "WARP", world = S.homeWorld })
        S.phase = "Warping Retry"
      else
        S.phase = "Retry"
      end
    elseif not S.inSurgery and not S.awaitingWarpReturn and Queue.len() == 0 and inWorld() then
      local p = nil
      if S.patientID then
        local okP, resP = pcall(GetPlayer, S.patientID)
        if okP and type(resP) == "table" then p = resP end
      end
      if not p and (S.patientUserID or S.patientName ~= "") then
        local t = nowMs()
        if (t - S.lastRefindAt) >= 1500 then
          S.lastRefindAt = t
          if refindPatient() and S.patientID then
            local okP, resP = pcall(GetPlayer, S.patientID)
            if okP and type(resP) == "table" then p = resP end
          end
        end
      end
      if p then
        local t = nowMs()
        if (t - S.lastWrenchAt) >= math.max(Cfg.ActionDelay * 3, 500) then
          S.lastWrenchAt = t
          Queue.push({ type = "WRENCH_PLAYER", netid = S.patientID })
          S.phase = "Wrenching Patient"
        end
      elseif S.patientID or S.patientUserID or S.patientName ~= "" then
        S.phase = "Waiting Patient"
      end
    end
  end

  Store.flushIfDue(false)
  if (nowMs() - S.lastUI) >= 1000 then
    S.lastUI = nowMs()
    refreshUI()
  end

  Sleep(didAction and Cfg.ActionDelay or 50)
end

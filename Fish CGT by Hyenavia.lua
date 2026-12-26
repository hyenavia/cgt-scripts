-- =============================================================================
-- Fish CGT by Hyenavia (Auto Fish + Top 10 Fastest + Live PATCH Webhook)
-- Platform : CreativeGrowtopia | Lua 5.4 API v1.55 Preview | UI.Window
-- Author   : Hyenavia
-- Storage  : Per-account JSON via LoadTextFile / SaveTextFile / DeleteTextFile
--            Prefix "fish_" keeps files isolated when launched from a Loader.
-- =============================================================================

local APP = {
  name    = "Fish CGT",
  author  = "Hyenavia",
  version = "1.55 Preview",
  prefix  = "fish_",
}

local WEBHOOK_IMAGE_URL  = "https://raw.githubusercontent.com/hyenavia/cgt-scripts/main/assets/hyenavia-banner.png"
local WEBHOOK_THUMB_URL  = "https://raw.githubusercontent.com/hyenavia/cgt-scripts/main/assets/mallow-mascot.png"
local WEBHOOK_AVATAR_URL = "https://raw.githubusercontent.com/hyenavia/cgt-scripts/main/assets/hyenavia-mallow-avatar.jpg"
local WEBHOOK_USERNAME   = "Fish — Hyenavia × Mallow"

local WIN = "fish_hyenavia_cgt"

local TARGET_MODES  = { "right", "left", "auto", "custom" }
local TARGET_LABELS = { "Right (+1, +1)", "Left (-1, +1)", "Auto (Follow Facing)", "Custom Tile" }
local TARGET_INDEX  = { right = 1, left = 2, auto = 3, custom = 4 }

-- =============================================================================
-- DEFAULT CONFIG SCHEMA
-- =============================================================================
local Cfg = {
  BaitID         = 5528,
  AutoItemSearch = true,
  RecastDelayMs  = 500,
  CastTimeoutSec = 30,

  TargetMode     = "right",
  TargetX        = 0,
  TargetY        = 0,

  LockPos        = false,
  AutoReconnect  = true,
  LockWorld      = "",
  LockX          = 0,
  LockY          = 0,
  WalkDelay      = 150,

  EnableWebhook  = false,
  WebhookUrl     = "",
  WebhookEveryN  = 20,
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
  userID        = "0",
  loadedUID     = "",
  name          = "Unknown",
  statusMsgID   = "",
  profileLabel  = "memory",
  dirtySaveAt   = nil,

  running       = false,
  waiting       = false,
  needReel      = false,
  activeTx      = nil,
  activeTy      = nil,
  phase         = "Idle",
  castCount     = 0,
  castStartMs   = 0,
  nextCastAt    = 0,
  lastDuration  = 0,
  totalDuration = 0,
  durations     = {},
  startTime     = 0,

  sessionWorld  = "",
  picking       = nil, -- "FISH" | "LOCK"
  joinReq       = false,
  wasInWorld    = false,
  reconnTry     = 0,
  kickTimes     = {},
  lastJoin      = -1e9,
  lastLockChk   = -1e9,
  lastUI        = 0,

  reqStart      = false,
  reqStop       = false,
  reqResetStats = false,
  reqWebhook    = false,
  reqTestWH     = false,
  reqClearWhMsg = false,
  reqSave       = false,
  reqReload     = false,
  reqSaveDef    = false,
  reqReset      = false,
}

local Cache = {
  worldT = -1e9, world = nil,
  invT   = -1e9, inv   = {},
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

local function stripColors(str)
  local cleaned = tostring(str or ""):gsub("`(%S)", "")
  cleaned = cleaned:gsub("``", ""):gsub("~~", "")
  return cleaned
end

local function itemName(id)
  local n = toint(id)
  if n <= 0 then return "Invalid ID" end
  local ok, info = pcall(GetItemInfo, n)
  if ok and type(info) == "table" and info.id and info.id > 0 and info.name and info.name ~= "" then
    return info.name
  end
  return "Invalid ID"
end

local function say(msg)
  local text = tostring(msg)
  pcall(LogToConsole, "`9[Fish]`0 " .. text)
  local clean = stripColors(text)
  if clean ~= "" then
    pcall(Log, "[Fish CGT] " .. clean)
  end
end

local function overlay(msg)
  pcall(SendVariantList, { [0] = "OnTextOverlay", [1] = tostring(msg) })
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
    return math.floor((me.pos.x + 8) / 32), math.floor((me.pos.y + 8) / 32)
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
-- NAVIGATION & RECONNECT (MainLoop Only)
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
  if not TARGET_INDEX[Cfg.TargetMode] then Cfg.TargetMode = "right" end
  Cfg.BaitID         = math.max(1, toint(Cfg.BaitID))
  Cfg.RecastDelayMs  = clamp(toint(Cfg.RecastDelayMs), 100, 5000)
  Cfg.CastTimeoutSec = clamp(toint(Cfg.CastTimeoutSec), 5, 180)
  Cfg.TargetX        = math.max(0, toint(Cfg.TargetX))
  Cfg.TargetY        = math.max(0, toint(Cfg.TargetY))
  Cfg.LockWorld      = tostring(Cfg.LockWorld or ""):gsub("%s+", ""):upper()
  Cfg.LockX          = math.max(0, toint(Cfg.LockX))
  Cfg.LockY          = math.max(0, toint(Cfg.LockY))
  Cfg.WalkDelay      = clamp(toint(Cfg.WalkDelay), 100, 1000)
  Cfg.WebhookUrl     = tostring(Cfg.WebhookUrl or ""):gsub("^%s+", ""):gsub("%s+$", "")
  Cfg.WebhookEveryN  = clamp(toint(Cfg.WebhookEveryN), 1, 1000)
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
  local fastest = (#S.durations > 0) and S.durations[1] or 0
  local avg = (S.castCount > 0) and (S.totalDuration / S.castCount) or 0

  local topParts = {}
  for i = 1, math.min(5, #S.durations) do
    topParts[#topParts + 1] = string.format("%d. `%.2fs`", i, S.durations[i])
  end
  local topStr = (#topParts > 0) and table.concat(topParts, " | ") or "None yet"

  local embed = {
    author = { name = APP.name .. " | " .. APP.author },
    title  = "AUTO FISH STATUS",
    color  = 1752220,
    fields = {
      {
        name   = "Account",
        value  = "**" .. S.name .. "** (`" .. S.userID .. "`)\nWorld: `" .. wn .. "`",
        inline = false,
      },
      {
        name   = "Bait",
        value  = string.format("%s (`%d`)\nStock: `%d`", itemName(Cfg.BaitID), Cfg.BaitID, invCount(Cfg.BaitID, false)),
        inline = true,
      },
      {
        name   = "Cast Stats",
        value  = string.format("Total: `%d`\nLast: `%.2fs`\nFastest: `%.2fs` | Avg: `%.2fs`",
          S.castCount, S.lastDuration, fastest, avg),
        inline = true,
      },
      {
        name   = "Top 5 Fastest",
        value  = topStr,
        inline = false,
      },
      {
        name   = "Runtime",
        value  = "`" .. fmtTime(elapsed) .. "`",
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
    end, "Fish WH Status")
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
-- FISHING LOGIC (MainLoop Only)
-- =============================================================================
local function getTargetTile()
  local okMe, me = pcall(GetLocal)
  if not okMe or type(me) ~= "table" or not me.pos then return nil, nil, 0 end
  local px = math.floor((me.pos.x + 10) / 32)
  local py = math.floor((me.pos.y + 15) / 32)
  if Cfg.TargetMode == "left" then
    return px - 1, py + 1, 16
  elseif Cfg.TargetMode == "auto" then
    if me.isleft then
      return px - 1, py + 1, 16
    end
    return px + 1, py + 1, 0
  elseif Cfg.TargetMode == "custom" then
    return Cfg.TargetX, Cfg.TargetY, (Cfg.TargetX < px) and 16 or 0
  end
  return px + 1, py + 1, 0
end

local function reelFish()
  local okMe, me = pcall(GetLocal)
  if not okMe or type(me) ~= "table" or me.netid == -1 or not me.pos then return end
  local tx, ty, flags = S.activeTx, S.activeTy, 0
  if not tx or not ty then
    tx, ty, flags = getTargetTile()
  else
    local px = math.floor((me.pos.x + 10) / 32)
    flags = (tx < px) and 16 or 0
  end
  if not tx then return end
  rawPkt({ type = 3, flags = flags, value = Cfg.BaitID, px = tx, py = ty, x = me.pos.x, y = me.pos.y })
  S.needReel = false
  S.nextCastAt = nowMs() + Cfg.RecastDelayMs
  S.phase = "Recasting..."
end

local function startCast()
  local okMe, me = pcall(GetLocal)
  if not okMe or type(me) ~= "table" or me.netid == -1 or not me.pos then return end

  if invCount(Cfg.BaitID, true) == 0 then
    if Cfg.AutoItemSearch then
      S.phase = "Buying bait..."
      SendPacket(2, "action|dialog_return\ndialog_name|item_search\n" .. Cfg.BaitID .. "|1\n")
      if not sleepWait(1000, true) then return end
    else
      S.running = false
      S.waiting = false
      S.needReel = false
      S.activeTx = nil
      S.activeTy = nil
      S.phase = "Out of bait"
      say("`4Out of bait (" .. itemName(Cfg.BaitID) .. ")")
      overlay("`4Out of bait!")
      if Cfg.EnableWebhook then WH.sendStatus(false, false) end
      return
    end
  end

  local tx, ty, flags = getTargetTile()
  if not tx then return end
  S.activeTx = tx
  S.activeTy = ty
  rawPkt({ type = 3, flags = flags, value = Cfg.BaitID, px = tx, py = ty, x = me.pos.x, y = me.pos.y })
  S.castStartMs = nowMs()
  S.waiting = true
  S.needReel = false
  S.phase = "Waiting fish..."
end

-- =============================================================================
-- HOOKS (Lightweight - NO Sleep / File I/O / RunThread)
-- =============================================================================
local function onTankPacket(pkt)
  if S.running and S.waiting and pkt.type == 17 then
    if S.activeTx and S.activeTy and pkt.x and pkt.y and (pkt.x ~= 0 or pkt.y ~= 0) then
      local ptx = math.floor(pkt.x / 32)
      local pty = math.floor(pkt.y / 32)
      if ptx ~= S.activeTx or math.abs(pty - S.activeTy) > 1 then
        return false
      end
    end

    local duration = math.max(0, (nowMs() - S.castStartMs) / 1000.0)
    S.castCount = S.castCount + 1
    S.lastDuration = duration
    S.totalDuration = S.totalDuration + duration
    S.durations[#S.durations + 1] = duration
    table.sort(S.durations)
    if #S.durations > 100 then
      S.durations[#S.durations] = nil
    end

    S.waiting = false
    S.needReel = true
    S.phase = "Reeling..."
    if Cfg.EnableWebhook and (S.castCount % Cfg.WebhookEveryN == 0) then
      S.reqWebhook = true
    end
  end
  return false
end

local function onVariant(var)
  if not S.running then return false end
  local ev, v1 = var[0], var[1]
  if ev == "OnConsoleMessage" and type(v1) == "string" and Cfg.AutoReconnect then
    local low = v1:lower()
    if v1:find("Where would you like to go", 1, true) then
      S.joinReq = true
    elseif low:find("you have been kicked", 1, true) or low:find("connection lost", 1, true) then
      S.kickTimes[#S.kickTimes + 1] = nowSec()
      S.joinReq = true
    end
  end
  return false
end

local function onRaw(pkt)
  if S.picking and pkt.type == 3 and pkt.value == 32 then
    local tx, ty = toint(pkt.px), toint(pkt.py)
    if S.picking == "FISH" then
      Cfg.TargetX = math.max(0, tx)
      Cfg.TargetY = math.max(0, ty)
      Cfg.TargetMode = "custom"
      say("`2Water Tile set -> (" .. Cfg.TargetX .. ", " .. Cfg.TargetY .. ")")
      overlay("`2Water tile: " .. Cfg.TargetX .. ", " .. Cfg.TargetY)
    elseif S.picking == "LOCK" then
      Cfg.LockX = math.max(0, tx)
      Cfg.LockY = math.max(0, ty)
      Cfg.LockPos = true
      local w = worldInfo(false)
      if Cfg.LockWorld == "" and w and w.name then
        Cfg.LockWorld = w.name:upper()
      end
      say("`2Lock Pos set -> (" .. Cfg.LockX .. ", " .. Cfg.LockY .. ")")
      overlay("`2Lock set: " .. Cfg.LockX .. ", " .. Cfg.LockY)
    end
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
    S.waiting = false
    S.needReel = false
    S.activeTx = nil
    S.activeTy = nil
  end
end

-- =============================================================================
-- GUI (UI.Window - 3 Tabs: Fishing | Position & Bait | Webhook & Profile)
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
  local fastest = (#S.durations > 0) and S.durations[1] or 0
  local avg = (S.castCount > 0) and (S.totalDuration / S.castCount) or 0

  pcall(UI.Set, "ui_meta", { text = S.name .. " (" .. S.userID .. ") | " .. (S.running and "RUNNING" or "STOPPED") .. dirtyTag })
  pcall(UI.Set, "ui_live", { text = string.format("%s | %s | Casts: %d", S.phase, wn, S.castCount) })
  local tx, ty = S.activeTx, S.activeTy
  if not tx or not ty then tx, ty = getTargetTile() end
  local tgtStr = tx and string.format("(%d, %d)", tx, ty) or "(-, -)"
  pcall(UI.Set, "ui_bait", {
    text = string.format("Bait: %s (%d) | Stock: %d | Target: %s",
      itemName(Cfg.BaitID), Cfg.BaitID, invCount(Cfg.BaitID, false), tgtStr),
  })
  pcall(UI.Set, "ui_stats", { text = string.format("Last: %.2fs | Fastest: %.2fs | Avg: %.2fs", S.lastDuration, fastest, avg) })

  for i = 1, 5 do
    local lIdx = i
    local rIdx = i + 5
    local leftStr = S.durations[lIdx] and string.format("%2d. %.2fs", lIdx, S.durations[lIdx]) or string.format("%2d. -", lIdx)
    local rightStr = S.durations[rIdx] and string.format("%2d. %.2fs", rIdx, S.durations[rIdx]) or string.format("%2d. -", rIdx)
    pcall(UI.Set, "ui_top_" .. i, { text = leftStr .. "        " .. rightStr })
  end

  pcall(UI.Set, "ui_target_xy", { text = string.format("Custom Tile : (%d, %d)", Cfg.TargetX, Cfg.TargetY) })
  pcall(UI.Set, "ui_lock_xy", { text = string.format("Lock : (%d, %d)", Cfg.LockX, Cfg.LockY) })
  local whTag = (S.statusMsgID ~= "" and ("MsgID: " .. S.statusMsgID)) or "MsgID: (new on send)"
  pcall(UI.Set, "ui_profile_info", { text = "File: " .. S.profileLabel .. " | " .. whTag })
  pcall(UI.Set, "ui_credit", { text = "Made by " .. APP.author .. " | v" .. APP.version .. " | " .. S.profileLabel })
end

function UIApp.syncFromCfg()
  for id, b in pairs(Bound) do
    if b.kind == "bool" then
      pcall(UI.Set, id, { value = Cfg[b.key] and true or false })
    elseif b.kind == "combo_target" then
      pcall(UI.Set, id, { value = TARGET_INDEX[Cfg.TargetMode] or 1 })
    else
      pcall(UI.Set, id, { value = tostring(Cfg[b.key] or "") })
    end
  end
  refreshUI()
end

function UIApp.build()
  UI.Clear()
  Bound, Buttons, uid = {}, {}, 0

  UI.Window(WIN, { title = APP.name .. " by " .. APP.author .. " (v1.55)", width = 410, height = 435 })

  UI.Text("ui_meta", { parent = WIN, text = S.name .. " (" .. S.userID .. ") | STOPPED" })
  UI.Text("ui_live", { parent = WIN, text = "Idle | Lobby | Casts: 0" })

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

  if UI.BeginTabBar("fish_tabs", { parent = WIN }) then
    if UI.BeginTabItem("tab_fish", { text = "Fishing" }) then
      UI.Text("ui_bait", { text = "Bait: - | Stock: 0" })
      UI.Text("ui_stats", { text = "Last: 0.00s | Fastest: 0.00s | Avg: 0.00s" })
      UI.Separator(nid("sep"))
      UI.Text("ui_top_hdr", { text = "Top 10 Fastest:" })
      for i = 1, 5 do
        UI.Text("ui_top_" .. i, { text = string.format("%2d. -         %2d. -", i, i + 5) })
      end
      UI.EndTabItem()
    end

    if UI.BeginTabItem("tab_pos", { text = "Position & Bait" }) then
      field("BaitID",         "Bait Item ID", "int")
      check("AutoItemSearch", "Auto Item Search (Buy Bait)")
      UI.Combo("cb_target", {
        text  = "Target Tile",
        items = table.concat(TARGET_LABELS, "|"),
        value = TARGET_INDEX[Cfg.TargetMode] or 1,
      })
      Bound["cb_target"] = { key = "TargetMode", kind = "combo_target" }
      UI.Text("ui_target_xy", { text = string.format("Custom Tile : (%d, %d)", Cfg.TargetX, Cfg.TargetY) })
      btn("bw_fish", "Wrench Water", function()
        S.picking = "FISH"
        overlay("`6Wrench water tile to fish")
      end, true)
      field("RecastDelayMs",  "Recast Delay (ms)", "int")
      field("CastTimeoutSec", "Cast Timeout (sec)", "int")
      UI.Separator(nid("sep"))
      field("LockWorld", "Lock World (blank=current)", "str_upper")
      UI.Text("ui_lock_xy", { text = string.format("Lock : (%d, %d)", Cfg.LockX, Cfg.LockY) })
      btn("bw_lock", "Wrench", function()
        S.picking = "LOCK"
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
      check("LockPos",       "Lock Position")
      check("AutoReconnect", "Auto-Reconnect", true)
      field("WalkDelay",     "Walk Delay (ms)", "int")
      UI.EndTabItem()
    end

    if UI.BeginTabItem("tab_wh", { text = "Webhook & Profile" }) then
      UI.Text("ui_profile_info", { text = "File: " .. S.profileLabel .. " | MsgID: (new on send)" })
      btn("b_save",    "Save Now",     function() S.reqSave = true end)
      btn("b_reload",  "Reload",       function() S.reqReload = true end, true)
      btn("b_savedef", "Save Default", function() S.reqSaveDef = true end, true)
      btn("b_reset",   "Reset",        function() S.reqReset = true end, true)
      UI.Separator(nid("sep"))
      check("EnableWebhook", "Enable Webhook (Live PATCH)")
      field("WebhookUrl",    "Webhook URL (PATCH)", "str")
      field("WebhookEveryN", "Send Every N Casts", "int")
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
  elseif b.kind == "combo_target" then
    Cfg.TargetMode = TARGET_MODES[clamp(toint(val), 1, #TARGET_MODES)] or "right"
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

Script.On("ProcessTankUpdatePacket", "fish_pkt", onTankPacket)
Script.On("OnVariant", "fish_var", onVariant)
Script.On("OnSendPacketRaw", "fish_raw", onRaw)
Script.On("OnWorldChanged", "fish_world", onWorldChanged)
Script.On("OnUI", "fish_ui", onUI)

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
      S.waiting = false
      S.needReel = false
      S.activeTx = nil
      S.activeTy = nil
      S.nextCastAt = 0
      S.joinReq = false
      S.reconnTry = 0
      S.kickTimes = {}
      if S.startTime == 0 then S.startTime = nowSec() end
      local w = worldInfo(true)
      if w and w.name then
        S.sessionWorld = w.name:upper()
        S.wasInWorld = true
      else
        S.wasInWorld = false
      end
      S.phase = "Starting..."
      say("`2Started Auto Fish (Bait: " .. itemName(Cfg.BaitID) .. ")")
      overlay("`2Fish CGT started")
      if Cfg.EnableWebhook then WH.sendStatus(false, false) end
      refreshUI()
    end
  end

  if S.reqStop then
    S.reqStop = false
    if S.running then
      S.running = false
      S.waiting = false
      S.needReel = false
      S.activeTx = nil
      S.activeTy = nil
      S.joinReq = false
      Store.flushIfDue(true)
      pcall(EditToggle, "Ghost Fly", false)
      S.phase = "Stopped"
      say("`4Stopped")
      overlay("`4Fish CGT stopped")
      if Cfg.EnableWebhook then WH.sendStatus(false, false) end
      refreshUI()
    end
  end

  if S.reqResetStats then
    S.reqResetStats = false
    S.castCount = 0
    S.lastDuration = 0
    S.totalDuration = 0
    S.durations = {}
    S.startTime = S.running and nowSec() or 0
    say("`9Fishing stats reset")
    refreshUI()
  end

  if S.reqWebhook then
    S.reqWebhook = false
    WH.sendStatus(false, false)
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

    local targetWorld = (Cfg.LockWorld ~= "" and Cfg.LockWorld) or S.sessionWorld
    if (not inWorld() or S.joinReq) and targetWorld ~= "" then
      S.joinReq = false
      S.waiting = false
      S.needReel = false
      S.activeTx = nil
      S.activeTy = nil
      if S.wasInWorld then
        S.wasInWorld = false
        say("`9Disconnected - reconnecting to " .. targetWorld)
      end
      S.reconnTry = S.reconnTry + 1
      local backoff = (S.reconnTry == 1 and 15000) or (S.reconnTry == 2 and 20000) or 30000
      S.phase = "Reconnect (" .. (backoff / 1000) .. "s)"
      refreshUI()
      if sleepWait(backoff, true) and joinWorld(targetWorld, 7000) then
        S.wasInWorld = true
        S.reconnTry = 0
        S.phase = "Casting..."
        say("`2Reconnected to " .. targetWorld)
        if Cfg.LockPos and (Cfg.LockX > 0 or Cfg.LockY > 0) then
          moveToLockPos(Cfg.LockX, Cfg.LockY)
        end
      end
    elseif inWorld() then
      S.wasInWorld = true
    end
  end

  if S.running and Cfg.LockPos and inWorld() and (Cfg.LockX > 0 or Cfg.LockY > 0) then
    local t = nowMs()
    if (t - S.lastLockChk) >= 1200 then
      S.lastLockChk = t
      local cx, cy = myPos()
      if cx and (cx ~= Cfg.LockX or cy ~= Cfg.LockY) then
        S.phase = "Returning Lock"
        moveToLockPos(Cfg.LockX, Cfg.LockY)
        if S.running then S.phase = S.waiting and "Waiting fish..." or "Casting..." end
      end
    end
  end

  if S.running and inWorld() then
    local t = nowMs()
    if S.needReel then
      reelFish()
    elseif S.waiting then
      if (t - S.castStartMs) >= (Cfg.CastTimeoutSec * 1000) then
        say("`9Cast timeout (" .. Cfg.CastTimeoutSec .. "s), recasting...")
        S.waiting = false
        S.needReel = false
        S.nextCastAt = t + Cfg.RecastDelayMs
      end
    elseif t >= S.nextCastAt then
      startCast()
    end
  end

  Store.flushIfDue(false)
  if (nowMs() - S.lastUI) >= 1000 then
    S.lastUI = nowMs()
    refreshUI()
  end

  Sleep(100)
end

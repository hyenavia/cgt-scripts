-- =============================================================================
-- Crime CGT by Hyenavia (Villain Auto Battle + Live PATCH Webhook)
-- Platform : CreativeGrowtopia | Lua 5.4 API v1.55 Preview | UI.Window
-- Author   : Hyenavia
-- Storage  : Per-account JSON via LoadTextFile / SaveTextFile / DeleteTextFile
--            Prefix "crime_" keeps files isolated when launched from a Loader.
-- =============================================================================

local APP = {
  name    = "Crime CGT",
  author  = "Hyenavia",
  version = "1.55 Preview",
  prefix  = "crime_",
}

local WEBHOOK_IMAGE_URL  = "https://raw.githubusercontent.com/hyenavia/cgt-scripts/main/assets/hyenavia-banner.png"
local WEBHOOK_THUMB_URL  = "https://raw.githubusercontent.com/hyenavia/cgt-scripts/main/assets/mallow-mascot.png"
local WEBHOOK_AVATAR_URL = "https://raw.githubusercontent.com/hyenavia/cgt-scripts/main/assets/hyenavia-mallow-avatar.jpg"
local WEBHOOK_USERNAME   = "Crime — Hyenavia × Mallow"

local WIN = "crime_hyenavia_cgt"
local MAX_VILLAIN_ROWS = 10

local CARD_POOLS = {
  fire      = { 2292, 2294, 2296, 2298, 2300 },
  ice       = { 2308, 2310, 2312, 2314, 2316 },
  muscle    = { 2320, 2322, 2324, 2326, 2328 },
  lightning = { 2332, 2334, 2336, 2338, 2340 },
  all       = {
    2292, 2294, 2296, 2298, 2300,
    2308, 2310, 2312, 2314, 2316,
    2320, 2322, 2324, 2326, 2328,
    2332, 2334, 2336, 2338, 2340,
    2330, 2342,
  },
}

local VILLAIN_DATA = {
  ["The Firebug"]      = { play = { 2316, 2308 }, bait = "any" },
  ["Jimmy Snow"]       = { play = { 2334, 2332 }, bait = "any" },
  ["Big Bertha"]       = { play = { 2300, 2294 }, bait = "any" },
  ["Shockinator"]      = { play = { 2324, 2326 }, bait = "any" },
  ["Generic Thug 17"]  = { play = { 2294, 2296 }, bait = "lightning" },
  ["Professor Pummel"] = { play = { 2294, 2296 }, bait = "any" },
  ["Dragon Hand"]      = { play = { 2326, 2328 }, bait = "ice" },
  ["Kat 5"]            = { opener = 2336, play = { 2332, 2334 }, bait = "any" },
  ["Z. Everett Koop"]  = { play = { 2294, 2296 }, bait = "lightning" },
  ["Dr. Destructo"]    = { play = { 2310, 2316 }, bait = "muscle" },
  ["Almighty Seth"]    = { play = { 2326, 2328 }, bait = "ice" },
  ["Devil Ham"]        = { play = { 2310, 2316 }, bait = "lightning" },
  ["Bunny Barko"]      = { play = { 2294, 2300 }, bait = "lightning" },
  ["El Peligro"]       = { play = { 2310, 2316 }, bait = "muscle" },
  ["Pine-Fresh"]       = { play = { 2326, 2328 }, bait = "ice" },
  ["Ms. Terry"]        = { play = { 2322, 2294, 2338, 2316, 2328 }, bait = "any" },
  ["H.R. Geiger"]      = { opener = 2336, play = { 2334, 2328, 2296, 2338 }, bait = "any" },
  ["Paddy O Malice"]   = { play = { 2328, 2300, 2294, 2316 }, bait = "lightning" },
  ["The Harvester"]    = { play = { 2310, 2316 }, extra = { 2320, 2322, 2326 }, bait = "muscle" },
}

-- =============================================================================
-- DEFAULT CONFIG SCHEMA
-- =============================================================================
local Cfg = {
  CardDelayMs      = 300,
  StartWaitMs      = 3000,
  BetweenBattleMs  = 1000,
  BattleTimeoutSec = 45,

  MoveToVillain    = true,
  WalkDelay        = 150,

  AutoReconnect    = false,
  LockWorld        = "",

  EnableWebhook    = false,
  WebhookUrl       = "",
  WebhookEveryN    = 5,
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
  userID           = "0",
  loadedUID        = "",
  name             = "Unknown",
  statusMsgID      = "",
  profileLabel     = "memory",
  dirtySaveAt      = nil,

  running          = false,
  isFighting       = false,
  battleStarted    = false,
  battleWon        = false,
  battleEnded      = false,
  currentAction    = "Idle",
  currentTarget    = nil,
  currentDeck      = nil,
  currentCard      = nil,
  lastReward       = "None yet",

  villainInstances = {},
  uniqueVillains   = {},
  villainStats     = {},
  instIdx          = 1,
  defeatedTotal    = 0,
  lostTotal        = 0,
  skippedTotal     = 0,
  battlesDone      = 0,
  startTime        = 0,
  sessionWorld     = "",

  joinReq          = false,
  lastJoin         = -1e9,
  lastUI           = 0,

  reqStart         = false,
  reqStop          = false,
  reqScan          = false,
  reqDebugScan     = false,
  reqTestWH        = false,
  reqClearWhMsg    = false,
  reqSave          = false,
  reqReload        = false,
  reqSaveDef       = false,
  reqReset         = false,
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

local function normalizeVillainName(raw)
  local clean = stripColors(raw)
  clean = clean:gsub("[!#'%.]", " "):gsub("%s+", " "):gsub("^%s*(.-)%s*$", "%1")
  return clean
end

local function itemName(id)
  local n = toint(id)
  if n <= 0 then return "Invalid ID" end
  local ok, info = pcall(GetItemInfo, n)
  if ok and type(info) == "table" and info.id and info.id > 0 and info.name and info.name ~= "" then
    return info.name
  end
  return "ID " .. tostring(n)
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
    return math.floor((me.pos.x + 10) / 32), math.floor((me.pos.y + 15) / 32)
  end
  return nil, nil
end

local function say(msg)
  local text = tostring(msg)
  pcall(LogToConsole, "`9[Crime]`0 " .. text)
  local clean = stripColors(text)
  if clean ~= "" then
    pcall(Log, "[Crime CGT] " .. clean)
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

local function walkGhost(tx, ty)
  if not S.running or not inWorld() then return false end
  local sx, sy = myPos()
  if not sx then return false end
  if math.abs(sx - tx) <= 2 and math.abs(sy - ty) <= 2 then return true end
  local delay = clamp(toint(Cfg.WalkDelay), 100, 1000)

  pcall(EditToggle, "Ghost Fly", true)
  local cx, cy, rb = sx, sy, 0
  while math.abs(cx - tx) > 2 or math.abs(cy - ty) > 2 do
    if not S.running or not inWorld() then
      pcall(EditToggle, "Ghost Fly", false)
      return false
    end
    if math.abs(cy - ty) > 2 then
      cy = cy + ((ty > cy) and 1 or -1)
    elseif math.abs(cx - tx) > 2 then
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

local function moveNearVillain(tx, ty)
  if not S.running or not inWorld() then return false end
  local sx, sy = myPos()
  if not sx then return false end
  if math.abs(sx - tx) <= 2 and math.abs(sy - ty) <= 2 then return true end

  local okChk, hasPath = pcall(CheckPath, tx, ty)
  if okChk and hasPath then
    pcall(FindPath, tx, ty)
    local t0 = nowMs()
    while S.running and (nowMs() - t0) < 4000 do
      local cx, cy = myPos()
      if cx and math.abs(cx - tx) <= 2 and math.abs(cy - ty) <= 2 then return true end
      if not sleepWait(150, true) then return false end
    end
  end

  return walkGhost(tx, ty)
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
  Cfg.CardDelayMs      = clamp(toint(Cfg.CardDelayMs), 100, 3000)
  Cfg.StartWaitMs      = clamp(toint(Cfg.StartWaitMs), 500, 10000)
  Cfg.BetweenBattleMs  = clamp(toint(Cfg.BetweenBattleMs), 200, 10000)
  Cfg.BattleTimeoutSec = clamp(toint(Cfg.BattleTimeoutSec), 10, 180)
  Cfg.WalkDelay        = clamp(toint(Cfg.WalkDelay), 100, 1000)
  Cfg.LockWorld        = tostring(Cfg.LockWorld or ""):gsub("%s+", ""):upper()
  Cfg.WebhookUrl       = tostring(Cfg.WebhookUrl or ""):gsub("^%s+", ""):gsub("%s+$", "")
  Cfg.WebhookEveryN    = clamp(toint(Cfg.WebhookEveryN), 1, 100)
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
  local totalInst = #S.villainInstances
  local remaining = math.max(0, totalInst - S.battlesDone)
  local targetText = S.currentTarget
    and string.format("%s @ (%d, %d)", S.currentTarget.name, S.currentTarget.x, S.currentTarget.y)
    or "None"

  local embed = {
    author = { name = APP.name .. " | " .. APP.author },
    title  = "AUTO CRIME STATUS",
    color  = 15158332,
    fields = {
      {
        name   = "Account",
        value  = "**" .. S.name .. "** (`" .. S.userID .. "`)\nWorld: `" .. wn .. "`",
        inline = false,
      },
      {
        name   = "Progress",
        value  = string.format("Defeated: `%d`\nLost: `%d`\nSkipped: `%d`\nRemaining: `%d / %d`",
          S.defeatedTotal, S.lostTotal, S.skippedTotal, remaining, totalInst),
        inline = true,
      },
      {
        name   = "Battle Info",
        value  = string.format("Status: `%s`\nTarget: `%s`", S.currentAction, targetText),
        inline = true,
      },
      {
        name   = "Last Reward",
        value  = tostring(S.lastReward),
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
    end, "Crime WH Status")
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
-- VILLAIN SCANNING & DECK BUILDING
-- =============================================================================
local function readVillainLabel(extra)
  if type(extra) ~= "table" then return nil end
  for _, key in ipairs({ "label2", "name", "text", "id" }) do
    local v = extra[key]
    if type(v) == "string" and v ~= "" then
      return v
    end
  end
  return nil
end

local function scanVillains(debugDump)
  S.villainInstances = {}
  S.uniqueVillains = {}
  S.villainStats = {}

  local w = worldInfo(true)
  if not w then
    say("`4Join a world first to scan villains.")
    return 0
  end

  local step = 50
  local debugLogged = 0
  for cy = 0, w.height - 1, step do
    for cx = 0, w.width - 1, step do
      local cw = math.min(step, w.width - cx)
      local ch = math.min(step, w.height - cy)
      local ok, tiles = pcall(Client.GetTiles, cx, cy, cw, ch)
      if ok and type(tiles) == "table" then
        for _, ct in ipairs(tiles) do
          if ct.fg and ct.fg ~= 0 then
            local okT, tile = pcall(GetTile, ct.x, ct.y)
            if okT and tile and type(tile.extra) == "table" then
              local rawName = readVillainLabel(tile.extra)
              if debugDump and debugLogged < 25 then
                local parts = {}
                for k, v in pairs(tile.extra) do
                  if v ~= nil and v ~= "" and type(v) ~= "table" then
                    parts[#parts + 1] = tostring(k) .. "=" .. tostring(v)
                  end
                end
                if #parts > 0 then
                  debugLogged = debugLogged + 1
                  say(string.format("`7[DBG] (%d,%d) fg=%d | %s", ct.x, ct.y, ct.fg, table.concat(parts, ", ")))
                end
              end
              if rawName then
                local cleanName = normalizeVillainName(rawName)
                for vName in pairs(VILLAIN_DATA) do
                  local normKey = normalizeVillainName(vName)
                  if cleanName:find(normKey, 1, true) then
                    S.villainInstances[#S.villainInstances + 1] = { name = vName, x = ct.x, y = ct.y }
                    if not S.villainStats[vName] then
                      S.villainStats[vName] = { total = 0, defeated = 0 }
                    end
                    S.villainStats[vName].total = S.villainStats[vName].total + 1
                    break
                  end
                end
              end
            end
          end
        end
      end
      Sleep(0)
    end
  end

  for name in pairs(S.villainStats) do
    S.uniqueVillains[#S.uniqueVillains + 1] = name
  end
  table.sort(S.uniqueVillains, function(a, b)
    return #VILLAIN_DATA[a].play > #VILLAIN_DATA[b].play
  end)

  say(string.format("`2Scan complete: %d unique, %d total villain(s)", #S.uniqueVillains, #S.villainInstances))
  if debugDump then
    say("`7[DBG] Logged " .. debugLogged .. " tile(s) with extra fields.")
  end
  return #S.villainInstances
end

local function buildDeckFor(villainName)
  local spec = VILLAIN_DATA[villainName]
  if not spec then return nil, nil, nil, "Unknown villain" end

  invCount(2294, true)

  local deck, seen = {}, {}
  local function addRequired(id)
    if not id or seen[id] then return true end
    if invCount(id, false) <= 0 then
      return false, "Missing " .. itemName(id) .. " (" .. id .. ")"
    end
    seen[id] = true
    deck[#deck + 1] = id
    return true
  end

  if spec.opener then
    local ok, err = addRequired(spec.opener)
    if not ok then return nil, nil, nil, err end
  end
  for _, id in ipairs(spec.play) do
    local ok, err = addRequired(id)
    if not ok then return nil, nil, nil, err end
  end
  if spec.extra then
    for _, id in ipairs(spec.extra) do
      local ok, err = addRequired(id)
      if not ok then return nil, nil, nil, err end
    end
  end

  if #deck < 5 and spec.bait and spec.bait ~= "any" and CARD_POOLS[spec.bait] then
    for _, id in ipairs(CARD_POOLS[spec.bait]) do
      if #deck >= 5 then break end
      if not seen[id] and invCount(id, false) > 0 then
        seen[id] = true
        deck[#deck + 1] = id
      end
    end
  end

  if #deck < 5 then
    for _, id in ipairs(CARD_POOLS.all) do
      if #deck >= 5 then break end
      if not seen[id] and invCount(id, false) > 0 then
        seen[id] = true
        deck[#deck + 1] = id
      end
    end
  end

  if #deck < 5 then
    return nil, nil, nil, "Need 5 unique superpower cards in inventory"
  end

  return deck, spec.play, spec.opener, nil
end

local refreshUI

local function fightInstance(inst, idx, total)
  if Cfg.MoveToVillain then
    S.currentAction = string.format("Moving to %s (%d,%d)", inst.name, inst.x, inst.y)
    refreshUI()
    moveNearVillain(inst.x, inst.y)
    if not S.running then return false end
  end

  local deck, playCards, openerCard, err = buildDeckFor(inst.name)
  if not deck then
    S.skippedTotal = S.skippedTotal + 1
    S.battlesDone = S.battlesDone + 1
    S.currentAction = "Skipped " .. inst.name .. ": " .. tostring(err)
    say("`6" .. S.currentAction)
    return false
  end

  S.currentTarget = { name = inst.name, x = inst.x, y = inst.y }
  S.currentDeck = deck
  S.currentCard = nil
  S.isFighting = true
  S.battleStarted = false
  S.battleWon = false
  S.battleEnded = false
  S.currentAction = string.format("Starting %s (%d/%d)", inst.name, idx, total)

  local pkt = "action|dialog_return\ndialog_name|crimewave\nx|" .. inst.x .. "|\ny|" .. inst.y .. "|\n"
  for _, cardId in ipairs(deck) do
    pkt = pkt .. cardId .. "|1\n"
  end
  SendPacket(2, pkt)

  local waitStart = nowMs()
  while S.running and not S.battleStarted and not S.battleEnded and (nowMs() - waitStart) < Cfg.StartWaitMs do
    if not sleepWait(100, true) then break end
  end

  if not S.running then
    S.isFighting = false
    return false
  end

  if not S.battleStarted and not S.battleEnded then
    S.isFighting = false
    S.currentCard = nil
    S.currentDeck = nil
    S.currentTarget = nil
    S.skippedTotal = S.skippedTotal + 1
    S.battlesDone = S.battlesDone + 1
    S.currentAction = "Did not open: " .. inst.name
    say("`6Battle did not open for " .. inst.name .. " (range/cooldown/missing card)")
    return false
  end

  local battleStart = nowMs()
  local timeoutMs = Cfg.BattleTimeoutSec * 1000
  local usedOpener = false
  local turnIdx = 1
  S.currentAction = string.format("Fighting %s (%d,%d)", inst.name, inst.x, inst.y)

  while S.running and S.isFighting and not S.battleEnded do
    if (nowMs() - battleStart) >= timeoutMs then
      S.currentAction = "Timeout vs " .. inst.name
      say("`4Battle timeout vs " .. inst.name)
      break
    end
    local cardToUse
    if openerCard and not usedOpener then
      cardToUse = openerCard
      usedOpener = true
    else
      cardToUse = playCards[turnIdx]
      turnIdx = (turnIdx % #playCards) + 1
    end
    S.currentCard = cardToUse
    SendPacket(2,
      "action|dialog_return\ndialog_name|crimewave\nx|" .. inst.x .. "|\ny|" .. inst.y .. "|\nbuttonClicked|" .. cardToUse)
    if not sleepWait(Cfg.CardDelayMs, true) then break end
  end

  S.isFighting = false
  S.battleStarted = false
  S.currentCard = nil
  S.currentDeck = nil
  S.currentTarget = nil
  S.battlesDone = S.battlesDone + 1

  if S.battleWon then
    S.defeatedTotal = S.defeatedTotal + 1
    if S.villainStats[inst.name] then
      S.villainStats[inst.name].defeated = S.villainStats[inst.name].defeated + 1
    end
  elseif S.battleEnded then
    S.lostTotal = S.lostTotal + 1
  end
  return S.battleWon
end

-- =============================================================================
-- HOOKS (Lightweight - NO Sleep / MakeRequest / RunThread / File I/O)
-- =============================================================================
local function onVariant(var)
  local ev, v1 = var[0], var[1]
  if S.isFighting and S.currentTarget and ev == "OnConsoleMessage" and type(v1) == "string" then
    if v1:find("Reward:", 1, true) then
      S.isFighting = false
      S.battleWon = true
      S.battleEnded = true
      S.lastReward = stripColors(v1)
      S.currentAction = "Won vs " .. S.currentTarget.name
      say("`2" .. S.currentAction)
      return false
    end
    local cleanMsg = stripColors(v1)
    if cleanMsg:find(S.currentTarget.name .. " crushed", 1, true) then
      S.isFighting = false
      S.battleWon = false
      S.battleEnded = true
      S.currentAction = "Lost vs " .. S.currentTarget.name
      say("`4" .. S.currentAction)
      return false
    end
  end
  if S.running and ev == "OnDialogRequest" and type(v1) == "string" and v1:find("Fighting Crime", 1, true) then
    S.battleStarted = true
    return true
  end
  if S.running and Cfg.AutoReconnect and ev == "OnConsoleMessage" and type(v1) == "string" then
    if v1:find("Where would you like to go", 1, true) then
      S.joinReq = true
    end
  end
  return false
end

local function onWorldChanged(current, _previous)
  Cache.worldT = -1e9
  if (not current or current == "") and S.running and Cfg.AutoReconnect then
    S.joinReq = true
  end
end

-- =============================================================================
-- GUI (UI.Window - 3 Tabs: Battle | Settings | Webhook & Profile)
-- =============================================================================
local UIApp = {}
local Bound, Buttons, uid = {}, {}, 0

local function nid(prefix)
  uid = uid + 1
  return prefix .. "_" .. uid
end

refreshUI = function()
  local dirtyTag = S.dirtySaveAt and " *" or ""
  local w = worldInfo(false)
  local wn = (w and w.name) or "Lobby"
  pcall(UI.Set, "ui_meta", { text = S.name .. " (" .. S.userID .. ") | " .. (S.running and "RUNNING" or "STOPPED") .. dirtyTag })
  pcall(UI.Set, "ui_status", { text = "Status: " .. tostring(S.currentAction) })
  local tgtStr = S.currentTarget
    and string.format("Target: %s @ (%d, %d)", S.currentTarget.name, S.currentTarget.x, S.currentTarget.y)
    or "Target: -"
  pcall(UI.Set, "ui_target", { text = tgtStr })
  local deckStr = S.currentDeck and table.concat(S.currentDeck, ", ") or "-"
  pcall(UI.Set, "ui_deck", { text = "Deck: " .. deckStr .. " | Last Card: " .. tostring(S.currentCard or "-") })
  pcall(UI.Set, "ui_counts", {
    text = string.format("World: %s | Unique: %d | Total: %d | Won: %d | Lost: %d | Skip: %d",
      wn, #S.uniqueVillains, #S.villainInstances, S.defeatedTotal, S.lostTotal, S.skippedTotal),
  })
  for i = 1, MAX_VILLAIN_ROWS do
    local name = S.uniqueVillains[i]
    if name then
      local st = S.villainStats[name] or { total = 0, defeated = 0 }
      local cards = #VILLAIN_DATA[name].play
      pcall(UI.Set, "ui_vrow_" .. i, {
        text = string.format("%d. %s (%d cards) - %d / %d", i, name, cards, st.defeated, st.total),
      })
    else
      pcall(UI.Set, "ui_vrow_" .. i, { text = "" })
    end
  end
  local whTag = (S.statusMsgID ~= "" and ("MsgID: " .. S.statusMsgID)) or "MsgID: (new on send)"
  pcall(UI.Set, "ui_profile_info", { text = "File: " .. S.profileLabel .. " | " .. whTag })
  pcall(UI.Set, "ui_credit", { text = "Made by " .. APP.author .. " | v" .. APP.version .. " | " .. S.profileLabel })
end

function UIApp.syncFromCfg()
  for id, b in pairs(Bound) do
    if b.kind == "bool" then
      pcall(UI.Set, id, { value = Cfg[b.key] and true or false })
    else
      pcall(UI.Set, id, { value = tostring(Cfg[b.key] or "") })
    end
  end
  refreshUI()
end

function UIApp.build()
  UI.Clear()
  Bound, Buttons, uid = {}, {}, 0

  UI.Window(WIN, { title = APP.name .. " by " .. APP.author .. " (v1.55)", width = 410, height = 450 })

  UI.Text("ui_meta", { parent = WIN, text = S.name .. " (" .. S.userID .. ") | STOPPED" })
  UI.Text("ui_status", { parent = WIN, text = "Status: Idle" })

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
  UI.Button("b_scan", { parent = WIN, text = "Refresh Scan" })
  Buttons["b_scan"] = function() S.reqScan = true end
  UI.SameLine(nid("sl"), { parent = WIN })
  UI.Button("b_dbg", { parent = WIN, text = "Debug Scan" })
  Buttons["b_dbg"] = function() S.reqDebugScan = true end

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

  if UI.BeginTabBar("crime_tabs", { parent = WIN }) then
    if UI.BeginTabItem("tab_battle", { text = "Battle" }) then
      UI.Text("ui_target", { text = "Target: -" })
      UI.Text("ui_deck", { text = "Deck: - | Last Card: -" })
      UI.Text("ui_counts", { text = "World: Lobby | Unique: 0 | Total: 0 | Won: 0 | Lost: 0" })
      UI.Separator(nid("sep"))
      for i = 1, MAX_VILLAIN_ROWS do
        UI.Text("ui_vrow_" .. i, { text = "" })
      end
      UI.EndTabItem()
    end

    if UI.BeginTabItem("tab_set", { text = "Settings" }) then
      field("CardDelayMs",      "Card Delay (ms)", "int")
      field("StartWaitMs",      "Start Battle Wait (ms)", "int")
      field("BetweenBattleMs",  "Between Battles Delay (ms)", "int")
      field("BattleTimeoutSec", "Battle Timeout (s)", "int")
      UI.Separator(nid("sep"))
      check("MoveToVillain", "Auto-Move to Villain")
      field("WalkDelay",     "Walk Delay (ms)", "int")
      UI.Separator(nid("sep"))
      check("AutoReconnect", "Auto-Reconnect")
      field("LockWorld", "Reconnect World (blank=current)", "str_upper")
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
      field("WebhookEveryN", "Send Every N Battles", "int")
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
math.randomseed(os.time())
updateIdentity()
Store.loadProfile(S.userID)
say("`2" .. APP.name .. " v" .. APP.version .. " - Made by " .. APP.author .. " [" .. S.profileLabel .. "]")
UIApp.build()
refreshUI()

Script.On("OnVariant", "crime_var", onVariant)
Script.On("OnWorldChanged", "crime_world", onWorldChanged)
Script.On("OnUI", "crime_ui", onUI)

while true do
  if updateIdentity() then
    Store.loadProfile(S.userID)
    UIApp.syncFromCfg()
    say("`2Loaded JSON profile for UserID " .. S.userID)
  end

  if S.reqStart then
    S.reqStart = false
    if not S.running then
      local w = worldInfo(true)
      if w and w.name then S.sessionWorld = w.name:upper() end
      scanVillains(false)
      if #S.villainInstances == 0 then
        S.currentAction = "No villains found in this world."
        say("`4" .. S.currentAction)
        refreshUI()
      else
        S.running = true
        S.instIdx = 1
        S.defeatedTotal = 0
        S.lostTotal = 0
        S.skippedTotal = 0
        S.battlesDone = 0
        S.battleStarted = false
        S.startTime = nowSec()
        S.currentAction = "Starting..."
        say("`2Started Auto Crime (" .. #S.villainInstances .. " villains)")
        overlay("`2Crime CGT started")
        if Cfg.EnableWebhook then WH.sendStatus(false, false) end
        refreshUI()
      end
    end
  end

  if S.reqStop then
    S.reqStop = false
    if S.running then
      S.running = false
      S.isFighting = false
      S.battleStarted = false
      S.currentTarget = nil
      S.currentDeck = nil
      S.currentCard = nil
      S.currentAction = "Stopped by user."
      pcall(EditToggle, "Ghost Fly", false)
      Store.flushIfDue(true)
      say("`4Stopped")
      overlay("`4Crime CGT stopped")
      if Cfg.EnableWebhook then WH.sendStatus(false, false) end
      refreshUI()
    end
  end

  if S.reqScan then
    S.reqScan = false
    scanVillains(false)
    refreshUI()
  end

  if S.reqDebugScan then
    S.reqDebugScan = false
    scanVillains(true)
    refreshUI()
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

  if S.running then
    local targetWorld = (Cfg.LockWorld ~= "" and Cfg.LockWorld) or S.sessionWorld
    if Cfg.AutoReconnect and (not inWorld() or S.joinReq) and targetWorld ~= "" then
      S.joinReq = false
      S.currentAction = "Reconnecting to " .. targetWorld
      refreshUI()
      if sleepWait(10000, true) then
        joinWorld(targetWorld, 8000)
      end
    elseif S.instIdx <= #S.villainInstances then
      local inst = S.villainInstances[S.instIdx]
      fightInstance(inst, S.instIdx, #S.villainInstances)
      if Cfg.EnableWebhook and (S.battlesDone % Cfg.WebhookEveryN == 0) then
        WH.sendStatus(false, false)
      end
      S.instIdx = S.instIdx + 1
      refreshUI()
      if S.running and S.instIdx <= #S.villainInstances then
        sleepWait(Cfg.BetweenBattleMs, true)
      end
    else
      S.running = false
      S.isFighting = false
      S.currentAction = "Finished."
      Store.flushIfDue(true)
      say("`2All battles finished!")
      overlay("`2Crime CGT finished")
      if Cfg.EnableWebhook then WH.sendStatus(false, false) end
      refreshUI()
    end
  end

  Store.flushIfDue(false)
  if (nowMs() - S.lastUI) >= 1000 then
    S.lastUI = nowMs()
    refreshUI()
  end

  Sleep(100)
end

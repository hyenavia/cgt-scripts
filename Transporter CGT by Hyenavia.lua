-- =============================================================================
-- Transporter CGT by Hyenavia (World-to-World Item Transporter)
-- Platform : CreativeGrowtopia | Lua 5.4 API v1.55 Preview | UI.Window
-- Author   : Hyenavia
-- Storage  : Per-account JSON via LoadTextFile / SaveTextFile / DeleteTextFile
--            Prefix "tr_" keeps files isolated when launched from a Loader.
-- =============================================================================

local APP = {
  name    = "Transporter CGT",
  author  = "Hyenavia",
  version = "1.55 Preview",
  prefix  = "tr_",
}

local WIN = "tr_hyenavia_cgt"

local TAKE_MODES  = { "VEND", "MAG", "DROP" }
local TAKE_LABELS = { "Vending", "Magplant", "Dropped Item" }
local TAKE_INDEX  = { VEND = 1, MAG = 2, DROP = 3 }

local DROP_MODES  = { "VEND", "MAG" }
local DROP_LABELS = { "Vending", "Magplant" }
local DROP_INDEX  = { VEND = 1, MAG = 2 }

local PRICE_MODES  = { "per_item", "per_wl" }
local PRICE_LABELS = { "WLs per Item", "Items per WL" }
local PRICE_INDEX  = { per_item = 1, per_wl = 2 }

-- =============================================================================
-- DEFAULT CONFIG SCHEMA
-- =============================================================================
local Cfg = {
  ItemID         = 4602,
  JoinDelayMs    = 3000,
  WalkDelay      = 150,
  BatchThreshold = 250,

  WorldTake      = "",
  ModeTake       = "DROP",
  MagBgTake      = 558,
  VendMarkerTake = 1884,

  WorldDrop      = "",
  ModeDrop       = "VEND",
  MagBgDrop      = 200,
  VendMarkerDrop = 1684,
  VendPrice      = 1,
  VendPriceMode  = "per_item",

  AutoReconnect  = true,
}

local Defaults = {}
local CFG_KEYS = {}
for k, v in pairs(Cfg) do
  Defaults[k] = v
  CFG_KEYS[#CFG_KEYS + 1] = k
end
table.sort(CFG_KEYS)

local HAS_STORAGE = (type(LoadTextFile) == "function"
                 and type(SaveTextFile) == "function"
                 and type(DeleteTextFile) == "function")

-- =============================================================================
-- RUNTIME STATE
-- =============================================================================
local S = {
  userID             = "0",
  loadedUID          = "",
  name               = "Unknown",
  profileLabel       = "memory",
  dirtySaveAt        = nil,

  running            = false,
  phase              = "Ready",
  scanned            = false,

  takeMagplants      = {},
  takeVends          = {},
  dropMagplants      = {},
  dropVends          = {},

  magIndex           = 1,
  takeVendIndex      = 1,
  magDropIndex       = 1,
  vendIndex          = 1,
  noObjectCounter    = 0,
  movedBatches       = 0,

  shouldChangeVend   = false,
  shouldSetVend      = false,
  shouldChangeMag    = false,
  shouldSetMag       = false,
  shouldSkipEmptyMag = false,

  joinReq            = false,
  wasInWorld         = false,
  reconnTry          = 0,
  kickTimes          = {},
  lastJoin           = -1e9,
  lastUI             = 0,

  reqStart           = false,
  reqStop            = false,
  reqRescan          = false,
  reqSave            = false,
  reqReload          = false,
  reqSaveDef         = false,
  reqReset           = false,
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

local function stripColors(str)
  local cleaned = tostring(str or ""):gsub("`(%S)", "")
  cleaned = cleaned:gsub("``", ""):gsub("~~", "")
  return cleaned
end

local function say(msg)
  local text = tostring(msg)
  pcall(LogToConsole, "`3[TR]`0 " .. text)
  local clean = stripColors(text)
  if clean ~= "" then
    pcall(Log, "[Transporter CGT] " .. clean)
  end
end

local function overlay(msg)
  pcall(SendVariantList, { [0] = "OnTextOverlay", [1] = tostring(msg) })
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
  if force or (t - Cache.worldT) >= 500 then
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
  if force or (t - Cache.invT) >= 250 then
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

local function splitWorldDoor(raw)
  local cleaned = tostring(raw or ""):gsub("%s+", ""):upper()
  if cleaned == "" then return "", "" end
  local base = cleaned:match("^([^:]+)") or cleaned
  return base, cleaned
end

local function isInTargetWorld(spec)
  local base = splitWorldDoor(spec)
  if base == "" then return false end
  local w = worldInfo(true)
  return w ~= nil and w.name ~= nil and w.name:upper() == base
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
-- NAVIGATION & WORLD JOIN (MainLoop Only)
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

local function moveTo(tx, ty, nearDist)
  if not S.running or not inWorld() then return false end
  nearDist = nearDist or 0
  local sx, sy = myPos()
  if not sx then return false end
  if math.abs(sx - tx) <= nearDist and math.abs(sy - ty) <= nearDist then
    return true
  end

  local okChk, hasPath = pcall(CheckPath, tx, ty)
  if okChk and hasPath then
    pcall(FindPath, tx, ty)
    local t0 = nowMs()
    while S.running and (nowMs() - t0) < 4000 do
      local cx, cy = myPos()
      if cx and math.abs(cx - tx) <= nearDist and math.abs(cy - ty) <= nearDist then
        return true
      end
      if not sleepWait(150, true) then return false end
    end
  end

  return walkGhost(tx, ty)
end

local function joinWorld(spec, waitMs)
  local base, full = splitWorldDoor(spec)
  if base == "" then return false end
  local w = worldInfo(true)
  if w and w.name and w.name:upper() == base then
    return true
  end

  local now = nowMs()
  if (now - S.lastJoin) < 5000 then
    if not sleepWait(5000 - (now - S.lastJoin), S.running) then return false end
  end
  S.lastJoin = nowMs()
  SendPacket(3, "action|join_request\nname|" .. full .. "\ninvitedWorld|0")

  local limit = waitMs or 7000
  local elapsed = 0
  while elapsed < limit do
    if not sleepWait(250, S.running) then return false end
    elapsed = elapsed + 250
    local cur = worldInfo(true)
    if cur and cur.name and cur.name:upper() == base then
      if full:find(":", 1, true) then
        sleepWait(clamp(Cfg.JoinDelayMs, 500, 15000), S.running)
      else
        sleepWait(math.min(clamp(Cfg.JoinDelayMs, 500, 15000), 1500), S.running)
      end
      return true
    end
  end
  local cur = worldInfo(true)
  return cur ~= nil and cur.name ~= nil and cur.name:upper() == base
end

-- =============================================================================
-- SCANNING (Chunked Client.GetTiles)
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
          if t.fg == 5638 and t.bg == bg then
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

local function scanVends(markerFg)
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
          if t.fg == 9268 and t.y > 0 then
            local okUp, up = pcall(GetTile, t.x, t.y - 1)
            if okUp and up and up.fg == markerFg then
              list[#list + 1] = { x = t.x, y = t.y }
            end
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

local function findNearestObject(targetItemId)
  local okMe, me = pcall(GetLocal)
  if not okMe or type(me) ~= "table" or not me.pos then return nil end
  local okObjs, objs = pcall(Client.GetObjects)
  if not okObjs or type(objs) ~= "table" then return nil end

  local best, bestDist = nil, math.huge
  local px, py = me.pos.x, me.pos.y
  for _, o in ipairs(objs) do
    if o.id == targetItemId and o.pos then
      local dx, dy = o.pos.x - px, o.pos.y - py
      local d = math.sqrt(dx * dx + dy * dy)
      if d < bestDist then
        bestDist = d
        best = o
      end
    end
  end
  return best
end

local function wrenchTile(x, y)
  rawPkt({ type = 3, value = 32, px = x, py = y, x = x * 32, y = y * 32 })
end

local function performScan()
  S.phase = "Scanning..."
  if Cfg.WorldTake ~= "" then
    if not isInTargetWorld(Cfg.WorldTake) then
      say("`2Warping to TAKE world: " .. Cfg.WorldTake)
      if not joinWorld(Cfg.WorldTake, 8000) then
        say("`4Failed to enter TAKE world: " .. Cfg.WorldTake)
        return false
      end
    end
    if Cfg.ModeTake == "MAG" then
      S.takeMagplants = scanMagplants(Cfg.MagBgTake)
      say("`2Scanned TAKE MAG: " .. #S.takeMagplants)
    elseif Cfg.ModeTake == "VEND" then
      S.takeVends = scanVends(Cfg.VendMarkerTake)
      say("`2Scanned TAKE VEND: " .. #S.takeVends)
    end
  end

  if Cfg.WorldDrop ~= "" then
    if not isInTargetWorld(Cfg.WorldDrop) then
      say("`2Warping to SAVE world: " .. Cfg.WorldDrop)
      if not joinWorld(Cfg.WorldDrop, 8000) then
        say("`4Failed to enter SAVE world: " .. Cfg.WorldDrop)
        return false
      end
    end
    if Cfg.ModeDrop == "MAG" then
      S.dropMagplants = scanMagplants(Cfg.MagBgDrop)
      say("`2Scanned DROP MAG: " .. #S.dropMagplants)
    elseif Cfg.ModeDrop == "VEND" then
      S.dropVends = scanVends(Cfg.VendMarkerDrop)
      say("`2Scanned DROP VEND: " .. #S.dropVends)
    end
  end

  S.scanned = true
  S.phase = S.running and "Active" or "Scan Complete"
  return true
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

local function normalizeCfg()
  if not TAKE_INDEX[Cfg.ModeTake] then Cfg.ModeTake = "DROP" end
  if not DROP_INDEX[Cfg.ModeDrop] then Cfg.ModeDrop = "VEND" end
  if not PRICE_INDEX[Cfg.VendPriceMode] then Cfg.VendPriceMode = "per_item" end
  Cfg.ItemID         = math.max(1, toint(Cfg.ItemID))
  Cfg.JoinDelayMs    = clamp(toint(Cfg.JoinDelayMs), 500, 15000)
  Cfg.WalkDelay      = clamp(toint(Cfg.WalkDelay), 100, 1000)
  Cfg.BatchThreshold = clamp(toint(Cfg.BatchThreshold), 1, 250)
  Cfg.WorldTake      = tostring(Cfg.WorldTake or ""):gsub("%s+", ""):upper()
  Cfg.WorldDrop      = tostring(Cfg.WorldDrop or ""):gsub("%s+", ""):upper()
  Cfg.MagBgTake      = math.max(0, toint(Cfg.MagBgTake))
  Cfg.MagBgDrop      = math.max(0, toint(Cfg.MagBgDrop))
  Cfg.VendMarkerTake = math.max(0, toint(Cfg.VendMarkerTake))
  Cfg.VendMarkerDrop = math.max(0, toint(Cfg.VendMarkerDrop))
  Cfg.VendPrice      = math.max(1, toint(Cfg.VendPrice))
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
-- HOOKS (Lightweight - NO Sleep / File I/O / RunThread)
-- =============================================================================
local function onVariant(v)
  if not S.running then return false end
  local ev, v1, v2 = v[0], v[1], v[2]

  if ev == "OnConsoleMessage" and type(v1) == "string" then
    local low = v1:lower()
    if Cfg.AutoReconnect then
      if v1:find("Where would you like to go", 1, true) then
        S.joinReq = true
        return false
      elseif low:find("you have been kicked", 1, true) or low:find("connection lost", 1, true) then
        S.kickTimes[#S.kickTimes + 1] = nowSec()
        S.joinReq = true
      end
    end
  elseif ev == "OnTalkBubble" and type(v2) == "string" then
    if Cfg.ModeDrop == "VEND" and v2:find("too full", 1, true) then
      S.shouldChangeVend = true
      say("`4DigiVend full!")
      return true
    end
    if Cfg.ModeDrop == "MAG" and v2:find("doesn't fit", 1, true) then
      S.shouldChangeMag = true
      say("`4Magplant full!")
      return true
    end
  elseif ev == "OnDialogRequest" and type(v1) == "string" then
    if v1:find("MAGPLANT", 1, true) then
      if v1:find("disabled", 1, true) or v1:find("Choose Item", 1, true) then
        S.shouldSetMag = true
      elseif v1:find("EMPTY", 1, true) or v1:find("currently empty", 1, true) then
        S.shouldSkipEmptyMag = true
      else
        S.shouldSkipEmptyMag = false
        S.shouldSetMag = false
      end
      return true
    end
    if v1:find("DigiVend", 1, true) then
      if v1:find("is empty", 1, true) then
        S.shouldSetVend = true
      end
      return true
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
-- GUI (UI.Window - 3 Tabs: Take | Save | Settings & Profile)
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
  local cnt = invCount(Cfg.ItemID, false)
  pcall(UI.Set, "ui_meta", { text = S.name .. " (" .. S.userID .. ") | " .. (S.running and "RUNNING" or "STOPPED") .. dirtyTag })
  pcall(UI.Set, "ui_live", { text = string.format("%s | %s | Inv: %d | Batches: %d", S.phase, wn, cnt, S.movedBatches) })
  pcall(UI.Set, "ui_item_name", { text = "Item: " .. itemName(Cfg.ItemID) .. " (" .. Cfg.ItemID .. ")" })
  pcall(UI.Set, "ui_take_info", {
    text = string.format("Take MAG: %d/%d | VEND: %d/%d | EmptyDrops: %d/5",
      S.magIndex, #S.takeMagplants, S.takeVendIndex, #S.takeVends, S.noObjectCounter),
  })
  pcall(UI.Set, "ui_take_names", {
    text = string.format("MagBG: %s | VendMark: %s", itemName(Cfg.MagBgTake), itemName(Cfg.VendMarkerTake)),
  })
  pcall(UI.Set, "ui_drop_info", {
    text = string.format("Drop MAG: %d/%d | VEND: %d/%d",
      S.magDropIndex, #S.dropMagplants, S.vendIndex, #S.dropVends),
  })
  pcall(UI.Set, "ui_drop_names", {
    text = string.format("MagBG: %s | VendMark: %s", itemName(Cfg.MagBgDrop), itemName(Cfg.VendMarkerDrop)),
  })
  local priceEx = (Cfg.VendPriceMode == "per_wl")
    and ("Example: " .. Cfg.VendPrice .. " items for 1 WL")
    or ("Example: 1 item for " .. Cfg.VendPrice .. " WLs")
  pcall(UI.Set, "ui_price_ex", { text = priceEx })
  pcall(UI.Set, "ui_profile_info", { text = "File: " .. S.profileLabel })
  pcall(UI.Set, "ui_credit", { text = "Made by " .. APP.author .. " | v" .. APP.version .. " | " .. S.profileLabel })
end

function UIApp.syncFromCfg()
  for id, b in pairs(Bound) do
    if b.kind == "bool" then
      pcall(UI.Set, id, { value = Cfg[b.key] and true or false })
    elseif b.kind == "combo_take" then
      pcall(UI.Set, id, { value = TAKE_INDEX[Cfg.ModeTake] or 3 })
    elseif b.kind == "combo_drop" then
      pcall(UI.Set, id, { value = DROP_INDEX[Cfg.ModeDrop] or 1 })
    elseif b.kind == "combo_price" then
      pcall(UI.Set, id, { value = PRICE_INDEX[Cfg.VendPriceMode] or 1 })
    else
      pcall(UI.Set, id, { value = tostring(Cfg[b.key] or "") })
    end
  end
  refreshUI()
end

function UIApp.build()
  UI.Clear()
  Bound, Buttons, uid = {}, {}, 0

  UI.Window(WIN, { title = APP.name .. " by " .. APP.author .. " (v1.55)", width = 410, height = 430 })

  UI.Text("ui_meta", { parent = WIN, text = S.name .. " (" .. S.userID .. ") | STOPPED" })
  UI.Text("ui_live", { parent = WIN, text = "Ready | Lobby | Inv: 0 | Batches: 0" })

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
  UI.Button("b_scan", { parent = WIN, text = "Rescan" })
  Buttons["b_scan"] = function() S.reqRescan = true end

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

  if UI.BeginTabBar("tr_tabs", { parent = WIN }) then
    if UI.BeginTabItem("tab_take", { text = "Take" }) then
      field("WorldTake", "WORLD:DOOR (Take)", "str_upper")
      UI.Combo("cb_take_mode", {
        text  = "Take Mode",
        items = table.concat(TAKE_LABELS, "|"),
        value = TAKE_INDEX[Cfg.ModeTake] or 3,
      })
      Bound["cb_take_mode"] = { key = "ModeTake", kind = "combo_take" }
      field("VendMarkerTake", "Vend Marker FG ID", "int")
      field("MagBgTake",      "Magplant BG ID", "int")
      UI.Text("ui_take_names", { text = "MagBG: - | VendMark: -" })
      UI.Separator(nid("sep"))
      UI.Text("ui_take_info", { text = "Take MAG: 1/0 | VEND: 1/0 | EmptyDrops: 0/5" })
      UI.EndTabItem()
    end

    if UI.BeginTabItem("tab_save", { text = "Save" }) then
      field("WorldDrop", "WORLD:DOOR (Save)", "str_upper")
      UI.Combo("cb_drop_mode", {
        text  = "Save Mode",
        items = table.concat(DROP_LABELS, "|"),
        value = DROP_INDEX[Cfg.ModeDrop] or 1,
      })
      Bound["cb_drop_mode"] = { key = "ModeDrop", kind = "combo_drop" }
      field("VendMarkerDrop", "Vend Marker FG ID", "int")
      field("MagBgDrop",      "Magplant BG ID", "int")
      UI.Text("ui_drop_names", { text = "MagBG: - | VendMark: -" })
      UI.Separator(nid("sep"))
      field("VendPrice", "Vend Price Value", "int")
      UI.Combo("cb_price_mode", {
        text  = "Price Mode",
        items = table.concat(PRICE_LABELS, "|"),
        value = PRICE_INDEX[Cfg.VendPriceMode] or 1,
      })
      Bound["cb_price_mode"] = { key = "VendPriceMode", kind = "combo_price" }
      UI.Text("ui_price_ex", { text = "Example: 1 item for 1 WLs" })
      UI.Text("ui_drop_info", { text = "Drop MAG: 1/0 | VEND: 1/0" })
      UI.EndTabItem()
    end

    if UI.BeginTabItem("tab_set", { text = "Settings & Profile" }) then
      field("ItemID", "Item ID to Move", "int")
      UI.Text("ui_item_name", { text = "Item: -" })
      field("BatchThreshold", "Drop Threshold (>=)", "int")
      field("JoinDelayMs",    "Join World Delay (ms)", "int")
      field("WalkDelay",      "Walk Delay (ms)", "int")
      check("AutoReconnect",  "Auto-Reconnect")
      UI.Separator(nid("sep"))
      UI.Text("ui_profile_info", { text = "File: " .. S.profileLabel })
      btn("b_save",    "Save Now",     function() S.reqSave = true end)
      btn("b_reload",  "Reload",       function() S.reqReload = true end, true)
      btn("b_savedef", "Save Default", function() S.reqSaveDef = true end, true)
      btn("b_reset",   "Reset",        function() S.reqReset = true end, true)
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
  elseif b.kind == "combo_take" then
    Cfg.ModeTake = TAKE_MODES[clamp(toint(val), 1, #TAKE_MODES)] or "DROP"
  elseif b.kind == "combo_drop" then
    Cfg.ModeDrop = DROP_MODES[clamp(toint(val), 1, #DROP_MODES)] or "VEND"
  elseif b.kind == "combo_price" then
    Cfg.VendPriceMode = PRICE_MODES[clamp(toint(val), 1, #PRICE_MODES)] or "per_item"
  elseif b.kind == "int" then
    local n = tonumber(val)
    if n then Cfg[b.key] = math.floor(n) end
  elseif b.kind == "str_upper" then
    Cfg[b.key] = tostring(val or ""):gsub("%s+", ""):upper()
  else
    Cfg[b.key] = tostring(val or ""):gsub("^%s+", ""):gsub("%s+$", "")
  end

  normalizeCfg()
  Store.markDirty(600)
  refreshUI()
end

-- =============================================================================
-- TRANSPORT STEP (MainLoop Only)
-- =============================================================================
local function stopBot(reason)
  S.running = false
  S.phase = reason or "Stopped"
  pcall(EditToggle, "Ghost Fly", false)
  Store.flushIfDue(true)
  say("`4" .. S.phase)
  overlay("`4" .. S.phase)
  refreshUI()
end

local function stepDrop()
  if Cfg.WorldDrop == "" then
    stopBot("Save world is empty")
    return
  end
  if not isInTargetWorld(Cfg.WorldDrop) then
    S.phase = "Warping SAVE..."
    refreshUI()
    if not joinWorld(Cfg.WorldDrop, 8000) then return end
  end

  if Cfg.ModeDrop == "MAG" then
    if #S.dropMagplants == 0 then
      S.dropMagplants = scanMagplants(Cfg.MagBgDrop)
      if #S.dropMagplants == 0 then
        stopBot("No drop magplants found")
        return
      end
    end
    if S.magDropIndex > #S.dropMagplants then
      stopBot("All drop magplants full")
      return
    end
    local t = S.dropMagplants[S.magDropIndex]
    S.phase = "DROP MAG #" .. S.magDropIndex
    refreshUI()
    if not moveTo(t.x, t.y - 1, 2) then return end
    if not sleepWait(200, true) then return end
    wrenchTile(t.x, t.y)
    if not sleepWait(500, true) then return end

    if S.shouldSetMag then
      SendPacket(2,
        "action|dialog_return\ndialog_name|magplant_edit\nx|" ..
        t.x .. "|\ny|" .. t.y .. "|\nitemToSelect|" .. Cfg.ItemID .. "\n")
      say("`2Setting MAG #" .. S.magDropIndex .. " item " .. Cfg.ItemID)
      S.shouldSetMag = false
      sleepWait(350, true)
    elseif S.shouldChangeMag then
      S.shouldChangeMag = false
      S.magDropIndex = S.magDropIndex + 1
      if S.magDropIndex > #S.dropMagplants then
        stopBot("All drop magplants full")
      end
    else
      local before = invCount(Cfg.ItemID, true)
      SendPacket(2,
        "action|dialog_return\ndialog_name|magplant_edit\nx|" ..
        t.x .. "|\ny|" .. t.y .. "|\nbuttonClicked|additems\n")
      say("`2Added to MAG #" .. S.magDropIndex)
      sleepWait(500, true)
      local after = invCount(Cfg.ItemID, true)
      if after < before then S.movedBatches = S.movedBatches + 1 end
    end
  elseif Cfg.ModeDrop == "VEND" then
    if #S.dropVends == 0 then
      S.dropVends = scanVends(Cfg.VendMarkerDrop)
      if #S.dropVends == 0 then
        stopBot("No drop vends found")
        return
      end
    end
    if S.vendIndex > #S.dropVends then
      stopBot("All drop vends full")
      return
    end
    local v = S.dropVends[S.vendIndex]
    local chkPerItem = (Cfg.VendPriceMode == "per_item") and 1 or 0
    local chkPerLock = (Cfg.VendPriceMode == "per_wl") and 1 or 0
    S.phase = "DROP VEND #" .. S.vendIndex
    refreshUI()
    if not moveTo(v.x, v.y, 2) then return end
    if not sleepWait(200, true) then return end
    wrenchTile(v.x, v.y)
    if not sleepWait(500, true) then return end

    if S.shouldSetVend then
      say("`2Setting VEND #" .. S.vendIndex)
      SendPacket(2,
        "action|dialog_return\ndialog_name|vend_edit\nx|" ..
        v.x .. "|\ny|" .. v.y .. "|\nstockitem|" .. Cfg.ItemID)
      if not sleepWait(300, true) then return end
      SendPacket(2,
        "action|dialog_return\ndialog_name|vend_edit\nx|" ..
        v.x .. "|\ny|" .. v.y .. "|\nsetprice|" .. Cfg.VendPrice ..
        "\nchk_peritem|" .. chkPerItem .. "\nchk_perlock|" .. chkPerLock)
      S.shouldSetVend = false
      sleepWait(350, true)
    elseif S.shouldChangeVend then
      S.shouldChangeVend = false
      S.vendIndex = S.vendIndex + 1
      if S.vendIndex > #S.dropVends then
        stopBot("All drop vends full")
      end
    else
      local before = invCount(Cfg.ItemID, true)
      SendPacket(2,
        "action|dialog_return\ndialog_name|vend_edit\nx|" ..
        v.x .. "|\ny|" .. v.y .. "|\nbuttonClicked|addstock\n")
      say("`2Stock added to VEND #" .. S.vendIndex)
      sleepWait(500, true)
      local after = invCount(Cfg.ItemID, true)
      if after < before then S.movedBatches = S.movedBatches + 1 end
    end
  end
end

local function stepTake()
  if Cfg.WorldTake == "" then
    stopBot("Take world is empty")
    return
  end
  if not isInTargetWorld(Cfg.WorldTake) then
    S.phase = "Warping TAKE..."
    refreshUI()
    if not joinWorld(Cfg.WorldTake, 8000) then return end
  end

  if Cfg.ModeTake == "MAG" then
    if #S.takeMagplants == 0 then
      S.takeMagplants = scanMagplants(Cfg.MagBgTake)
      if #S.takeMagplants == 0 then
        stopBot("No take magplants found")
        return
      end
    end
    if S.magIndex > #S.takeMagplants then
      stopBot("All take magplants empty")
      return
    end
    local t = S.takeMagplants[S.magIndex]
    S.phase = "TAKE MAG #" .. S.magIndex
    refreshUI()
    if not moveTo(t.x, t.y - 1, 2) then return end
    if not sleepWait(200, true) then return end
    wrenchTile(t.x, t.y)
    if not sleepWait(500, true) then return end

    if S.shouldSkipEmptyMag then
      S.shouldSkipEmptyMag = false
      S.magIndex = S.magIndex + 1
      say("`4TAKE MAG empty -> next")
      if S.magIndex > #S.takeMagplants then
        stopBot("All take magplants empty")
      end
    else
      SendPacket(2,
        "action|dialog_return\ndialog_name|magplant_edit\nx|" ..
        t.x .. "|\ny|" .. t.y .. "|\nbuttonClicked|withdraw\n")
      say("`2Withdraw from MAG #" .. S.magIndex)
      sleepWait(500, true)
    end
  elseif Cfg.ModeTake == "VEND" then
    if #S.takeVends == 0 then
      S.takeVends = scanVends(Cfg.VendMarkerTake)
      if #S.takeVends == 0 then
        stopBot("No take vends found")
        return
      end
    end
    if S.takeVendIndex > #S.takeVends then
      stopBot("All take vends empty")
      return
    end
    local v = S.takeVends[S.takeVendIndex]
    S.phase = "TAKE VEND #" .. S.takeVendIndex
    refreshUI()
    if not moveTo(v.x, v.y, 2) then return end
    if not sleepWait(200, true) then return end
    wrenchTile(v.x, v.y)
    if not sleepWait(500, true) then return end

    if S.shouldSetVend then
      S.shouldSetVend = false
      S.takeVendIndex = S.takeVendIndex + 1
      say("`4TAKE VEND empty -> next")
      if S.takeVendIndex > #S.takeVends then
        stopBot("All take vends empty")
      end
    else
      SendPacket(2,
        "action|dialog_return\ndialog_name|vend_edit\nx|" ..
        v.x .. "|\ny|" .. v.y .. "|\nbuttonClicked|pullstock\n")
      say("`2Pullstock from VEND #" .. S.takeVendIndex)
      sleepWait(500, true)
    end
  elseif Cfg.ModeTake == "DROP" then
    S.phase = "TAKE DROP..."
    refreshUI()
    local obj = findNearestObject(Cfg.ItemID)
    if obj then
      S.noObjectCounter = 0
      local tx = math.floor(obj.pos.x / 32)
      local ty = math.floor(obj.pos.y / 32)
      if moveTo(tx, ty, 0) then
        if not sleepWait(100, true) then return end
        rawPkt({ type = 11, value = obj.oid, x = obj.pos.x, y = obj.pos.y })
        sleepWait(200, true)
      end
    else
      S.noObjectCounter = S.noObjectCounter + 1
      say("`4No dropped object (" .. S.noObjectCounter .. "/5)")
      if S.noObjectCounter >= 5 then
        stopBot("No dropped objects found")
      else
        sleepWait(400, true)
      end
    end
  end
end

-- =============================================================================
-- BOOTSTRAP & MAIN LOOP
-- =============================================================================
updateIdentity()
Store.loadProfile(S.userID)
say("`2" .. APP.name .. " v" .. APP.version .. " - Made by " .. APP.author .. " [" .. S.profileLabel .. "]")
UIApp.build()
refreshUI()

Script.On("OnVariant", "tr_var", onVariant)
Script.On("OnWorldChanged", "tr_world", onWorldChanged)
Script.On("OnUI", "tr_ui", onUI)

while true do
  if updateIdentity() then
    Store.loadProfile(S.userID)
    UIApp.syncFromCfg()
    say("`2Loaded JSON profile for UserID " .. S.userID)
  end

  if S.reqStart then
    S.reqStart = false
    if not S.running then
      normalizeCfg()
      S.running = true
      S.scanned = false
      S.shouldChangeVend = false
      S.shouldSetVend = false
      S.shouldChangeMag = false
      S.shouldSetMag = false
      S.shouldSkipEmptyMag = false
      S.noObjectCounter = 0
      S.magIndex = 1
      S.takeVendIndex = 1
      S.magDropIndex = 1
      S.vendIndex = 1
      S.movedBatches = 0
      S.joinReq = false
      S.reconnTry = 0
      S.kickTimes = {}
      say("`2Started Transporter (" .. Cfg.ModeTake .. " -> " .. Cfg.ModeDrop .. ")")
      overlay("`2Transporter started")
      performScan()
      refreshUI()
    end
  end

  if S.reqStop then
    S.reqStop = false
    if S.running then
      stopBot("Stopped by user")
    end
  end

  if S.reqRescan then
    S.reqRescan = false
    performScan()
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
    if Cfg.AutoReconnect and (not inWorld() or S.joinReq) then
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

      S.joinReq = false
      local target = (invCount(Cfg.ItemID, true) >= Cfg.BatchThreshold) and Cfg.WorldDrop or Cfg.WorldTake
      if target ~= "" then
        S.reconnTry = S.reconnTry + 1
        local backoff = (S.reconnTry == 1 and 10000) or (S.reconnTry == 2 and 20000) or 30000
        S.phase = "Reconnect (" .. (backoff / 1000) .. "s)"
        refreshUI()
        if sleepWait(backoff, true) and joinWorld(target, 8000) then
          S.reconnTry = 0
          S.wasInWorld = true
          say("`2Reconnected to " .. target)
        end
      end
    else
      S.wasInWorld = inWorld()
      local count = invCount(Cfg.ItemID, true)
      if count >= Cfg.BatchThreshold then
        stepDrop()
      else
        stepTake()
      end
    end
  end

  Store.flushIfDue(false)
  if (nowMs() - S.lastUI) >= 1000 then
    S.lastUI = nowMs()
    refreshUI()
  end

  Sleep(100)
end

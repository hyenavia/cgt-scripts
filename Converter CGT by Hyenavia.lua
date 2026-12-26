-- =============================================================================
-- Converter CGT by Hyenavia (Gems/Locks, Tax/PGems/UWS, Activity Shop)
-- Platform : CreativeGrowtopia | Lua 5.4 API v1.55 Preview | UI.Window
-- Author   : Hyenavia
-- Storage  : Per-account JSON via LoadTextFile / SaveTextFile / DeleteTextFile
--            Prefix "conv_" keeps files isolated when launched from a Loader.
-- =============================================================================

local APP = {
  name    = "Converter CGT",
  author  = "Hyenavia",
  version = "1.55 Preview",
  prefix  = "conv_",
}

local WIN = "conv_hyenavia_cgt"

local MODES = { "gems", "pgems_uws", "tax_gtoken", "tax_pgems_uws", "activity" }
local MODE_LABELS = {
  "Gems -> DL/BGL (Telephone)",
  "PGems -> UWS (Princess)",
  "Tax Credit -> GToken (Telephone)",
  "Tax -> PGems -> UWS (Tel + Princess)",
  "Activity Shop Purchase",
}
local MODE_INDEX = {
  gems          = 1,
  pgems_uws     = 2,
  tax_gtoken    = 3,
  tax_pgems_uws = 4,
  activity      = 5,
}

-- =============================================================================
-- DEFAULT CONFIG SCHEMA
-- =============================================================================
local Cfg = {
  Mode            = "gems",

  MaxTelDist      = 3,
  GemsDelayMs     = 100,

  TaxDelayMs      = 150,
  DropUwsAt       = 249,
  BuyUwsCount     = 2,

  ActivityOffer   = 3,
  ActivityDelayMs = 100,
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
  userID        = "0",
  loadedUID     = "",
  name          = "Unknown",
  profileLabel  = "memory",
  dirtySaveAt   = nil,

  running       = false,
  phase         = "Idle",
  actionCount   = 0,

  telX          = nil,
  telY          = nil,
  prinX         = nil,
  prinY         = nil,
  pendingAction = nil, -- "BUY_UWS" | "CHECK_DROP_AND_BUY" | "TAX_TO_PGEMS"
  stopReason    = nil,
  lastActionAt  = -1e9,
  lastUI        = 0,

  reqStart      = false,
  reqStop       = false,
  reqScanTel    = false,
  reqSave       = false,
  reqReload     = false,
  reqSaveDef    = false,
  reqReset      = false,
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

local function say(msg)
  local text = tostring(msg)
  pcall(LogToConsole, "`9[Conv]`0 " .. text)
  local clean = stripColors(text)
  if clean ~= "" then
    pcall(Log, "[Converter CGT] " .. clean)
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

local function getGems(force)
  local t = nowMs()
  if force or (t - Cache.gemsT) >= 200 then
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
  if force or (t - Cache.invT) >= 200 then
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
  S.userID, S.name = uid, nm
  return changed
end

-- =============================================================================
-- TELEPHONE SCANNER (Chunked Client.GetTiles)
-- =============================================================================
local function scanNearestTelephone(maxDist)
  local w = worldInfo(true)
  local px, py = myPos()
  if not w or not px then
    say("`4Join a world first to scan Telephone.")
    return nil, nil, nil
  end

  local bestX, bestY, bestDist2 = nil, nil, math.huge
  local count = 0
  local step = 50
  for cy = 0, w.height - 1, step do
    for cx = 0, w.width - 1, step do
      local cw = math.min(step, w.width - cx)
      local ch = math.min(step, w.height - cy)
      local ok, tiles = pcall(Client.GetTiles, cx, cy, cw, ch)
      if ok and type(tiles) == "table" then
        for _, t in ipairs(tiles) do
          if t.fg == 3898 then
            count = count + 1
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

  if not bestX then
    say("`4No Telephone (3898) found in world.")
    return nil, nil, nil
  end
  local dist = math.sqrt(bestDist2)
  if maxDist and maxDist > 0 and dist > maxDist then
    say(string.format("`4Nearest Telephone (%d,%d) is %.1f tiles away (max %d).", bestX, bestY, dist, maxDist))
    return nil, nil, dist
  end
  say(string.format("`2Telephone found (%d,%d), distance %.1f (%d total).", bestX, bestY, dist, count))
  return bestX, bestY, dist
end

-- =============================================================================
-- PACKET HELPERS (MainLoop Only)
-- =============================================================================
local function sendPgemsToUws()
  if not S.prinX or not S.prinY then return false end
  SendPacket(2, "action|dialog_return\ndialog_name|princess_dialog\nx|" ..
    S.prinX .. "|\ny|" .. S.prinY .. "|\nbuyitem|actuallybuyitem13|\nbuy_count|" .. Cfg.BuyUwsCount)
  S.actionCount = S.actionCount + 1
  return true
end

local function sendTaxToPgems()
  if not S.telX or not S.telY then return false end
  SendPacket(2, "action|dialog_return\ndialog_name|telephone\nnum|12345|\nx|" ..
    S.telX .. "|\ny|" .. S.telY .. "|\nbuttonClicked|tax_to_pgems")
  S.actionCount = S.actionCount + 1
  return true
end

local function checkDropUws()
  local uws = invCount(12600, true)
  if uws >= Cfg.DropUwsAt then
    SendPacket(2, "action|dialog_return\ndialog_name|drop\nitem_drop|12600|\nitem_count|" .. uws)
    say("`2Dropped " .. uws .. " UWS")
    sleepWait(200, true)
  end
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
  if not MODE_INDEX[Cfg.Mode] then Cfg.Mode = "gems" end
  Cfg.MaxTelDist      = clamp(toint(Cfg.MaxTelDist), 1, 10)
  Cfg.GemsDelayMs     = clamp(toint(Cfg.GemsDelayMs), 50, 2000)
  Cfg.TaxDelayMs      = clamp(toint(Cfg.TaxDelayMs), 50, 2000)
  Cfg.DropUwsAt       = clamp(toint(Cfg.DropUwsAt), 1, 250)
  Cfg.BuyUwsCount     = clamp(toint(Cfg.BuyUwsCount), 1, 250)
  Cfg.ActivityOffer   = math.max(1, toint(Cfg.ActivityOffer))
  Cfg.ActivityDelayMs = clamp(toint(Cfg.ActivityDelayMs), 50, 5000)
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
local function onVariant(var)
  if not S.running then return false end
  local ev, v1, v2 = var[0], var[1], var[2]

  if Cfg.Mode == "gems" then
    if ev == "OnDialogRequest" and type(v1) == "string" then
      if v1:find("Telephone", 1, true) or v1:find("Diamond Lock", 1, true) or v1:find("Blue Gem Lock", 1, true) then
        return true
      end
    end
  elseif Cfg.Mode == "pgems_uws" then
    if ev == "OnDialogRequest" and type(v1) == "string" and v1:find("Princess", 1, true) then
      local px = v1:match("embed_data|x|(%d+)")
      local py = v1:match("embed_data|y|(%d+)")
      if px and py then
        S.prinX, S.prinY = px, py
        S.pendingAction = "BUY_UWS"
      end
      return true
    elseif ev == "OnTalkBubble" and type(v2) == "string" and S.prinX then
      if v2:find("Thank you", 1, true) then
        S.pendingAction = "CHECK_DROP_AND_BUY"
      elseif v2:find("You don't have enough", 1, true) then
        S.pendingAction = "BUY_UWS"
      end
    end
  elseif Cfg.Mode == "tax_gtoken" then
    if ev == "OnTalkBubble" and type(v2) == "string" and v2:find("Not enough Tax Credit", 1, true) then
      S.stopReason = "Not enough Tax Credit"
    end
  elseif Cfg.Mode == "tax_pgems_uws" then
    if ev == "OnDialogRequest" and type(v1) == "string" then
      if v1:find("Telephone", 1, true) then
        local tx = v1:match("embed_data|x|(%d+)")
        local ty = v1:match("embed_data|y|(%d+)")
        if tx and ty then S.telX, S.telY = tx, ty end
        return true
      elseif v1:find("Princess", 1, true) then
        local px = v1:match("embed_data|x|(%d+)")
        local py = v1:match("embed_data|y|(%d+)")
        if px and py then
          S.prinX, S.prinY = px, py
          S.pendingAction = "BUY_UWS"
        end
        return true
      end
    elseif ev == "OnTalkBubble" and type(v2) == "string" then
      if v2:find("Not enough Tax Credit", 1, true) then
        S.stopReason = "Not enough Tax Credit"
      elseif (v2:find("Pink Gemstones,", 1, true) or v2:find("Your backpack is full", 1, true)) and S.prinX then
        S.pendingAction = "CHECK_DROP_AND_BUY"
      elseif (v2:find("Thank you", 1, true) or v2:find("You don't have enough", 1, true) or v2:find("too far away", 1, true)) and S.telX then
        S.pendingAction = "TAX_TO_PGEMS"
      end
    end
  end

  return false
end

local function onWorldChanged(_current, _previous)
  Cache.worldT = -1e9
  if S.running then
    S.stopReason = "World changed"
  end
end

-- =============================================================================
-- GUI (UI.Window - 4 Tabs: Gems -> DL/BGL | Tax & UWS | Activity Shop | Profile)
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
  pcall(UI.Set, "ui_live", { text = string.format("%s | %s | Actions: %d", S.phase, wn, S.actionCount) })
  local telStr = (S.telX and S.telY) and string.format("(%s, %s)", tostring(S.telX), tostring(S.telY)) or "Not set"
  local prinStr = (S.prinX and S.prinY) and string.format("(%s, %s)", tostring(S.prinX), tostring(S.prinY)) or "Wrench Princess"
  pcall(UI.Set, "ui_tel_info", { text = "Telephone: " .. telStr .. " | Princess: " .. prinStr })
  pcall(UI.Set, "ui_gems_info", {
    text = string.format("Gems: %s | WL: %d | DL: %d | BGL: %d | UWS: %d",
      fmtNum(getGems(false)), invCount(242, false), invCount(1796, false), invCount(7188, false), invCount(12600, false)),
  })
  pcall(UI.Set, "ui_profile_info", { text = "File: " .. S.profileLabel })
  pcall(UI.Set, "ui_credit", { text = "Made by " .. APP.author .. " | v" .. APP.version .. " | " .. S.profileLabel })
end

function UIApp.syncFromCfg()
  for id, b in pairs(Bound) do
    if b.kind == "bool" then
      pcall(UI.Set, id, { value = Cfg[b.key] and true or false })
    elseif b.kind == "combo_mode" then
      pcall(UI.Set, id, { value = MODE_INDEX[Cfg.Mode] or 1 })
    else
      pcall(UI.Set, id, { value = tostring(Cfg[b.key] or "") })
    end
  end
  refreshUI()
end

function UIApp.build()
  UI.Clear()
  Bound, Buttons, uid = {}, {}, 0

  UI.Window(WIN, { title = APP.name .. " by " .. APP.author .. " (v1.55)", width = 415, height = 395 })

  UI.Text("ui_meta", { parent = WIN, text = S.name .. " (" .. S.userID .. ") | STOPPED" })
  UI.Text("ui_live", { parent = WIN, text = "Idle | Lobby | Actions: 0" })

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
  UI.Button("b_scan", { parent = WIN, text = "Scan Tel" })
  Buttons["b_scan"] = function() S.reqScanTel = true end

  UI.Text("ui_tel_info", { parent = WIN, text = "Telephone: Not set | Princess: Wrench Princess" })
  UI.Separator(nid("sep"), { parent = WIN })

  local function field(key, label, kind)
    local id = "in_" .. key
    UI.Input(id, { text = label, value = tostring(Cfg[key] or "") })
    Bound[id] = { key = key, kind = kind }
  end

  if UI.BeginTabBar("conv_tabs", { parent = WIN }) then
    if UI.BeginTabItem("tab_gems", { text = "Gems -> DL/BGL" }) then
      UI.Text("ui_gems_info", { text = "Gems: 0 | WL: 0 | DL: 0 | BGL: 0 | UWS: 0" })
      field("MaxTelDist",  "Max Telephone Distance", "int")
      field("GemsDelayMs", "Convert Delay (ms)", "int")
      UI.EndTabItem()
    end

    if UI.BeginTabItem("tab_tax", { text = "Tax & UWS" }) then
      UI.Text("ui_tax_tip", { text = "For Princess modes, wrench Princess once after START." })
      field("TaxDelayMs",  "Tax Delay (ms)", "int")
      field("BuyUwsCount", "UWS Buy Count", "int")
      field("DropUwsAt",   "Drop UWS At (>=)", "int")
      UI.EndTabItem()
    end

    if UI.BeginTabItem("tab_act", { text = "Activity Shop" }) then
      field("ActivityOffer",   "Offer ID", "int")
      field("ActivityDelayMs", "Purchase Delay (ms)", "int")
      UI.EndTabItem()
    end

    if UI.BeginTabItem("tab_prof", { text = "Profile" }) then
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

  if b.kind == "combo_mode" then
    Cfg.Mode = MODES[clamp(toint(val), 1, #MODES)] or "gems"
  elseif b.kind == "int" then
    local n = tonumber(val)
    if n then Cfg[b.key] = math.floor(n) end
  else
    Cfg[b.key] = tostring(val or ""):gsub("^%s+", ""):gsub("%s+$", "")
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

Script.On("OnVariant", "conv_var", onVariant)
Script.On("OnWorldChanged", "conv_world", onWorldChanged)
Script.On("OnUI", "conv_ui", onUI)

local function stopWithReason(reason)
  S.running = false
  S.pendingAction = nil
  S.stopReason = nil
  S.phase = reason or "Stopped"
  Store.flushIfDue(true)
  say("`4" .. S.phase)
  overlay("`4" .. S.phase)
  refreshUI()
end

while true do
  if updateIdentity() then
    Store.loadProfile(S.userID)
    UIApp.syncFromCfg()
    say("`2Loaded JSON profile for UserID " .. S.userID)
  end

  if S.reqScanTel then
    S.reqScanTel = false
    local tx, ty = scanNearestTelephone(Cfg.Mode == "gems" and Cfg.MaxTelDist or nil)
    if tx then S.telX, S.telY = tx, ty end
    refreshUI()
  end

  if S.reqStart then
    S.reqStart = false
    if not S.running then
      if not inWorld() then
        say("`4Join a world first.")
      else
        local okStart = true
        if Cfg.Mode == "gems" then
          local tx, ty = scanNearestTelephone(Cfg.MaxTelDist)
          if not tx then okStart = false else S.telX, S.telY = tx, ty end
        elseif Cfg.Mode == "tax_gtoken" or Cfg.Mode == "tax_pgems_uws" then
          local tx, ty = scanNearestTelephone(nil)
          if tx then S.telX, S.telY = tx, ty end
          if Cfg.Mode == "tax_gtoken" and not tx then okStart = false end
        end
        if okStart then
          S.running = true
          S.actionCount = 0
          S.pendingAction = nil
          S.stopReason = nil
          S.lastActionAt = -1e9
          S.phase = "Running (" .. Cfg.Mode .. ")"
          say("`2Started Converter: " .. (MODE_LABELS[MODE_INDEX[Cfg.Mode] or 1] or Cfg.Mode))
          if Cfg.Mode == "pgems_uws" or Cfg.Mode == "tax_pgems_uws" then
            say("`6Wrench Princess to begin.")
          end
          overlay("`2Converter started")
          refreshUI()
        end
      end
    end
  end

  if S.reqStop then
    S.reqStop = false
    if S.running then
      stopWithReason("Stopped by user")
    end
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

  if S.stopReason and S.running then
    stopWithReason(S.stopReason)
  end

  if S.running and inWorld() then
    local t = nowMs()
    if Cfg.Mode == "gems" then
      if (t - S.lastActionAt) >= Cfg.GemsDelayMs then
        S.lastActionAt = t
        local gems = getGems(true)
        if gems >= 22000000 then
          SendPacket(2, "action|dialog_return\ndialog_name|telephone\nnum|53785|\nx|" ..
            S.telX .. "|\ny|" .. S.telY .. "|\nbuttonClicked|bglconvert2")
          S.actionCount = S.actionCount + 1
        elseif gems >= 220000 then
          SendPacket(2, "action|dialog_return\ndialog_name|telephone\nnum|53785|\nx|" ..
            S.telX .. "|\ny|" .. S.telY .. "|\nbuttonClicked|dlconvert")
          S.actionCount = S.actionCount + 1
        else
          stopWithReason("Not enough gems")
        end
        if S.running then
          if invCount(242, true) >= 100 then
            rawPkt({ type = 10, value = 242 })
            sleepWait(Cfg.GemsDelayMs, true)
          end
          if invCount(1796, true) >= 100 then
            SendPacket(2, "action|dialog_return\ndialog_name|telephone\nnum|53785|\nx|" ..
              S.telX .. "|\ny|" .. S.telY .. "|\nbuttonClicked|bglconvert")
            sleepWait(Cfg.GemsDelayMs, true)
          end
          if invCount(7188, true) >= 100 then
            SendPacket(2, "action|dialog_return\ndialog_name|info_box\nbuttonClicked|make_bgl")
            sleepWait(Cfg.GemsDelayMs, true)
          end
        end
      end
    elseif Cfg.Mode == "tax_gtoken" then
      if (t - S.lastActionAt) >= Cfg.TaxDelayMs then
        S.lastActionAt = t
        for _ = 1, 2 do
          rawPkt({ type = 10, value = 1486 })
          if not sleepWait(Cfg.TaxDelayMs, true) then break end
        end
        if S.running then
          SendPacket(2, "action|dialog_return\ndialog_name|telephone\nnum|12345|\nx|" ..
            S.telX .. "|\ny|" .. S.telY .. "|\nbuttonClicked|tax_to_gtoken")
          S.actionCount = S.actionCount + 1
        end
      end
    elseif Cfg.Mode == "pgems_uws" or Cfg.Mode == "tax_pgems_uws" then
      if S.pendingAction then
        local act = S.pendingAction
        S.pendingAction = nil
        if act == "CHECK_DROP_AND_BUY" then
          checkDropUws()
          sendPgemsToUws()
        elseif act == "BUY_UWS" then
          sendPgemsToUws()
        elseif act == "TAX_TO_PGEMS" then
          sendTaxToPgems()
        end
        sleepWait(Cfg.TaxDelayMs, true)
      end
    elseif Cfg.Mode == "activity" then
      if (t - S.lastActionAt) >= Cfg.ActivityDelayMs then
        S.lastActionAt = t
        SendPacket(2, "action|dialog_return\ndialog_name|activity_purchase\noffer|" .. Cfg.ActivityOffer .. "|")
        S.actionCount = S.actionCount + 1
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

-- =============================================================================
-- Modage CGT by Hyenavia (Auto /modage + Lock Position + Auto-Reconnect)
-- Platform : CreativeGrowtopia | Lua 5.4 API v1.55 Preview | UI.Window
-- Author   : Hyenavia
-- Storage  : Per-account JSON via LoadTextFile / SaveTextFile / DeleteTextFile
--            Prefix "modage_" keeps files isolated when launched from a Loader.
-- =============================================================================

local APP = {
  name    = "Modage CGT",
  author  = "Hyenavia",
  version = "1.55 Preview",
  prefix  = "modage_",
}

local WIN = "modage_hyenavia_cgt"

local Cfg = {
  ModageMinutes = 60,
  CooldownMs    = 1500,
  ChatTrigger   = "!reset",
  OnRecovering  = true,
  OnMalpractice = true,
  OnChatTrigger = true,
  HideSpam      = true,
  HideHealed    = true,

  LockPos       = false,
  AutoReconnect = true,
  LockWorld     = "",
  LockX         = 0,
  LockY         = 0,
  WalkDelay     = 150,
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

local S = {
  userID        = "0",
  loadedUID     = "",
  name          = "Unknown",
  profileLabel  = "memory",
  dirtySaveAt   = nil,

  running       = false,
  phase         = "Idle",
  sessionWorld  = "",
  pickingLock   = false,

  pendingReason = nil,
  lastTrigger   = "None",
  lastSentAt    = -1e9,
  sentCount     = 0,

  joinReq       = false,
  wasInWorld    = false,
  reconnTry     = 0,
  kickTimes     = {},
  lastJoin      = -1e9,
  lastLockChk   = -1e9,
  lastUI        = 0,

  reqStart      = false,
  reqStop       = false,
  reqRunNow     = false,
  reqSave       = false,
  reqReload     = false,
  reqSaveDef    = false,
  reqReset      = false,
}

local Cache = {
  worldT = -1e9, world = nil,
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
  pcall(LogToConsole, "`9[Modage]`0 " .. text)
  local clean = stripColors(text)
  if clean ~= "" then
    pcall(Log, "[Modage CGT] " .. clean)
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

local function normalizeCfg()
  Cfg.ModageMinutes = clamp(toint(Cfg.ModageMinutes), 1, 1440)
  Cfg.CooldownMs    = clamp(toint(Cfg.CooldownMs), 200, 30000)
  Cfg.ChatTrigger   = tostring(Cfg.ChatTrigger or "!reset"):gsub("^%s+", ""):gsub("%s+$", "")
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
  if force or nowMs() >= S.dirtySaveAt then
    Store.saveProfile(true)
  end
end

-- =============================================================================
-- HOOKS (Lightweight - NO Sleep / File I/O / MakeRequest / RunThread)
-- =============================================================================
local function onVariant(var)
  if not S.running then return false end
  local ev, v1, v2 = var[0], var[1], var[2]

  if ev == "OnConsoleMessage" and type(v1) == "string" then
    local low = v1:lower()
    if Cfg.OnRecovering and v1:find("You are recovering", 1, true) then
      S.pendingReason = "recovering"
    end
    if Cfg.OnMalpractice and v1:find("not allowed to perform surgery", 1, true) then
      S.pendingReason = "malpractice"
    end
    if Cfg.AutoReconnect then
      if v1:find("Where would you like to go", 1, true) then
        S.joinReq = true
      elseif low:find("you have been kicked", 1, true) or low:find("connection lost", 1, true) then
        S.kickTimes[#S.kickTimes + 1] = nowSec()
        S.joinReq = true
      end
    end
    if Cfg.HideSpam and v1:find("Spam detected!", 1, true) then
      return true
    end
  elseif ev == "OnTalkBubble" and type(v2) == "string" then
    if Cfg.HideHealed and v2:find("You are healed", 1, true) then
      return true
    end
    if Cfg.OnChatTrigger and Cfg.ChatTrigger ~= "" and v2:find(Cfg.ChatTrigger, 1, true) then
      S.pendingReason = "trigger"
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

local function onWorldChanged(current, _previous)
  Cache.worldT = -1e9
  if (not current or current == "") and S.running and Cfg.AutoReconnect then
    S.joinReq = true
  end
end

-- =============================================================================
-- GUI (UI.Window - 2 Tabs: Modage | Position & Profile)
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
  pcall(UI.Set, "ui_live", { text = string.format("%s | %s | Count: %d | Last: %s", S.phase, wn, S.sentCount, S.lastTrigger) })
  pcall(UI.Set, "ui_lock_xy", { text = string.format("Lock : (%d, %d)", Cfg.LockX, Cfg.LockY) })
  pcall(UI.Set, "ui_profile_info", { text = "File: " .. S.profileLabel })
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

  UI.Window(WIN, { title = APP.name .. " by " .. APP.author .. " (v1.55)", width = 370, height = 415 })

  UI.Text("ui_meta", { parent = WIN, text = S.name .. " (" .. S.userID .. ") | STOPPED" })
  UI.Text("ui_live", { parent = WIN, text = "Idle | Lobby | Count: 0 | Last: None" })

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
  UI.Button("b_run_now", { parent = WIN, text = "Run Now" })
  Buttons["b_run_now"] = function() S.reqRunNow = true end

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

  if UI.BeginTabBar("modage_tabs", { parent = WIN }) then
    -- Tab 1: Modage
    if UI.BeginTabItem("tab_modage", { text = "Modage" }) then
      field("ModageMinutes", "Modage Minutes", "int")
      field("CooldownMs",    "Cooldown (ms)", "int")
      field("ChatTrigger",   "Chat Trigger", "str")
      UI.Separator(nid("sep"))
      check("OnRecovering",  "Auto on Recovering")
      check("OnMalpractice", "Auto on Malpractice")
      check("OnChatTrigger", "Auto on Chat Trigger")
      check("HideSpam",      "Hide \"Spam detected!\"")
      check("HideHealed",    "Hide \"You are healed\"")
      UI.EndTabItem()
    end

    -- Tab 2: Position & Profile
    if UI.BeginTabItem("tab_pos", { text = "Position & Profile" }) then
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
  elseif b.kind == "int" then
    local n = tonumber(val)
    if n then
      Cfg[b.key] = math.floor(n)
    end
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
-- BOOTSTRAP & MAIN LOOP
-- =============================================================================
updateIdentity()
Store.loadProfile(S.userID)
say("`2" .. APP.name .. " v" .. APP.version .. " - Made by " .. APP.author .. " [" .. S.profileLabel .. "]")
UIApp.build()

Script.On("OnVariant", "modage_var", onVariant)
Script.On("OnSendPacketRaw", "modage_raw", onRaw)
Script.On("OnWorldChanged", "modage_world", onWorldChanged)
Script.On("OnUI", "modage_ui", onUI)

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
      S.pendingReason = nil
      S.joinReq = false
      S.reconnTry = 0
      S.kickTimes = {}
      local w = worldInfo(true)
      if w and w.name then
        S.sessionWorld = w.name:upper()
        S.wasInWorld = true
      else
        S.wasInWorld = false
      end
      S.phase = "Active"
      say("`2Started (/modage " .. Cfg.ModageMinutes .. " | trigger: " .. Cfg.ChatTrigger .. ")")
      overlay("`2Modage CGT started")
      refreshUI()
    end
  end

  if S.reqStop then
    S.reqStop = false
    if S.running then
      S.running = false
      S.pendingReason = nil
      S.joinReq = false
      Store.flushIfDue(true)
      pcall(EditToggle, "Ghost Fly", false)
      S.phase = "Stopped"
      say("`4Stopped")
      overlay("`4Modage CGT stopped")
      refreshUI()
    end
  end

  if S.reqRunNow then
    S.reqRunNow = false
    S.pendingReason = "manual"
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
        S.phase = "Active"
        say("`2Reconnected to " .. targetWorld)
        if Cfg.LockPos and (Cfg.LockX > 0 or Cfg.LockY > 0) then
          moveToLockPos(Cfg.LockX, Cfg.LockY)
        end
      end
    elseif inWorld() then
      S.wasInWorld = true
    end
  end

  -- Lock Position check
  if S.running and Cfg.LockPos and inWorld() and (Cfg.LockX > 0 or Cfg.LockY > 0) then
    local t = nowMs()
    if (t - S.lastLockChk) >= 1200 then
      S.lastLockChk = t
      local cx, cy = myPos()
      if cx and (cx ~= Cfg.LockX or cy ~= Cfg.LockY) then
        S.phase = "Returning Lock"
        moveToLockPos(Cfg.LockX, Cfg.LockY)
        if S.running then S.phase = "Active" end
      end
    end
  end

  -- Execute pending /modage
  if S.pendingReason then
    local t = nowMs()
    if (t - S.lastSentAt) >= Cfg.CooldownMs then
      local reason = S.pendingReason
      S.pendingReason = nil
      S.lastSentAt = t
      S.sentCount = S.sentCount + 1
      S.lastTrigger = reason
      SendPacket(2, "action|input\n|text|/modage " .. tostring(Cfg.ModageMinutes))
      say("`2/modage " .. Cfg.ModageMinutes .. " `7(" .. reason .. " #" .. S.sentCount .. ")")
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

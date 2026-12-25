-- =============================================================================
-- Hyenavia Script Loader v2.0 (Single-Window)
-- Platform : CreativeGrowtopia | Lua 5.4 API v1.55 Preview | UI.Window
-- Author   : Hyenavia
-- Source   : raw.githubusercontent.com (MANIFEST_URL hidden from UI)
-- =============================================================================

local MANIFEST_URL = "https://raw.githubusercontent.com/hyenavia/cgt-scripts/main/manifest.json"

local LOADER = {
  name    = "Hyenavia Loader",
  version = "2.0",
  author  = "Hyenavia",
}

local META_FILE     = "loader_meta"
local MANIFEST_FILE = "loader_manifest"
local MAX_LUA_BYTES = 1048576 -- RunThread source limit (1 MiB)
local WIN           = "hyenavia_loader_cgt"

local HAS_STORAGE   = (type(LoadTextFile) == "function"
                   and type(SaveTextFile) == "function"
                   and type(DeleteTextFile) == "function")
local HAS_SHA256    = (type(Sha256) == "function")
local HAS_RUNTHREAD = (type(RunThread) == "function")

-- =============================================================================
-- HELPERS
-- =============================================================================
local function say(msg)
  local text = tostring(msg)
  pcall(LogToConsole, "`9[Loader]`0 " .. text)
  local clean = text:gsub("`.", "")
  pcall(Log, "[Hyenavia Loader] " .. clean)
end

local function overlay(msg)
  pcall(SendVariantList, { [0] = "OnTextOverlay", [1] = tostring(msg) })
end

local function sanitizeSlug(slug)
  local clean = tostring(slug or "script"):lower():gsub("[^a-z0-9_%-]", "_")
  if clean == "" then clean = "script" end
  return clean:sub(1, 64)
end

local function cacheKey(slug)
  return "loader_cache_" .. sanitizeSlug(slug)
end

local function encodeUrlSpaces(url)
  return (tostring(url or ""):gsub(" ", "%%20"))
end

local function urlBaseDir(url)
  return tostring(url or ""):match("^(https?://.*/)") or ""
end

local function displayPath(url)
  local raw = tostring(url or "")
  local stripped = raw:gsub("^https?://raw%.githubusercontent%.com/[^/]+/[^/]+/[^/]+/", "")
  return (stripped:gsub("%%20", " "))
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

local function encodeVal(v, seen)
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
    local keys = {}
    for k in pairs(v) do
      if type(k) == "string" then
        keys[#keys + 1] = k
      end
    end
    table.sort(keys)
    local out = {}
    for i, k in ipairs(keys) do
      out[i] = jsonEscapeStr(k) .. ":" .. encodeVal(v[k], seen)
    end
    seen[v] = nil
    return "{" .. table.concat(out, ",") .. "}"
  end
  error("unsupported JSON type: " .. tv)
end

function Json.encode(value)
  return encodeVal(value, {})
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
-- STATE & STORAGE (Callback-Safe, Quota-Safe)
-- =============================================================================
local L = {
  scripts      = {},
  filtered     = {},
  selectedIdx  = 1,
  search       = "",
  status       = "Initializing...",
  progVal      = 0,
  progText     = "Idle",

  closeAfter   = true,
  offlineCache = true,
  lastSlug     = "",
  cacheMeta    = {}, -- [slug] = { hash = "...", bytes = 0 }

  reqRefresh   = false,
  reqLaunch    = false,
  reqClear     = false,
  reqSaveMeta  = false,
  done         = false,
}

local Store = {}

function Store.loadMeta()
  if not HAS_STORAGE then return end
  local raw = LoadTextFile(META_FILE)
  if not raw or raw == "" then return end
  local ok, data = Json.decode(raw)
  if not ok or type(data) ~= "table" then return end
  if type(data.closeAfter) == "boolean" then L.closeAfter = data.closeAfter end
  if type(data.offlineCache) == "boolean" then L.offlineCache = data.offlineCache end
  if type(data.lastSlug) == "string" then L.lastSlug = data.lastSlug end
  if type(data.cache) == "table" then
    local clean = {}
    for k, v in pairs(data.cache) do
      if type(k) == "string" and type(v) == "table" then
        clean[k] = {
          hash  = tostring(v.hash or ""),
          bytes = math.max(0, math.floor(tonumber(v.bytes) or 0)),
        }
      end
    end
    L.cacheMeta = clean
  end
end

function Store.saveMeta()
  if not HAS_STORAGE then return false end
  local payload = Json.encode({
    version      = 1,
    closeAfter   = L.closeAfter,
    offlineCache = L.offlineCache,
    lastSlug     = L.lastSlug,
    cache        = L.cacheMeta,
  })
  local ok = SaveTextFile(META_FILE, payload)
  return ok == true
end

function Store.cacheUsedKB()
  local total = 0
  for _, info in pairs(L.cacheMeta) do
    total = total + (tonumber(info.bytes) or 0)
  end
  return math.floor((total + 1023) / 1024)
end

function Store.isCached(slug)
  return L.cacheMeta[slug] ~= nil
end

function Store.saveScriptCache(slug, code)
  if not HAS_STORAGE or not L.offlineCache then return false end
  local h = HAS_SHA256 and Sha256(code) or ""
  local prev = L.cacheMeta[slug]
  if prev and h ~= "" and prev.hash == h and prev.bytes == #code then
    return false -- unchanged, skip redundant write
  end
  local ok, err = SaveTextFile(cacheKey(slug), code)
  if ok then
    L.cacheMeta[slug] = { hash = h, bytes = #code }
    Store.saveMeta()
    return true
  end
  say("`4Cache write failed (" .. slug .. "): " .. tostring(err))
  return false
end

function Store.clearCache()
  if not HAS_STORAGE then
    say("`4Storage API unavailable")
    return 0
  end
  local removed = 0
  for slug in pairs(L.cacheMeta) do
    local ok = pcall(DeleteTextFile, cacheKey(slug))
    if ok then removed = removed + 1 end
  end
  pcall(DeleteTextFile, MANIFEST_FILE)
  L.cacheMeta = {}
  Store.saveMeta()
  return removed
end

-- =============================================================================
-- HTTP & MANIFEST
-- =============================================================================
local function httpGet(url)
  if type(MakeRequest) ~= "function" then
    return nil, "MakeRequest API unavailable"
  end
  local safe = encodeUrlSpaces(url)
  local ts = (os and type(os.time) == "function") and tostring(os.time()) or "0"
  local sep = safe:find("?", 1, true) and "&" or "?"
  local fullUrl = safe .. sep .. "t=" .. ts
  local headers = { ["User-Agent"] = "Hyenavia-Loader" }
  local ok, r = pcall(MakeRequest, fullUrl, "GET", headers, "", 12000)
  if ok and type(r) == "table" and not r.error
      and (tonumber(r.status) or 0) >= 200 and (tonumber(r.status) or 0) < 300
      and type(r.content) == "string" and #r.content > 0 then
    return r.content, nil
  end
  if not ok then return nil, tostring(r) end
  if type(r) == "table" then
    return nil, "status=" .. tostring(r.status) .. " " .. tostring(r.errorMessage or ""):sub(1, 60)
  end
  return nil, "nil response"
end

local function isPlaceholderUrl(url)
  return url == "" or url:find("<USER>", 1, true) ~= nil or url:find("<REPO>", 1, true) ~= nil
end

local function resolveScriptUrl(item)
  if item.url ~= "" and item.url:match("^https?://") then
    return encodeUrlSpaces(item.url)
  end
  if item.file ~= "" then
    local base = urlBaseDir(MANIFEST_URL)
    if base ~= "" then
      return encodeUrlSpaces(base .. item.file:gsub("^/+", ""))
    end
  end
  return ""
end

local function matchesClient(clientField)
  if clientField == nil or clientField == "" then return true end
  local c = tostring(clientField):lower():gsub("%s+", "")
  return c == "all" or c == "cgt"
end

local function parseManifest(raw)
  local ok, data = Json.decode(raw)
  if not ok or type(data) ~= "table" or type(data.scripts) ~= "table" then
    return nil, (not ok and tostring(data)) or "Invalid manifest.json format"
  end
  local out = {}
  for _, s in ipairs(data.scripts) do
    if type(s) == "table" and type(s.name) == "string" and s.name ~= "" and matchesClient(s.client) then
      out[#out + 1] = {
        slug = sanitizeSlug(s.slug or s.name),
        name = tostring(s.name),
        tag  = tostring(s.tag or "v1.0"),
        desc = tostring(s.desc or ""),
        url  = (type(s.url) == "string") and s.url or "",
        file = (type(s.file) == "string") and s.file or "",
      }
    end
  end
  return out, nil
end

local function rebuildFiltered(preferSlug)
  local q = tostring(L.search or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  local list = {}
  for _, s in ipairs(L.scripts) do
    if q == ""
        or s.name:lower():find(q, 1, true)
        or s.tag:lower():find(q, 1, true)
        or s.desc:lower():find(q, 1, true) then
      list[#list + 1] = s
    end
  end
  L.filtered = list
  if preferSlug and preferSlug ~= "" then
    for i, s in ipairs(L.filtered) do
      if s.slug == preferSlug then
        L.selectedIdx = i
        return
      end
    end
  end
  if L.selectedIdx < 1 or L.selectedIdx > #L.filtered then
    L.selectedIdx = 1
  end
end

-- =============================================================================
-- UI (Single-Window UI.Window - Zero Tabs, Hidden MANIFEST_URL)
-- =============================================================================
local function setProgress(val, text)
  L.progVal  = val
  L.progText = text
  pcall(UI.Set, "hl_prog", { value = val, text = text })
end

local function refreshUI()
  local items = {}
  for _, s in ipairs(L.filtered) do
    items[#items + 1] = s.name .. " [" .. s.tag .. "]"
  end
  if #items == 0 then
    items[1] = "(No matching scripts)"
  end
  pcall(UI.Set, "hl_status", { text = "Status: " .. L.status })
  pcall(UI.Set, "hl_combo", { items = table.concat(items, "|"), value = math.max(1, L.selectedIdx) })
  pcall(UI.Set, "hl_prog", { value = L.progVal, text = L.progText })

  local sel = L.filtered[L.selectedIdx]
  if sel then
    local path = displayPath(resolveScriptUrl(sel))
    local cacheLabel = Store.isCached(sel.slug) and "Cached" or "Remote"
    pcall(UI.Set, "hl_desc", { text = (sel.desc ~= "" and sel.desc) or "Ready to launch." })
    pcall(UI.Set, "hl_meta", { text = "File: " .. (path ~= "" and path or "-") .. " | Cache: " .. cacheLabel .. " (" .. Store.cacheUsedKB() .. "/1024 KiB)" })
  else
    pcall(UI.Set, "hl_desc", { text = "No CGT script available." })
    pcall(UI.Set, "hl_meta", { text = "File: - | Cache: " .. Store.cacheUsedKB() .. "/1024 KiB" })
  end
end

local function buildUI()
  UI.Clear()
  UI.Window(WIN, {
    title  = LOADER.name .. " - CGT v" .. LOADER.version .. " (v1.55)",
    width  = 410,
    height = 275,
  })
  UI.Text("hl_status", { parent = WIN, text = "Status: " .. L.status })
  UI.Separator("hl_sep1", { parent = WIN })
  UI.Input("hl_search", { parent = WIN, text = "Search", value = L.search })
  UI.Combo("hl_combo", { parent = WIN, text = "Script", items = "(Loading...)", value = 1 })
  UI.Text("hl_desc", { parent = WIN, text = "Syncing manifest..." })
  UI.Text("hl_meta", { parent = WIN, text = "File: - | Cache: " .. Store.cacheUsedKB() .. "/1024 KiB" })
  UI.Progress("hl_prog", { parent = WIN, value = 0, text = "Idle" })
  UI.Button("hl_launch", { parent = WIN, text = "Launch Script" })
  UI.SameLine("hl_sl1", { parent = WIN })
  UI.Button("hl_refresh", { parent = WIN, text = "Refresh" })
  UI.SameLine("hl_sl2", { parent = WIN })
  UI.Button("hl_clear", { parent = WIN, text = "Clear Cache" })
  UI.Checkbox("hl_close", { parent = WIN, text = "Close after launch", value = L.closeAfter })
  UI.SameLine("hl_sl3", { parent = WIN })
  UI.Checkbox("hl_cache", { parent = WIN, text = "Offline Cache", value = L.offlineCache })
  UI.Separator("hl_sep2", { parent = WIN })
  UI.Text("hl_credit", { parent = WIN, text = "Made by " .. LOADER.author .. " | v1.55 RunThread" })
end

-- Callback MUST stay lightweight: no HTTP, RunThread, Sleep, or file I/O
local function onUI(id, event, value)
  if event == "close" then return end
  if id == "hl_search" then
    local snap = UI.Get("hl_search")
    L.search = tostring((snap and snap.value) or value or "")
    rebuildFiltered()
    refreshUI()
  elseif id == "hl_combo" then
    local snap = UI.Get("hl_combo")
    local idx = math.floor(tonumber((snap and snap.value) or value) or 1)
    L.selectedIdx = math.max(1, math.min(idx, math.max(1, #L.filtered)))
    refreshUI()
  elseif id == "hl_close" then
    local snap = UI.Get("hl_close")
    local v = (snap and snap.value ~= nil) and snap.value or value
    L.closeAfter = (v == true or v == 1 or v == "1" or v == "true")
    L.reqSaveMeta = true
  elseif id == "hl_cache" then
    local snap = UI.Get("hl_cache")
    local v = (snap and snap.value ~= nil) and snap.value or value
    L.offlineCache = (v == true or v == 1 or v == "1" or v == "true")
    L.reqSaveMeta = true
  elseif id == "hl_refresh" and event == "click" then
    L.reqRefresh = true
  elseif id == "hl_launch" and event == "click" then
    L.reqLaunch = true
  elseif id == "hl_clear" and event == "click" then
    L.reqClear = true
  end
end

-- =============================================================================
-- ACTIONS
-- =============================================================================
local function fetchManifest()
  if isPlaceholderUrl(MANIFEST_URL) then
    if HAS_STORAGE then
      local cached = LoadTextFile(MANIFEST_FILE)
      if cached and cached ~= "" then
        local list = parseManifest(cached)
        if list and #list > 0 then
          L.scripts = list
          rebuildFiltered(L.lastSlug)
          L.status = "Cached (" .. #L.scripts .. ") - edit MANIFEST_URL"
          setProgress(0, "Idle")
          refreshUI()
          return true
        end
      end
    end
    L.status = "Edit MANIFEST_URL in script"
    setProgress(0, "Setup required")
    refreshUI()
    say("`eSet MANIFEST_URL at the top of - Hyenavia Loader CGT.lua")
    return false
  end

  L.status = "Refreshing manifest..."
  setProgress(0.4, "Fetching manifest.json...")
  refreshUI()

  local body, err = httpGet(MANIFEST_URL)
  if body then
    local list, perr = parseManifest(body)
    if list then
      L.scripts = list
      rebuildFiltered(L.lastSlug)
      if HAS_STORAGE and L.offlineCache then
        pcall(SaveTextFile, MANIFEST_FILE, body)
      end
      L.status = "Synced (" .. #L.scripts .. " scripts)"
      setProgress(0, "Idle")
      refreshUI()
      return true
    end
    say("`4manifest.json error: " .. tostring(perr))
    L.status = "Invalid manifest.json"
    setProgress(0, "Manifest error")
    refreshUI()
    return false
  end

  say("`4Manifest fetch failed: " .. tostring(err))
  if HAS_STORAGE then
    local cached = LoadTextFile(MANIFEST_FILE)
    if cached and cached ~= "" then
      local list = parseManifest(cached)
      if list and #list > 0 then
        L.scripts = list
        rebuildFiltered(L.lastSlug)
        L.status = "Offline cache (" .. #L.scripts .. " scripts)"
        setProgress(0, "Offline mode")
        refreshUI()
        return true
      end
    end
  end

  L.status = "Fetch failed"
  setProgress(0, "Error")
  refreshUI()
  return false
end

local function launchSelected()
  if not HAS_RUNTHREAD then
    L.status = "RunThread API unavailable"
    setProgress(0, "Need v1.55")
    refreshUI()
    say("`4RunThread unavailable (requires CGT v1.55+)")
    return false
  end

  local item = L.filtered[L.selectedIdx]
  if not item then
    L.status = "No script selected"
    refreshUI()
    return false
  end

  local scriptUrl = resolveScriptUrl(item)
  if scriptUrl == "" then
    L.status = "Missing script URL"
    setProgress(0, "Invalid entry")
    refreshUI()
    say("`4No url/file defined for " .. item.name)
    return false
  end

  L.status = "Fetching " .. item.name .. "..."
  setProgress(0.45, "1/2 Fetching .lua...")
  refreshUI()

  local code, err = httpGet(scriptUrl)
  local fromCache = false

  if code and #code > 0 then
    if #code > MAX_LUA_BYTES then
      L.status = "Script exceeds 1 MiB limit"
      setProgress(0, "Too large")
      refreshUI()
      say("`4" .. item.name .. " is " .. #code .. " bytes (max 1 MiB for RunThread)")
      return false
    end
    Store.saveScriptCache(item.slug, code)
  else
    if err then say("`4Download failed (" .. item.name .. "): " .. tostring(err)) end
    local cached = HAS_STORAGE and LoadTextFile(cacheKey(item.slug)) or nil
    if cached and #cached > 0 and #cached <= MAX_LUA_BYTES then
      code = cached
      fromCache = true
      say("`eUsing cached copy of " .. item.name)
    else
      L.status = "Download failed"
      setProgress(0, "Failed")
      overlay("`4Failed to load " .. item.name)
      refreshUI()
      return false
    end
  end

  local label = item.name:sub(1, 80)
  local queued, qerr = RunThread(code, label)
  if not queued then
    say("`4Launch failed (" .. item.name .. "): " .. tostring(qerr))
    L.status = "Launch failed"
    setProgress(0, "Error")
    refreshUI()
    return false
  end

  L.lastSlug = item.slug
  Store.saveMeta()
  L.status = "Launched " .. item.name .. (fromCache and " (cache)" or "")
  setProgress(1.0, "2/2 RunThread launched!")
  refreshUI()
  say("`2Launched " .. item.name .. (fromCache and " (cached)" or " (latest)"))
  overlay("`2Launched " .. item.name)

  if L.closeAfter then
    Sleep(350)
    L.done = true
    pcall(Script.Off, "OnUI", "hl_ui")
    pcall(UI.Remove, WIN)
    pcall(KillMe)
  end
  return true
end

-- =============================================================================
-- BOOTSTRAP
-- =============================================================================
Store.loadMeta()
say("`2" .. LOADER.name .. " v" .. LOADER.version .. " - Made by " .. LOADER.author)
buildUI()
Script.On("OnUI", "hl_ui", onUI)
L.reqRefresh = true
Sleep(50)

while not L.done do
  if L.reqSaveMeta then
    L.reqSaveMeta = false
    Store.saveMeta()
  end
  if L.reqRefresh then
    L.reqRefresh = false
    fetchManifest()
  end
  if L.reqClear then
    L.reqClear = false
    local count = Store.clearCache()
    L.status = "Cleared " .. count .. " cached file(s)"
    setProgress(0, "Cache cleared")
    refreshUI()
    say("`eCleared " .. count .. " cached file(s)")
  end
  if L.reqLaunch then
    L.reqLaunch = false
    if launchSelected() and L.done then
      break
    end
  end
  Sleep(150)
end

-- rex-worker.lua - a long-running `rex [-S HOST] do rex-worker.lua` that
-- rex-prefix.ahk feeds one command per line on stdin:
--
--   <action>[ key=value ...]<TAB><pane title>
--
-- Starting rex.exe for every key press costs ~0.1s locally and ~0.3s on a
-- remote host, and quick presses ran in parallel and out of order. One worker
-- per host keeps its connection open and runs commands in order (~5ms local,
-- ~20ms remote).
--
-- The Windows app doesn't expose which session or tab it is showing, so the
-- pane title from its window title picks the pane (see resolve()). The
-- action then runs on that pane, so it acts on the tab the app is showing.
--
-- Nothing is printed: AHK never reads stdout, and a full pipe would block.
-- Errors go to %TEMP%\rex-worker.log (or $TMPDIR).

local LOG = (os.getenv("TEMP") or os.getenv("TMPDIR") or "/tmp") .. "/rex-worker.log"

local function log(msg)
  local f = io.open(LOG, "a")
  if f then
    f:write(os.date("%H:%M:%S "), tostring(msg), "\n")
    f:close()
  end
end

local attached = {}
local last_sid

local function sessions()
  local list = (rex.call("session.list") or {}).sessions or {}
  for _, s in ipairs(list) do
    if not attached[s.session_id] then
      rex.session.attach{ session_id = s.session_id }
      attached[s.session_id] = true
    end
  end
  return list
end

local function block_title(sid, block_id)
  local t = rex.call("com.superlogical.terminal.title", {
    session_id = sid, block_id = block_id,
  })
  return t and t.title
end

-- The app switches tabs locally, so the tab it shows is often not the
-- server's active window. Match the title against the focused pane of every
-- tab in every session. Returns the session and the pane the app is showing.
-- rex-prefix.ahk sends the pane's ID instead of its title when it could get
-- one from the app. Find the session that holds it.
local block_session = {}
local function session_of(block_id)
  local sid = block_session[block_id]
  if sid then return sid end
  for _, s in ipairs(sessions()) do
    local blocks = (rex.session.list_blocks{ session_id = s.session_id } or {}).blocks or {}
    for _, b in ipairs(blocks) do
      block_session[b.block_id] = s.session_id
    end
  end
  return block_session[block_id]
end

local last_block
local function resolve(title)
  if title:match("^block:") then
    local sid = session_of(title)
    if sid then return sid, title end
    log("no session holds " .. title .. "; using last session")
    return last_sid, nil
  end
  -- Fast path: the pane matched last time still has this title.
  if last_sid and last_block and block_title(last_sid, last_block) == title then
    return last_sid, last_block
  end

  local matches = {}
  for _, s in ipairs(sessions()) do
    local view = rex.session.view{ session_id = s.session_id }
    for _, w in ipairs(view and view.windows or {}) do
      if w.focused_block_id and block_title(s.session_id, w.focused_block_id) == title then
        matches[#matches + 1] = {
          sid = s.session_id, block = w.focused_block_id,
          active = w.window_id == view.active_window_id,
        }
      end
    end
  end
  if #matches == 0 then
    log("no pane titled " .. string.format("%q", title) .. "; using last session")
    return last_sid, nil
  end
  if #matches == 1 then return matches[1].sid, matches[1].block end
  -- Several panes share the title (eg. "nvim"): prefer the last session,
  -- then a server-active tab.
  for _, m in ipairs(matches) do
    if m.sid == last_sid then return m.sid, m.block end
  end
  for _, m in ipairs(matches) do
    if m.active then return m.sid, m.block end
  end
  return matches[1].sid, matches[1].block
end

-- "srv_split direction=right" -> "srv_split", { direction = "right" }
local function parse(spec)
  local name, args = nil, nil
  for word in spec:gmatch("%S+") do
    if not name then
      name = word
    else
      local k, v = word:match("^([^=]+)=(.*)$")
      if k then
        args = args or {}
        args[k] = tonumber(v) or v
      end
    end
  end
  return name, args
end

local function handle(line)
  local spec, title = line:match("^([^\t]*)\t?(.*)$")
  local action, args = parse(spec or "")
  if not action then return end
  local sid, block = resolve(title)
  if not sid then error("no session to act on", 0) end
  last_sid, last_block = sid, block
  local _, err = rex.call("client.action", {
    action = action, args = args, session_id = sid, block_id = block,
    origin = "key",
  })
  if err then log(action .. ": " .. tostring(err)) end
end

sessions()
while true do
  local line = io.read("*l")
  if not line then break end
  local ok, err = pcall(handle, line)
  if not ok then
    log("error: " .. tostring(err))
    -- If the connection is gone, exit so AHK starts a fresh worker.
    local ok_call, status = pcall(rex.call, "server.status")
    if not (ok_call and status) then
      log("connection lost, exiting")
      rex.stop(1)
    end
  end
end

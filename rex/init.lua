-- ~/.config/rex/init.lua
--
-- tmux-flavoured Rex config: pane focus / swap / resize, single-chord bindings,
-- floating layers, and a tmux passthrough toggle.
--
-- Reload after editing:  rex config reload

local shell = "com.superlogical.terminal.shell"

-- Ctrl+Q/E: false wraps within this session; true uses Rex's tab navigation
-- across sessions in sidebar mode. Cmd+Shift+N (Alt+Shift+N on Windows)
-- toggles and saves it.
local TAB_NAV_ACROSS_SESSIONS = true

-- Rex now loads init.lua on Windows too, so keep the complete keymap here
-- rather than delegating Windows bindings and prefix sequences to AutoHotkey.
local IS_WINDOWS = package.config:sub(1, 1) == "\\"

-- Platform-specific single-chord helper (avoids GlazeWM conflicts on both OSes).
local function chord(mac_key, win_key)
  return IS_WINDOWS and win_key or mac_key
end

-- == tmux passthrough ========================================================
-- Rex and tmux want the same keys (Ctrl+Space above all, plus C-hjkl,
-- C-S-hjkl, M-C-hjkl, C-f). A Rex prefix is a key *sequence*, and a sequence
-- consumes its first key, so Rex has to stop binding Ctrl+Space entirely for
-- tmux to receive it.
--
-- Rex cannot bind or unbind at runtime, but the server can reload the config,
-- so a toggle edits this file and asks for a reload. While passthrough is on
-- this file installs no bindings at all, so every key reaches the focused
-- terminal. No key mode is used, so the app's "pending keys" indicator never
-- appears.
--
-- The state is the marker line just below. It has to live in THIS file rather
-- than a side file: a reload whose config hash is unchanged is ignored by
-- clients - they keep their cached keymap - so the toggle must change the file
-- to make clients re-fetch.
--
--   Ctrl+Shift+Space   toggle tmux passthrough
-- tmux-mode: off
local CONFIG_DIR = IS_WINDOWS
  and ((os.getenv("APPDATA") or ".") .. "\\rex")
  or ((os.getenv("XDG_CONFIG_HOME") or ((os.getenv("HOME") or ".") .. "/.config")) .. "/rex")
local CONFIG_PATH = CONFIG_DIR .. (IS_WINDOWS and "\\" or "/") .. "init.lua"
-- Resolve rex from the server's PATH. The previous macOS app-bundle path made
-- the fzf picker fail on the WSL server that owns these terminal blocks.
local REX_BIN = os.getenv("REX_BIN") or "rex"

-- NixOS systemd services run rex with a minimal PATH that omits system and
-- user profiles. Prepend standard + Nix + macOS Rex locations for Unix helpers,
-- and point rex at /run/rex when the NixOS system daemon socket is present.
local UNIX_PATH_PREFIX = table.concat({
  'export PATH="/run/current-system/sw/bin:/etc/profiles/per-user/${USER:-$(id -un)}/bin:${HOME:-}/.nix-profile/bin:/opt/homebrew/bin:/usr/local/bin:/Applications/Rex Beta.app/Contents/Helpers/Rex Server.rex/Contents/MacOS:$PATH"',
  '[ -z "${REX_RUNTIME_DIR:-}" ] && [ -S /run/rex/server.sock ] && export REX_RUNTIME_DIR=/run/rex',
  '',
}, "\n")

local function shell_command(script, ...)
  local command = { "/bin/sh", "-c", UNIX_PATH_PREFIX .. script }
  for i = 1, select("#", ...) do command[#command + 1] = select(i, ...) end
  return command
end

-- Actions can run on one machine (e.g. the Windows client's local server)
-- while spawning terminal blocks on a remote Unix server (macOS / NixOS).
-- Only a Windows server has a local windows_peer / named_pipe client.
local function target_is_windows()
  local clients = (rex.call("client.list") or {}).clients or {}
  for _, c in ipairs(clients) do
    if c.principal and (c.principal.kind == "windows_peer" or c.principal.transport == "named_pipe") then
      return true
    end
  end
  return false
end

local function temp_path(name)
  if IS_WINDOWS then
    local dir = (os.getenv("TEMP") or os.getenv("TMP") or "."):gsub("\\$", "")
    return dir .. "\\" .. name
  end
  local dir = (os.getenv("TMPDIR") or "/tmp"):gsub("/$", "")
  return dir .. "/" .. name
end

-- Reload after the action returns: reloading while an action runs cancels it.
local function reload_config_async()
  if IS_WINDOWS then
    rex.exec{
      "powershell.exe", "-NoProfile", "-WindowStyle", "Hidden", "-Command",
      'Start-Process -WindowStyle Hidden -FilePath powershell.exe -ArgumentList @("-NoProfile","-Command","Start-Sleep -Milliseconds 500; rex config reload")',
    }
  else
    rex.exec(shell_command('(sleep 0.5; "$0" config reload) >/dev/null 2>&1 &', REX_BIN))
  end
end

local function config_source()
  local f = io.open(CONFIG_PATH)
  if not f then return "" end
  local src = f:read("*a")
  f:close()
  return src
end

local tmux_mode = config_source():match("\n%-%- tmux%-mode: (%a+)") == "on"

-- Install a binding unless tmux passthrough is on.
local function rb(...)
  if not tmux_mode then rex.bind(...) end
end

-- The app's one in-app popup is the "pending keys" overlay it draws while a
-- key MODE is active (this is the box that appeared for the old tmux mode).
-- Shown for the new state on both Ctrl+Shift+Space (toggle) and Ctrl+Shift+T
-- (status only), then dismissed after ~2s by a helper process. Its position
-- follows the app's Settings > Notifications > "Notification position".
--
-- A mode only exists once it has a binding, so it must list at least one row.
-- Bind the same key that opens the popup, so that row doubles as "press again
-- to dismiss" - and in particular there is no Escape row.
-- The box is shown while passthrough is on and goes away when it is turned
-- off, so there is nothing to schedule and no helper process (and no banner).
--
-- Escape has to be bound, or the app's built-in "Escape leaves the mode" would
-- drop the box the first time you press Escape in tmux. It is bound to
-- *forwarding*, so Escape still reaches tmux. A mode needs at least one
-- binding, so that single row is the unavoidable price of a box that stays.
rex.mode("tmux-on")
rex.bind("tmux-on/escape", "client.key.forward")

-- Show the box while passthrough is on; leave it when passthrough goes off.
local function show_status(ctx, on)
  if ctx.origin ~= "key" and ctx.origin ~= "palette" then return end
  rex.client.queue("client.mode.exit_all")
  if on then
    rex.client.queue("client.mode.enter", { name = "tmux-on" })
  end
end

rex.action{
  name  = "tmux_passthrough_toggle",
  title = "Toggle tmux Passthrough",
  run = function(ctx)
    local src = config_source()
    src = src:gsub("%-%- tmux%-mode: %a+",
                   "-- tmux-mode: " .. (tmux_mode and "off" or "on"), 1)
    local f = io.open(CONFIG_PATH, "w")
    f:write(src)
    f:close()
    -- Show the popup for the state we just switched to, then dismiss it.
    show_status(ctx, not tmux_mode)
    -- Reload after the action returns: reloading while it runs cancels it.
    reload_config_async()
  end,
}

-- Always bound, so it works in both states.
rex.bind("ctrl+shift+space", "tmux_passthrough_toggle")

-- == ALL-CAPS session / tab names ============================================
-- The config can't hear rename events, so a long-lived `rex do` script
-- (upper-labels.lua) re-labels renamed sessions/tabs in upper case. Start it
-- once in the background; the pgrep guard keeps reloads from stacking copies.
local UPPER_SCRIPT = CONFIG_DIR .. (IS_WINDOWS and "\\" or "/") .. "upper-labels.lua"
if not IS_WINDOWS then
  rex.exec(shell_command(
    'pgrep -f "upper-labels.lua" >/dev/null || (nohup "$0" do "$1" --all >/tmp/rex-upper-labels.log 2>&1 &)',
    REX_BIN, UPPER_SCRIPT))
end

-- == Helpers =================================================================

local function active_window(view)
  for _, w in ipairs(view.windows or {}) do
    if w.window_id == view.active_window_id then return w end
  end
end

-- The tab holding the action's pane. The Windows app switches tabs locally,
-- so the server's active window can be a different tab from the one shown.
local function ctx_window(ctx, view)
  if ctx.block_id then
    for _, w in ipairs(view.windows or {}) do
      for _, layer in ipairs(w.layers or {}) do
        for _, b in ipairs(layer.blocks or {}) do
          if b.block_id == ctx.block_id then return w end
        end
      end
    end
  end
  return active_window(view)
end

-- Apply the local Ghostty-style palette to the focused Rex terminal. The
-- action is also available from Rex's command palette, which avoids relying
-- on a prefix sequence while testing key bindings.
rex.action{
  name = "apply_usgc_polyminimal_theme",
  title = "Apply USGC Polyminimal Theme",
  category = "Appearance",
  run = function(ctx)
    local block_id = ctx.block_id
    if not block_id then
      local window = active_window(rex.session.view{})
      block_id = window and window.focused_block_id
    end
    if not block_id then return end
    rex.block.call("com.superlogical.terminal", "set_theme", {
      block_id = block_id,
      theme = {
        background = "#050505",
        foreground = "#DDDDDD",
        cursor = "#74acdf",
        scheme = "dark",
        palette = {
          "0=#000000", "1=#EC8FB0", "2=#00FFAA", "3=#f6b40e",
          "4=#74acdf", "5=#CDC1FF", "6=#7E86B4", "7=#DDDDDD",
          "8=#403833", "9=#E8838F", "10=#00FFAA", "11=#FFD166",
          "12=#7AA2FF", "13=#AD99FF", "14=#7E86B4", "15=#A8A8A8",
        },
      },
    })
  end,
}
rb("ctrl+alt+y", "apply_usgc_polyminimal_theme")

rex.action{
  name = "apply_cafe_mate_theme",
  title = "Apply Cafe-Mate Theme",
  category = "Appearance",
  run = function(ctx)
    local block_id = ctx.block_id
    if not block_id then
      local window = active_window(rex.session.view{})
      block_id = window and window.focused_block_id
    end
    if not block_id then return end
    rex.block.call("com.superlogical.terminal", "set_theme", {
      block_id = block_id,
      theme = {
        background = "#14100D",
        foreground = "#EAE0D5",
        cursor = "#CFA078",
        scheme = "dark",
        palette = {
          "0=#1F1915", "1=#B57260", "2=#A8947E", "3=#D9A870",
          "4=#CFA078", "5=#B8967A", "6=#B39B86", "7=#EAE0D5",
          "8=#786557", "9=#C98876", "10=#BFB09C", "11=#E6BD8E",
          "12=#DFB692", "13=#CCA98B", "14=#CBB6A3", "15=#F7F1EA",
        },
      },
    })
  end,
}

-- Rectangles are stored on layout leaves, not in layer.blocks. Rex currently
-- reports them as {x, y, w, h} arrays (older views used named fields).
local function layout_blocks(node, blocks)
  if not node then return end
  if node.split then
    layout_blocks(node.split.before, blocks)
    layout_blocks(node.split.after, blocks)
  elseif node.block_id and node.rect then
    local r = node.rect
    blocks[#blocks + 1] = {
      block_id = node.block_id,
      rect = { x = r.x or r[1], y = r.y or r[2],
               w = r.w or r[3], h = r.h or r[4] },
    }
  end
end

local function center(r) return r.x + r.w / 2, r.y + r.h / 2 end

-- Nearest block in `dir` that overlaps `me` on the perpendicular axis.
local function neighbor_in(blocks, me, dir)
  local mx, my = center(me.rect)
  local best, best_d
  for _, b in ipairs(blocks) do
    if b.block_id ~= me.block_id then
      local bx, by = center(b.rect)
      local ahead =
        (dir == "left"  and bx < mx) or
        (dir == "right" and bx > mx) or
        (dir == "up"    and by < my) or
        (dir == "down"  and by > my)
      if ahead then
        local overlap
        if dir == "left" or dir == "right" then
          overlap = math.min(me.rect.y + me.rect.h, b.rect.y + b.rect.h)
                  - math.max(me.rect.y, b.rect.y)
        else
          overlap = math.min(me.rect.x + me.rect.w, b.rect.x + b.rect.w)
                  - math.max(me.rect.x, b.rect.x)
        end
        if overlap > 0 then
          local d
          if dir == "left" then d = mx - bx
          elseif dir == "right" then d = bx - mx
          elseif dir == "up" then d = my - by
          else d = by - my end
          if not best_d or d < best_d then best_d, best = d, b end
        end
      end
    end
  end
  return best
end

-- == Pane focus (tmux: bind -n C-h/j/k/l select-pane) ========================

-- Native pane.focus only considers geometry: in A/B | C it can choose A
-- when moving left from C even if we arrived from B. Remember which pane we
-- entered from for each return direction, across config reloads as well.
local FOCUS_STATE = IS_WINDOWS
  and (os.getenv("APPDATA") or ".") .. "\\rex\\pane-focus-state.tsv"
  or (os.getenv("HOME") or ".") .. "/.config/rex/pane-focus-state.tsv"
local opposite = { left = "right", right = "left", up = "down", down = "up" }

local function load_focus_state()
  local state = {}
  local f = io.open(FOCUS_STATE, "r")
  if not f then return state end
  for line in f:lines() do
    local window, source, dir, target = line:match("^([^\t]+)\t([^\t]+)\t([^\t]+)\t([^\t]+)$")
    if window and opposite[dir] then
      state[window] = state[window] or {}
      state[window][source] = state[window][source] or {}
      state[window][source][dir] = target
    end
  end
  f:close()
  return state
end

local function save_focus_state(state)
  local tmp = FOCUS_STATE .. ".tmp"
  local f, err = io.open(tmp, "w")
  if not f then error(err, 0) end
  for window, panes in pairs(state) do
    for source, directions in pairs(panes) do
      for dir, target in pairs(directions) do
        f:write(window, "\t", source, "\t", dir, "\t", target, "\n")
      end
    end
  end
  f:close()
  -- Windows rename won't replace an existing file.
  if IS_WINDOWS then os.remove(FOCUS_STATE) end
  local ok, rename_err = os.rename(tmp, FOCUS_STATE)
  if not ok then error(rename_err, 0) end
end

local function in_direction(from, to, dir)
  local fx, fy = center(from.rect)
  local tx, ty = center(to.rect)
  if dir == "left" or dir == "right" then
    return (dir == "left" and tx < fx or dir == "right" and tx > fx)
       and math.min(from.rect.y + from.rect.h, to.rect.y + to.rect.h)
         > math.max(from.rect.y, to.rect.y)
  end
  return (dir == "up" and ty < fy or dir == "down" and ty > fy)
     and math.min(from.rect.x + from.rect.w, to.rect.x + to.rect.w)
       > math.max(from.rect.x, to.rect.x)
end

local function define_focus(dir, key)
  local name = "focus_pane_" .. dir
  rex.action{
    name = name,
    title = "Focus Pane " .. dir,
    category = "Panes",
    repeats = true,
    run = function(ctx)
      local view = rex.session.view{}
      local win = ctx_window(ctx, view)
      if not win then return end
      local from = ctx.block_id or win.focused_block_id
      if not from then return end
      local block_list = {}
      local blocks = {}
      for _, layer in ipairs(win.layers or {}) do
        layout_blocks(layer.layout, block_list)
      end
      for _, b in ipairs(block_list) do blocks[b.block_id] = b end
      local state = load_focus_state()
      local panes = state[win.window_id] or {}
      local preferred = panes[from] and blocks[panes[from][dir]]
      local target
      if blocks[from] and preferred and in_direction(blocks[from], preferred, dir) then
        target = preferred
      elseif blocks[from] then
        target = neighbor_in(block_list, blocks[from], dir)
      end
      local result, err
      if target then
        result, err = rex.session.focus_block{ block_id = target.block_id }
      else
        result, err = rex.session.focus_direction{ direction = dir, wrap = false }
      end
      if err then error(err, 0) end
      local focused = target and target.block_id
      if not focused then
        local after = rex.session.view{}
        for _, w in ipairs(after.windows or {}) do
          if w.window_id == win.window_id then focused = w.focused_block_id; break end
        end
      end
      if focused and focused ~= from then
        panes[focused] = panes[focused] or {}
        panes[focused][opposite[dir]] = from
        state[win.window_id] = panes
        save_focus_state(state)
      end
    end,
  }
  rb(key, name)
end

define_focus("left", "ctrl+h")
define_focus("down", "ctrl+j")
define_focus("up", "ctrl+k")
define_focus("right", "ctrl+l")

-- Ctrl+; clears the terminal, the same key your tmux binds to `send-keys C-l`.
-- For a full wipe including scrollback, use the terminal.clear block method
-- instead (see below).
rb("ctrl+;", "pane.send_key", { key = "ctrl+l" })

-- == Pane resize (5px / 3px) ================================================
-- Windows GlazeWM binds alt+ctrl+h/j/k/l, so use ctrl+shift+arrows there.

rb(chord("ctrl+alt+h", "ctrl+shift+left"),  "pane.resize", { direction = "left",  amount = 5 })
rb(chord("ctrl+alt+j", "ctrl+shift+down"),  "pane.resize", { direction = "down",  amount = 5 })
rb(chord("ctrl+alt+k", "ctrl+shift+up"),    "pane.resize", { direction = "up",    amount = 5 })
rb(chord("ctrl+alt+l", "ctrl+shift+right"), "pane.resize", { direction = "right", amount = 5 })

rb("ctrl+shift+h", "pane.resize", { direction = "left",  amount = 3 })
rb("ctrl+shift+j", "pane.resize", { direction = "down",  amount = 3 })
rb("ctrl+shift+k", "pane.resize", { direction = "up",    amount = 3 })
rb("ctrl+shift+l", "pane.resize", { direction = "right", amount = 3 })

-- == Pane swap (tmux: prefix + h/j/k/l swap-pane.sh L/D/U/R) =================
-- Rex has no "swap with neighbour" primitive; find the neighbour from the
-- layout geometry, then call session.swap_blocks. Focus follows the pane.

local function define_swap(name, dir)
  rex.action{
    name     = name,
    title    = "Swap Pane " .. string.upper(string.sub(dir, 1, 1)) .. string.sub(dir, 2),
    category = "Panes",
    run = function(ctx)
      local view = rex.session.view{}
      local win = ctx_window(ctx, view)
      if not win then return end
      local from = ctx.block_id or win.focused_block_id
      local blocks = {}
      for _, layer in ipairs(win.layers or {}) do
        layout_blocks(layer.layout, blocks)
      end
      local me
      for _, b in ipairs(blocks) do
        if b.block_id == from then me = b; break end
      end
      if not me then return end
      local other = neighbor_in(blocks, me, dir)
      if not other then return end
      rex.session.swap_blocks{
        block_id       = me.block_id,
        other_block_id = other.block_id,
      }
    end,
  }
end

define_swap("swap_pane_left",  "left")
define_swap("swap_pane_right", "right")
define_swap("swap_pane_up",    "up")
define_swap("swap_pane_down",  "down")

rb(chord("cmd+alt+h", "alt+shift+h"), "swap_pane_left")
rb(chord("cmd+alt+j", "alt+shift+j"), "swap_pane_down")
rb(chord("cmd+alt+k", "alt+shift+k"), "swap_pane_up")
rb(chord("cmd+alt+l", "alt+shift+l"), "swap_pane_right")

-- == Splits, close, zoom, tabs (native single-chord bindings) =================

rb(chord("cmd+d",       "alt+d"),       "pane.split", { direction = "right" })
rb(chord("cmd+shift+d", "alt+shift+d"), "pane.split", { direction = "down" })

rb(chord("cmd+e",       "alt+e"),       "pane.zoom")
rb(chord("cmd+t",       "alt+t"),       "client.tab.new")
-- Switch between top tabs and the sidebar layout.
rb(chord("cmd+shift+t", "alt+shift+t"), "client.tab_style.toggle")
rb(chord("cmd+shift+]", "alt+shift+]"), "client.tab.next")
rb(chord("cmd+shift+[", "alt+shift+["), "client.tab.previous")

-- Ctrl+Q / Ctrl+E: previous / next tab, no prefix. These take the keys from
-- the shell (ctrl+e is end-of-line in most shells); use End or the arrow keys
-- there instead. tmux passthrough (rb) frees them again.
-- Rex's key-mode overlay provides an in-app status popup. Both modes stay
-- defined across reloads; Escape dismisses the popup without reaching the shell.
local TAB_SCOPE_SESSION = "tabs-current-session-only"
local TAB_SCOPE_ALL = "tabs-across-all-sessions"
for _, name in ipairs({ TAB_SCOPE_SESSION, TAB_SCOPE_ALL }) do
  rex.mode(name)
  rex.bind(name .. "/escape", "client.mode.exit")
end

-- Like tmux passthrough, save the toggle and reload after the action returns.
rex.action{
  name = "toggle_tab_navigation_scope",
  title = "Toggle Tab Navigation Across Sessions",
  category = "Tab",
  run = function()
    local src, count = config_source():gsub(
      "local TAB_NAV_ACROSS_SESSIONS = %a+",
      "local TAB_NAV_ACROSS_SESSIONS = " .. tostring(not TAB_NAV_ACROSS_SESSIONS),
      1
    )
    if count ~= 1 then error("Tab navigation setting not found", 0) end
    local f, err = io.open(CONFIG_PATH, "w")
    if not f then error(err, 0) end
    local ok, write_err = f:write(src)
    local closed, close_err = f:close()
    if not ok then error(write_err, 0) end
    if not closed then error(close_err, 0) end
    rex.client.queue("client.mode.exit_all")
    rex.client.queue("client.mode.enter", {
      name = TAB_NAV_ACROSS_SESSIONS and TAB_SCOPE_SESSION or TAB_SCOPE_ALL,
    })
    reload_config_async()
  end,
}
rb(chord("cmd+shift+n", "alt+shift+n"), "toggle_tab_navigation_scope")

-- Session-local actions are used unless TAB_NAV_ACROSS_SESSIONS is enabled.
for _, nav in ipairs({
  { key = "ctrl+q", name = "session_tab_previous", step = -1 },
  { key = "ctrl+e", name = "session_tab_next", step = 1 },
}) do
  rex.action{
    name = nav.name,
    title = nav.name == "session_tab_previous" and "Previous Tab in Session"
      or "Next Tab in Session",
    category = "Tab",
    repeats = true,
    run = function()
      local view, err = rex.session.view{}
      if err then error(err, 0) end
      local windows = view.windows or {}
      for i, window in ipairs(windows) do
        if window.window_id == view.active_window_id then
          local target = windows[(i - 1 + nav.step) % #windows + 1]
          rex.client.queue("session.select", {
            session_id = view.session_id,
            window_id = target.window_id,
          })
          return
        end
      end
    end,
  }
  local action = nav.name
  if TAB_NAV_ACROSS_SESSIONS then
    action = nav.step == -1 and "client.tab.previous" or "client.tab.next"
  end
  rb(nav.key, action)
end

-- Ctrl+1..9 jump straight to tab N (client.tab.goto is 1-based).
for i = 1, 9 do
  rb("ctrl+" .. i, "client.tab.goto", { index = i })
end

-- Nudge / rename tabs and sessions.
rb(chord("cmd+shift+,", "alt+shift+,"), "client.tab.move.backward")
rb(chord("cmd+shift+.", "alt+shift+."), "client.tab.move.forward")
rb(chord("cmd+r",       "alt+r"),       "client.tab.rename")
rb(chord("cmd+shift+r", "alt+shift+r"), "session.rename")

-- Fuzzy session picker in a floating terminal. fzf runs in the terminal so
-- it gets a real TTY. On Windows the AutoHotkey prefix invokes this action
-- through the server, not the Rex app, so key modes cannot intercept fzf's
-- Enter. The picker therefore selects the app client directly after fzf exits.
local PICKER_BLOCK  = "/tmp/rex-picker.block"
local PICKER_RESULT = "/tmp/rex-picker.result"

-- Pick the app that initiated the action, as something `rex -C` accepts on
-- ANY server. Actions for a remote session run on the app's local server, so
-- ctx.client_id is meaningless on the remote host; the app's label (e.g.
-- "MAXSDESKTOP") is the same everywhere, so prefer it over the ID.
local function picker_client(ctx, owner)
  local clients = (rex.call("client.list") or {}).clients or {}
  local function live_app(c)
    return c.connection_state ~= "lost" and c.info and c.info.kind == "app"
  end
  local function ref(c) return (c.info and c.info.label) or c.client_id end
  local source
  for _, c in ipairs(clients) do
    if c.client_id == ctx.client_id then source = c end
  end
  if source and live_app(source) then return ref(source) end
  -- A CLI caller: the app on the same machine.
  if source and source.principal and source.principal.node then
    for _, c in ipairs(clients) do
      if live_app(c) and c.principal and c.principal.node == source.principal.node then
        return ref(c)
      end
    end
  end
  for _, c in ipairs(clients) do
    if owner and c.client_id == owner and live_app(c) then return ref(c) end
  end
  -- This config runs locally on Windows, so the caller is the Windows app.
  if IS_WINDOWS then
    for _, c in ipairs(clients) do
      if live_app(c) and c.info.platform == "windows" then return ref(c) end
    end
  end
  local app
  for _, c in ipairs(clients) do
    if live_app(c) then
      if app then return nil end
      app = ref(c)
    end
  end
  return app
end

local function read_file(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

-- Type `data` into the focused terminal; true if that terminal is the picker.
local function picker_key(ctx, data)
  if ctx.block_id then
    rex.block.call("com.superlogical.terminal", "write",
      { block_id = ctx.block_id, data = data })
  end
  return ctx.block_id ~= nil and ctx.block_id == read_file(PICKER_BLOCK)
end

rex.action{
  name = "fzf_session_picker_enter",
  title = "Session Picker: Confirm",
  category = "Sessions",
  run = function(ctx)
    if not picker_key(ctx, "\r") then return end
    -- Wait (up to 3s) for the picker to write its result: a session ID, or
    -- "-" when there is nothing to switch to.
    local r = rex.exec(shell_command([=[
for i in $(seq 150); do [ -s "$0" ] && { cat "$0"; exit 0; }; sleep 0.02; done; exit 1
]=], PICKER_RESULT))
    os.remove(PICKER_BLOCK)
    rex.client.queue("client.mode.exit")
    local id = r and r.ok and r.stdout:gsub("%s+$", "") or ""
    if id ~= "" and id ~= "-" then
      rex.client.queue("session.select", { session_id = id })
    end
  end,
}

rex.action{
  name = "fzf_session_picker_cancel",
  title = "Session Picker: Cancel",
  category = "Sessions",
  run = function(ctx, args)
    if picker_key(ctx, args and args.data or "\27") then
      os.remove(PICKER_BLOCK)
      rex.client.queue("client.mode.exit")
    end
  end,
}

-- Always bound (not rb): without them the picker can't switch at all.
rex.bind("picker/enter",  "fzf_session_picker_enter")
rex.bind("picker/escape", "fzf_session_picker_cancel", { data = "\27" })
rex.bind("picker/ctrl+c", "fzf_session_picker_cancel", { data = "\3" })

rex.action{
  name = "fzf_session_picker",
  title = "Fuzzy Session Picker",
  category = "Sessions",
  run = function(ctx)
    local view = rex.session.view{}
    local win = ctx_window(ctx, view)
    if not win then return end
    local source_block = ctx.block_id or win.focused_block_id
    local owner
    if source_block then
      for _, layer in ipairs(win.layers or {}) do
        for _, b in ipairs(layer.blocks or {}) do
          if b.block_id == source_block then owner = b.owner; break end
        end
        if owner then break end
      end
    end
    local source_size = source_block and rex.block.call("com.superlogical.terminal", "size", {
      block_id = source_block,
    }) or {}

    local listed = rex.call("session.list") or {}
    local rows = {}
    for _, s in ipairs(listed.sessions or {}) do
      rows[#rows + 1] = (s.label or s.session_id) .. "\t" .. s.session_id
    end
    local list_text = table.concat(rows, "\n") .. (#rows > 0 and "\n" or "")

    local client = picker_client(ctx, owner)
    local command
    if target_is_windows() then
      local stamp = string.format("%d-%d", os.time(), math.random(1e6))
      local list_path = temp_path("rex-picker-list-" .. stamp .. ".tsv")
      local lf = assert(io.open(list_path, "wb"))
      lf:write(list_text)
      lf:close()

      local ps_path = temp_path("rex-picker-" .. stamp .. ".ps1")
      local ps_script = [=[
param([string]$ListPath, [string]$Client)
$ErrorActionPreference = 'Stop'
$extra = @("$env:LOCALAPPDATA\Superlogical\Rex", "$env:LOCALAPPDATA\Programs\Rex", 'C:\Program Files\fzf\bin')
$env:Path = (($extra + $env:Path) -join ';')
try {
  if (-not (Get-Command fzf -ErrorAction SilentlyContinue)) {
    Write-Host 'fzf is required (not found on Windows PATH).'
    Read-Host | Out-Null
    exit 1
  }
  $items = if (Test-Path -LiteralPath $ListPath) { Get-Content -LiteralPath $ListPath -Encoding UTF8 } else { @() }
  $fzfArgs = @(
    '--color=fg:#DDDDDD,hl:#CDC1FF',
    '--color=fg+:#CDC1FF,hl+:#CDC1FF',
    '--color=info:#898989,prompt:#CDC1FF,pointer:#CDC1FF',
    '--color=marker:#CDC1FF,spinner:#66A5AD,header:#EC8FB0',
    '--color=border:#403833',
    '--print-query',
    "--delimiter=`t",
    '--with-nth=1',
    '--prompt=Session> ',
    '--height=100%',
    '--layout=reverse'
  )
  $res = @($items | & fzf @fzfArgs)
  $code = $LASTEXITCODE
  if ($code -ne 0 -and $code -ne 1) { exit 0 }
  $query = if ($res.Count -ge 1) { $res[0] } else { '' }
  $selected = if ($res.Count -ge 2) { $res[1] } else { '' }
  if ($selected) {
    $id = ($selected -split "`t")[-1]
  } elseif ($query) {
    $name = $query.ToUpperInvariant()
    $created = (& rex new $name --json | Out-String | ConvertFrom-Json)
    $id = $created.session_id
  } else {
    exit 0
  }
  if ($Client) {
    & rex -C $Client do session.select "session_id=$id"
  } else {
    & rex do session.select "session_id=$id"
  }
  if ($LASTEXITCODE -ne 0) {
    Write-Host 'Rex could not switch sessions. Press Enter to close.'
    Read-Host | Out-Null
  }
} finally {
  Remove-Item -LiteralPath $ListPath -ErrorAction SilentlyContinue
  Remove-Item -LiteralPath $PSCommandPath -ErrorAction SilentlyContinue
}
]=]
      local pf = assert(io.open(ps_path, "wb"))
      pf:write(ps_script)
      pf:close()
      command = {
        "powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass",
        "-File", ps_path, list_path, client or "",
      }
    else
      local picker = [=[
set -eu
rex_bin="$0"
list="$1"
client="$2"
command -v fzf >/dev/null 2>&1 || { echo "fzf is required (not found on Rex server PATH)."; read -r _; exit 1; }
set +e
fzf_colors='--color=fg:#DDDDDD,hl:#CDC1FF --color=fg+:#CDC1FF,hl+:#CDC1FF --color=info:#898989,prompt:#CDC1FF,pointer:#CDC1FF --color=marker:#CDC1FF,spinner:#66A5AD,header:#EC8FB0 --color=border:#403833'
result=$(printf '%s' "$list" | fzf $fzf_colors --print-query --delimiter='\t' --with-nth=1 --prompt='Session> ' --height=100% --layout=reverse)
status=$?
set -e
# fzf returns 1 when the query has no match; that query becomes a new session.
[ "$status" -eq 0 ] || [ "$status" -eq 1 ] || exit 0
query=$(printf '%s\n' "$result" | sed -n '1p')
selected=$(printf '%s\n' "$result" | sed -n '2p')
if [ -n "$selected" ]; then
  id=${selected##*$(printf '\t')}
else
  [ -n "$query" ] || exit 0
  name=$(printf '%s' "$query" | tr '[:lower:]' '[:upper:]')
  created=$("$rex_bin" new "$name" --json)
  id=$(printf '%s' "$created" | jq -er '.session_id')
fi
if [ -z "$client" ]; then
  echo 'No connected Rex app client found. Press Enter to close.' >&2
  read -r _
elif ! "$rex_bin" -C "$client" do session.select session_id="$id"; then
  echo 'Rex could not switch sessions. Press Enter to close.' >&2
  read -r _
fi
]=]
      command = shell_command(picker, REX_BIN, list_text, client or "")
    end

    local result, err = rex.session.new_layer{
      window_id = win.window_id,
      bounds = { 0.15, 0.2, 0.7, 0.6 },
      focus = true,
      layout = rex.layout.block{
        flavor = shell,
        options = {
          command = command,
          exit = { on_completion = true },
        },
      },
    }
    if err then error(err, 0) end
    -- The Windows client sometimes does not send the floating layer's first
    -- resize until a key is pressed. Seed the PTY from the source pane so fzf
    -- never starts with its fallback 80-column width.
    local columns = math.floor((source_size.columns or 0) * 0.7)
    local rows = math.floor((source_size.rows or 0) * 0.6)
    if columns > 0 and rows > 0 then
      rex.block.call("com.superlogical.terminal", "resize", {
        block_id = result.block_ids[1], columns = columns, rows = rows,
      })
    end
  end,
}
rb(chord("cmd+shift+s", "alt+shift+s"), "fzf_session_picker")

-- == Reorder sessions ========================================================
-- These actions also appear in the command palette by title.
local function move_session_order(direction, ctx)
  local current = ctx.session_id
  local result, err = rex.call("session.list")
  if err then error(err, 0) end
  local sessions = result.sessions or {}
  local index
  for i, session in ipairs(sessions) do
    if session.session_id == current then index = i; break end
  end
  if not index then return end

  if direction == "up" and index > 1 then
    local _, move_err = rex.call("session.move", {
      session_id = current,
      before_session_id = sessions[index - 1].session_id,
    })
    if move_err then error(move_err, 0) end
  elseif direction == "down" and index < #sessions then
    local _, move_err = rex.call("session.move", {
      session_id = current,
      before_session_id = sessions[index + 2]
        and sessions[index + 2].session_id or nil,
    })
    if move_err then error(move_err, 0) end
  end
end

rex.action{
  name = "session_order_up",
  title = "Move Session Up",
  category = "Sessions",
  run = function(ctx) move_session_order("up", ctx) end,
}
rex.action{
  name = "session_order_down",
  title = "Move Session Down",
  category = "Sessions",
  run = function(ctx) move_session_order("down", ctx) end,
}
rb(chord("cmd+alt+u", "alt+shift+up"),   "session_order_up")
rb(chord("cmd+alt+d", "alt+shift+down"), "session_order_down")

-- == Close pane / tab, scrollback in nvim =====================================

rb(chord("cmd+shift+x", "alt+shift+x"), "pane.close")
rb(chord("cmd+shift+w", "alt+shift+w"), "client.tab.close")

-- The app's own Close command cascades: focused pane -> selected tab -> window.
rb(chord("cmd+w",       "alt+w"),       "client.close")

-- The app that should switch tabs: the client that ran the action when it is
-- an app (a key press or the palette), else the one app attached to the
-- session (e.g. when run with `rex do` from a terminal).
local function app_client(ctx, owner)
  -- The action's client ID can belong to another server. The source block's
  -- owner is identified on the server where the new terminal runs.
  if owner then return owner end
  if ctx.client_id then return ctx.client_id end
  local clients = (rex.session.list_clients{} or {}).clients or {}
  local only
  for _, c in ipairs(clients) do
    if c.info and c.info.kind == "app" then
      if c.client_id == ctx.client_id then return c.client_id end
      only = only == nil and c.client_id or false
    end
  end
  return only or nil
end

-- Capture scrollback on the target server (works locally and across Windows ->
-- macOS/NixOS remote hosts), open it in Neovim in a new tab, and focus that tab.
rex.action{
  name     = "scrollback_nvim",
  title    = "Open Pane Scrollback in Neovim",
  category = "Panes",
  run = function(ctx)
    local term = "com.superlogical.terminal"
    local view = rex.session.view{}
    local previous = ctx_window(ctx, view)
    local block_id = ctx.block_id or (previous and previous.focused_block_id)
    if not block_id then error("No source pane for scrollback", 0) end
    local owner
    if previous then
      for _, layer in ipairs(previous.layers or {}) do
        for _, b in ipairs(layer.blocks or {}) do
          if b.block_id == block_id then owner = b.owner; break end
        end
        if owner then break end
      end
    end

    local client = picker_client(ctx, owner) or app_client(ctx, owner)
    local target_idx = #(view.windows or {}) + 1
    local command
    if target_is_windows() then
      local out, fmt_err = rex.block.call(term, "format", {
        block_id = block_id, trim = true, unwrap = true,
      })
      if fmt_err then error(fmt_err, 0) end
      local path = temp_path(string.format("rex-scrollback-%d-%d.txt", os.time(), math.random(1e6)))
      local f = assert(io.open(path, "wb"))
      f:write(out and out.content or "")
      f:close()
      local wsl_path = path:gsub("^(%a):", function(d) return "/mnt/" .. d:lower() end):gsub("\\", "/")
      local win_script = [=[
file="$1" client="$2" idx="$3"
trap 'rm -f -- "$file"' EXIT
if [ -n "$client" ] && [ -n "$idx" ]; then
  (sleep 0.1; rex.exe -C "$client" do client.tab.goto index="$idx" >/dev/null 2>&1) &
fi
nvim + "$file"
]=]
      command = {
        "wsl.exe", "-e", "bash", "-lc", win_script,
        "scrollback", wsl_path, client or "", tostring(target_idx),
      }
    else
      local script = [=[
client="$1" rex_bin="$2" session="$3" prev="$4" source="$5"
file=$(mktemp "${TMPDIR:-/tmp}/rex-scrollback.XXXXXXXX") || exit 1
trap 'rm -f -- "$file"' EXIT
if ! "$rex_bin" capture -s "$session" -b "$source" --trim --unwrap > "$file"; then
  echo 'Scrollback capture failed. Press Enter to close.' >&2
  read -r _
  exit 1
fi
if [ -n "$client" ] && [ -n "${REX_BLOCK:-}" ]; then
  window=$("$rex_bin" block inspect -s "$session" "$REX_BLOCK" --json | jq -r '.block.window_id // empty')
  [ -n "$window" ] && "$rex_bin" -C "$client" do session.select session_id="$session" window_id="$window" >/dev/null 2>&1 &
fi
nvim + "$file"
[ -n "$client" ] && [ -n "$prev" ] && "$rex_bin" -C "$client" do session.select session_id="$session" window_id="$prev" >/dev/null 2>&1 || true
]=]
      command = shell_command(
        script, "scrollback", client or "", REX_BIN,
        view.session_id, previous and previous.window_id or "", block_id
      )
    end

    local win, new_err = rex.session.new_window{
      window_label = "Scrollback",
      focus = true,
      layout = rex.layout.block{
        flavor = term .. ".shell",
        options = {
          command = command,
          exit = { on_completion = true },
        },
      },
    }
    if new_err then error(new_err, 0) end
    if win and win.window_id then
      rex.session.focus_window{ window_id = win.window_id }
    end
  end,
}

rb(chord("cmd+alt+x", "alt+x"), "scrollback_nvim")

-- == Three columns (tmux: prefix 3) ==========================================

rex.action{
  name     = "three_columns",
  title    = "Three Columns (30/50/20)",
  category = "Panes",
  run = function(ctx)
    local anchor = ctx.block_id
    if not anchor then return end
    -- left 30% | right 70%
    local r = rex.session.new_split{
      anchor_block_id = anchor,
      direction       = "horizontal",
      side            = "after",
      ratio           = 0.3,
      layout          = rex.layout.block{ flavor = shell },
    }
    if r == nil then return end
    local mid = r.block_ids[1]
    -- middle 50% of the window = 0.5/0.7 of the 70% region; right gets 20%
    rex.session.new_split{
      anchor_block_id = mid,
      direction       = "horizontal",
      side            = "after",
      ratio           = 0.5 / 0.7,
      layout          = rex.layout.block{ flavor = shell },
    }
  end,
}

rb(chord("cmd+alt+3", "alt+3"), "three_columns")

-- == Floating shells =========================================================
-- Like the tmux popups: Ctrl+f belongs to the session, prefix+f to the tab.
-- Detaching hides a shell without killing its process or losing scrollback;
-- reattaching it via a split and floating it again restores the same block.
-- Rex blocks cannot move between sessions, so a server-wide popup isn't
-- possible with the current session API (prefix+Ctrl+f remains unbound).
local FLOAT_BOUNDS = { 0.1, 0.1, 0.8, 0.8 }

local function checked(result, err)
  if err then error(err, 0) end
  return result
end

-- Labels and distinct near-black backgrounds shown on floating shells.
local FLOAT_LABELS = { session = "Float (session)", tab = "Float (tab)" }
local FLOAT_BACKGROUNDS = { session = "#0F161D", tab = "#291B19" }

local function style_float(scope, block_id)
  rex.block.call("com.superlogical.terminal", "set_theme", {
    block_id = block_id,
    theme = { background = FLOAT_BACKGROUNDS[scope], scheme = "dark" },
  })
end

-- A terminal reports its current directory through OSC 7 as either a path or
-- a file URL. Shell creation accepts a path, so normalize the latter.
local function shell_cwd(block_id)
  if not block_id then return nil end
  local reported = rex.block.call("com.superlogical.terminal", "pwd", {
    block_id = block_id,
  }) or {}
  local cwd = reported.pwd
  if not cwd or cwd == "" then return nil end
  if cwd:match("^file://") then
    cwd = cwd:gsub("^file://[^/]*", "")
    cwd = cwd:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end)
  end
  return cwd
end

local function block_layer(view, block_id)
  for _, window in ipairs(view.windows or {}) do
    for _, layer in ipairs(window.layers or {}) do
      for _, block in ipairs(layer.blocks or {}) do
        if block.block_id == block_id then return window, layer end
      end
    end
  end
end

-- Which block is which float lives in a state file (a session_id or
-- window_id -> block_id) rather than in the label, so labels stay readable.
-- A hidden tab float is detached and has no window, so the label alone
-- couldn't tell tabs apart.
local FLOAT_STATE = FOCUS_STATE:gsub("pane%-focus%-state%.tsv$", "float-state.tsv")

local function load_float_state()
  local state = {}
  local f = io.open(FLOAT_STATE, "r")
  if not f then return state end
  for line in f:lines() do
    local key, block = line:match("^([^\t]+)\t([^\t]+)$")
    if key then state[key] = block end
  end
  f:close()
  return state
end

local function save_float_state(state)
  local f, err = io.open(FLOAT_STATE, "w")
  if not f then error(err, 0) end
  for key, block in pairs(state) do f:write(key, "\t", block, "\n") end
  f:close()
end

local function floating_shell(scope, ctx)
  local view = checked(rex.session.view{})
  local win = ctx_window(ctx, view)
  if not win then return end
  local key = scope == "tab" and win.window_id or view.session_id
  local label = FLOAT_LABELS[scope]
  -- Labels used before the state file existed; found once, then relabelled.
  local old_label = scope == "tab" and "rex.float.tab:" .. win.window_id
                                 or "rex.float.session"
  local state = load_float_state()
  local blocks = checked(rex.session.list_blocks{}).blocks or {}
  local target
  for _, b in ipairs(blocks) do
    if b.block_id == state[key] then target = b; break end
  end
  if not target then
    for _, b in ipairs(blocks) do
      if b.label == old_label then target = b; break end
    end
  end
  -- Forget floats of closed tabs and blocks that no longer exist.
  local alive = {}
  for _, b in ipairs(blocks) do alive[b.block_id] = true end
  for k, block in pairs(state) do
    if not alive[block] then state[k] = nil end
  end
  if target then
    state[key] = target.block_id
    save_float_state(state)
    if target.label ~= label then
      checked(rex.session.set_block_label{ block_id = target.block_id, label = label })
    end
  end

  if target then
    style_float(scope, target.block_id)
    local _, target_layer = block_layer(view, target.block_id)
    if target_layer and target_layer.state == "minimized" then
      checked(rex.session.set_layer_state{
        layer_id = target_layer.layer_id, state = "normal", focus = true,
      })
      return
    end
    if target.placement == "placed" then
      -- Hiding detaches the block; showing it later reuses the same shell and
      -- scrollback. (Minimizing the layer instead works on macOS, but the
      -- Windows app keeps drawing minimized layers.)
      if target.block_id == ctx.block_id or target.block_id == win.focused_block_id then
        checked(rex.session.detach_block{ block_id = target.block_id })
        return
      end
      if target.window_id == win.window_id then
        checked(rex.session.focus_block{ block_id = target.block_id })
        return
      end
      checked(rex.session.detach_block{ block_id = target.block_id })
    end
    -- move_block can place a detached block only in a split. Float it right
    -- afterwards; this leaves the tiled layout exactly as it was.
    local anchor
    for _, layer in ipairs(win.layers or {}) do
      if layer.kind == "tiled" and layer.blocks and layer.blocks[1] then
        anchor = layer.blocks[1].block_id
        break
      end
    end
    if not anchor then return end
    checked(rex.session.move_block{
      block_id = target.block_id, anchor_block_id = anchor,
    })
    checked(rex.session.float_block{
      block_id = target.block_id, bounds = FLOAT_BOUNDS,
    })
    checked(rex.session.focus_block{ block_id = target.block_id })
  else
    local source_block = ctx.block_id or win.focused_block_id
    local options = {}
    local cwd = shell_cwd(source_block)
    local bg = FLOAT_BACKGROUNDS[scope]
    -- Emit OSC 11 before exec'ing the login shell so clients that don't render
    -- server-side set_theme (e.g. rex-win32) still show the float background.
    if target_is_windows() then
      options.command = {
        "wsl.exe", "--cd", cwd or "~", "-e", "/bin/sh", "-c",
        'printf "\\033]11;%s\\007" "$1"; exec "${SHELL:-/bin/sh}" -l',
        "float", bg,
      }
    else
      if cwd then options.cwd = cwd end
      options.command = {
        "/bin/sh", "-c",
        'printf "\\033]11;%s\\007" "$1"; exec "${SHELL:-/bin/sh}" -l',
        "float", bg,
      }
    end
    local created = checked(rex.session.new_layer{
      window_id = win.window_id,
      bounds = FLOAT_BOUNDS,
      layout = rex.layout.block{
        flavor = shell,
        options = options,
      },
      focus = true,
    })
    checked(rex.session.set_block_label{
      block_id = created.block_ids[1], label = label,
    })
    style_float(scope, created.block_ids[1])
    state[key] = created.block_ids[1]
    save_float_state(state)
  end
end

rex.action{
  name = "floating_session_shell",
  title = "Toggle Session Floating Shell",
  category = "Panes",
  run = function(ctx) floating_shell("session", ctx) end,
}
rex.action{
  name = "floating_tab_shell",
  title = "Toggle Tab Floating Shell",
  category = "Panes",
  run = function(ctx) floating_shell("tab", ctx) end,
}
rb("ctrl+f", "floating_session_shell")
rb(chord("cmd+shift+f", "alt+shift+f"), "floating_tab_shell")

-- == Server-side equivalents (Windows app) ===================================
-- The Windows tester app doesn't run this file's key bindings, and ignores
-- client actions (client.tab.new, pane.split, ...) sent from outside it.
-- These actions do the same jobs through the server API, so they work from
-- `rex do` - which is how rex/rex-prefix.ahk drives the Ctrl+Space prefix.

local function srv_shell() return rex.layout.block{ flavor = shell } end

local function srv_action(name, title, run, args)
  rex.action{ name = name, title = title, category = "Server", run = run, args = args }
end

srv_action("srv_new_tab", "New Tab (Server)", function()
  checked(rex.session.new_window{ layout = srv_shell() })
end)

srv_action("srv_next_tab", "Next Tab (Server)", function()
  checked(rex.session.focus_next_window{ wrap = true })
end)

srv_action("srv_prev_tab", "Previous Tab (Server)", function()
  checked(rex.session.focus_previous_window{ wrap = true })
end)

srv_action("srv_goto_tab", "Go to Tab (Server)", function(_, args)
  local view = checked(rex.session.view{})
  local w = (view.windows or {})[args.index]
  if w then checked(rex.session.focus_window{ window_id = w.window_id }) end
end, { index = "integer" })

srv_action("srv_close_tab", "Close Tab (Server)", function()
  local view = checked(rex.session.view{})
  checked(rex.session.close_window{ window_id = view.active_window_id })
end)

srv_action("srv_split", "Split Pane (Server)", function(ctx, args)
  checked(rex.session.new_split{
    -- The Windows client can show a tab other than the server's active one.
    -- Split the block identified by rex-prefix.ahk, not that active tab.
    anchor_id = ctx.block_id,
    direction = args.direction == "down" and "vertical" or "horizontal",
    side = "after",
    layout = srv_shell(),
    focus = true,
  })
end, { direction = "string" })

srv_action("srv_zoom", "Zoom Pane (Server)", function()
  checked(rex.session.zoom_block{})
end)

srv_action("srv_close_pane", "Close Pane (Server)", function()
  local view = checked(rex.session.view{})
  checked(rex.call("block.close", {
    session_id = view.session_id, window_id = view.active_window_id,
  }))
end)

-- Portable scrollback_nvim: capture through the terminal block's format
-- method (no sh/rex/jq needed), write a temp file on the server's machine,
-- and open it with nvim there - via WSL on Windows. The tab closes on exit.
-- rex-prefix.ahk then shows the new (last) tab, since the Windows app
-- ignores session.select from the server.
srv_action("srv_scrollback_nvim", "Open Pane Scrollback in Neovim (Server)", function(ctx)
  local block_id = ctx.block_id
  if not block_id then
    local w = active_window(checked(rex.session.view{}))
    block_id = w and w.focused_block_id
  end
  if not block_id then error("No source pane for scrollback", 0) end
  local out = checked(rex.block.call("com.superlogical.terminal", "format", {
    block_id = block_id, trim = true, unwrap = true,
  }))
  local name = string.format("rex-scrollback-%d-%d.txt", os.time(), math.random(1e6))
  local path, command
  if IS_WINDOWS then
    local dir = os.getenv("TEMP") or os.getenv("TMP") or "."
    path = dir .. "\\" .. name
    local wsl_path = path:gsub("^(%a):", function(d) return "/mnt/" .. d:lower() end):gsub("\\", "/")
    command = { "wsl.exe", "-e", "bash", "-lc", 'nvim + "$1"; rm -f -- "$1"', "scrollback", wsl_path }
  else
    path = (os.getenv("TMPDIR") or "/tmp"):gsub("/$", "") .. "/" .. name
    command = shell_command('nvim + "$1"; rm -f -- "$1"', "scrollback", path)
  end
  local f = assert(io.open(path, "wb"))
  f:write(out.content or "")
  f:close()
  checked(rex.session.new_window{
    window_label = "Scrollback",
    layout = rex.layout.block{
      flavor = shell,
      options = {
        command = command,
        exit = { on_completion = true },
      },
    },
  })
end)

-- Move the focused pane to another tab (tmux join-pane / break-pane).
-- args.to: a tab number, "next" or "prev". Past the last tab - a number
-- beyond the count, or "next" from the last tab - the pane gets a new tab
-- of its own. Returns the destination tab's 1-based index and the tab count,
-- so rex-prefix.ahk can switch the app to it (the server can't change which
-- tab the Windows app shows).
srv_action("srv_move_pane", "Move Pane to Tab (Server)", function(ctx, args)
  local view = checked(rex.session.view{})
  local windows = view.windows or {}
  local block_id = ctx.block_id
  if not block_id then
    local w = active_window(view)
    block_id = w and w.focused_block_id
  end
  if not block_id then return end
  -- The tab holding the pane (normally the active one).
  local cur
  for i, w in ipairs(windows) do
    for _, layer in ipairs(w.layers or {}) do
      for _, b in ipairs(layer.blocks or {}) do
        if b.block_id == block_id then cur = i end
      end
    end
  end
  if not cur then return end
  local to = args.to
  local target_i = to == "next" and cur + 1 or to == "prev" and cur - 1 or tonumber(to)
  if not target_i or target_i < 1 or target_i == cur then return end

  local target = windows[target_i]
  if target then
    checked(rex.session.move_block{ block_id = block_id, anchor_block_id = target.focused_block_id })
  else
    -- No such tab: there is no API to put an existing pane in a new window,
    -- so open one with a placeholder shell, move the pane beside it, and
    -- close the placeholder.
    local created = checked(rex.session.new_window{ layout = srv_shell(), focus = false })
    local placeholder = created.block_ids[1]
    checked(rex.session.move_block{ block_id = block_id, anchor_block_id = placeholder })
    checked(rex.call("block.close", { session_id = view.session_id, block_id = placeholder }))
  end

  -- Indices shift if the source tab closed (it held only this pane).
  local after = checked(rex.session.view{})
  for i, w in ipairs(after.windows or {}) do
    for _, layer in ipairs(w.layers or {}) do
      for _, b in ipairs(layer.blocks or {}) do
        if b.block_id == block_id then
          return { index = i, count = #after.windows }
        end
      end
    end
  end
end, { to = "any" })

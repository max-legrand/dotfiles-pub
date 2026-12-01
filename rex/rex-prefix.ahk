; rex-prefix.ahk - tmux-style Ctrl+Space prefix for the Rex Windows app.
;
; The Windows app (rex-native 0.1.1) doesn't run init.lua's key bindings, so:
;   - single-key shortcuts live in the app's own config.ini [keybinds]
;   - this script handles the Ctrl+Space prefix. For the app's own actions it
;     presses the app's native shortcut (instant); for actions that only exist
;     in init.lua it runs `rex.exe do <action>` in the background.
;
;   Ctrl+Space, <key>    run the prefix action for <key> (Ctrl may stay held)
;   Ctrl+Space, m, <1-9|n|p>  move the focused pane to that tab (new tab past the end)
;   Ctrl+Space, Space    send a literal Ctrl+Space to the terminal
;   Ctrl+Space, Esc      cancel
;   Ctrl+Shift+Space     toggle tmux passthrough (Ctrl+Space goes to tmux)
;   Ctrl+F               floating session shell (init.lua action)
;   Ctrl+H/J/K/L         focus pane (init.lua focus_pane_* actions)
;
; Only these exact key combos are taken; every other key reaches the app.
; Requires AutoHotkey v2. Only active while a Rex window is focused.

#Requires AutoHotkey v2.0
#SingleInstance Force

; #SingleInstance only covers one file path, so a copy started from somewhere
; else (e.g. the dotfiles repo) would run alongside and every key would fire
; twice. Run only from %AppData%\rex: started elsewhere, deploy this script and
; its helpers there, start that copy, and exit.
INSTALLED := EnvGet("APPDATA") "\rex\rex-prefix.ahk"
if (A_ScriptFullPath != INSTALLED) {
  DirCreate(EnvGet("APPDATA") "\rex")
  FileCopy(A_ScriptFullPath, INSTALLED, true)
  for helper in ["rex-run.lua", "rex-worker.lua"]
    if FileExist(A_ScriptDir "\" helper)
      FileCopy(A_ScriptDir "\" helper, EnvGet("APPDATA") "\rex\" helper, true)
  Run('"' A_AhkPath '" "' INSTALLED '"')
  ExitApp
}

; Globals first: hotkeys are live as soon as the script loads, so anything
; they touch must exist before the rest of this file runs.
REX := EnvGet("LOCALAPPDATA") "\Programs\Rex\rex.exe"
RUN_LUA := EnvGet("APPDATA") "\rex\rex-run.lua"
WORKER_LUA := EnvGet("APPDATA") "\rex\rex-worker.lua"
LOG_FILE := EnvGet("TEMP") "\rex-prefix.log"
global Passthrough := false
global Workers := Map()   ; host -> long-running rex-worker.lua (see Worker())

; Second key -> ["send", keys] (an app shortcut from config.ini, "^" = Ctrl,
; "+" = Shift, "!" = Alt) or ["do", "action args"] (an init.lua action).
; "do_last" waits for the action, then shows the last tab (tab_select_last,
; Ctrl+Shift+9): the server can't change which tab the app is showing.
; Case-sensitive: "T" is Shift+T. Shifted punctuation is the character typed.
PREFIX := Map(
  "t", ["send", "^+t"],                ; tab_new
  "c", ["send", "^+t"],
  "n", ["send", "^e"],                 ; tab_next
  "p", ["send", "^q"],                 ; tab_prev
  "v", ["send", "^d"],                 ; pane_split:right
  "%", ["send", "^d"],
  "s", ["send", "^+d"],               ; pane_split:down
  '"', ["send", "^+d"],
  "z", ["send", "^+{Enter}"],          ; pane_maximize_toggle
  "X", ["send", "^+w"],                ; pane_close
  "w", ["send", "^+w"],
  "&", ["do", "srv_close_tab"],
  "r", ["send", "{F2}"],               ; tab_rename_prompt
  "R", ["send", "+{F2}"],              ; session_rename_prompt (config.ini: shift+f2)
  "S", ["do", "fzf_session_picker"],  ; floating fzf session picker
  "T", ["send", "^+s"],                ; tab_style_toggle
  "<", ["send", "^+{PgUp}"],           ; tab_move_backward
  ">", ["send", "^+{PgDn}"],           ; tab_move_forward
  "h", ["do", "swap_pane_left"],
  "j", ["do", "swap_pane_down"],
  "k", ["do", "swap_pane_up"],
  "l", ["do", "swap_pane_right"],
  "m", ["move"],                       ; then 1-9 / n / p: move pane to tab
  "x", ["do_last", "srv_scrollback_nvim"],  ; opens a new tab, then show it
  "3", ["do", "three_columns"],
  "f", ["do", "floating_tab_shell"],
  "u", ["do", "session_order_up"],
  "d", ["do", "session_order_down"],
  "Y", ["do", "apply_usgc_polyminimal_theme"],
)

WriteLog(msg) {
  FileAppend(FormatTime(, "HH:mm:ss") " " msg "`n", LOG_FILE)
}


; The window title is "<pane title> - Rex" locally and
; "<pane title> - Rex (<host url>)" when the app is on a remote host.
; The pane title tells the server-side code which session is being shown.
RexTarget(&pane, &host) {
  title := WinGetTitle("A"), pane := "", host := ""
  if RegExMatch(title, "^(.*) - Rex(?: \((.+)\))?$", &m) {
    pane := m[1]
    host := m[2]
  }
}

RexExe(host) => '"' REX '"' (host != "" ? ' -S "' host '"' : "")

; One long-running rex-worker.lua per host, fed one command per line. It
; keeps its connection open and runs commands in order, so a key press costs
; ~5ms (local) or ~20ms (remote) instead of starting rex.exe each time.
; Workers share a hidden console so no window flashes; a dead worker
; (server restart, lost connection) is replaced on the next key press.
EnsureConsole() {
  static ready := false
  if !ready {
    DllCall("AllocConsole")
    DllCall("ShowWindow", "ptr", DllCall("GetConsoleWindow", "ptr"), "int", 0)
    ready := true
  }
}

Worker(host) {
  if Workers.Has(host) && Workers[host].Status = 0
    return Workers[host]
  EnsureConsole()
  WriteLog("starting worker for " (host != "" ? host : "local"))
  w := ComObject("WScript.Shell").Exec(RexExe(host) ' do "' WORKER_LUA '"')
  Workers[host] := w
  return w
}

; The pane the app is showing, via its own Copy Pane ID (pane_copy_id, bound
; to Ctrl+Alt+Shift+F12 in config.ini). The window title only gives the
; pane's title, which panes in several sessions can share. The clipboard is
; restored afterwards. Returns "" if the app doesn't answer in time.
FocusedBlock() {
  saved := ClipboardAll()
  A_Clipboard := ""
  Send("^!+{F12}")
  id := ClipWait(0.5) ? A_Clipboard : ""
  A_Clipboard := saved
  return (id ~= "^block:") ? id : ""
}

; exact: identify the pane by its ID rather than its title (slower; used for
; actions that open something in the current tab).
RexDo(action, exact := false) {
  RexTarget(&pane, &host)
  if exact {
    block := FocusedBlock()
    if (block != "")
      pane := block
  }
  RexSend(host, action "`t" pane)
}

RexSend(host, line) {
  WriteLog("do " StrReplace(line, "`t", " | ") " | " (host != "" ? host : "local"))
  try {
    Worker(host).StdIn.WriteLine(line)
  } catch as e {
    ; The worker died between the status check and the write: retry once
    ; with a fresh one.
    WriteLog("worker write failed (" e.Message "), restarting")
    Workers.Delete(host)
    Worker(host).StdIn.WriteLine(line)
  }
}

; Used when the next step must wait for the action (scrollback, then show
; its new tab): a one-shot rex.exe running rex-run.lua.
RexDoWait(action) {
  RexTarget(&pane, &host)
  cmd := RexExe(host) ' do "' RUN_LUA '" "title=' StrReplace(pane, '"', '\"') '" action=' action
  WriteLog("do (wait) " cmd)
  RunWait(cmd, , "Hide")
}

; Like RexDoWait, but returns what rex.exe printed (the action's result).
RexDoOutput(action) {
  RexTarget(&pane, &host)
  cmd := RexExe(host) ' do "' RUN_LUA '" "title=' StrReplace(pane, '"', '\"') '" action=' action
  EnsureConsole()
  out := ComObject("WScript.Shell").Exec(cmd).StdOut.ReadAll()
  WriteLog("do (output) " action " -> " out)
  return out
}

; Ctrl+Space m <1-9 | n | p>: move the focused pane to that tab (a number past
; the last tab, or n from the last tab, makes a new tab), then show the tab -
; the server can't switch the app's tab, so press tab_select (Ctrl+<n>).
RexMovePane() {
  ToolTip("Rex ▸ move pane to tab: 1-9 / n / p", 10, 10)
  KeyWait("Ctrl")   ; Ctrl+digit types nothing, so let go of Ctrl first
  ih := InputHook("L1 T3", "{Escape}")
  ih.Start()
  ih.Wait()
  ToolTip()
  key := ih.Input
  if (key ~= "^[1-9]$")
    to := key
  else if (key = "n")
    to := "next"
  else if (key = "p")
    to := "prev"
  else
    return
  out := RexDoOutput("srv_move_pane to=" to)
  if RegExMatch(out, '"index":(\d+)', &m) {
    idx := Integer(m[1])
    KeyWait("Shift")
    Send(idx <= 9 ? "^" idx : "^+9")   ; tab_select:N / tab_select_last
  }
}

IsRex() => WinActive("ahk_exe rex.exe")

#HotIf IsRex()
^+Space:: {
  global Passthrough := !Passthrough
  ToolTip(Passthrough ? "tmux passthrough ON" : "tmux passthrough off", 10, 10)
  SetTimer(() => ToolTip(), -1500)
}

^f:: RexDo("floating_session_shell", true)

; Pane focus with init.lua's "return to the pane you came from" logic.
; config.ini binds the same keys to the app's geometric focus as a fallback
; for when this script isn't running.
^h:: RexDo("focus_pane_left")
^j:: RexDo("focus_pane_down")
^k:: RexDo("focus_pane_up")
^l:: RexDo("focus_pane_right")

#HotIf IsRex() && !Passthrough
^Space:: {
  WriteLog("prefix pressed (window: " WinGetTitle("A") ")")
  ToolTip("Rex ▸", 10, 10)
  ih := InputHook("L1 T3 M", "{Escape}")
  ih.Start()
  ih.Wait()
  ToolTip()
  key := ih.Input
  WriteLog("input=" (key = "" ? "<none: " ih.EndReason ">" : "chr " Ord(key)))
  if (key = "")
    return
  ; With Ctrl still held, M turns letters into control characters (Ctrl+T
  ; is chr 20). Map them back to the plain letter.
  code := Ord(key)
  if (code >= 1 && code <= 26)
    key := Chr(code + 96)
  if (key = " ") {
    Send("^{Space}")
    return
  }
  if !PREFIX.Has(key)
    return
  entry := PREFIX[key]
  ; Let go of Ctrl/Shift the user may still be holding, so the app sees
  ; exactly the shortcut we send.
  KeyWait("Ctrl"), KeyWait("Shift")
  if (entry[1] = "move") {
    RexMovePane()
    return
  }
  if (entry[1] = "do_last") {
    RexDoWait(entry[2])
    Send("^+9")
    return
  }
  if (entry[1] = "send") {
    WriteLog("send " entry[2])
    Send(entry[2])
  }
  else
    RexDo(entry[2], true)
}
#HotIf

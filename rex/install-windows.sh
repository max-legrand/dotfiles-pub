#!/usr/bin/env bash
# install-windows.sh - set up the Rex Windows config from WSL.
#
#   rex/install-windows.sh            install/update, keep the live config.ini
#   rex/install-windows.sh --config   also overwrite the app's config.ini/palettes
#
# Installs:
#   %AppData%\rex\                     init.lua + helpers
#   %LocalAppData%\Superlogical\Rex\   config.ini, palettes\ (only if missing,
#                                      or with --config: the app's Settings UI
#                                      writes to the live file, so it is often
#                                      newer than the repo)
# then reloads the Rex config.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
WITH_CONFIG=false
[[ ${1:-} == --config ]] && WITH_CONFIG=true

# Windows tools complain when started from a \\wsl$ working directory.
cd /mnt/c

# NixOS WSL exposes the Windows drives and tools but does not ship wslpath.
# Supply the subset this installer uses when it is absent.
if ! command -v wslpath >/dev/null 2>&1; then
  wslpath() {
    if [[ ${1:-} == -w ]]; then
      local path=${2:?path required}
      if [[ $path =~ ^/mnt/([[:alpha:]])/(.*)$ ]]; then
        local drive=${BASH_REMATCH[1]^^}
        local rest=${BASH_REMATCH[2]//\//\\}
        printf '%s:\\%s\n' "$drive" "$rest"
      else
        printf 'cannot convert to a Windows path: %s\n' "$path" >&2
        return 1
      fi
    else
      local path=${1:?path required}
      if [[ $path =~ ^([[:alpha:]]):\\(.*)$ ]]; then
        local drive=${BASH_REMATCH[1],,}
        local rest=${BASH_REMATCH[2]//\\//}
        printf '/mnt/%s/%s\n' "$drive" "$rest"
      else
        printf 'cannot convert to a WSL path: %s\n' "$path" >&2
        return 1
      fi
    fi
  }
fi

winenv() { cmd.exe /c "echo %$1%" 2>/dev/null | tr -d '\r'; }
APPDATA_W=$(winenv APPDATA)
LOCALAPPDATA_W=$(winenv LOCALAPPDATA)
TEMP_W=$(winenv TEMP)
REX_DIR=$(wslpath "$APPDATA_W")/rex
APP_DIR=$(wslpath "$LOCALAPPDATA_W")/Superlogical/Rex
TMP=$(wslpath "$TEMP_W")
REX_EXE=$(wslpath "$LOCALAPPDATA_W")/Superlogical/Rex/rex.exe
[[ -x $REX_EXE ]] || REX_EXE=$(wslpath "$LOCALAPPDATA_W")/Programs/Rex/rex.exe

say() { printf '\033[1m==>\033[0m %s\n' "$*"; }

ps() { # run a PowerShell script given on stdin
  local f="$TMP/rex-install-$$.ps1"
  cat > "$f"
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$(wslpath -w "$f")" | tr -d '\r'
  rm -f "$f"
}

# 1. fzf (the floating Rex session picker runs it on the Windows host)
if ! where.exe fzf >/dev/null 2>&1; then
  say "Installing fzf (winget)"
  winget.exe install -e --id junegunn.fzf \
    --accept-package-agreements --accept-source-agreements
fi

# 2. Rex config
say "Copying Rex files to $APPDATA_W\\rex"
mkdir -p "$REX_DIR"
for f in init.lua rex-bell.lua tab-zoom.lua upper-labels.lua usgc-polyminimal2.conf; do
  cp "$HERE/$f" "$REX_DIR/$f"
done

# 3. App settings
mkdir -p "$APP_DIR/palettes"
if $WITH_CONFIG || [[ ! -f $APP_DIR/config.ini ]]; then
  say "Installing config.ini and palettes"
  cp "$HERE/config.ini" "$APP_DIR/config.ini"
  cp "$HERE"/palettes/*.ini "$APP_DIR/palettes/"
elif ! cmp -s "$HERE/config.ini" "$APP_DIR/config.ini"; then
  say "config.ini differs from the repo - left as is (use --config to overwrite)"
  echo "    diff: diff '$HERE/config.ini' '$APP_DIR/config.ini'"
fi

# Keep Windows fzf's colours in sync with fish's FZF_DEFAULT_OPTS_FILE palette.
FZF_DIR=$(wslpath "$APPDATA_W")/fzf
mkdir -p "$FZF_DIR"
cp "$HERE/fzf-colors" "$FZF_DIR/colors"
powershell.exe -NoProfile -Command \
  "\$fzf = 'C:\\Program Files\\fzf\\bin'; \$path = [Environment]::GetEnvironmentVariable('Path', 'User'); if ((\$path -split ';') -notcontains \$fzf) { [Environment]::SetEnvironmentVariable('Path', ((\$path.TrimEnd(';') + ';' + \$fzf).TrimStart(';')), 'User') }; [Environment]::SetEnvironmentVariable('FZF_DEFAULT_OPTS_FILE', '$APPDATA_W\\fzf\\colors', 'User')"

# 4. Remove any leftover AutoHotkey Startup shortcut so it no longer intercepts keys
ps <<'EOF'
$lnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'rex-prefix.lnk'
if (Test-Path -LiteralPath $lnk) {
  Remove-Item -LiteralPath $lnk -Force
  "    removed $lnk"
}
EOF

# 5. Reload Rex's config
if [[ -x $REX_EXE ]]; then
  say "Reloading Rex config"
  "$REX_EXE" config reload >/dev/null && echo "    ok"
fi

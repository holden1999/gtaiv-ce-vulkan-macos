#!/usr/bin/env bash
#
# gtaiv-ce-vulkan-macos - one-run DXVK installer for GTA IV: The Complete Edition
# on macOS Steam + BridgePlay (WineCX 11.17).
#
# Default: apply the patch. Use --dry-run to preview, --rollback to restore.
#
set -euo pipefail

VERSION="1.0.0"
APP_NAME="Grand Theft Auto IV"
GAME_SUBDIR="GTAIV"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
DIST_DIR="$SCRIPT_DIR/dist"

BRIDGEPLAY_DIR="${BRIDGEPLAY_DIR:-$HOME/Library/Application Support/bridgeplay}"
STEAM_ROOT="${STEAM_ROOT:-$HOME/Library/Application Support/Steam}"
STATE_DIR="$HOME/Library/Application Support/gtaiv-vulkan-macos"
BACKUP_ROOT="$STATE_DIR/backups"

DRY_RUN=0
NO_BACKUP=0
FORCE=0
ROLLBACK=0

if [ -t 1 ]; then
  C_RED='\033[0;31m'; C_GRN='\033[0;32m'; C_YEL='\033[0;33m'
  C_BLU='\033[0;34m'; C_OFF='\033[0m'
else
  C_RED=''; C_GRN=''; C_YEL=''; C_BLU=''; C_OFF=''
fi

log()  { printf '%b\n' "$*"; }
info() { printf '%b[info]%b %s\n' "$C_BLU" "$C_OFF" "$*"; }
ok()   { printf '%b[ ok ]%b %s\n' "$C_GRN" "$C_OFF" "$*"; }
warn() { printf '%b[warn]%b %s\n' "$C_YEL" "$C_OFF" "$*"; }
die()  { printf '%b[fail]%b %s\n' "$C_RED" "$C_OFF" "$*" >&2; exit 1; }

usage() {
  cat <<EOF
gtaiv-ce-vulkan-macos $VERSION

Usage: ./install.sh [options]

Patches Grand Theft Auto IV: The Complete Edition (Steam app 12210) to render
through DXVK (Vulkan) on macOS with BridgePlay + WineCX 11.17.

Options:
  --dry-run      Print every change, write nothing.
  --rollback     Restore the files changed by the last run.
  --no-backup    Do not create a backup before applying.
  --force        Patch even when GTAIV.exe is running.
  -h, --help     Show this help.
  --version      Print the version.

Environment:
  GTAIV_DIR      Game root (the folder that contains GTAIV/).
  BRIDGEPLAY_DIR Default: ~/Library/Application Support/bridgeplay
  STEAM_ROOT     Default: ~/Library/Application Support/Steam
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    --rollback) ROLLBACK=1 ;;
    --no-backup) NO_BACKUP=1 ;;
    --force) FORCE=1 ;;
    -h|--help) usage; exit 0 ;;
    --version) echo "$VERSION"; exit 0 ;;
    *) die "Unknown option: $1 (use --help)" ;;
  esac
  shift
done

# ---------------------------------------------------------------- game lookup

find_game() {
  local candidates=()
  local p v c found=""

  if [ -n "${GTAIV_DIR:-}" ]; then
    candidates+=("$GTAIV_DIR")
  else
    candidates+=("$STEAM_ROOT/steamapps/common/$APP_NAME")

    if [ -f "$STEAM_ROOT/steamapps/libraryfolders.vdf" ]; then
      while IFS= read -r p; do
        [ -n "$p" ] && candidates+=("$p/steamapps/common/$APP_NAME")
      done < <(sed -n 's/^[[:space:]]*"path"[[:space:]]*"\(.*\)".*/\1/p' \
                 "$STEAM_ROOT/steamapps/libraryfolders.vdf")
    fi

    for v in /Volumes/*; do
      [ -d "$v" ] || continue
      candidates+=("$v/SteamLibrary/steamapps/common/$APP_NAME")
      candidates+=("$v/steamapps/common/$APP_NAME")
    done
  fi

  for c in "${candidates[@]}"; do
    if [ -f "$c/$GAME_SUBDIR/GTAIV.exe" ]; then
      found="$c"
      break
    fi
  done

  [ -n "$found" ] || return 1
  printf '%s\n' "$found"
}

# ------------------------------------------------------------- file helpers

set_ini_key() {
  local file="$1" section="$2" key="$3" value="$4" tmp

  if [ "$DRY_RUN" = 1 ]; then
    info "[dry-run] set [$section] $key = $value in $file"
    return 0
  fi

  mkdir -p "$(dirname "$file")"

  if [ ! -f "$file" ]; then
    printf '[%s]\n%s = %s\n' "$section" "$key" "$value" > "$file"
    return 0
  fi

  if ! grep -q "^\[$section\]" "$file"; then
    printf '\r\n[%s]\r\n%s = %s\r\n' "$section" "$key" "$value" >> "$file"
    return 0
  fi

  tmp="$file.tmp.$$"
  awk -v sec="$section" -v k="$key" -v v="$value" '
    BEGIN { insec = 0; done = 0 }
    {
      line = $0
      sub(/\r$/, "", line)
      if (line ~ /^\[.*\]$/) {
        if (insec && !done) { print k " = " v; done = 1 }
        insec = (line == "[" sec "]")
      } else if (insec && line ~ ("^" k "[ \t]*=")) {
        if (!done) { print k " = " v; done = 1 }
        next
      }
      print
    }
    END { if (insec && !done) print k " = " v }
  ' "$file" > "$tmp"
  mv "$tmp" "$file"
}

set_conf_key() {
  local file="$1" key="$2" value="$3" tmp

  if [ "$DRY_RUN" = 1 ]; then
    info "[dry-run] set $key=$value in $file"
    return 0
  fi

  mkdir -p "$(dirname "$file")"

  if [ ! -f "$file" ]; then
    printf '%s=%s\n' "$key" "$value" > "$file"
    return 0
  fi

  tmp="$file.tmp.$$"
  awk -v k="$key" -v v="$value" '
    BEGIN { done = 0 }
    $0 ~ ("^" k "=") { if (!done) { print k "=" v; done = 1 } next }
    { print }
    END { if (!done) print k "=" v }
  ' "$file" > "$tmp"
  mv "$tmp" "$file"
}

add_commandline_arg() {
  local file="$1" arg="$2"

  if [ "$DRY_RUN" = 1 ]; then
    info "[dry-run] add '$arg' to $file"
    return 0
  fi

  mkdir -p "$(dirname "$file")"
  [ -f "$file" ] || : > "$file"
  grep -qxF -- "$arg" "$file" && return 0
  printf '%s\n' "$arg" >> "$file"
}

write_d3d9_cfg() {
  local file="$1"

  if [ "$DRY_RUN" = 1 ]; then
    info "[dry-run] write DXVK selector to $file"
    return 0
  fi

  printf '[MAIN]\r\nAPI = 1\r\n' > "$file"
}

# ------------------------------------------------------------------- backup

backup_path() {
  printf '%s' "$1" | shasum | cut -c1-16
}

make_backup() {
  local game_dir="$1" gamefix="$2" backup files f h existed existing

  backup="$BACKUP_ROOT/$(date +%Y%m%dT%H%M%SZ)"
  if [ -f "$STATE_DIR/latest" ]; then
    existing="$(cat "$STATE_DIR/latest" 2>/dev/null || true)"
    if [ -n "$existing" ] && [ -d "$existing" ]; then
      info "Keeping the original backup: $existing"
      return 0
    fi
  fi
  files="$game_dir/d3d9.cfg
$game_dir/dxvk.conf
$game_dir/vulkan.dll
$game_dir/commandline.txt
$game_dir/GTAIV.EFLC.FusionFix.ini
$game_dir/GTAIV.EFLC.FusionFix.cfg
$game_dir/plugins/GTAIV.EFLC.FusionFix.cfg
$gamefix"

  if [ "$DRY_RUN" = 1 ]; then
    info "[dry-run] backup the files this run changes to $backup"
    return 0
  fi

  mkdir -p "$backup/files"

  while IFS= read -r f; do
    [ -n "$f" ] || continue
    [ "$f" = "$backup" ] && continue
    h="$(backup_path "$f")"
    if [ -e "$f" ]; then
      existed=1
      cp -p "$f" "$backup/files/$h"
    else
      existed=0
    fi
    printf '%s\t%s\t%s\n' "$f" "$h" "$existed" >> "$backup/manifest"
  done <<EOF
$files
EOF

  printf '%s\n' "$backup" > "$STATE_DIR/latest"
  ok "Backup: $backup"
}

rollback() {
  local latest manifest path h existed restored=0 removed=0

  latest="$(cat "$STATE_DIR/latest" 2>/dev/null || true)"
  if [ -z "$latest" ] || [ ! -d "$latest" ]; then
    latest="$(ls -1dt "$BACKUP_ROOT"/* 2>/dev/null | head -1 || true)"
  fi
  [ -n "$latest" ] && [ -d "$latest" ] || die "No backup found to roll back."

  manifest="$latest/manifest"
  [ -f "$manifest" ] || die "Backup manifest missing: $manifest"

  while IFS="$(printf '\t')" read -r path h existed; do
    [ -n "$path" ] || continue
    if [ "$DRY_RUN" = 1 ]; then
      if [ "$existed" = 1 ]; then
        info "[dry-run] restore $path"
      else
        info "[dry-run] remove $path"
      fi
      continue
    fi
    if [ "$existed" = 1 ]; then
      cp -p "$latest/files/$h" "$path"
      restored=$((restored + 1))
    else
      rm -f "$path"
      removed=$((removed + 1))
    fi
  done < "$manifest"

  if [ "$DRY_RUN" = 1 ]; then
    ok "[dry-run] rollback preview complete"
  else
    ok "Rolled back $restored file(s), removed $removed file(s) from $latest"
  fi
}

# ---------------------------------------------------------------------- main

[ "$(uname -s)" = "Darwin" ] || die "This installer runs on macOS only."
[ -f "$DIST_DIR/vulkan.dll" ] || die "Missing dist/vulkan.dll"
[ -f "$DIST_DIR/dxvk.conf" ] || die "Missing dist/dxvk.conf"

if [ "$(uname -m)" != "arm64" ]; then
  warn "Apple Silicon is required for BridgePlay; this Mac reports $(uname -m)."
fi

major="$(sw_vers -productVersion | cut -d. -f1)"
if [ "${major:-0}" -lt 26 ] 2>/dev/null; then
  warn "BridgePlay requires macOS 26 or later; this Mac reports $(sw_vers -productVersion)."
fi

GAME_ROOT="$(find_game || true)"
if [ -z "$GAME_ROOT" ]; then
  cat >&2 <<EOF
${C_RED}[fail]${C_OFF} Grand Theft Auto IV: The Complete Edition was not found.

Install it from Steam, or set the game root explicitly:

  GTAIV_DIR="/Volumes/YourDisk/SteamLibrary/steamapps/common/Grand Theft Auto IV" ./install.sh

The folder must contain GTAIV/GTAIV.exe.
EOF
  exit 1
fi

GAME_DIR="$GAME_ROOT/$GAME_SUBDIR"
GAMEFIX="$BRIDGEPLAY_DIR/gamefixes/12210.conf"

info "Game: $GAME_ROOT"
info "BridgePlay: $BRIDGEPLAY_DIR"

[ -d "$GAME_DIR" ] || die "GTAIV folder missing: $GAME_DIR"
[ -f "$GAME_DIR/GTAIV.exe" ] || die "GTAIV.exe missing in $GAME_DIR"

if [ ! -f "$GAME_DIR/d3d9.dll" ]; then
  die "FusionFix d3d9.dll proxy is missing. Install FusionFix first: https://github.com/ThirteenAG/GTAIV.EFLC.FusionFix"
fi

if ! strings "$GAME_DIR/d3d9.dll" 2>/dev/null | grep -qi "FusionFix"; then
  warn "d3d9.dll does not look like the FusionFix proxy; continuing anyway."
fi

if [ ! -f "$GAME_DIR/dinput8.dll" ]; then
  warn "dinput8.dll is missing; FusionFix's ASI loader may not load."
fi

if ! pgrep -f "GTAIV.exe" >/dev/null 2>&1; then
  :
elif [ "$FORCE" = 1 ]; then
  warn "GTA IV is running; --force overrides the safety check."
else
  die "GTA IV is running. Quit the game first, then run this installer again (or use --force)."
fi

if [ "$ROLLBACK" = 1 ]; then
  rollback
  exit 0
fi

if [ -d "$BRIDGEPLAY_DIR" ]; then
  if ! find "$BRIDGEPLAY_DIR/engines" -maxdepth 1 -name "WineCX 11.17.app" 2>/dev/null | grep -q .; then
    warn "WineCX 11.17 is not installed in BridgePlay. Install that engine before launching."
  fi
else
  warn "BridgePlay folder not found at $BRIDGEPLAY_DIR; the gamefix will still be written."
fi

if [ "$NO_BACKUP" = 0 ]; then
  make_backup "$GAME_DIR" "$GAMEFIX"
else
  info "Backups disabled (--no-backup)."
fi

info "Installing DXVK 1.10.3 (patched macOS fork)..."
if [ "$DRY_RUN" = 1 ]; then
  info "[dry-run] install dist/vulkan.dll -> $GAME_DIR/vulkan.dll"
  info "[dry-run] install dist/dxvk.conf  -> $GAME_DIR/dxvk.conf"
else
  install -m 755 "$DIST_DIR/vulkan.dll" "$GAME_DIR/vulkan.dll"
  install -m 644 "$DIST_DIR/dxvk.conf" "$GAME_DIR/dxvk.conf"
fi
ok "DXVK files staged."

info "Pointing FusionFix at vulkan.dll..."
write_d3d9_cfg "$GAME_DIR/d3d9.cfg"
ok "d3d9.cfg: API = 1."

info "Configuring FusionFix for focus loss and borderless..."
set_ini_key "$GAME_DIR/GTAIV.EFLC.FusionFix.ini" "MAIN" "BlockOnLostFocus" "0"
set_ini_key "$GAME_DIR/plugins/GTAIV.EFLC.FusionFix.cfg" "MAIN" "GraphicsAPI" "1"
set_ini_key "$GAME_DIR/plugins/GTAIV.EFLC.FusionFix.cfg" "MAIN" "Windowed" "1"
set_ini_key "$GAME_DIR/plugins/GTAIV.EFLC.FusionFix.cfg" "MAIN" "BorderlessWindowed" "1"
set_ini_key "$GAME_DIR/GTAIV.EFLC.FusionFix.cfg" "MAIN" "GraphicsAPI" "1"
set_ini_key "$GAME_DIR/GTAIV.EFLC.FusionFix.cfg" "MAIN" "Windowed" "1"
set_ini_key "$GAME_DIR/GTAIV.EFLC.FusionFix.cfg" "MAIN" "BorderlessWindowed" "1"
add_commandline_arg "$GAME_DIR/commandline.txt" "-noBlockOnLostFocus"
ok "FusionFix focus-loss settings applied."

info "Writing BridgePlay gamefix 12210.conf..."
if [ "$DRY_RUN" = 1 ]; then
  info "[dry-run] write $GAMEFIX"
else
  mkdir -p "$(dirname "$GAMEFIX")"
  if [ ! -f "$GAMEFIX" ]; then
    cat > "$GAMEFIX" <<'EOF'
# GTA IV: The Complete Edition (12210) on macOS BridgePlay + WineCX 11.17.
# Installed by gtaiv-ce-vulkan-macos.
BACKEND=dxvk
ROCKSTAR_SHIM=1
DLLOVERRIDES=version=n,b;d3d9=n,b;dinput8=n,b
DXVK_METAL_PERMUTE=0xFFFFFFFF
MVK_CONFIG_FAST_MATH_ENABLED=0
DXVK_HUD=0
MTL_HUD_ENABLED=0
EOF
  else
    set_conf_key "$GAMEFIX" "BACKEND" "dxvk"
    set_conf_key "$GAMEFIX" "ROCKSTAR_SHIM" "1"
    set_conf_key "$GAMEFIX" "DLLOVERRIDES" "version=n,b;d3d9=n,b;dinput8=n,b"
    set_conf_key "$GAMEFIX" "DXVK_METAL_PERMUTE" "0xFFFFFFFF"
    set_conf_key "$GAMEFIX" "MVK_CONFIG_FAST_MATH_ENABLED" "0"
    set_conf_key "$GAMEFIX" "DXVK_HUD" "0"
    set_conf_key "$GAMEFIX" "MTL_HUD_ENABLED" "0"
  fi
fi
ok "gamefix written."

if [ "$DRY_RUN" = 0 ]; then
  cmp -s "$DIST_DIR/vulkan.dll" "$GAME_DIR/vulkan.dll" || die "vulkan.dll verification failed"
  cmp -s "$DIST_DIR/dxvk.conf" "$GAME_DIR/dxvk.conf" || die "dxvk.conf verification failed"
  grep -q "API = 1" "$GAME_DIR/d3d9.cfg" || die "d3d9.cfg verification failed"
  grep -q "DXVK_METAL_PERMUTE=0xFFFFFFFF" "$GAMEFIX" || die "gamefix verification failed"
  ok "Verification passed."
fi

cat <<EOF

Done.

Launch GTA IV from Steam (Play button), not PlayGTAIV.exe by hand.
First start compiles DXVK pipelines and can take a minute.

Verify in-game:
  - the pause menu renders and the map is visible
  - no black radar or black squares
  - DXVK frame rate is above 30 FPS after shader warm-up

Rollback:
  ./install.sh --rollback

Logs:
  $BRIDGEPLAY_DIR/launchers/12210/bridgeplay-wine.log
  ~/Documents/Rockstar Games/Launcher/launcher.log   (inside the prefix)

EOF

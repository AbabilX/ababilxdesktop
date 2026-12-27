#!/usr/bin/env bash
set -e

# ==============================================================================
# AbabilX Talk (AbabilX Desktop) cross-platform installer
# macOS (Apple Silicon) | Linux (x86_64) | Windows (Git Bash / WSL)
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/AbabilX/ababilxdesktop/main/install.sh | bash
# Download and check the newest file, without installing anything:
#   curl -fsSL https://raw.githubusercontent.com/AbabilX/ababilxdesktop/main/install.sh | ABABILX_DRY_RUN=1 bash
# ==============================================================================

GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
BOLD='\033[1m'
NC='\033[0m'

echo -e "\n${BOLD}${BLUE}╔═══════════════════════════════════════════════════════╗${NC}"
echo -e "${BOLD}${BLUE}║               🚀  AbabilX Talk Installer               ║${NC}"
echo -e "${BOLD}${BLUE}╚═══════════════════════════════════════════════════════╝${NC}\n"

OS_NAME="$(uname -s)"
ARCH="$(uname -m)"
SCRIPT_DIR=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
  SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd 2>/dev/null || echo "")"
fi

fail() {
  echo -e "${RED}✘ $1${NC}" >&2
  exit 1
}

cleanup() {
  [ -n "${MOUNT_DIR:-}" ] && [ -d "$MOUNT_DIR" ] && hdiutil detach "$MOUNT_DIR" >/dev/null 2>&1 || true
  [ -n "${MOUNT_DIR:-}" ] && rm -rf "$MOUNT_DIR" 2>/dev/null || true
  # A Windows setup that was started may still be running from the temp folder.
  [ -n "${TEMP_DIR:-}" ] && [ "${KEEP_TEMP_DIR:-0}" = "0" ] && rm -rf "$TEMP_DIR" 2>/dev/null || true
}
trap cleanup EXIT
trap 'exit 130' INT TERM

# Bundled installers under desktopapp/ are for offline installs only. They are
# opt-in because they go stale the moment a new release ships: preferring them
# by default would make `./install.sh` from a clone reinstall the old build and
# leave the app stuck on "update available" forever.
use_local() { [ "${ABABILX_LOCAL:-0}" = "1" ]; }

# Releases live on R2. desktop/release.json lists the newest installers. There
# is no fallback to an older release: stopping is better than putting an old
# build over a newer app.
R2_BASE="${ABABILX_R2_BASE:-https://assetsbox.ababilx.com}"

# Prints the text at a URL.
read_url() {
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL -H "Cache-Control: no-cache" "$1"
  else
    wget -qO- --header="Cache-Control: no-cache" "$1"
  fi
}

# Downloads the URL $1 into the file $2.
download_file() {
  if command -v curl >/dev/null 2>&1; then
    curl -fSL "$1" -o "$2" --progress-bar || return 1
  else
    wget --show-progress "$1" -O "$2" || return 1
  fi
  [ -s "$2" ]
}

# Prints the text field $2 of the JSON object $1, or nothing when it is missing.
json_text() {
  printf '%s\n' "$1" | sed -n "s/.*\"$2\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p"
}

# Stops unless the file $1 has the sha256 $2.
check_sha256() {
  local file="$1" expected="$2" actual
  if [ -z "$expected" ]; then
    echo -e "${YELLOW}⚠  This release lists no sha256, so the download was not checked.${NC}"
    return 0
  fi
  if command -v sha256sum >/dev/null 2>&1; then
    actual="$(sha256sum < "$file" | cut -d ' ' -f 1)"
  else
    actual="$(shasum -a 256 < "$file" | cut -d ' ' -f 1)"
  fi
  [ "$actual" = "$expected" ] \
    || fail "The downloaded file does not match its sha256. Nothing was installed. Please try again."
  echo -e "${GREEN}✔  Download checked (sha256).${NC}"
}

# Downloads the newest installer whose name ends with $1 (a regex) into a temp
# folder as $2 and checks it. Sets INSTALLER (the file) and INSTALLER_URL.
download_latest() {
  local name_end="$1" file_name="$2" release asset
  command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || fail "curl or wget required."

  release="$(read_url "$R2_BASE/desktop/release.json")" \
    || fail "Could not read the latest release. Nothing was installed. Check your internet connection and try again."

  # One asset per line, so a sha256 is never taken from another file.
  asset="$(printf '%s' "$release" | tr -d '\r\n' | tr '{}' '\n\n' \
    | grep -E "\"url\"[[:space:]]*:[[:space:]]*\"[^\"]*${name_end}\"" | head -n 1)"
  INSTALLER_URL="$(json_text "$asset" url)"

  # Only URLs on our own host, so release.json cannot send this script anywhere else.
  case "$INSTALLER_URL" in
    "$R2_BASE/desktop/v"*) ;;
    *) fail "The latest release has no installer for $OS_NAME ($ARCH). Nothing was installed. Please try again later." ;;
  esac

  TEMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/ababilx_XXXXXX")"
  INSTALLER="$TEMP_DIR/$file_name"
  download_file "$INSTALLER_URL" "$INSTALLER" \
    || fail "Download failed. Nothing was installed. Check your internet connection and try again."
  check_sha256 "$INSTALLER" "$(json_text "$asset" sha256)"
}

# A dry run ends here, before anything on this computer is changed.
stop_if_dry_run() {
  [ "${ABABILX_DRY_RUN:-0}" = "1" ] || return 0
  echo -e "${GREEN}✔  Would install:${NC} $1"
  exit 0
}

install_macos() {
  echo -e "${BLUE}ℹ  Target Platform:${NC} macOS ($ARCH)"
  # Only an Apple Silicon build is published; an Intel Mac cannot run it, so
  # stop here instead of installing an app that will not open.
  if [ "$ARCH" != "arm64" ]; then
    echo -e "${RED}✘ AbabilX Talk for macOS needs an Apple Silicon Mac (M1 or newer). Intel Macs are not supported yet.${NC}"
    exit 1
  fi

  local local_dmg=""
  if use_local && [ -n "$SCRIPT_DIR" ] && [ -d "$SCRIPT_DIR/desktopapp" ]; then
    local_dmg="$(find "$SCRIPT_DIR/desktopapp" -name "*aarch64*.dmg" -o -name "AbabilX*.dmg" -o -name "Macos*.dmg" 2>/dev/null | head -n 1 || true)"
  fi

  local dmg_path="$local_dmg"
  if [ -z "$dmg_path" ] || [ ! -f "$dmg_path" ]; then
    echo -e "${YELLOW}⬇  Downloading AbabilX Talk for macOS ($ARCH)...${NC}"
    download_latest "aarch64\.dmg" "AbabilX.dmg"
    dmg_path="$INSTALLER"
  else
    echo -e "${GREEN}✔  Using local installer:${NC} $dmg_path"
  fi

  stop_if_dry_run "${INSTALLER_URL:-$dmg_path}"

  echo -e "${BLUE}📦 Mounting disk image...${NC}"
  MOUNT_DIR="$(mktemp -d /tmp/ababilx_mount_XXXXXX)"
  hdiutil attach "$dmg_path" -nobrowse -mountpoint "$MOUNT_DIR"

  # The app is "AbabilX Talk" (was "Ababil Talk" from 0.2.1); older DMGs still carry AbabilX.app.
  local app_src="$(find "$MOUNT_DIR" -maxdepth 2 \( -name "AbabilX Talk.app" -o -name "Ababil Talk.app" -o -name "AbabilX.app" -o -name "ababilxdesktop.app" \) | head -n 1 || true)"
  [ -z "$app_src" ] && { echo -e "${RED}✘ App not found in DMG.${NC}"; exit 1; }

  echo -e "${YELLOW}⏳ Stopping running instances...${NC}"
  pkill -f "AbabilX Talk.app" || true
  pkill -f "Ababil Talk.app" || true
  pkill -f "AbabilX.app" || true
  sleep 0.5

  local target="/Applications/$(basename "$app_src")"
  echo -e "${BLUE}📂 Copying to /Applications...${NC}"
  rm -rf "$target" && cp -R "$app_src" "$target"
  # Renamed app: the old bundle would stay beside it as a second, stale copy.
  for old in "/Applications/AbabilX.app" "/Applications/Ababil Talk.app"; do
    [ "$target" != "$old" ] && rm -rf "$old"
  done
  xattr -cr "$target" || true

  if [ -f "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister" ]; then
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$target" || true
  fi

  echo -e "\n${BOLD}${GREEN}✔  AbabilX Talk installed to $target!${NC}\n"
  if [ -t 0 ]; then
    read -r -p "Launch AbabilX Talk now? [Y/n] " prompt_launch || prompt_launch="y"
    case "$prompt_launch" in [nN]*) ;; *) open "$target" ;; esac
  else
    open "$target"
  fi
}

install_linux() {
  echo -e "${BLUE}ℹ  Target Platform:${NC} Linux ($ARCH)"
  local bin_dir="$HOME/.local/bin"
  local target_bin="$bin_dir/ababilx"

  local local_app=""
  use_local && [ -n "$SCRIPT_DIR" ] && local_app="$(find "$SCRIPT_DIR/desktopapp" -name "AbabilX*.AppImage" -o -name "*.AppImage" | head -n 1 || true)"

  if [ -n "$local_app" ] && [ -f "$local_app" ]; then
    echo -e "${GREEN}✔  Using local installer:${NC} $local_app"
  else
    # Only an x86_64 build is published; an arm64 machine cannot run it.
    case "$ARCH" in
      x86_64|amd64) ;;
      *) echo -e "${RED}✘ AbabilX Talk for Linux needs an x86_64 (64-bit Intel/AMD) machine. $ARCH is not supported yet.${NC}"; exit 1 ;;
    esac
    echo -e "${YELLOW}⬇  Downloading AbabilX Talk AppImage...${NC}"
    download_latest "amd64\.AppImage" "AbabilX.AppImage"
    local_app="$INSTALLER"
  fi
  stop_if_dry_run "${INSTALLER_URL:-$local_app}"

  mkdir -p "$bin_dir"
  cp -f "$local_app" "$target_bin"
  chmod +x "$target_bin"
  echo -e "\n${BOLD}${GREEN}✔  AbabilX Talk installed to $target_bin${NC}"
  echo -e "${BLUE}Tip: Ensure $bin_dir is in your PATH to run 'ababilx'.${NC}\n"
  [ -n "$DISPLAY" ] || [ -n "$WAYLAND_DISPLAY" ] && "$target_bin" &
}

install_windows() {
  echo -e "${BLUE}ℹ  Target Platform:${NC} Windows ($ARCH)"
  local local_setup=""
  if use_local && [ -n "$SCRIPT_DIR" ] && [ -d "$SCRIPT_DIR/desktopapp" ]; then
    local_setup="$(find "$SCRIPT_DIR/desktopapp" -type f \( -name "AbabilX*.exe" -o -name "AbabilX*.msi" -o -name "*setup*.exe" \) 2>/dev/null | head -n 1 || true)"
  fi

  local installer="$local_setup"
  if [ -z "$installer" ] || [ ! -f "$installer" ]; then
    echo -e "${YELLOW}⬇  Downloading Windows setup...${NC}"
    download_latest "setup\.exe" "AbabilX_setup.exe"
    installer="$INSTALLER"
  else
    echo -e "${GREEN}✔  Using local installer:${NC} $installer"
  fi

  stop_if_dry_run "${INSTALLER_URL:-$installer}"
  KEEP_TEMP_DIR=1

  # Convert path to Windows format if running under WSL or Cygwin/MSYS/Git Bash
  local win_installer="$installer"
  if command -v cygpath >/dev/null 2>&1; then
    win_installer="$(cygpath -w "$installer")"
  elif command -v wslpath >/dev/null 2>&1; then
    win_installer="$(wslpath -w "$installer")"
  fi

  echo -e "${GREEN}🚀 Launching setup: $win_installer...${NC}"
  if command -v powershell.exe >/dev/null 2>&1; then
    powershell.exe -NoProfile -Command "Start-Process -FilePath '$win_installer' -Wait" || powershell.exe -NoProfile -Command "Start-Process -FilePath '$win_installer'"
  elif command -v cmd.exe >/dev/null 2>&1; then
    cmd.exe /c start "" "$win_installer"
  else
    "$installer" &
  fi
  echo -e "${GREEN}✔  AbabilX Talk installation process completed!${NC}\n"
}

case "$OS_NAME" in
  Darwin*) install_macos ;;
  Linux*)
    if grep -qi microsoft /proc/version && command -v cmd.exe >/dev/null 2>&1; then
      echo -e "${BLUE}ℹ  WSL detected. Forwarding to Windows installer...${NC}"
      install_windows
    else
      install_linux
    fi
    ;;
  MINGW*|MSYS*|CYGWIN*|Windows*) install_windows ;;
  *) echo -e "${RED}✘ Unsupported OS: $OS_NAME${NC}"; exit 1 ;;
esac

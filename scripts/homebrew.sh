#!/usr/bin/env bash
# Custom bootstrap step sourced by the installer. Linux prerequisites are
# declared in packages.list; the shared runner installs them before this step.

# Locate Homebrew, load its environment, and verify it runs.
# Args: $1 — selected host platform.
load_brew() {
  local prefix shellenv
  if ! command -v brew >/dev/null; then
    case $1 in
      macos)
        for prefix in /opt/homebrew /usr/local; do
          [[ -x $prefix/bin/brew ]] && break
        done
        ;;
      linux) prefix=/home/linuxbrew/.linuxbrew ;;
    esac
    [[ -x $prefix/bin/brew ]] || return 1
    shellenv=$("$prefix/bin/brew" shellenv bash) || command_failed 'Homebrew setup' "$prefix/bin/brew" shellenv bash
    eval "$shellenv" || fail 'Homebrew setup: could not load brew shellenv'
    command -v brew >/dev/null || fail 'Homebrew setup: brew shellenv did not put brew on PATH'
  fi
  run 'Homebrew setup' brew --version >/dev/null
}

# Reuse Homebrew or run its official installer.
# Args: $1 — selected host platform.
setup_brew() {
  local installer url=https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh
  export HOMEBREW_NO_INSTALL_CLEANUP=1
  if load_brew "$1"; then
    log debug 'Using existing Homebrew installation.'
    return
  fi

  log info 'Setting up Homebrew...'
  # Authenticate sudo before invoking the noninteractive Homebrew installer.
  (( EUID != 0 )) || fail 'Homebrew bootstrap requires a non-root user with sudo access'
  command -v sudo >/dev/null || fail 'Homebrew bootstrap requires sudo access'
  run 'Homebrew bootstrap requires sudo access' sudo -v

  # Let Homebrew install Command Line Tools on macOS.
  installer=$(curl -fsSL "$url") || command_failed 'Homebrew bootstrap' curl -fsSL "$url"
  NONINTERACTIVE=1 run 'Homebrew bootstrap' /bin/bash -c "$installer"
  load_brew "$1" || fail 'Homebrew bootstrap finished but brew was not found'
  log success 'Homebrew is ready.'
}

setup_brew "$1"

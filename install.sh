#!/usr/bin/env bash
set -euo pipefail

# This launcher finds or clones the dotfiles checkout, then hands off to
# scripts/install.sh. It can also be run directly from a pipe.

fail() {
  printf 'dotfiles [ERROR] %s\n' "$*" >&2
  exit 1
}

# Read answers on descriptor 3. When Bash is reading the launcher from a
# pipe, open the terminal so prompts don't consume the rest of the script.
open_prompt_input() {
  if [[ -t 0 || -n ${BASH_SOURCE[0]:-} ]]; then
    exec 3<&0
  else
    { exec 3</dev/tty; } 2>/dev/null
  fi
}

# Ensure Git is usable before cloning. Install Apple's Command Line Tools if needed.
# Args: $1 — full or remote profile.
prepare_clone_git() {
  local kernel choice
  kernel=$(uname -s) || fail 'Could not detect the operating system.'

  # On macOS, Git may not be usable until the Command Line Tools are installed.
  if [[ $kernel == Darwin ]]; then
    [[ $1 == full ]] || fail 'remote requires supported Linux; use full setup on macOS'

    if ! xcode-select -p >/dev/null 2>&1; then
      open_prompt_input ||
        fail 'Command Line Tools are required. Run this installer from a terminal on the Mac.'

      printf '%s\n' 'dotfiles [INFO] Opening the macOS Command Line Tools installer…' >&2
      xcode-select --install </dev/null ||
        fail 'Could not start Command Line Tools installation. If it is already in progress, finish it and rerun.'

      # Wait for the dialog without polling in the background.
      until xcode-select -p >/dev/null 2>&1; do
        printf '%s' 'Complete the macOS installation dialog, then press Enter (or q to quit): ' >&2
        IFS= read -r -u 3 choice || fail 'Command Line Tools setup was not confirmed.'
        case $choice in
          q|Q) fail 'Installation canceled.' ;;
        esac
      done

      exec 3<&-
    fi
  fi

  # Check for Git on every platform before attempting the clone.
  command -v git >/dev/null ||
    fail 'Git is required to clone the dotfiles. Install Git, then rerun this script.'
}

# Clone over SSH first and require explicit consent before using HTTPS.
# Args: $1 — destination directory.
clone_checkout() {
  local destination=$1 choice
  local ssh_url=git@github.com:baxterjo/.dotfiles.git
  local https_url=https://github.com/baxterjo/.dotfiles.git

  # The logging utility isn't available yet when bootstrapping from a pipe.
  printf 'dotfiles [INFO] Cloning dotfiles into %s...\n' "$destination" >&2

  # Keep Git from reading the launcher when the script is piped into Bash.
  if git clone -- "$ssh_url" "$destination" </dev/null; then
    return
  fi

  # Offer an SSH retry, HTTPS fallback, or cancellation.
  open_prompt_input ||
    fail 'SSH clone failed. Set up GitHub SSH or rerun interactively to choose HTTPS.'

  while :; do
    printf '\nSSH clone failed. Choose how to proceed:\n  1) Set up GitHub SSH and retry\n  2) Clone over HTTPS instead\n  q) Quit\nChoice: ' >&2
    IFS= read -r -u 3 choice || fail 'No choice received; HTTPS clone not attempted.'

    case $choice in
      1)
        printf '%s\n' 'Set up SSH in another terminal: https://docs.github.com/en/authentication/connecting-to-github-with-ssh' >&2
        printf 'Press Enter when ready to retry: ' >&2
        IFS= read -r -u 3 choice || fail 'No SSH retry requested.'
        if git clone -- "$ssh_url" "$destination" </dev/null; then
          break
        fi
        ;;
      2)
        GIT_TERMINAL_PROMPT=0 git clone -- "$https_url" "$destination" </dev/null ||
          fail 'HTTPS clone failed.'
        break
        ;;
      q|Q) fail 'Installation canceled.' ;;
      *) printf '%s\n' 'Invalid choice.' >&2 ;;
    esac
  done

  exec 3<&-
}

# Locate or clone the checkout, then install or link its configs.
main() {
  local profile=full bootstrap=false configs_only=false
  local repo='' source_file=${BASH_SOURCE[0]:-}
  local usage='Usage: install.sh --configs-only | [--bootstrap] [--remote] [--list]'

  # Configs-only is a local operation and does not accept installer flags.
  if [[ ${1:-} == --configs-only ]]; then
    (( $# == 1 )) || fail "$usage"
    configs_only=true
    shift
  fi

  # Consume the launcher flags in order. Only --list can be forwarded as-is.
  if [[ ${1:-} == --bootstrap ]]; then
    bootstrap=true
    shift
  fi

  if [[ ${1:-} == --remote ]]; then
    profile=remote
    shift
  fi

  if (( $# > 1 )) || [[ $# == 1 && $1 != --list ]]; then
    fail "$usage"
  fi

  if $bootstrap; then
    # Bootstrap requires a fresh destination; listing never clones a checkout.
    (( $# == 0 )) ||
      fail '--list requires a local checkout or extracted archive; nothing was cloned.'

    repo=${HOME:?}/.dotfiles
    [[ ! -e $repo && ! -L $repo ]] ||
      fail "$repo already exists. Run the installer from that checkout, or move it aside before cloning."

    prepare_clone_git "$profile"
    clone_checkout "$repo"
  else
    # Look beside the launcher, not in the caller's working directory.
    if [[ -n $source_file ]]; then
      repo=$(CDPATH='' cd -- "$(dirname -- "$source_file")" && pwd -P)
    fi

    # Link configs without loading the manifest or running the installer.
    if $configs_only; then
      [[ -n $repo && -f $repo/scripts/log.sh && -f $repo/scripts/stow.sh && -d $repo/stow ]] ||
        fail '--configs-only requires a local checkout or extracted archive.'
      # shellcheck source=scripts/log.sh
      . "$repo/scripts/log.sh"
      # shellcheck source=scripts/stow.sh
      . "$repo/scripts/stow.sh"
      stow_configs "$repo/stow"
      return
    fi

    # A full or remote local install also needs the runner and manifest.
    [[ -n $repo && -f $repo/scripts/install.sh && -f $repo/packages.list && -d $repo/stow ]] ||
      fail 'Run this from a checkout or extracted archive, or use --bootstrap for a new machine.'
  fi

  # Hand off the selected profile and any remaining arguments to the runner.
  [[ -f $repo/scripts/install.sh ]] || fail "Installer runner not found in $repo."
  exec bash "$repo/scripts/install.sh" "$profile" "$@"
}

main "$@"

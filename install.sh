#!/usr/bin/env bash
set -euo pipefail

# Print a launcher error and exit.
# Args: $@ — diagnostic words.
fail() { printf '%s\n' "$*" >&2; exit 1; }

# Open descriptor 3 for answers without consuming piped script input.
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
  if [[ $kernel == Darwin ]]; then
    [[ $1 == full ]] || fail 'remote requires apt Linux; use full setup on macOS'
    if ! xcode-select -p >/dev/null 2>&1; then
      open_prompt_input || fail 'Command Line Tools are required. Run this installer from a terminal on the Mac.'
      printf '%s\n' 'Opening the macOS Command Line Tools installer…' >&2
      xcode-select --install </dev/null || fail 'Could not start Command Line Tools installation. If it is already in progress, finish it and rerun.'
      # Wait for the dialog without polling in the background.
      until xcode-select -p >/dev/null 2>&1; do
        printf '%s' 'Complete the macOS installation dialog, then press Enter (or q to quit): ' >&2
        IFS= read -r -u 3 choice || fail 'Command Line Tools setup was not confirmed.'
        case $choice in q|Q) fail 'Installation canceled.' ;; esac
      done
      exec 3<&-
    fi
  fi
  command -v git >/dev/null || fail 'Git is required to clone the dotfiles. Install Git, then rerun this script.'
}

# Clone over SSH first and require explicit consent before using HTTPS.
# Args: $1 — destination directory.
clone_checkout() {
  local destination=$1 choice
  local ssh_url=git@github.com:baxterjo/.dotfiles.git
  local https_url=https://github.com/baxterjo/.dotfiles.git

  if git clone -- "$ssh_url" "$destination" </dev/null; then return; fi

  # Offer an SSH retry, HTTPS fallback, or cancellation.
  open_prompt_input || fail 'SSH clone failed. Set up GitHub SSH or rerun interactively to choose HTTPS.'
  while :; do
    printf '\nSSH clone failed. Choose how to proceed:\n  1) Set up GitHub SSH and retry\n  2) Clone over HTTPS instead\n  q) Quit\nChoice: ' >&2
    IFS= read -r -u 3 choice || fail 'No choice received; HTTPS clone not attempted.'
    case $choice in
      1)
        printf '%s\n' 'Set up SSH in another terminal: https://docs.github.com/en/authentication/connecting-to-github-with-ssh' >&2
        printf 'Press Enter when ready to retry: ' >&2
        IFS= read -r -u 3 choice || fail 'No SSH retry requested.'
        if git clone -- "$ssh_url" "$destination" </dev/null; then break; fi
        ;;
      2)
        GIT_TERMINAL_PROMPT=0 git clone -- "$https_url" "$destination" </dev/null || fail 'HTTPS clone failed.'
        break
        ;;
      q|Q) fail 'Installation canceled.' ;;
      *) printf '%s\n' 'Invalid choice.' >&2 ;;
    esac
  done
  exec 3<&-
}

# Locate or clone the checkout, then run its installer.
# Args: $@ — optional --remote followed by optional --list.
main() {
  local profile=full repo='' source_file=${BASH_SOURCE[0]:-}
  if [[ ${1:-} == --remote ]]; then profile=remote; shift; fi
  if (( $# > 1 )) || [[ $# == 1 && $1 != --list ]]; then
    fail 'Usage: install.sh [--remote] [--list]'
  fi
  # Look beside the launcher for an existing checkout.
  if [[ -n $source_file ]]; then
    repo=$(CDPATH='' cd -- "$(dirname -- "$source_file")" && pwd -P)
  fi
  # Bootstrap only when no local installer is available.
  if [[ -z $repo || ! -f $repo/scripts/install.sh ]]; then
    (( $# == 0 )) || fail '--list requires a local checkout or extracted archive; nothing was cloned.'
    repo=${HOME:?}/.dotfiles
    [[ ! -e $repo && ! -L $repo ]] ||
      fail "$repo already exists. Run the installer from that checkout, or move it aside before cloning."
    prepare_clone_git "$profile"
    clone_checkout "$repo"
  fi
  [[ -f $repo/scripts/install.sh ]] || fail "Installer runner not found in $repo."
  exec bash "$repo/scripts/install.sh" "$profile" "$@"
}

main "$@"

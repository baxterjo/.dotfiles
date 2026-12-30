#!/bin/bash
# Run the interactive bootstrap installer inside the disposable macOS guest.
# Clone the local snapshot instead of GitHub and report the result to the host.
set -euo pipefail
umask 077
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

# Print a guest diagnostic and exit unsuccessfully.
# Args: $* — diagnostic message.
fail() { printf 'macOS smoke guest: %s\n' "$*" >&2; exit 1; }

# Require fresh installer state and record the OS build.
check_guest() {
  if xcode-select -p >/dev/null 2>&1; then fail 'Command Line Tools are already configured'; fi
  if command -v brew >/dev/null || [[ -e /opt/homebrew/bin/brew || -e /usr/local/bin/brew ]]; then
    fail 'Homebrew is already installed'
  fi
  [[ ! -e $HOME/.dotfiles && ! -L $HOME/.dotfiles ]] || fail "$HOME/.dotfiles already exists"
  sw_vers
  printf 'Architecture: %s\n' "$(uname -m)"
}

# Stage the launcher outside any checkout and invoke it once.
run_installer() {
  cp -- "$payload/install.sh" "$scratch/install.sh"
  cp -R -- "$payload/repo.git" "$scratch/repo.git"
  cd -- "$scratch"
  printf '%s\n' 'Finish the Apple tools dialog, then choose 2 (HTTPS) when the launcher asks.'
  # Redirect just the launcher URLs to local clone sources.
  env -i HOME="$HOME" USER="$(id -un)" LOGNAME="$(id -un)" TERM="${TERM:-xterm}" PATH="$PATH" \
    GIT_CONFIG_COUNT=2 \
    "GIT_CONFIG_KEY_0=url.file://$scratch/missing.git.insteadOf" \
    'GIT_CONFIG_VALUE_0=git@github.com:baxterjo/.dotfiles.git' \
    "GIT_CONFIG_KEY_1=url.file://$scratch/repo.git.insteadOf" \
    'GIT_CONFIG_VALUE_1=https://github.com/baxterjo/.dotfiles.git' \
    /bin/bash "$scratch/install.sh" --bootstrap
}

# Publish the PTY exit status only once it closes.
report_result() {
  local status=$? pending
  trap - EXIT
  pending=$(mktemp "$results/.exit-status.XXXXXXXX")
  chmod 644 "$pending"
  printf '%s\n' "$status" >"$pending"
  mv -f -- "$pending" "$results/exit-status"
  exit "$status"
}

# Refuse to execute outside the disposable guest console.
[[ $(uname -s) == Darwin && $(sysctl -n hw.model) == VirtualMac* ]] ||
  fail 'run only inside the disposable macOS VM'
[[ -t 0 && -t 1 ]] || fail 'run from guest Terminal'
[[ $EUID != 0 && " $(id -Gn) " == *' admin '* ]] || fail 'use a local admin account, not root'
payload='/Volumes/My Shared Files/payload'
results='/Volumes/My Shared Files/results'
[[ -r $payload/install.sh && -d $payload/repo.git && -w $results ]] || fail 'smoke shares are unavailable'

# Run the installer under a PTY that logs output only.
if [[ $# == 0 ]]; then
  [[ ! -e $results/exit-status && ! -L $results/exit-status ]] || fail 'this smoke run already finished'
  trap report_result EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  umask 022
  /usr/bin/script -q -t 0 "$results/guest.log" /bin/bash "$payload/smoke_macos_guest.sh" --install
else
  [[ $# == 1 && $1 == --install ]] || fail 'unexpected arguments'
  check_guest
  scratch=$(mktemp -d /tmp/dotfiles-smoke.XXXXXXXX)
  trap 'rm -rf -- "$scratch"' EXIT
  run_installer
fi

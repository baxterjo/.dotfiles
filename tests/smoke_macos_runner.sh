#!/bin/bash
# Run the same macOS bootstrap, checkout rerun, and checks in hosted CI or Tart.
# Each environment provides a disposable home and a local clone source.
set -euo pipefail
umask 077

fail() {
  printf 'macOS smoke: %s\n' "$*" >&2
  exit 1
}

# Run the real launcher from outside a checkout with a clean environment.
bootstrap() {
  cd -- "$scratch"

  # Make the SSH clone fail and the HTTPS fallback use the local clone source.
  env -i \
    HOME="$HOME" \
    USER="$(id -un)" \
    LOGNAME="$(id -un)" \
    TERM="${TERM:-xterm}" \
    PATH="$PATH" \
    CARGO_HOME="$CARGO_HOME" \
    RUSTUP_HOME="$RUSTUP_HOME" \
    HOMEBREW_CASK_OPTS="$HOMEBREW_CASK_OPTS" \
    GIT_CONFIG_COUNT=2 \
    "GIT_CONFIG_KEY_0=url.file://$scratch/missing.git.insteadOf" \
    'GIT_CONFIG_VALUE_0=git@github.com:baxterjo/.dotfiles.git' \
    "GIT_CONFIG_KEY_1=url.file://$clone_source.insteadOf" \
    'GIT_CONFIG_VALUE_1=https://github.com/baxterjo/.dotfiles.git' \
    /bin/bash "$launcher" --bootstrap
}

# The installer loads Brew in its own process; find it again on a fresh guest.
find_brew() {
  local candidate
  if command -v brew; then
    return
  fi

  # Fresh installs may not be on PATH until the next login.
  for candidate in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [[ -x $candidate ]]; then
      printf '%s\n' "$candidate"
      return
    fi
  done
  fail 'Homebrew was not found after installation'
}

# Verify full-profile Homebrew availability and receipts, plus stable Rust packages.
verify_packages() (
  local brew shellenv formulas casks formula_catalog cask_catalog rustup rustc cargo components i p

  # Load the package expectations from the installed checkout.
  # shellcheck source=scripts/manifest.sh
  . "$repo/scripts/manifest.sh"
  manifest_load "$repo/packages.list"

  # Load Brew's environment and collect the installed formula and cask names.
  brew=$(find_brew)
  shellenv=$("$brew" shellenv bash)
  eval "$shellenv"
  export PATH="$CARGO_HOME/bin:$PATH"
  formulas=$("$brew" list --formula -1)
  casks=$("$brew" list --cask -1)
  formula_catalog=$("$brew" formulae)
  cask_catalog=$("$brew" casks)

  # Keg-only Rustup may not be on PATH. Read receipts from stable only.
  rustup=$(command -v rustup || printf '%s/bin/rustup' "$("$brew" --prefix rustup)")
  rustc=$("$rustup" which --toolchain stable rustc)
  cargo=$(PATH="${rustc%/*}:$PATH" "$rustup" run stable cargo install --list)
  components=$("$rustup" component list --toolchain stable --installed)

  # Ignore rows that don't apply to the macOS full profile.
  for i in "${!manifest_line[@]}"; do
    manifest_matches "${manifest_platform[i]}" macos && [[ ${manifest_profile[i]} != remote ]] || continue
    p=${manifest_package[i]}

    case ${manifest_provider[i]} in
      brew-formula)
        grep -Fxq -- "$p" <<<"$formula_catalog" || fail "formula not in catalog: $p"
        grep -Fxq -- "$p" <<<"$formulas" || fail "missing formula: $p"
        ;;
      brew-cask)
        grep -Fxq -- "$p" <<<"$cask_catalog" || fail "cask not in catalog: $p"
        grep -Fxq -- "$p" <<<"$casks" || fail "missing cask: $p"
        ;;
      cargo)
        [[ $'\n'$cargo == *$'\n'"$p v"* ]] || fail "missing Cargo package: $p"
        ;;
      rustup-component)
        [[ $'\n'$components == *$'\n'"$p-"* ]] || fail "missing Rust component: $p"
        ;;
    esac
  done
)

# Args: $1 — Stow group; $2 — path relative to HOME.
check_link() {
  # A folded parent can provide the link even when the leaf is not a symlink.
  [[ $HOME/$2 -ef $repo/stow/$1/$2 ]] || fail "incorrect link: $2"
}

verify_install() {
  verify_packages

  # Check representative links against their sources in the checkout.
  check_link tmux .tmux.conf
  check_link nvim .config/nvim/init.lua
  check_link zsh .zshrc
  check_link pi .pi/agent/settings.json

  # Keep local-state directories real and leave unrelated files untouched.
  [[ ! -L $HOME/.pi/agent && ! -L $HOME/.ssh ]] || fail 'folded local-state directory'
  [[ ! -L $HOME/.pi/agent/auth.json && $(<"$HOME/.pi/agent/auth.json") == '{}' ]] ||
    fail 'Pi auth changed'
  [[ $(<"$HOME/unrelated") == 'preserve me' ]] || fail 'unrelated file changed'

  # Spot-check preferences that the full profile applies after Stow.
  [[ $(defaults read com.apple.finder ShowPathbar) == 1 ]] || fail 'Finder path bar preference missing'
  [[ $(defaults read com.apple.dock show-recents) == 0 ]] || fail 'Dock recents preference missing'
}

# Verify the same postconditions after both bootstrap and a checkout rerun.
run_suite() {
  local repo="$HOME/.dotfiles"
  [[ ! -e $repo && ! -L $repo ]] || fail "$repo already exists"
  printf 'Testing macOS %s (%s)\n' "$(sw_vers -productVersion)" "$(uname -m)"

  # Keep tool state and app bundles in the test home; skip optional SSH setup.
  export CARGO_HOME="$HOME/.cargo"
  export RUSTUP_HOME="$HOME/.rustup"
  export HOMEBREW_CASK_OPTS="--appdir=$HOME/Applications"
  unset SSH_PASSPHRASE

  # Seed files that both runs must preserve.
  mkdir -p "$HOME/Applications" "$HOME/.pi/agent"
  printf 'preserve me\n' >"$HOME/unrelated"
  printf '{}\n' >"$HOME/.pi/agent/auth.json"

  printf '\n== macOS full: bootstrap ==\n'
  bootstrap
  verify_install

  printf '\n== macOS full: checkout rerun ==\n'
  "$repo/install.sh" </dev/null
  verify_install

  printf 'Smoke passed: macOS full, both attempts\n'
}

# Reuse the hosted runner's tools, but isolate the test checkout and home.
run_hosted() {
  [[ ${RUNNER_ENVIRONMENT:-} == github-hosted && $(uname -s) == Darwin ]] ||
    fail '--hosted requires a GitHub-hosted macOS runner'
  clone_source=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
  launcher="$clone_source/install.sh"

  scratch=$(mktemp -d "${RUNNER_TEMP:-/tmp}/dotfiles-smoke.XXXXXXXX")
  trap 'rm -rf -- "$scratch"' EXIT
  export HOME="$scratch/home"
  mkdir -p "$HOME"

  # The image already has Apple's tools, so only HTTPS consent is needed.
  run_suite <<<2
}

# Publish the PTY exit status atomically after the guest test exits.
report_result() {
  local status=$? pending
  trap - EXIT
  pending=$(mktemp "$results/.exit-status.XXXXXXXX")
  chmod 644 "$pending"
  printf '%s\n' "$status" >"$pending"
  mv -f -- "$pending" "$results/exit-status"
  exit "$status"
}

run_guest() {
  # Refuse real installation outside the disposable guest console.
  [[ $(uname -s) == Darwin && $(sysctl -n hw.model) == VirtualMac* ]] ||
    fail 'run only inside the disposable macOS VM'
  [[ -t 0 && -t 1 ]] || fail 'run from guest Terminal'
  [[ $EUID != 0 && " $(id -Gn) " == *' admin '* ]] || fail 'use a local admin account, not root'

  # Find the launcher, clone source, and result directory on the Tart shares.
  export PATH=/usr/bin:/bin:/usr/sbin:/sbin
  local payload='/Volumes/My Shared Files/payload'
  results='/Volumes/My Shared Files/results'
  launcher="$payload/install.sh"
  [[ -r $launcher && -d $payload/repo.git && -w $results ]] || fail 'smoke shares are unavailable'

  if [[ $1 == --guest ]]; then
    [[ ! -e $results/exit-status && ! -L $results/exit-status ]] || fail 'this smoke run already finished'
    trap report_result EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM

    # Use a PTY for Apple and sudo prompts and log only the output.
    umask 022
    /usr/bin/script -q -t 0 "$results/guest.log" \
      /bin/bash "$payload/smoke_macos_runner.sh" --guest-inner
    return
  fi

  # Require a fresh image to exercise Apple's Command Line Tools dialog.
  if xcode-select -p >/dev/null 2>&1; then
    fail 'Command Line Tools are already configured'
  fi
  if command -v brew >/dev/null || [[ -e /opt/homebrew/bin/brew || -e /usr/local/bin/brew ]]; then
    fail 'Homebrew is already installed'
  fi

  # Copy the read-only clone source into private guest storage.
  scratch=$(mktemp -d /tmp/dotfiles-smoke.XXXXXXXX)
  trap 'rm -rf -- "$scratch"' EXIT
  clone_source="$scratch/repo.git"
  cp -R -- "$payload/repo.git" "$clone_source"

  printf '%s\n' 'Finish the Apple tools dialog, then choose 2 (HTTPS) when the launcher asks.'
  run_suite
}

# Select the environment; --guest-inner is only used by the PTY wrapper.
[[ $# == 1 ]] || fail 'expected --hosted or --guest'
case $1 in
  --hosted) run_hosted ;;
  --guest|--guest-inner) run_guest "$1" ;;
  *) fail 'expected --hosted or --guest' ;;
esac

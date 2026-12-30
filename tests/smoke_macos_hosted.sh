#!/bin/bash
# Run the full installer twice on a GitHub-hosted macOS runner with a temporary home.
# Verify installed packages, config links, macOS preferences, and file preservation.
set -euo pipefail

# Restrict real package and preference changes to disposable runners.
if [[ ${RUNNER_ENVIRONMENT:-} != github-hosted || $(uname -s) != Darwin ]]; then
  printf 'This smoke test requires a GitHub-hosted macOS runner.\n' >&2
  exit 2
fi

# Reuse the runner's installed Homebrew.
repo=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
brew=$(command -v brew)
printf 'Testing hosted macOS %s (%s)\n' "$(sw_vers -productVersion)" "$(uname -m)"

# Isolate Stow links, Cargo state, and app bundles.
export HOME
HOME=$(mktemp -d "${RUNNER_TEMP:-/tmp}/dotfiles-smoke.XXXXXXXX")
trap 'rm -rf -- "$HOME"' EXIT
export CARGO_HOME="$HOME/.cargo" RUSTUP_HOME="$HOME/.rustup"
export HOMEBREW_CASK_OPTS="--appdir=$HOME/Applications"
mkdir -p "$HOME/Applications" "$HOME/.pi/agent"
printf 'preserve me\n' >"$HOME/unrelated"
printf '{}\n' >"$HOME/.pi/agent/auth.json"

# Load the inventory to verify real package receipts.
# shellcheck source=scripts/manifest.sh
. "$repo/scripts/manifest.sh"
manifest_load "$repo/packages.list"

# Print the failing condition before exiting the test.
# Args: $* — diagnostic text.
fail() {
  printf 'macOS smoke: %s\n' "$*" >&2
  exit 1
}

# Check that a home symlink resolves to its source.
# Args: $1 — Stow group; $2 — relative home path.
check_link() {
  [[ -L $HOME/$2 && $HOME/$2 -ef $repo/stow/$1/$2 ]] || fail "incorrect link: $2"
}

# Verify full-profile Homebrew receipts and stable Rust packages.
verify_packages() {
  local formulas casks rustup rustc cargo components i p

  # Collect receipts once, then check the applicable manifest rows.
  formulas=$("$brew" list --formula -1)
  casks=$("$brew" list --cask -1)
  rustup=$(command -v rustup || printf '%s/bin/rustup' "$("$brew" --prefix rustup)")
  rustc=$("$rustup" which --toolchain stable rustc)
  cargo=$(PATH="${rustc%/*}:$PATH" "$rustup" run stable cargo install --list)
  components=$("$rustup" component list --toolchain stable --installed)
  for i in "${!manifest_line[@]}"; do
    [[ ${manifest_platform[i]} != linux && ${manifest_profile[i]} != remote ]] || continue
    p=${manifest_package[i]}
    case ${manifest_provider[i]} in
      brew-formula) grep -Fxq -- "$p" <<<"$formulas" || fail "missing formula: $p" ;;
      brew-cask) grep -Fxq -- "$p" <<<"$casks" || fail "missing cask: $p" ;;
      cargo) [[ $'\n'$cargo == *$'\n'"$p v"* ]] || fail "missing Cargo package: $p" ;;
      rustup-component) [[ $'\n'$components == *$'\n'"$p-"* ]] || fail "missing Rust component: $p" ;;
    esac
  done
}

# Install twice and verify links, preferences, and preservation.
for attempt in 1 2; do
  printf '\n== macOS full attempt %s ==\n' "$attempt"
  "$repo/install.sh" </dev/null
  verify_packages

  # Check representative links and ensure local state stayed in place.
  check_link tmux .tmux.conf
  check_link nvim .config/nvim/init.lua
  check_link zsh .zshrc
  check_link pi .pi/agent/settings.json
  [[ ! -L $HOME/.pi/agent && ! -L $HOME/.ssh ]] || fail 'folded local-state directory'
  [[ ! -L $HOME/.pi/agent/auth.json && $(<"$HOME/.pi/agent/auth.json") == '{}' ]] || fail 'Pi auth changed'
  [[ $(<"$HOME/unrelated") == 'preserve me' ]] || fail 'unrelated file changed'

  # Spot-check preferences that the full profile applies after Stow.
  [[ $(defaults read com.apple.finder ShowPathbar) == 1 ]] || fail 'Finder path bar preference missing'
  [[ $(defaults read com.apple.dock show-recents) == 0 ]] || fail 'Dock recents preference missing'
done

printf 'Smoke passed: macOS full, both attempts\n'

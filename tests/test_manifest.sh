#!/usr/bin/env bash
# Check that the manifest parser accepts valid rows and reports invalid ones with line numbers.
# Verify the checked-in inventory for bootstrap, remote, and language tools.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
. scripts/manifest.sh

# Isolate manifest fixtures and remove them after testing.
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

fail() {
  printf '%s\n' "$*" >&2
  exit 1
}

# Require rejection with a path and line diagnostic.
# Args: $1 — fixture path; $2 — expected line number.
reject() {
  if manifest_load "$1" 2>"$tmp/error"; then
    fail "accepted invalid fixture: $2"
  fi
  grep -Fq "$1:$2:" "$tmp/error" || fail "missing file/line diagnostic: $2"
}

# Test unreadable input, line endings, and shorthand fields.
reject "$tmp/missing" 1
printf '# comment\r\n\t\r\npackages linux both git apt # inline\r\npackages linux full editor apt neovim\r\npackages all full audit cargo cargo-audit --features=fix,other-feature\r\npackages all full cargo-edit cargo --features=extra' >"$tmp/valid"
manifest_load "$tmp/valid"
[[ ${manifest_line[*]} == '3 4 5 6' &&
   ${manifest_package[*]} == 'git neovim cargo-audit cargo-edit' &&
   -z ${manifest_option[0]} && -z ${manifest_option[1]} &&
   ${manifest_option[2]} == --features=fix,other-feature &&
   ${manifest_option[3]} == --features=extra ]] || fail 'bad parsing'

# Reject malformed selectors, unsafe tokens, and unsupported arguments.
for row in \
  'packages linux full git' \
  'unknown linux full git apt git' \
  'packages windows full git apt git' \
  'packages linux default git apt git' \
  'packages linux both git yum git' \
  'packages linux remote git brew-formula git' \
  'packages all both git apt git' \
  'packages macos remote git apt git' \
  'bootstrap linux full git brew-formula git' \
  'bootstrap macos full git apt' \
  'bootstrap linux remote homebrew custom' \
  'bootstrap linux full homebrew custom ../homebrew' \
  'bootstrap linux full homebrew custom --features=foo' \
  'packages all full homebrew custom' \
  'toolchain all full homebrew custom' \
  'toolchain all full git cargo git' \
  'packages all full fmt rustup-component rustfmt' \
  'packages all full foo brew-cask foo' \
  'packages linux full --git apt' \
  'packages linux full git apt --help' \
  'packages linux full git apt --features=fix' \
  'packages linux full git apt git -y' \
  'packages all full audit cargo cargo-audit --features=fix --locked' \
  'packages all full audit cargo cargo-audit --features=fix,,extra' \
  'packages all full cargo-audit cargo --features=fix,,extra' \
  'packages linux full git apt ../../git' \
  'packages linux full git apt "git"' \
  'packages linux full git apt $(touch marker)' \
  'packages linux full git apt `id`' \
  'packages linux full git apt git;'; do
  printf '# comment\n%s\n' "$row" >"$tmp/bad"
  reject "$tmp/bad" 2
done

# Reject overlapping rows, even if they name different providers.
printf '%s\n' 'packages all full same brew-formula' 'packages linux full same brew-formula git' >"$tmp/bad"
reject "$tmp/bad" 2
printf '%s\n' 'packages linux both same apt git' 'packages linux remote same apt git' >"$tmp/bad"
reject "$tmp/bad" 2
printf '%s\n' 'packages all full same brew-formula' 'packages linux both same apt git' >"$tmp/bad"
reject "$tmp/bad" 2
printf '%s\n' 'packages all full same brew-formula' 'packages linux remote same apt git' >"$tmp/valid"
manifest_load "$tmp/valid"
printf '%s\n' 'bootstrap linux both git apt' 'bootstrap linux full homebrew custom' 'bootstrap macos full homebrew custom brew-setup' >"$tmp/valid"
manifest_load "$tmp/valid"
[[ ${manifest_package[*]} == 'git homebrew brew-setup' ]] || fail 'bad bootstrap script names'

# Check inventory boundaries for bootstrap, remote, and Rust.
manifest_load packages.list
remote=() bootstrap=() langs=()
for i in "${!manifest_line[@]}"; do
  p=${manifest_package[i]}
  if [[ ${manifest_profile[i]} != full ]]; then
    remote+=("$p")
  fi
  if [[ ${manifest_phase[i]} == bootstrap ]]; then
    bootstrap+=("${manifest_platform[i]}/${manifest_profile[i]}/${manifest_provider[i]}/$p")
  fi
  case ${manifest_provider[i]} in
    cargo|npm) langs+=("$p${manifest_option[i]:+ ${manifest_option[i]}}") ;;
  esac
  case $p in
    mas|telnet) [[ ${manifest_platform[i]} == macos ]] || fail "non-macOS $p" ;;
  esac
done

# Compare the collected sets with the inventory each profile promises.
[[ ${remote[*]} == 'git ca-certificates neovim stow tmux' ]] || fail 'changed remote inventory'
expected_bootstrap=(
  linux/full/apt/build-essential linux/full/apt/ca-certificates linux/full/apt/curl
  linux/full/apt/file linux/both/apt/git linux/full/apt/procps
  linux/full/custom/homebrew macos/full/custom/homebrew
)
[[ ${bootstrap[*]} == "${expected_bootstrap[*]}" ]] || fail 'changed bootstrap inventory'
[[ ${langs[*]} == 'cargo-audit --features=fix cargo-edit cargo-expand cargo-llvm-cov cargo-nextest cargo-update' ]] || fail 'changed language inventory'
printf 'Manifest fixtures and inventory passed\n'

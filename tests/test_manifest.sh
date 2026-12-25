#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
. scripts/manifest.sh

tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
fail() { printf '%s\n' "$*" >&2; exit 1; }
reject() {
  if manifest_load "$1" 2>"$tmp/error"; then fail "accepted invalid fixture: $2"; fi
  grep -Fq "$1:$2:" "$tmp/error" || fail "missing file/line diagnostic: $2"
}
reject "$tmp/missing" 1
printf '# comment\r\n\t\r\npackages linux both git apt git # inline\r\npackages all full audit cargo cargo-audit --features=fix,other-feature' >"$tmp/valid"
manifest_load "$tmp/valid"
[[ ${manifest_line[*]} == '3 4' && ${manifest_package[1]} == cargo-audit &&
   ${manifest_option[1]} == --features=fix,other-feature ]] || fail 'bad parsing'

for row in \
  'packages linux' \
  'unknown linux full git apt git' \
  'packages windows full git apt git' \
  'packages linux default git apt git' \
  'packages linux both git yum git' \
  'packages linux remote git brew-formula git' \
  'packages all both git apt git' \
  'packages macos remote git apt git' \
  'bootstrap linux remote git apt git' \
  'bootstrap linux full git brew-formula git' \
  'toolchain all full git cargo git' \
  'packages all full fmt rustup-component rustfmt' \
  'packages all full foo brew-cask foo' \
  'packages linux full git apt --help' \
  'packages linux full git apt git -y' \
  'packages all full audit cargo cargo-audit --features=fix --locked' \
  'packages all full audit cargo cargo-audit --features=fix,,extra' \
  'packages linux full git apt ../../git' \
  'packages linux full git apt "git"' \
  'packages linux full git apt $(touch marker)' \
  'packages linux full git apt `id`' \
  'packages linux full git apt git;'; do
  printf '# comment\n%s\n' "$row" >"$tmp/bad"
  reject "$tmp/bad" 2
done
printf '%s\n' 'packages all full same brew-formula git' 'packages linux full same brew-formula git' >"$tmp/bad"
reject "$tmp/bad" 2
printf '%s\n' 'packages linux both same apt git' 'packages linux remote same apt git' >"$tmp/bad"
reject "$tmp/bad" 2
printf '%s\n' 'packages linux full same apt git' 'packages linux remote same apt git' >"$tmp/valid"
manifest_load "$tmp/valid"

manifest_load packages.list
remote=() bootstrap=() langs=() components=()
for i in "${!manifest_line[@]}"; do
  p=${manifest_package[i]}
  if [[ ${manifest_profile[i]} != full ]]; then remote+=("$p"); fi
  if [[ ${manifest_phase[i]} == bootstrap ]]; then bootstrap+=("$p"); fi
  case ${manifest_provider[i]} in
    cargo|npm) langs+=("$p${manifest_option[i]:+ ${manifest_option[i]}}") ;;
    rustup-component) components+=("$p") ;;
  esac
  case $p in mas|pinentry-mac|telnet) [[ ${manifest_platform[i]} == macos ]] || fail "non-macOS $p" ;; esac
done
[[ ${remote[*]} == 'git neovim stow tmux' ]] || fail 'changed remote inventory'
[[ ${bootstrap[*]} == 'build-essential ca-certificates curl file git procps' ]] || fail 'changed bootstrap inventory'
[[ ${langs[*]} == 'cargo-audit --features=fix cargo-edit cargo-expand cargo-llvm-cov cargo-nextest cargo-update' ]] || fail 'changed language inventory'
[[ ${components[*]} == 'rustfmt clippy' ]] || fail 'changed component inventory'
printf 'Manifest fixtures and inventory passed\n'

#!/usr/bin/env bash
set -euo pipefail

# Explicit opt-in: downloads and installs real packages in a disposable container.
case ${1:-} in
  ubuntu-full) image=ubuntu:24.04 profile=full ;;
  ubuntu-remote) image=ubuntu:24.04 profile=remote ;;
  debian-remote) image=debian:13 profile=remote ;;
  *) printf 'Usage: %s {ubuntu-full|ubuntu-remote|debian-remote}\n' "$0" >&2; exit 2 ;;
esac
if (( $# != 1 )); then printf 'Select one smoke case\n' >&2; exit 2; fi
repo=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)

docker run --rm -i --mount "type=bind,source=$repo,target=/dotfiles,readonly" "$image" bash -se -- "$profile" <<'CONTAINER'
set -euo pipefail
. /etc/os-release
printf 'Smoke: %s %s (%s)\n' "$PRETTY_NAME" "$(uname -m)" "$1"
export LC_ALL=C DEBIAN_FRONTEND=noninteractive
apt-get -o APT::Update::Error-Mode=any update
apt-get install -y --no-install-recommends sudo
useradd -m -s /bin/bash smoke
printf 'smoke ALL=(ALL) NOPASSWD: ALL\n' >/etc/sudoers.d/smoke
chmod 0440 /etc/sudoers.d/smoke

sudo -u smoke -H bash -se -- "$1" <<'USER'
set -euo pipefail
cd "$HOME"
profile=$1
brew=/home/linuxbrew/.linuxbrew/bin/brew
test ! -e "$brew"
printf 'preserve me\n' > unrelated

installed_apt() {
  dpkg-query -W -f='${db:Status-Status} ${Package}\n' | awk '$1 == "installed" {print $2}' | sort -u
}
check_link() {
  local group=$1 path=$2
  test -L "$HOME/$path"
  test "$(readlink -f "$HOME/$path")" = "/dotfiles/stow/$group/$path"
}
verify_remote() {
  local p path
  installed_apt >actual-apt
  diff -u expected-apt actual-apt
  for p in git stow tmux neovim; do
    dpkg-query -W -f='${Status} ${Version}\n' "$p" | grep '^install ok installed '
  done
  test ! -e "$brew"
  for p in brew rustup cargo rustc npm node; do
    if command -v "$p"; then printf 'Unexpected remote tool: %s\n' "$p" >&2; exit 1; fi
  done
  while IFS= read -r path; do
    case $path in .tmux.conf|.config/nvim/*) ;; *) printf 'Unexpected remote Stow link: %s\n' "$path" >&2; exit 1 ;; esac
  done < <(find "$HOME" -type l -printf '%P\n')
}
verify_full() (
  local p installed catalog rustup rustc cargo_packages components
  eval "$("$brew" shellenv bash)"
  installed=$(brew list --formula -1)
  catalog=$(brew formulae)
  for p in $(awk '$1=="packages" && ($2=="all" || $2=="linux") && $5=="brew-formula" {print $6}' /dotfiles/packages.list); do
    grep -Fxq "$p" <<<"$catalog" || { printf 'Formula not in catalog: %s\n' "$p" >&2; return 1; }
    grep -Fxq "$p" <<<"$installed" || { printf 'Formula not installed: %s\n' "$p" >&2; return 1; }
  done
  test -z "$(brew list --cask -1)"
  rustup=$(command -v rustup || printf '%s/bin/rustup' "$(brew --prefix rustup)")
  "$rustup" run stable rustc --version
  rustc=$("$rustup" which --toolchain stable rustc)
  cargo_packages=$(PATH="${rustc%/*}:$PATH" "$rustup" run stable cargo install --list)
  for p in $(awk '$5=="cargo" {print $6}' /dotfiles/packages.list); do
    grep -Fq "$p v" <<<"$cargo_packages"
  done
  components=$("$rustup" component list --toolchain stable --installed)
  for p in $(awk '$5=="rustup-component" {print $6}' /dotfiles/packages.list); do
    grep -q "^$p-" <<<"$components"
  done
  check_link fd .config/fd/ignore
  check_link ghostty .config/ghostty/config.ghostty
  check_link git .config/git/ignore
  check_link gnupg .gnupg/gpg-agent.conf
  check_link jq .jq
  check_link lf .config/lf/clean
  check_link p10k .p10k.zsh
  check_link pi .pi/agent/settings.json
  check_link rex .config/rex/catppuccin-mocha.ghostty
  check_link ripgrep .config/ripgrep/rg
  check_link ssh .ssh/config
  check_link zsh .zshrc
  test ! -L "$HOME/.pi/agent"
)

if [[ $profile == remote ]]; then
  # Compare against the distro solver's required-dependency plan, not a fixed
  # dependency list that would become stale with archive updates.
  planned=$(apt-get --simulate install --no-install-recommends git stow tmux neovim)
  { installed_apt; awk '$1 == "Inst" {sub(/:.*/, "", $2); print $2}' <<<"$planned"; } | sort -u >expected-apt
  entry=/dotfiles/install-remote.sh
else
  entry=/dotfiles/install.sh
fi
for attempt in 1 2; do
  printf '\n== %s attempt %s ==\n' "$profile" "$attempt"
  "$entry" </dev/null
  check_link tmux .tmux.conf
  check_link nvim .config/nvim/init.lua
  test ! -L "$HOME/.config/nvim"
  test "$(<unrelated)" = 'preserve me'
  "verify_$profile"
done
printf 'Smoke passed: %s, both attempts\n' "$profile"
USER
CONTAINER

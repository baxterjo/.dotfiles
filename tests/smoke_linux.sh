#!/usr/bin/env bash
set -euo pipefail

# Explicit opt-in: downloads and installs real packages in a disposable container.
if [[ $# != 1 || $1 != ubuntu-full ]]; then
  printf 'Usage: %s ubuntu-full\n' "$0" >&2
  exit 2
fi
repo=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)

docker run --rm -i --mount "type=bind,source=$repo,target=/dotfiles,readonly" ubuntu:24.04 bash -se <<'CONTAINER'
set -euo pipefail
. /etc/os-release
printf 'Smoke: %s %s (full)\n' "$PRETTY_NAME" "$(uname -m)"
export DEBIAN_FRONTEND=noninteractive
apt-get -o APT::Update::Error-Mode=any update
apt-get install -y --no-install-recommends sudo
useradd -m -s /bin/bash smoke
printf 'smoke ALL=(ALL) NOPASSWD: ALL\n' >/etc/sudoers.d/smoke
chmod 0440 /etc/sudoers.d/smoke

sudo -u smoke -H bash -se <<'USER'
set -euo pipefail
cd "$HOME"
test ! -e /home/linuxbrew/.linuxbrew/bin/brew
/dotfiles/install.sh
brew=/home/linuxbrew/.linuxbrew/bin/brew
eval "$("$brew" shellenv bash)"
brew list --formula --versions git stow tmux neovim zsh rustup
if [[ -n $(brew list --cask -1) ]]; then exit 1; fi
"$(brew --prefix rustup)/bin/rustup" run stable rustc --version
test -x "$HOME/.cargo/bin/cargo-audit"
test -L "$HOME/.tmux.conf"
test -L "$HOME/.config/nvim/init.lua"
test -L "$HOME/.pi/agent/settings.json"
test -L "$HOME/.zshrc"
USER
CONTAINER

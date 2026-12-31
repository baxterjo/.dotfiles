#!/usr/bin/env bash
# Run the full or remote installer twice in a disposable Linux container.
# Verify packages and config links, and check that reruns preserve unrelated files.
set -euo pipefail

# Arch publishes its base image for x86_64 only.
case ${1:-} in
  debian-full|debian-remote) image=(debian:13) ;;
  arch-full|arch-remote)
    image=(--platform linux/amd64 --env "DOCKER_ARCH=$(docker info --format '{{.Architecture}}')" archlinux:base)
    ;;
  *)
    printf 'Usage: %s {debian-full|debian-remote|arch-full|arch-remote}\n' "$0" >&2
    exit 2
    ;;
esac
if (( $# != 1 )); then
  printf 'Select one smoke case\n' >&2
  exit 2
fi
repo=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)

# Copy tracked installer inputs without restoring locally deleted files.
snapshot=$(mktemp -d)
trap 'rm -rf -- "$snapshot"' EXIT
snapshot=$(cd -P -- "$snapshot" && pwd -P)
umask 022
git -C "$repo" ls-files -z -- install.sh packages.list scripts/ stow/ |
  while IFS= read -r -d '' path; do
    if [[ -e $repo/$path || -L $repo/$path ]]; then
      printf '%s\0' "$path"
    fi
  done |
  tar -C "$repo" -cf - --no-recursion --null -T - |
  tar -C "$snapshot" -xf -
chmod -R a+rX "$snapshot"

# Mount the clean snapshot read-only for installation.
docker run --rm -i --mount "type=bind,source=$snapshot,target=/dotfiles,readonly" "${image[@]}" bash -se -- "${1#*-}" <<'CONTAINER'
set -euo pipefail
. /etc/os-release
printf 'Smoke: %s %s (%s)\n' "$PRETTY_NAME" "$(uname -m)" "$1"
export LC_ALL=C

# Bring only the disposable test image up to date, before the baseline.
case $ID in
  debian)
    export DEBIAN_FRONTEND=noninteractive
    apt-get -o APT::Update::Error-Mode=any update
    apt-get install -y --no-install-recommends sudo
    ;;
  arch)
    # ARM emulation cannot install pacman's x86 seccomp filter. Limit this
    # workaround to the disposable guest; keep Docker's own filter intact.
    if [[ $DOCKER_ARCH == aarch64 || $DOCKER_ARCH == arm64 ]]; then
      awk '/^#DisableSandboxSyscalls$/ {sub(/^#/, "")} {print}' /etc/pacman.conf > /tmp/pacman.conf
      mv /tmp/pacman.conf /etc/pacman.conf
    fi
    pacman -Syu --needed --noconfirm sudo diffutils
    ;;
  *) exit 2 ;;
esac

# Provision a non-root test user with sudo access.
useradd -m -s /bin/bash smoke
printf 'smoke ALL=(ALL) NOPASSWD: ALL\n' >/etc/sudoers.d/smoke
chmod 0440 /etc/sudoers.d/smoke

sudo -u smoke -H bash -se -- "$1" <<'USER'
set -euo pipefail
cd "$HOME"
profile=$1
. /etc/os-release
brew=/home/linuxbrew/.linuxbrew/bin/brew
test ! -e "$brew"
printf 'preserve me\n' > unrelated

# Print installed names and predict required dependencies without installing.
installed_native() {
  if [[ $ID == arch ]]; then
    pacman -Qq
  else
    dpkg-query -W -f='${db:Status-Status} ${Package}\n' | awk '$1 == "installed" {print $2}'
  fi
}

planned_remote() {
  if [[ $ID == arch ]]; then
    pacman -Sp --needed --print-format '%n' "$@"
  else
    apt-get --simulate install --no-install-recommends "$@" |
      awk '$1 == "Inst" {sub(/:.*/, "", $2); print $2}'
  fi
}

# Verify a home path resolves into its Stow group, possibly via a folded parent.
# Args: $1 — Stow group; $2 — relative home path.
check_link() {
  local group=$1 path=$2
  if [[ ! -e $HOME/$path || $(readlink -f "$HOME/$path") != "/dotfiles/stow/$group/$path" ]]; then
    printf 'Incorrect Stow link: %s (expected group %s)\n' "$path" "$group" >&2
    return 1
  fi
}

# Check the remote package set and reject extra tools or links.
verify_remote() {
  local p path
  installed_native | sort -u >actual-native
  diff -u expected-native actual-native
  for p in "${remote_packages[@]}"; do
    grep -Fxq "$p" actual-native
  done
  test -s /etc/ssl/certs/ca-certificates.crt

  # Remote setup should leave Homebrew and language tools absent.
  test ! -e "$brew"
  for p in brew rustup cargo rustc npm node; do
    if command -v "$p"; then
      printf 'Unexpected remote tool: %s\n' "$p" >&2
      exit 1
    fi
  done

  # Keep the shared config directory real; only link tmux and Neovim.
  test -d "$HOME/.config" && test ! -L "$HOME/.config" || {
    printf 'Expected a real ~/.config directory\n' >&2
    return 1
  }
  while IFS= read -r path; do
    case $path in
      .tmux.conf) check_link tmux "$path" ;;
      .config/nvim|.config/nvim/*) check_link nvim "$path" ;;
      *)
        printf 'Unexpected remote Stow link: %s\n' "$path" >&2
        exit 1
        ;;
    esac
  done < <(find "$HOME" -type l -printf '%P\n')
}

# Check full-profile Homebrew packages, Rust tools, and configuration links.
verify_full() (
  local i p installed catalog rustup rustc cargo_packages components
  . /dotfiles/scripts/manifest.sh
  manifest_load /dotfiles/packages.list
  local target=deb-linux
  [[ $ID != arch ]] || target=arch-linux

  # Check installed Linux formulas against the current catalog.
  eval "$("$brew" shellenv bash)"
  installed=$(brew list --formula -1)
  catalog=$(brew formulae)
  for i in "${!manifest_line[@]}"; do
    manifest_matches "${manifest_platform[i]}" "$target" || continue
    [[ ${manifest_phase[i]} == packages && ${manifest_provider[i]} == brew-formula ]] || continue
    p=${manifest_package[i]}
    grep -Fxq "$p" <<<"$catalog" || {
      printf 'Formula not in catalog: %s\n' "$p" >&2
      return 1
    }
    grep -Fxq "$p" <<<"$installed" || {
      printf 'Formula not installed: %s\n' "$p" >&2
      return 1
    }
  done
  test -z "$(brew list --cask -1)"

  # Check Cargo tools and Rustup components on stable.
  rustup=$(command -v rustup || printf '%s/bin/rustup' "$(brew --prefix rustup)")
  "$rustup" run stable rustc --version
  rustc=$("$rustup" which --toolchain stable rustc)
  cargo_packages=$(PATH="${rustc%/*}:$PATH" "$rustup" run stable cargo install --list)
  for i in "${!manifest_line[@]}"; do
    manifest_matches "${manifest_platform[i]}" "$target" || continue
    [[ ${manifest_provider[i]} == cargo ]] || continue
    p=${manifest_package[i]}
    grep -Fq "$p v" <<<"$cargo_packages"
  done
  components=$("$rustup" component list --toolchain stable --installed)
  for i in "${!manifest_line[@]}"; do
    manifest_matches "${manifest_platform[i]}" "$target" || continue
    [[ ${manifest_provider[i]} == rustup-component ]] || continue
    p=${manifest_package[i]}
    grep -q "^$p-" <<<"$components"
  done

  # Verify representative links without folding Pi's agent directory.
  check_link fd .config/fd/ignore
  check_link ghostty .config/ghostty/config.ghostty
  check_link git .config/git/ignore
  check_link jq .jq
  check_link lf .config/lf/clean
  check_link p10k .p10k.zsh
  check_link pi .pi/agent/settings.json
  check_link rex .config/rex/catppuccin-mocha.ghostty
  check_link ripgrep .config/ripgrep/rg
  check_link ssh .ssh/config
  check_link zsh .zshrc
  test ! -L "$HOME/.pi/agent"
  test ! -L "$HOME/.ssh"

  # Exercise interactive Zsh startup with a terminal and clean PATH.
  env -i HOME="$HOME" USER="$USER" TERM=xterm PATH=/usr/bin:/bin \
    SMOKE_ZSH="$(command -v zsh)" SMOKE_CHECK='
      for tool in rustup cargo rustc rustfmt; do
        if ! command -v "$tool" || ! "$tool" --version; then
          print -u2 "Fresh Zsh cannot run $tool"
          exit 1
        fi
      done
    ' script -q -e -c 'exec "$SMOKE_ZSH" -ic "$SMOKE_CHECK"' /dev/null </dev/null
)

# Keep installer profile arguments identical across both attempts.
set --
if [[ $profile == remote ]]; then
  set -- --remote

  # Merge the starting package set with the distro solver's prediction.
  remote_packages=(git ca-certificates neovim stow tmux)
  {
    installed_native
    planned_remote "${remote_packages[@]}"
  } | sort -u >expected-native
fi

# Verify initial setup and rerun preserve unrelated files.
for attempt in 1 2; do
  printf '\n== %s attempt %s ==\n' "$profile" "$attempt"
  /dotfiles/install.sh "$@" </dev/null
  check_link tmux .tmux.conf
  check_link nvim .config/nvim/init.lua
  test "$(<unrelated)" = 'preserve me'
  "verify_$profile"
done
printf 'Smoke passed: %s, both attempts\n' "$profile"
USER
CONTAINER

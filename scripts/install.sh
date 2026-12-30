#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

# Resolve the checkout and load the installer helpers.
repo=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
# shellcheck source=scripts/manifest.sh
. "$repo/scripts/manifest.sh"
# shellcheck source=scripts/stow.sh
. "$repo/scripts/stow.sh"

# Diagnostics shared by all package providers.

fail() {
  printf 'dotfiles: %s\n' "$*" >&2
  exit 1
}

# Print the failing command with shell quoting and exit.
# Args: $1 — operation context; $2... — command and arguments.
command_failed() {
  local context=$1
  shift

  {
    printf 'dotfiles: %s: command failed:' "$context"
    printf ' %q' "$@"
    printf '\n'
  } >&2
  exit 1
}

# Run a command or exit with its operation context.
# Args: $1 — operation context; $2... — command and arguments.
run() {
  local context=$1
  shift
  "$@" || command_failed "$context" "$@"
}

# Format a manifest row as a package diagnostic label.
# Args: $1 — manifest row index.
row_context() {
  printf '%s [%s/%s]' "${manifest_key[$1]}" "${manifest_provider[$1]}" "${manifest_package[$1]}"
}

# Manifest selection and inventory listing.

# Test whether a row applies to the current platform and profile.
# Args: $1 — manifest row index.
matches() {
  local i=$1
  [[ ( ${manifest_platform[i]} == all || ${manifest_platform[i]} == "$platform" ) &&
     ( ${manifest_profile[i]} == both || ${manifest_profile[i]} == "$profile" ) ]]
}

# Print the selection tier for a package provider.
# Args: $1 — provider token.
priority() {
  case $1 in
    brew-formula|brew-cask) printf 1 ;;
    apt) printf 2 ;;
    cargo|npm) printf 3 ;;
    rustup-component) printf 4 ;;
  esac
}

# Detect the host platform and reject unsupported profile combinations.
check_platform() {
  local kernel tool
  kernel=$(uname -s) || command_failed platform uname -s
  case $kernel in
    Darwin)
      platform=macos
      [[ $profile == full ]] || fail 'remote requires apt Linux; use full setup on macOS'
      ;;
    Linux)
      platform=linux
      for tool in apt-get apt-cache dpkg-query; do
        command -v "$tool" >/dev/null || fail "Linux setup requires apt ($tool not found)"
      done
      ;;
    *) fail "unsupported platform: $kernel" ;;
  esac
}

# Print matching inventory rows without running any package managers.
list_rows() {
  local i rank
  printf 'Profile: %s (%s)\n' "$profile" "$platform"
  printf 'PRIORITY  PHASE PLATFORM PROFILE KEY PROVIDER PACKAGE [ARGS]\n'

  for i in "${!manifest_line[@]}"; do
    matches "$i" || continue

    # Bootstrap prerequisites aren't part of ordinary provider selection.
    if [[ ${manifest_phase[i]} == bootstrap ]]; then
      rank=if-no-brew
    else
      rank=$(priority "${manifest_provider[i]}")
    fi

    printf '%-10s%s %s %s %s %s %s%s\n' "$rank" "${manifest_phase[i]}" "${manifest_platform[i]}" \
      "${manifest_profile[i]}" "${manifest_key[i]}" "${manifest_provider[i]}" "${manifest_package[i]}" \
      "${manifest_option[i]:+ ${manifest_option[i]}}"
  done
}

# APT: resolve candidates and install required sets.

# Track whether apt indexes were refreshed during installation.
apt_updated=false

# Run apt directly as root or through sudo otherwise.
# Args: $1 — operation context; $2... — apt-get arguments.
apt_run() {
  local context=$1
  shift

  if (( EUID == 0 )); then
    run "$context" apt-get "$@"
  else
    run "$context" sudo apt-get "$@"
  fi
}

# Refresh apt indexes once, treating any repository error as fatal.
# Args: $1 — operation context.
apt_update() {
  if ! $apt_updated; then
    apt_run "$1" -o APT::Update::Error-Mode=any update
    apt_updated=true
  fi
}

# Check whether an exact package is installed or held.
# Args: $1 — package name; $2 — operation context.
apt_installed() {
  local package=$1 context=$2 status rc
  if status=$(dpkg-query -W -f='${Status}\n' "$package" 2>&1); then
    [[ $status == 'install ok installed' || $status == 'hold ok installed' ]]
  else
    rc=$?
    # dpkg-query uses 1 for no matching record, 2 for fatal errors.
    if [[ $rc != 1 ]]; then
      printf '%s\n' "$status" >&2
      command_failed "$context" dpkg-query -W -f='${Status}\n' "$package"
    fi
    return 1
  fi
}

# Test whether apt lists an installable candidate for a package.
# Args: $1 — package name; $2 — operation context.
apt_candidate() {
  local package=$1 context=$2 policy candidate
  local pattern=$'\n[ \t]+Candidate: ([^ \t\n]+)'
  apt_update "$context"
  policy=$(apt-cache policy "$package") || command_failed "$context" apt-cache policy "$package"
  [[ -n $policy ]] || return 1
  if [[ $policy =~ $pattern ]]; then
    candidate=${BASH_REMATCH[1]}
    [[ $candidate != '(none)' ]]
  else
    fail "$context: unrecognized output from apt-cache policy $package"
  fi
}

# Verify all required apt candidates before installing them together.
# Args: $1 — manifest phase to install for the current profile.
required_apt_set() {
  local phase=$1 i package context
  # Collect matching packages that are not already installed.
  local -a missing=()
  for i in "${!manifest_line[@]}"; do
    matches "$i" && [[ ${manifest_phase[i]} == "$phase" ]] || continue
    package=${manifest_package[i]}
    context=$(row_context "$i")
    if ! apt_installed "$package" "$context"; then
      missing+=("$i")
    fi
  done

  # Resolve every missing package before changing the system.
  local -a packages=() contexts=()
  for i in ${missing[@]+"${missing[@]}"}; do
    package=${manifest_package[i]}
    context=$(row_context "$i")
    apt_candidate "$package" "$context" || fail "$context: no apt candidate in configured repositories"
    packages+=("$package")
    contexts+=("$context")
  done

  # Install the whole set only after every candidate has been checked.
  if [[ -n ${packages[0]:-} ]]; then
    apt_run "${contexts[*]}" install -y --no-install-recommends "${packages[@]}"
  fi
}

# Homebrew: discover or install Brew, then check its package catalogs.

# Locate Homebrew, load its environment, and verify it runs.
load_brew() {
  local prefix shellenv
  if ! command -v brew >/dev/null; then
    case $platform in
      macos)
        for prefix in /opt/homebrew /usr/local; do
          [[ -x $prefix/bin/brew ]] && break
        done
        ;;
      linux) prefix=/home/linuxbrew/.linuxbrew ;;
    esac
    [[ -x $prefix/bin/brew ]] || return 1
    shellenv=$("$prefix/bin/brew" shellenv bash) || command_failed 'Homebrew setup' "$prefix/bin/brew" shellenv bash
    eval "$shellenv" || fail 'Homebrew setup: could not load brew shellenv'
    command -v brew >/dev/null || fail 'Homebrew setup: brew shellenv did not put brew on PATH'
  fi
  run 'Homebrew setup' brew --version >/dev/null
}

# Reuse Homebrew or install it with the required host prerequisites.
setup_brew() {
  local installer url=https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh
  export HOMEBREW_NO_INSTALL_CLEANUP=1 HOMEBREW_NO_AUTO_UPDATE=1
  if load_brew; then
    return
  fi

  # Authenticate sudo before invoking the noninteractive Homebrew installer.
  (( EUID != 0 )) || fail 'Homebrew bootstrap requires a non-root user with sudo access'
  command -v sudo >/dev/null || fail 'Homebrew bootstrap requires sudo access'
  run 'Homebrew bootstrap requires sudo access' sudo -v
  if [[ $platform == linux ]]; then
    required_apt_set bootstrap
  fi

  # Let Homebrew install Command Line Tools on macOS.
  installer=$(curl -fsSL "$url") || command_failed 'Homebrew bootstrap' curl -fsSL "$url"
  NONINTERACTIVE=1 run 'Homebrew bootstrap' /bin/bash -c "$installer"
  load_brew || fail 'Homebrew bootstrap finished but brew was not found'
}

# Match a complete output line rather than a substring.
# Args: $1 — newline-delimited output; $2 — exact line to find.
contains_line() {
  [[ $'\n'$1$'\n' == *$'\n'"$2"$'\n'* ]]
}

# Cache formula and cask catalogs for this run.
formula_catalog='' cask_catalog='' formula_loaded=false cask_loaded=false brew_refreshed=false

# Load the requested catalog and check for an exact name.
# Args: $1 — formula or cask; $2 — package name; $3 — operation context.
brew_catalog_has() {
  local kind=$1 package=$2 context=$3
  if [[ $kind == formula ]]; then
    if ! $formula_loaded; then
      formula_catalog=$(brew formulae) || command_failed "$context" brew formulae
      formula_loaded=true
    fi
    contains_line "$formula_catalog" "$package" || return 1
  else
    if ! $cask_loaded; then
      cask_catalog=$(brew casks) || command_failed "$context" brew casks
      cask_loaded=true
    fi
    contains_line "$cask_catalog" "$package" || return 1
  fi
}

# Install a Homebrew package, returning 1 only for a catalog miss.
# Args: $1 — provider token; $2 — package name; $3 — operation context.
brew_try() {
  local provider=$1 package=$2 context=$3 kind installed
  case $provider in
    brew-formula) kind=formula ;;
    brew-cask) kind=cask ;;
  esac

  installed=$(brew list "--$kind" -1) || command_failed "$context" brew list "--$kind" -1
  if contains_line "$installed" "$package"; then
    return 0
  fi

  # Refresh both catalogs once before trusting any miss.
  if ! brew_catalog_has "$kind" "$package" "$context"; then
    if $brew_refreshed; then
      return 1
    fi
    run "$context (refresh catalog)" brew update
    brew_refreshed=true formula_loaded=false cask_loaded=false
    brew_catalog_has "$kind" "$package" "$context" || return 1
  fi

  # Approve Homebrew's install plan without bypassing macOS or sudo prompts.
  HOMEBREW_NO_ASK=1 run "$context" brew install "--$kind" "$package"
}

# Try the row's native provider; only a confirmed catalog miss allows fallback.
# Args: $1 — manifest row index.
try_native() {
  local i=$1 package context
  package=${manifest_package[i]}
  context=$(row_context "$i")
  case ${manifest_provider[i]} in
    brew-*) brew_try "${manifest_provider[i]}" "$package" "$context" ;;
    apt)
      if apt_installed "$package" "$context"; then
        return 0
      fi
      apt_candidate "$package" "$context" || return 1
      apt_run "$context" install -y --no-install-recommends "$package"
      ;;
  esac
}

# Prepare stable Rust without changing the user's default toolchain.
# Args: $1 — operation context.
setup_rust() {
  local context=$1 prefix rustc

  # Locate Rustup in user, system, or Homebrew paths.
  if [[ -d $HOME/.cargo/bin ]]; then
    export PATH="$HOME/.cargo/bin:$PATH"
  fi
  if ! command -v rustup >/dev/null && ! command -v rustup-init >/dev/null; then
    # Modern Brew rustup is keg-only; older releases may expose rustup-init.
    prefix=$(brew --prefix rustup) || command_failed "$context" brew --prefix rustup
    export PATH="$prefix/bin:$PATH"
  fi

  # Initialize older Rustup installations without modifying shell profiles.
  if ! command -v rustup >/dev/null && command -v rustup-init >/dev/null; then
    run "$context" rustup-init -y --no-modify-path --default-toolchain none
    export PATH="$HOME/.cargo/bin:$PATH"
  fi
  command -v rustup >/dev/null || fail "$context: rustup not found"
  if ! rustup run stable rustc --version >/dev/null 2>&1; then
    run "$context" rustup toolchain install stable --profile minimal --no-self-update
  fi

  # Brew's keg-only rustup may not provide the rustc/rustdoc proxies Cargo
  # expects on PATH. Use the selected toolchain's binaries, not system Rust.
  rustc=$(rustup which --toolchain stable rustc) || command_failed "$context" rustup which --toolchain stable rustc
  stable_bin=${rustc%/*}
}

# Install full-profile packages by provider priority, deferring language tools.
full_packages() {
  local i j key tier selected context stable_bin tried=''
  local -a seen=() deferred=()

  # Resolve each package key in its first appearance order.
  for i in "${!manifest_line[@]}"; do
    matches "$i" && [[ ${manifest_phase[i]} == packages ]] || continue
    key=${manifest_key[i]}
    # Skip processed keys; the array guard supports Bash 3.2 with nounset.
    for j in ${seen[@]+"${seen[@]}"}; do
      [[ $j != "$key" ]] || continue 2
    done
    seen+=("$key")
    selected=false tried=''

    # Search tiers first, keeping manifest order within tiers.
    for tier in 1 2 3; do
      for j in "${!manifest_line[@]}"; do
        # Filter to applicable alternatives for the same key.
        matches "$j" && [[ ${manifest_phase[j]} == packages && ${manifest_key[j]} == "$key" ]] || continue
        [[ $(priority "${manifest_provider[j]}") == "$tier" ]] || continue
        if [[ $tier == 3 ]]; then
          # Reserve the language fallback until native installs finish.
          deferred+=("$j")
        elif ! try_native "$j"; then
          # Record confirmed misses and keep searching this tier.
          tried+=" $(row_context "$j")"
          continue
        fi
        selected=true
        break 2 # Leave both the row and tier loops once selected.
      done
    done
    $selected || fail "no available candidate for $key; catalog misses:$tried"
  done

  # Queue Rustup components after the deferred language packages.
  for i in "${!manifest_line[@]}"; do
    matches "$i" && [[ ${manifest_phase[i]} == toolchain ]] || continue
    deferred+=("$i")
  done

  # Prepare stable Rust only if deferred work needs it.
  for i in ${deferred[@]+"${deferred[@]}"}; do
    case ${manifest_provider[i]} in
      cargo|rustup-component)
        setup_rust "$(row_context "$i")"
        break
        ;;
    esac
  done

  # Run deferred installers with their selected toolchain and options.
  for i in ${deferred[@]+"${deferred[@]}"}; do
    context=$(row_context "$i")
    case ${manifest_provider[i]} in
      cargo)
        local -a args=("${manifest_package[i]}")
        if [[ -n ${manifest_option[i]} ]]; then
          args+=("${manifest_option[i]}")
        fi
        PATH="$stable_bin:$PATH" run "$context" rustup run stable cargo install "${args[@]}"
        ;;
      npm)
        command -v npm >/dev/null || fail "$context: npm not found; declare its runtime in packages"
        run "$context" npm install --global "${manifest_package[i]}"
        ;;
      rustup-component) run "$context" rustup component add --toolchain stable "${manifest_package[i]}" ;;
    esac
  done
}

# Validate the inventory, then list or install the selected profile.
# Args: $1 — full or remote profile; $2 — optional --list flag.
main() {
  profile=$1
  shift
  case $profile in
    full|remote) ;;
    *) fail 'expected full or remote profile' ;;
  esac
  if (( $# > 1 )) || [[ $# == 1 && $1 != --list ]]; then
    fail 'usage: installer [--list]'
  fi

  # Validate the inventory even when only listing candidates.
  check_platform
  manifest_load "$repo/packages.list"
  if (( $# == 1 )); then
    list_rows
    return
  fi

  # Install and link only what the profile selects.
  if [[ $profile == remote ]]; then
    required_apt_set packages
    stow_configs "$repo/stow" tmux nvim
  else
    setup_brew
    full_packages
    stow_configs "$repo/stow"

    # Apply preferences only after packages and links are in place.
    if [[ $platform == macos ]]; then
      # shellcheck source=scripts/osx.sh
      . "$repo/scripts/osx.sh"
      setup_osx
      printf 'macOS defaults applied; restart when convenient.\n'
      setup_github_ssh
    fi
  fi
}

main "$@"

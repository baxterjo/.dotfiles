#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

# Resolve the checkout and load the installer helpers.
repo=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
# shellcheck source=scripts/log.sh
. "$repo/scripts/log.sh"
# shellcheck source=scripts/manifest.sh
. "$repo/scripts/manifest.sh"
# shellcheck source=scripts/stow.sh
. "$repo/scripts/stow.sh"

# Diagnostics shared by all package providers.

fail() {
  log error "$@"
  exit 1
}

# Print the failing command with shell quoting and exit.
# Args: $1 — operation context; $2... — command and arguments.
command_failed() {
  local context=$1 command
  shift
  printf -v command ' %q' "$@"
  fail "$context: command failed:$command"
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
  manifest_matches "${manifest_platform[i]}" "$target" &&
    [[ ${manifest_profile[i]} == both || ${manifest_profile[i]} == "$profile" ]]
}

# Prefer an exact distribution ID over a derivative's family hints.
linux_target() {
  local release=/etc/os-release ID='' ID_LIKE='' token family='' candidate
  local -a parents
  [[ -e $release ]] || release=/usr/lib/os-release
  [[ -r $release ]] || fail 'Cannot identify Linux distribution: missing os-release'
  # shellcheck source=/dev/null
  . "$release"
  case $ID in
    debian|ubuntu) target=deb-linux; return ;;
    arch) target=arch-linux; return ;;
    '') fail 'Missing ID in os-release' ;;
  esac
  read -r -a parents <<<"$ID_LIKE"
  for token in ${parents[@]+"${parents[@]}"}; do
    case $token in
      debian|ubuntu) candidate=deb-linux ;;
      arch) candidate=arch-linux ;;
      *) continue ;;
    esac
    [[ -z $family || $family == "$candidate" ]] || fail "Ambiguous Linux family: $ID_LIKE"
    family=$candidate
  done
  [[ -n $family ]] || fail "Unsupported Linux distribution: $ID"
  target=$family
}

# Detect the host platform and reject unsupported profile combinations.
check_platform() {
  local kernel tool
  local -a tools
  kernel=$(uname -s) || command_failed platform uname -s
  case $kernel in
    Darwin)
      platform=macos target=macos backend=''
      [[ $profile == full ]] || fail 'remote requires supported Linux; use full setup on macOS'
      ;;
    Linux)
      platform=linux
      linux_target
      case $target in
        deb-linux) backend=apt; tools=(apt-get apt-cache dpkg-query) ;;
        arch-linux) backend=pacman; tools=(pacman) ;;
      esac
      for tool in "${tools[@]}"; do
        command -v "$tool" >/dev/null || fail "$target requires $backend ($tool not found)"
      done
      ;;
    *) fail "unsupported platform: $kernel" ;;
  esac
}

# Print matching inventory rows without running any package managers.
list_rows() {
  local i
  printf 'Profile: %s (%s%s)\n' "$profile" "$target" "${backend:+; native=$backend}"
  printf 'PHASE PLATFORM PROFILE KEY PROVIDER PACKAGE [ARGS]\n'

  for i in "${!manifest_line[@]}"; do
    matches "$i" || continue
    printf '%s %s %s %s %s %s%s\n' "${manifest_phase[i]}" "${manifest_platform[i]}" \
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
    log info 'Refreshing APT package lists...'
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
# Args: $@ — applicable apt row indexes.
install_apt_rows() {
  local i package context
  # Collect packages that are not already installed.
  local -a missing=()
  for i in "$@"; do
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
    log info "Installing with APT: ${packages[*]}"
    apt_run "${contexts[*]}" install -y --no-install-recommends "${packages[@]}"
  fi
}

# Use the user's current sync databases. Never refresh or upgrade Arch here.
# Args: $@ — applicable native row indexes.
install_pacman_rows() {
  local i installed package context
  local advice='Check configured repositories and system updates before retrying'
  local -a packages=() contexts=() cmd=(pacman)
  (( $# )) || return 0
  installed=$(pacman -Qq) || command_failed "$(row_context "$1"): $advice" pacman -Qq
  for i in "$@"; do
    package=${manifest_package[i]}
    [[ $'\n'$installed$'\n' == *$'\n'"$package"$'\n'* ]] && continue
    context=$(row_context "$i")
    run "$context: $advice" pacman -Si "$package" >/dev/null
    packages+=("$package")
    contexts+=("$context")
  done

  if [[ -n ${packages[0]:-} ]]; then
    (( EUID == 0 )) || cmd=(sudo pacman)
    log info "Installing with pacman: ${packages[*]}"
    run "${contexts[*]}: $advice" "${cmd[@]}" -S --needed --noconfirm "${packages[@]}"
  fi
}

# Run a trusted repo-local step in this shell so it can update PATH.
# Args: $1 — absolute script path.
run_custom() {
  log debug "Running bootstrap step: ${1##*/}"
  # shellcheck source=/dev/null
  . "$1" "$platform"
}

# Dispatch nonempty batches using the backend selected at startup.
install_native_rows() {
  (( $# )) || return 0
  case $backend in
    apt) install_apt_rows "$@" ;;
    pacman) install_pacman_rows "$@" ;;
    *) fail 'No native package manager selected' ;;
  esac
}

# Check selected custom scripts before changing anything.
validate_custom_steps() {
  local i script
  for i in "${!manifest_line[@]}"; do
    matches "$i" && [[ ${manifest_provider[i]} == custom ]] || continue
    script=$repo/scripts/${manifest_package[i]}.sh
    [[ -f $script && -r $script ]] || fail "$(row_context "$i"): cannot read $script"
  done
}

# Run one phase in manifest order, batching adjacent native packages.
setup_packages() {
  local phase=$1 i
  local -a native_rows=()
  for i in "${!manifest_line[@]}"; do
    matches "$i" && [[ ${manifest_phase[i]} == "$phase" ]] || continue
    if [[ ${manifest_provider[i]} == native ]]; then
      native_rows+=("$i")
      continue
    fi
    install_native_rows ${native_rows[@]+"${native_rows[@]}"}
    native_rows=()
    case ${manifest_provider[i]} in
      custom) run_custom "$repo/scripts/${manifest_package[i]}.sh" ;;
      brew-formula) install_brew brew-formula "${manifest_package[i]}" "$(row_context "$i")" ;;
      *) fail "$(row_context "$i"): unsupported provider for $phase" ;;
    esac
  done
  install_native_rows ${native_rows[@]+"${native_rows[@]}"}
}

# Install the declared Homebrew package unless it is already installed.
# Args: $1 — provider token; $2 — package name; $3 — operation context.
install_brew() {
  local provider=$1 package=$2 context=$3 kind installed
  command -v brew >/dev/null || fail "$context: brew not found; enable the Homebrew bootstrap step or put brew on PATH"
  case $provider in
    brew-formula) kind=formula ;;
    brew-cask) kind=cask ;;
  esac

  installed=$(brew list "--$kind" -1) || command_failed "$context" brew list "--$kind" -1
  if [[ $'\n'$installed$'\n' == *$'\n'"$package"$'\n'* ]]; then
    log debug "Already installed with Homebrew: $package"
    return 0
  fi

  log info "Installing with Homebrew: $package"
  # Approve Homebrew's install plan without bypassing macOS or sudo prompts.
  HOMEBREW_NO_ASK=1 run "$context" brew install "--$kind" "$package"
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

# Install full-profile packages from their declared providers, deferring language tools.
full_packages() {
  local i context stable_bin
  local -a deferred=()

  for i in "${!manifest_line[@]}"; do
    matches "$i" && [[ ${manifest_phase[i]} == packages ]] || continue
    case ${manifest_provider[i]} in
      brew-*) install_brew "${manifest_provider[i]}" "${manifest_package[i]}" "$(row_context "$i")" ;;
      native) install_native_rows "$i" ;;
      cargo|npm) deferred+=("$i") ;;
    esac
  done

  # Queue Rustup components after the deferred language packages.
  for i in "${!manifest_line[@]}"; do
    matches "$i" && [[ ${manifest_phase[i]} == toolchain ]] || continue
    deferred+=("$i")
  done

  if [[ -n ${deferred[0]:-} ]]; then
    log info 'Installing language tools and toolchain components...'
  fi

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

  log info "Starting $profile installation ($target)."
  validate_custom_steps
  log info 'Preparing installation prerequisites...'
  setup_packages bootstrap

  # Link configs before applications can create conflicting defaults.
  stow_configs "$repo/stow" "$profile"

  log info 'Installing applications and tools...'
  if [[ $profile == remote ]]; then
    setup_packages packages
  else
    full_packages

    # Apply preferences only after packages and links are in place.
    if [[ $platform == macos ]]; then
      # shellcheck source=scripts/osx.sh
      . "$repo/scripts/osx.sh"
      setup_osx
      log success 'macOS defaults applied; restart when convenient.'
      setup_github_ssh
    fi
  fi
  log success "$profile installation complete."
}

main "$@"

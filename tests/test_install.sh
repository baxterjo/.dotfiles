#!/usr/bin/env bash
# Test installer profiles, declared providers, and failure handling with mocked tools.
# Use real GNU Stow in temporary homes to check conflicts, links, and local-state preservation.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

# Copy the checkout into a path containing spaces.
root=$PWD
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
fixture="$tmp/checkout with spaces"
mkdir -p "$fixture/scripts" "$tmp/elsewhere" "$tmp/bin" "$tmp/home"
cp install.sh "$fixture/"
cp scripts/{log,manifest,stow,osx}.sh "$fixture/scripts/"

# Keep both release paths inside the fixture, including on Linux hosts.
runner=$(<scripts/install.sh)
runner=${runner//\/etc\/os-release/\"\$MOCK_ROOT\/os-release\"}
runner=${runner//\/usr\/lib\/os-release/\"\$MOCK_ROOT\/fallback\"}
printf '%s\n' "$runner" >"$fixture/scripts/install.sh"
release=$tmp/os-release
# Isolate the mocked Brew prefixes from the real host.
homebrew=$(<scripts/homebrew.sh)
homebrew=${homebrew//\/opt\/homebrew/\"\$MOCK_ROOT\/opt\"}
homebrew=${homebrew//\/usr\/local/\"\$MOCK_ROOT\/local\"}
homebrew=${homebrew//\/home\/linuxbrew\/\.linuxbrew/\"\$MOCK_ROOT\/linuxbrew\"}
printf '%s\n' "$homebrew" >"$fixture/scripts/homebrew.sh"
export MOCK_ROOT=$tmp MOCK_LOG=$tmp/commands
mkdir -p "$fixture/stow"/{tmux,nvim,pi,ssh}
printf '%s\n' 'nvim both fold .config' 'pi full fold .pi,.pi/agent' 'ssh full no-fold .ssh' 'tmux both fold' >"$fixture/stow/packages.list"
for package in pi ssh; do
  cp "stow/$package/.stow-local-ignore" "$fixture/stow/$package/"
done

# Intentionally put no host managers in PATH (even on Brew-equipped CI).
for tool in dirname mktemp rm mkdir ln; do
  ln -s "$(command -v "$tool")" "$tmp/bin/$tool"
done
ln -s "$BASH" "$tmp/bin/bash"
cp tests/mock_provider.sh "$tmp/driver"
chmod +x "$tmp/driver"
for tool in uname pacman apt-cache dpkg-query apt-get sudo curl brew rustup npm stow defaults nvram ssh-keygen ssh-add; do
  ln -s "$tmp/driver" "$tmp/bin/$tool"
done

# List some language tools before native packages to check deferred installs.
printf '%s\n' \
  'bootstrap linux full curl native curl' \
  'bootstrap linux full homebrew custom' \
  'bootstrap macos full homebrew custom' \
  'bootstrap macos full stow brew-formula' \
  'packages all full audit cargo cargo-audit --features=fix' \
  'packages all full editor brew-formula editor-brew' \
  'packages linux full linux-tool native linux-tool-apt' \
  'packages all full native brew-formula native-brew' \
  'packages all full js npm dotfiles-npm' \
  'packages macos full window brew-cask window-app' \
  'toolchain all full clippy rustup-component clippy' \
  'packages linux both tmux native tmux' \
  'packages linux remote neovim native neovim' >"$fixture/packages.list"
cp "$fixture/packages.list" "$tmp/full.list"
cp packages.list "$tmp/remote.list"

# Print the failing assertion, recent calls, and installer output.
# Args: $@ — diagnostic words.
fail() {
  printf '%s\n' "$*" >&2
  printf '%s\n' '--- calls ---' >&2
  tail -n 50 "$MOCK_LOG" >&2
  tail -n 30 "$tmp/output" >&2
  exit 1
}

# Assertions against the mock call log and captured installer output.
called() {
  grep -Fq -- "$1" "$MOCK_LOG" || fail "missing call: $1"
}

not_called() {
  if grep -Fq -- "$1" "$MOCK_LOG"; then
    fail "unexpected call: $1"
  fi
}

# Args: $1 — literal log fragment; $2 — expected matching line count.
count() {
  local n
  n=$(grep -Fc -- "$1" "$MOCK_LOG" || true)
  [[ $n == "$2" ]] || fail "expected $2 calls, got $n: $1"
}

output() {
  grep -Fq -- "$1" "$tmp/output" || fail "missing output: $1"
}

# Require that the first matching call precede the second.
# Args: $1 — earlier call fragment; $2 — later call fragment.
before() {
  local first second
  first=$(grep -nF -- "$1" "$MOCK_LOG" | head -n 1)
  second=$(grep -nF -- "$2" "$MOCK_LOG" | head -n 1)
  [[ ${first%%:*} -lt ${second%%:*} ]] || fail "out of order: $1 before $2"
}

# Run a fixture launcher with isolated tools and capture the output.
# Args: $1 — fixture entry point; $2... — launcher arguments.
invoke() {
  local entry=$1
  shift

  : >"$MOCK_LOG"
  (
    cd "$tmp/elsewhere"
    PATH="$tmp/bin" HOME="$tmp/home" "$fixture/$entry" "$@"
  ) >"$tmp/output" 2>&1 </dev/null
}

ok() {
  invoke "$@" || fail "failed: $*"
}

reject() {
  if invoke "$@"; then
    fail "unexpected success: $*"
  fi
}

# Check listing and validation without invoking package managers.
export MOCK_OS=Linux
reject install.sh --list
output 'missing os-release'
printf 'ID=ubuntu\n' >"$tmp/fallback"
ok install.sh --list
output 'deb-linux; native=apt'
for invalid in 'ID=archish' 'ID_LIKE=arch' 'ID=other ID_LIKE=debianish' 'ID=other ID_LIKE="arch debian"'; do
  printf '%s\n' "$invalid" >"$release"
  reject install.sh --list
  count '|' 1
done
printf 'ID=mint\nID_LIKE="ubuntu debian"\n' >"$release"
ok install.sh --list
output 'deb-linux; native=apt'
printf 'ID=debian\n' >"$release"
output 'bootstrap linux full homebrew custom homebrew'
output 'editor-brew'
not_called 'brew|'
not_called 'apt-'
not_called 'stow|--'
reject install.sh --unknown
[[ ! -s $MOCK_LOG ]] || fail 'invalid arguments ran commands'
reject install.sh --list extra
[[ ! -s $MOCK_LOG ]] || fail 'extra arguments ran commands'
printf '%s\n' 'packages macos remote sneaky brew-formula sneaky' >>"$fixture/packages.list"
reject install.sh
output 'packages.list:14:'
count '|' 1 # uname only; even the unselected invalid row blocks Brew.
cp "$tmp/full.list" "$fixture/packages.list"

# Removing the custom row disables Brew setup, even for a full install.
# An explicit script name works independently of the inventory key.
grep -v '^bootstrap linux full homebrew custom' "$tmp/full.list" >"$fixture/packages.list"
ok install.sh
not_called 'brew|--version'
not_called 'curl|'
printf '%s\n' 'bootstrap linux full missing custom no-such-script' >>"$fixture/packages.list"
reject install.sh
output 'missing [custom/no-such-script]: cannot read'
not_called 'apt-get|'
# shellcheck disable=SC2016
printf '%s\n' 'printf "%s\n" "custom-step|ran" >> "$MOCK_LOG"' >"$fixture/scripts/check.sh"
grep -v '^bootstrap linux full homebrew custom' "$tmp/full.list" >"$fixture/packages.list"
printf '%s\n' 'bootstrap linux full check-step custom check' >>"$fixture/packages.list"
ok install.sh
before 'apt-get|install|-y|--no-install-recommends|curl' 'custom-step|ran'
before 'custom-step|ran' 'stow|--simulate|'
before 'stow|--dir|' 'brew|install|--formula|editor-brew'
cp "$tmp/full.list" "$fixture/packages.list"

# Reuse installed bootstrap prerequisites for regular full-profile scenarios.
export MOCK_APT_INSTALLED=curl
# Verify progress and that native installs precede deferred language tools on Linux.
DOTFILES_DEBUG=1 ok install.sh
output 'dotfiles [INFO] Preparing installation prerequisites...'
output 'dotfiles [DEBUG] Running bootstrap step: homebrew.sh'
output 'dotfiles [SUCCESS] Stow: configs linked successfully.'
output 'dotfiles [INFO] Installing applications and tools...'
output 'dotfiles [SUCCESS] full installation complete.'
if grep -Fq $'\033' "$tmp/output"; then
  fail 'Installer output used terminal colors when redirected'
fi
called 'brew|install|--formula|editor-brew'
called 'apt-get|install|-y|--no-install-recommends|linux-tool-apt'
count 'apt-get|-o|APT::Update::Error-Mode=any|update' 1
called 'rustup|run|stable|cargo|install|cargo-audit|--features=fix'
called 'rustup|component|add|--toolchain|stable|clippy'
called 'npm|install|--global|dotfiles-npm'
before '|native-brew' '|cargo|install|'
before '|cargo|install|' '|component|add|'
not_called '|cask'
not_called 'xcode-select|'
not_called 'defaults|'
not_called 'nvram|'
count 'stow|' 4

# A missing formula fails at Brew, without a catalog probe or provider switch.
MOCK_FORMULA_MISS=editor-brew reject install.sh
output 'No available formula: editor-brew'
output 'editor [brew-formula/editor-brew]: command failed: brew install --formula editor-brew'
not_called 'brew|update'
not_called 'brew|formulae'
not_called 'apt-get|install|'
not_called '|cargo|install|'
before 'stow|--dir|' 'brew|install|--formula|editor-brew'

# Stable Rust setup stays deferred until native installs finish.
MOCK_STABLE_MISSING=1 ok install.sh
called 'rustup|toolchain|install|stable|--profile|minimal|--no-self-update'
before '|native-brew' '|toolchain|install|'

# Exercise a Rustup installation that exposes only rustup-init.
rm "$tmp/bin/rustup"
ln -s "$tmp/driver" "$tmp/bin/rustup-init"
ok install.sh
called 'rustup-init|-y|--no-modify-path|--default-toolchain|none'
called 'home/.cargo/bin/rustup|run|stable|cargo|install|cargo-audit|--features=fix'
rm "$tmp/bin/rustup-init" "$tmp/home/.cargo/bin/rustup"
ln -s "$tmp/driver" "$tmp/bin/rustup"

# Check that installed packages are reused and errors stop setup.
MOCK_BREW_INSTALLED=editor-brew ok install.sh
not_called '|install|--formula|editor-brew'
MOCK_BREW_FAIL=editor-brew reject install.sh
output 'command failed: brew install --formula editor-brew'
not_called 'apt-get|install|'
MOCK_APT_MISS=linux-tool-apt reject install.sh
output 'linux-tool [native/linux-tool-apt]: no apt candidate'
not_called 'apt-get|install|'
MOCK_APT_POLICY_FAIL=linux-tool-apt reject install.sh
output 'command failed: apt-cache policy linux-tool-apt'
before 'stow|--dir|' 'apt-cache|policy|linux-tool-apt'
MOCK_APT_UPDATE_FAIL=1 reject install.sh
output 'command failed:'
not_called '|policy|'
before 'stow|--dir|' 'apt-get|-o|APT::Update::Error-Mode=any|update'
MOCK_STOW_FAIL=1 reject install.sh
output 'dotfiles [ERROR] Stow simulate failed.'
output 'Move or back up'
if grep -Fq 'installation complete.' "$tmp/output"; then
  fail 'Installer reported success after a Stow failure'
fi
count 'stow|' 1
not_called 'brew|install|'
not_called 'apt-get|'

# Check macOS casks, defaults, and remote profile rejection.
export MOCK_OS=Darwin
ok install.sh --list
output 'window-app'
count '|' 1

ok install.sh
called 'brew|install|--cask|window-app'
not_called 'apt-get|'
not_called 'curl|'
called 'defaults|write'
before 'brew|--version' 'brew|install|--formula|stow'
before 'brew|install|--formula|stow' 'stow|--simulate|'
before 'stow|--dir|' 'brew|install|--cask|window-app'
before 'stow|--dir|' 'defaults|write'
output 'restart when convenient'
not_called 'shutdown'
not_called 'ssh-keygen|'

MOCK_STOW_FAIL=1 reject install.sh
not_called 'brew|install|--cask|'
not_called 'defaults|'
MOCK_BREW_FAIL=stow reject install.sh
not_called 'stow|--'
reject install.sh --remote
output 'use full setup on macOS'
not_called 'brew|'

# Exercise opted-in SSH setup under a disposable terminal.
ssh_home="$tmp/ssh-home"
folded_ssh="$fixture/stow/ssh/.ssh"
mkdir -p "$ssh_home" "$folded_ssh"
ln -s "$folded_ssh" "$ssh_home/.ssh"

# Run only the optional SSH setup with mocks and terminal stdin.
run_ssh_fixture() (
  : >"$MOCK_LOG"
  export HOME="$ssh_home" SSH_PASSPHRASE='' SSH_FIXTURE="$fixture/scripts/osx.sh" LOG_FIXTURE="$fixture/scripts/log.sh"
  local script_path command='. "$LOG_FIXTURE"; . "$SSH_FIXTURE"; setup_github_ssh'
  script_path=$(command -v script)
  case $(uname -s) in
    Darwin) set -- -q /dev/null bash -c "$command" ;;
    *) set -- -q -e -c "$command" /dev/null ;;
  esac
  PATH="$tmp/bin" SHELL="$BASH" "$script_path" "$@" >"$tmp/output" 2>&1 </dev/null
)

if run_ssh_fixture; then fail 'SSH setup accepted a folded Stow link'; fi
output 'requires ~/.ssh to be a real directory'
[[ -L $ssh_home/.ssh ]] || fail 'SSH setup modified the folded link'
not_called 'ssh-keygen|'
not_called 'ssh-add|'
rm "$ssh_home/.ssh"
mkdir -m 700 "$ssh_home/.ssh"
run_ssh_fixture || fail 'SSH setup refused a real directory'
called "ssh-keygen|-t|ed25519|-f|$ssh_home/.ssh/id_ed25519"
called "ssh-add|--apple-use-keychain|$ssh_home/.ssh/id_ed25519"

# Discover preinstalled Brew at both standard macOS prefixes.
rm "$tmp/bin/brew"
for prefix in opt local; do
  mkdir -p "$tmp/$prefix/bin"
  ln -s "$tmp/driver" "$tmp/$prefix/bin/brew"
  ok install.sh
  called "$prefix/bin/brew|shellenv|bash"
  not_called 'curl|'
  rm "$tmp/$prefix/bin/brew"
done

# Check sudo and native prerequisites before installing Homebrew.
if (( EUID != 0 )); then
  MOCK_SUDO_FAIL=1 reject install.sh
  output 'Homebrew bootstrap requires sudo access'
  not_called 'curl|'
  MOCK_BOOTSTRAP_PREFIX=opt ok install.sh
  before 'sudo|-v' 'curl|'
  called 'opt/bin/brew|shellenv|bash'
  rm "$tmp/opt/bin/brew"
  export MOCK_OS=Linux
  MOCK_APT_INSTALLED='' MOCK_BOOTSTRAP_PREFIX=linuxbrew ok install.sh
  before 'apt-get|install|-y|--no-install-recommends|curl' 'curl|'
  before 'sudo|-v' 'curl|'
  called 'linuxbrew/bin/brew|shellenv|bash'
  count 'apt-get|-o|APT::Update::Error-Mode=any|update' 1
  rm "$tmp/linuxbrew/bin/brew"
fi

# Confirm remote setup uses apt even when Brew exists.
export MOCK_OS=Linux
ln -s "$tmp/driver" "$tmp/bin/brew"
cp "$tmp/remote.list" "$fixture/packages.list"
ok install.sh --remote --list
output 'Profile: remote (deb-linux; native=apt)'
output 'ca-certificates native ca-certificates'
output 'git native git'
output 'neovim native neovim'
output 'tmux native tmux'
output 'stow native stow'
count '|' 1
ok install.sh --remote
count '|update' 1
count 'apt-get|install|' 2
before 'apt-get|install|-y|--no-install-recommends|git|stow' 'stow|--simulate|'
before 'stow|--dir|' 'apt-cache|policy|tmux'
called 'apt-get|install|-y|--no-install-recommends|ca-certificates|neovim|tmux'
[[ $(grep -cF 'stow|--' "$MOCK_LOG") == 2 &&
   $(grep -cE '^stow\|.*\|--stow\|nvim\|tmux$' "$MOCK_LOG") == 2 ]] ||
  fail 'remote linked groups other than tmux and nvim'
not_called 'brew|'
not_called 'rustup|'
not_called 'npm|'
not_called 'curl|'
not_called 'defaults|'

# Verify remote reruns, missing candidates, and apt failures.
MOCK_APT_INSTALLED=all ok install.sh --remote
not_called 'apt-get|'
not_called 'apt-cache|'
count 'stow|' 2
MOCK_APT_INSTALLED=git ok install.sh --remote
called 'apt-get|install|-y|--no-install-recommends|ca-certificates|neovim|tmux'
not_called 'apt-cache|policy|git'
MOCK_APT_MISS=tmux reject install.sh --remote
output 'tmux [native/tmux]: no apt candidate'
count 'apt-get|install|' 1 # Only Git and Stow are installed.
before 'stow|--dir|' 'apt-cache|policy|tmux'
MOCK_STOW_FAIL=1 reject install.sh --remote
count 'apt-get|install|' 1
not_called 'apt-cache|policy|tmux'
MOCK_DPKG_FAIL=1 reject install.sh --remote
output 'command failed: dpkg-query'
not_called 'apt-get|'
MOCK_APT_INSTALL_FAIL=1 reject install.sh --remote
output 'apt-get install -y --no-install-recommends git stow'
not_called 'apt-cache|policy|tmux'
not_called 'stow|--'
MOCK_APT_INSTALLED=git MOCK_APT_INSTALL_FAIL=1 reject install.sh --remote
output 'apt-get install -y --no-install-recommends stow'
not_called 'stow|--'
# Compare the actual bootstrap command with each family's listed targets.
for distro in debian arch; do
  printf 'ID=%s\n' "$distro" >"$release"
  ok install.sh --list
  count '|' 1
  targets=$(awk '$1 == "bootstrap" && $5 == "native" {print $6}' "$tmp/output" | paste -sd '|' -)
  if [[ $distro == debian ]]; then
    output 'Profile: full (deb-linux; native=apt)'
    [[ $targets == 'build-essential|ca-certificates|curl|file|git|stow|procps' ]] || fail 'Debian inventory'
    MOCK_APT_INSTALLED='' ok install.sh
    before "apt-get|install|-y|--no-install-recommends|$targets" 'brew|--version'
    before 'brew|--version' 'stow|--simulate|'
    not_called 'brew|install|--formula|stow'
    not_called 'pacman|'
  else
    output 'Profile: full (arch-linux; native=pacman)'
    [[ $targets == 'base-devel|ca-certificates|curl|file|git|stow|procps-ng' ]] || fail 'Arch inventory'
    ok install.sh
    before "pacman|-S|--needed|--noconfirm|$targets" 'brew|--version'
    before 'brew|--version' 'stow|--simulate|'
    before 'stow|--dir|' '|cargo|install|'
    not_called 'brew|install|--formula|stow'
    not_called 'apt-'
  fi
done

printf 'ID=derivative\nID_LIKE="other arch"\n' >"$release"
ok install.sh --remote --list
output 'Profile: remote (arch-linux; native=pacman)'
count '|' 1
[[ $(awk '$5 == "native" {print $6}' "$tmp/output" | paste -sd '|' -) == 'git|stow|ca-certificates|neovim|tmux' ]] || fail 'Arch remote inventory'
ok install.sh --remote
count 'pacman|-Qq' 2
count 'pacman|-S|' 2
before 'pacman|-S|--needed|--noconfirm|git|stow' 'stow|--simulate|'
before 'stow|--dir|' 'pacman|-Si|tmux'
called 'pacman|-S|--needed|--noconfirm|ca-certificates|neovim|tmux'
count '|--stow|nvim|tmux' 2
not_called 'brew|'
not_called 'apt-'
not_called 'rustup|'
MOCK_PACMAN_INSTALLED=git ok install.sh --remote
not_called 'pacman|-Si|git'
called 'pacman|-S|--needed|--noconfirm|ca-certificates|neovim|tmux'
MOCK_PACMAN_INSTALLED=$'git\nca-certificates\nneovim\nstow\ntmux' ok install.sh --remote
not_called 'pacman|-S'
count 'stow|' 2
MOCK_QUERY_FAIL=1 reject install.sh --remote
output 'command failed: pacman -Qq'
not_called 'pacman|-S'
MOCK_PACMAN_MISS=tmux reject install.sh --remote
output 'tmux [native/tmux]'
count 'pacman|-S|' 1 # Only Git and Stow are installed.
before 'stow|--dir|' 'pacman|-Si|tmux'
MOCK_PACMAN_FAIL=1 reject install.sh --remote
output 'pacman -S --needed --noconfirm'
not_called 'stow|--'

# An installed alternative must never override the distribution.
rm "$tmp/bin/pacman"
reject install.sh --remote
output 'arch-linux requires pacman'
ln -s "$tmp/driver" "$tmp/bin/pacman"
printf 'ID=debian\nID_LIKE=arch\n' >"$release"
rm "$tmp/bin/apt-get"
reject install.sh --remote
output 'deb-linux requires apt'
reject install.sh
output 'deb-linux requires apt'

# Configs-only needs neither the installer runner nor its manifest or apt.
rm "$fixture/scripts/install.sh" "$fixture/packages.list"
ok install.sh --configs-only
count 'stow|' 4
count '|' 4 # A preflight and apply for each folding mode.
count '|--stow|nvim|pi|tmux' 2
count '|--no-folding|--stow|ssh' 2

# Reject combinations instead of bootstrapping or linking a different profile.
reject install.sh --configs-only --list
[[ ! -s $MOCK_LOG ]] || fail 'configs-only with --list ran commands'
reject install.sh --remote --configs-only
[[ ! -s $MOCK_LOG ]] || fail 'configs-only with --remote ran commands'
reject install.sh --bootstrap --configs-only
[[ ! -s $MOCK_LOG ]] || fail 'configs-only with --bootstrap ran commands'

# Prove real Stow rejects conflicts despite local configuration.
command -v stow >/dev/null || fail 'real GNU Stow is required for the conflict fixture'
real_home="$tmp/real home"
mkdir -p "$real_home/.pi/agent/sessions" "$real_home/.config/nvim"
printf 'private\n' >"$real_home/.pi/agent/auth.json"
printf 'session\n' >"$real_home/.pi/agent/sessions/test"
printf 'keep\n' >"$real_home/.config/nvim/init.lua"
printf '%s\n' '--adopt' >"$real_home/.stowrc"
if HOME="$real_home" "$root/install.sh" --configs-only >"$tmp/output" 2>&1; then
  fail 'Stow missed a real conflict'
fi
output 'Stow: checking for conflicts (simulation only)...'
output 'Move or back up'
output '.config/nvim/init.lua'
if grep -Eq 'Stow: (linking configs|configs linked successfully)' "$tmp/output"; then
  fail 'Stow reported linking after a failed simulation'
fi
[[ ! -e $real_home/.tmux.conf && $(<"$real_home/.config/nvim/init.lua") == keep ]] || fail 'Stow conflict modified files'

# Verify reruns preserve the backup and local Pi state.
mv "$real_home/.config/nvim/init.lua" "$real_home/init.lua.backup"
for attempt in 1 2; do
  HOME="$real_home" "$root/install.sh" --configs-only >"$tmp/output" 2>&1 || fail "real Stow attempt $attempt"
  output 'Stow: checking for conflicts (simulation only)...'
  output 'Stow: linking configs...'
  output 'Stow: configs linked successfully.'
  [[ -L $real_home/.tmux.conf && -L $real_home/.config/nvim/init.lua && -L $real_home/.pi/agent/settings.json ]] || fail 'missing links'
  [[ ! -L $real_home/.pi && ! -L $real_home/.pi/agent && $(<"$real_home/.pi/agent/auth.json") == private &&
     $(<"$real_home/.pi/agent/sessions/test") == session && $(<"$real_home/init.lua.backup") == keep ]] || fail 'local state changed'
done

. scripts/log.sh
. scripts/stow.sh

# A fresh remote install leaves the shared config directory real.
remote_home="$tmp/remote-home"
mkdir "$remote_home"
HOME="$remote_home" stow_configs "$root/stow" remote >"$tmp/output" 2>&1 || fail 'Fresh remote Stow failed'
[[ -d $remote_home/.config && ! -L $remote_home/.config && -L $remote_home/.config/nvim ]] ||
  fail 'Expected a real .config with a folded Neovim directory'

# Configs-only must reject a legacy SSH fold before invoking Stow.
legacy_ssh_home="$tmp/legacy-ssh-home"
mkdir "$legacy_ssh_home"
ln -s "$root/stow/ssh/.ssh" "$legacy_ssh_home/.ssh"
if HOME="$legacy_ssh_home" "$root/install.sh" --configs-only >"$tmp/output" 2>&1; then
  fail 'Accepted a folded .ssh directory'
fi
output "Expected a real directory at $legacy_ssh_home/.ssh"
[[ -L $legacy_ssh_home/.ssh && ! -e $legacy_ssh_home/.tmux.conf ]] || fail 'Modified links after rejecting .ssh'

# Conditional callers must stop on mktemp failure or empty output, even without errexit.
for mktemp_status in 1 0; do
  (
    cd "$tmp/elsewhere"
    mktemp() { return "$mktemp_status"; }
    rm() { printf 'Unexpected cleanup\n'; }
    stow() { printf 'Unexpected Stow invocation\n'; }
    if HOME="$remote_home" stow_configs "$root/stow" remote >"$tmp/output" 2>&1; then
      fail 'Accepted a missing scratch directory'
    fi
    output 'Could not create a temporary directory for Stow.'
    if grep -Fq 'Unexpected ' "$tmp/output"; then
      fail 'Continued after scratch directory setup failed'
    fi
  )
done

# A fresh install folds Pi's resource directories, but never its state boundaries.
pi_agent="$fixture/stow/pi/.pi/agent"
pi_home="$tmp/pi-home"
mkdir -p "$pi_agent"/{sessions,extensions,prompts,skills,themes} "$pi_home"
printf 'dummy\n' >"$pi_agent/auth.json"
printf 'dummy\n' >"$pi_agent/sessions/test"
printf 'dummy\n' >"$pi_agent/other-state.json"
printf '{}\n' >"$pi_agent/settings.json"
HOME="$pi_home" stow_configs "$fixture/stow" >"$tmp/output" 2>&1 || fail 'Fresh Pi fixture failed'
[[ ! -L $pi_home/.pi && ! -L $pi_home/.pi/agent && -L $pi_home/.pi/agent/settings.json &&
   ! -e $pi_home/.pi/agent/auth.json && ! -e $pi_home/.pi/agent/sessions &&
   ! -e $pi_home/.pi/agent/other-state.json ]] || fail 'Stow linked Pi local state'
for resource in extensions prompts skills themes; do
  mkdir "$pi_agent/$resource/new"
  [[ -L $pi_home/.pi/agent/$resource && -d $pi_home/.pi/agent/$resource/new ]] || fail "Pi $resource did not fold"
done

# An existing directory symlink must not let Stow write into the checkout.
unsafe_home="$tmp/unsafe-home"
mkdir -p "$unsafe_home/.pi"
ln -s "$pi_agent" "$unsafe_home/.pi/agent"
if HOME="$unsafe_home" stow_configs "$fixture/stow" >"$tmp/output" 2>&1; then
  fail 'Accepted a symlink at a Pi state boundary'
fi
output 'Expected a real directory'

# A conflict in the no-fold batch must also block links in the fold batch.
late_home="$tmp/late-home"
mkdir -p "$late_home/.ssh" "$fixture/stow/ssh/.ssh"
: >"$fixture/stow/ssh/.ssh/config"
: >"$late_home/.ssh/config"
if HOME="$late_home" stow_configs "$fixture/stow" >"$tmp/output" 2>&1; then
  fail 'Missed conflict in the no-fold batch'
fi
output '.ssh/config'
[[ ! -e $late_home/.pi/agent/settings.json ]] || fail 'Applied fold batch before preflighting no-fold batch'

# Skip leftover GnuPG state and link only SSH config.
legacy="$fixture/stow/gnupg"
ssh="$fixture/stow/ssh/.ssh"
keys_home="$tmp/keys-home"
mkdir -p "$legacy/.gnupg" "$ssh" "$keys_home"
touch "$legacy/.gnupg/gpg.conf" "$ssh/config" "$ssh/id_ed25519"
chmod 000 "$legacy"
if ! HOME="$keys_home" stow_configs "$fixture/stow" >"$tmp/output" 2>&1; then
  chmod 700 "$legacy"
  fail 'Stow could not skip the retired GnuPG group'
fi
chmod 700 "$legacy"
[[ ! -e $keys_home/.gnupg && -L $keys_home/.ssh/config && ! -e $keys_home/.ssh/id_ed25519 ]] ||
  fail 'Stow linked private state or missed SSH config'

printf 'Mock installers and real Stow fixtures passed\n'

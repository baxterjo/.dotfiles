# Installer maintenance and smoke tests

## Changing the inventory

Edit [`packages.list`](../packages.list), not the runner. Each row is
`phase platform profile key provider [package] [--features=...]`. The package
name defaults to the key; specify it when the provider uses a different name
(e.g. `packages linux full pinentry apt pinentry-curses`). Blank lines and `#`
comments are allowed. Select `macos`, `linux`, or `all` and `full`, `remote`, or
`both`. Use a common key only for candidates that satisfy the same requirement.
Do not declare the same provider twice for a key and phase if their selectors
overlap. Use plain package tokens, not shell quoting, globs, or commands.
The only option is a single Cargo token, e.g. `--features=fix,serde`.

- `bootstrap` is for full/Linux apt prerequisites and runs only if Linuxbrew is
  absent. `packages` holds normal packages; `toolchain` holds `rustup-component`
  rows. `brew-cask` is macOS only; `apt` is Linux only. Anything selectable by
  remote must be a Linux apt `packages` row. Keep that inventory deliberately
  minimal.
- Under `packages`, put a package's alternatives under the same key. Brew
  formulae and casks share the first tier, apt is second, and Cargo and npm
  share the third. Ties follow row order. Keys run in first-appearance order
  (for the selected platform/profile), with Cargo and npm deferred until after
  native packages. For future `npm` rows, make sure a native row or the host
  supplies `npm`. Rust toolchain and component operations explicitly target
  `stable` and do not change an existing default toolchain.
- Use canonical formula/cask tokens from the live [Homebrew JSON API](https://formulae.brew.sh/docs/api/)
  (`/api/formula.json`, `/api/cask.json`), not aliases or old tokens. For Linux
  rows, check that there is no macOS requirement and look for `x86_64_linux`,
  `arm64_linux`, or `all` bottles. Check apt fallbacks with `apt-cache policy
  <package>` after refreshing the target distro's configured catalog. Document
  mappings or platform exceptions next to the row; don't special-case names
  in the runner. Catalog presence is not an installability guarantee.
- Inspect with `./install.sh --list` or `./install.sh --remote --list`. The
  output shows candidates, not resolved choices: a lower priority number comes
  first, and `if-no-brew` denotes bootstrap. Run the syntax, manifest and
  installer fixtures in the README before requesting a smoke run.

If remote reports no apt candidate, ask the host administrator about its
configured repositories or use a supported host. The installer won't add apt
sources, switch providers, or install a newer Neovim than the distro supplies.
Successful package installation does not prove that Neovim plugins can run.

A Stow conflict is not resolved by automatic deletion or adoption. Move or
back up the reported paths (including stale symlinks from a different checkout
if applicable), then rerun. The helper ignores `.stowrc` options so local
`--adopt`/`--override` settings cannot change this behavior. Keep the checkout
or extracted archive in place after Stow creates links. Keep credentials, SSH
keys, Pi sessions, and machine-specific overrides outside the repository.

## Opt-in Linux smoke

Run from a clean local checkout or extracted archive with Docker and network
access (apt repositories, Homebrew and its bottle/source hosts, Rust dist
servers and crates.io for full). The container can read the mounted checkout,
so don't put local secrets in it:

```sh
./tests/smoke_linux.sh ubuntu-full
./tests/smoke_linux.sh ubuntu-remote
./tests/smoke_linux.sh debian-remote
```

Each command uses a fresh container, mounts the checkout read-only, and runs
the installer twice as a disposable non-root user with sudo. It checks the
package state, Stow links, and an unrelated home file after each run. The
remote checks compare the installed package set to apt's simulated dependency
plan and check that Brew and language toolchains remain absent. These networked
checks aren't part of push CI. Full can download large bottles and compile
several Cargo tools. Do not run real smoke tests on your working OS/account.

## macOS full-only smoke checklist

Use clean macOS VMs or other throwaway machines/accounts with GUI access,
network access, and administrator privileges. Capture the macOS version and
architecture with `sw_vers` and `uname -m`. Record any cask prompts, permissions,
failures or checks not run. Remote macOS is deliberately unsupported.

1. Start with no Homebrew or Command Line Tools. Run the standalone launcher
   from the README in Terminal before cloning. Verify it opens Apple's Command
   Line Tools dialog, waits for confirmation, and uses the installed Git to
   clone. If SSH isn't configured, choose HTTPS when prompted. Verify Homebrew
   installs after cloning. From the resulting checkout, run `./install.sh
   --list` and check that macOS formulae/casks are listed, Linux apt rows are
   absent, and there are no changes. Also test an extracted archive on a fresh
   Mac: the upstream Homebrew installer handles Command Line Tools in that path.
   For unattended runs after installing prerequisites, provision sudo access
   first; no SSH setup or reboot prompt should appear.
2. Load Brew's shell environment. Check the native prefix (`/opt/homebrew` on
   Apple Silicon, `/usr/local` on Intel), exact manifest formulae and casks,
   Cargo tools under `stable`, and the `rustfmt` and `clippy` components. Check
   every Stow group links into the checkout and that `~/.pi/agent` remains a
   real directory with local credentials and sessions intact.
3. Check representative preferences, e.g. `defaults read com.apple.finder
   ShowPathbar` and `defaults read com.apple.dock tilesize`, and the printed
   restart reminder. If testing optional SSH, set `SSH_PASSPHRASE` (the value
   is not used) and run in a terminal with a disposable keychain. Check key
   generation/registration and rerun without overwriting an existing key.
4. Run the full installer again with Brew already installed, first with its
   `bin` directory absent from `PATH` to exercise standard-prefix discovery.
   Verify existing formulae/casks are skipped and links and unrelated files are
   preserved. Also test existing Brew on `PATH` (e.g. `./dotfiles` in the same
   VM). Repeat on both architectures if available. Otherwise exercise the
   non-native path in the mocked fixtures, not by installing a second Brew on
   your machine. The mocks cover both macOS prefixes and fail-before-defaults
   on a Stow error; they don't prove that macOS GUI installs or settings work.

## Revamp verification (December 2026)

- Ubuntu 24.04.5 LTS x86_64: full passed both runs from a clean, read-only
  archive, including Linuxbrew, stable Rust, all six Cargo tools, both Rustup
  components, and the full Stow set. The rerun reused installed packages.
- Ubuntu 24.04.5 LTS and Debian 13 (trixie), both x86_64: remote passed both
  runs, including the apt package-set and Stow checks. The installed Neovim
  packages were 0.9.5 and 0.10.4 respectively; plugins were not exercised.
- The live Homebrew API contained all 44 canonical formula names and 11 cask
  tokens in the inventory. All 41 Linux-eligible formulae had a Linux bottle
  for both architectures (or an architecture-independent bottle) and no
  macOS requirement. The `telnet` formula requires macOS.
- Mock fixtures passed on Linux, including under Bash 3.2, and exercised both
  macOS Brew prefixes. No disposable macOS environment was available, so real
  fresh/preinstalled Brew, GUI casks, preferences and SSH were not verified.

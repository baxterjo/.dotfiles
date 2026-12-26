```
    ____        __  _____ __
   / __ \____  / /_/ __(_) /__  _____
  / / / / __ \/ __/ /_/ / / _ \/ ___/
 / /_/ / /_/ / /_/ __/ / /  __(__  )
/_____/\____/\__/_/ /_/_/\___/____/
```

[![shellcheck](https://github.com/baxterjo/.dotfiles/actions/workflows/shell.yml/badge.svg)](https://github.com/baxterjo/.dotfiles/actions/workflows/shell.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

My dotfiles to set up a dev environment in a **MacOS** or **Ubuntu** machine.
Summary:

- Installs all the packages and apps I use
- [stows](https://www.gnu.org/software/stow/) all config files
- Sets all my preferred MacOS configurations

## Apps

Main apps:

- Terminal: [Rex](https://www.superlogical.com/rex) OR [Ghostty](https://ghostty.org/) and [tmux](https://github.com/tmux/tmux)
- Shell: [zsh](https://www.zsh.org/)
- Text Editor: [neovim](https://neovim.io/)
- Browser: [Firefox](https://www.firefox.com/en-US/)

See [packages.list](./packages.list) for the complete package inventory.

## Neovim Plugins

Base Config:

- [NvChad](https://nvchad.com/)

Main plugins:

- [Telescope](https://github.com/nvim-telescope/telescope.nvim)
- [Mason](https://github.com/williamboman/mason.nvim)

Plugins are managed with [lazy.nvim](https://github.com/folke/lazy.nvim).
Check all [plugins](./stow/nvim/.config/nvim/lua/plugins).

## Installing

Review [packages.list](./packages.list), the [Stow configs](./stow),
and (for macOS) [the defaults script](./scripts/osx.sh) before installing.

On a new machine, download and review the launcher,
then run it from a terminal outside any existing checkout.
Stock macOS already has Bash and curl; you don't need to install Git or Homebrew first.
On Linux, have Bash, curl, and Git available before running the launcher.

```sh
curl -fsSL https://raw.githubusercontent.com/baxterjo/.dotfiles/main/install.sh -o install.sh
bash install.sh               # full setup
# bash install.sh --remote    # minimal remote setup instead
```

If you've already reviewed the launcher, you can pipe it to Bash instead.
Run one of these commands (`--remote` selects the minimal apt Linux setup):

```sh
curl -fsSL https://raw.githubusercontent.com/baxterjo/.dotfiles/main/install.sh | bash
curl -fsSL https://raw.githubusercontent.com/baxterjo/.dotfiles/main/install.sh | bash -s -- --remote
```

On a fresh Mac, the launcher opens Apple's Command Line Tools installer, which provides Git.
Finish the installation in the macOS dialog, then press Enter to continue.
The launcher clones into `~/.dotfiles` over SSH first.
If SSH fails, you can set up GitHub SSH and retry, explicitly choose HTTPS, or quit.
It won't overwrite an existing destination.

If you already have a checkout or extracted archive, run the installer there.
It uses those files as-is without cloning, pulling, or changing branches.
Keep the checkout or archive in place: Stow links point back into it.

```sh
./install.sh --list          # inspect the full profile for this OS
./install.sh                 # full setup (./dotfiles is an alias)
./install.sh --remote --list  # inspect the remote profile on apt Linux
./install.sh --remote        # minimal remote setup
./stow.sh                    # all configs only, with existing GNU Stow
```

The installer can also be invoked by path from another directory.
`--list` requires a checkout or extracted archive;
it reads and validates the entire manifest,
then prints candidates and priorities without cloning, running package managers, or installing anything.

- **Full:** macOS and Ubuntu 24.04 LTS.
  Run as your normal user; Bash, network access, and privileges for system dependencies are required.
  Full prefers Homebrew, then an explicitly declared apt fallback, then Cargo/npm.
  A failed command is not a catalog miss and stops the run.
  On Ubuntu, apt prerequisites are installed *before* Linuxbrew if it is missing;
  this is the one exception to provider order and requires a non-root user with sudo.
  On macOS, the installer sets up Homebrew if it is missing, then installs casks and applies system defaults.
  Optional interactive SSH setup is gated by `SSH_PASSPHRASE` being set;
  its value is not used as a passphrase or key comment.
  Restart macOS when convenient; the script does not reboot.
- **Remote:** apt-based Linux only.
  Installs Git, GNU Stow, tmux, and the distro Neovim package with required dependencies,
  using only configured apt sources.
  Package installation needs network access and root or sudo.
  It checks candidates for all missing packages before installing any.
  Only tmux and Neovim configs are linked.
  It does not use Brew, language providers, or macOS settings.
  Distro Neovim can be older than the config or plugins expect.

Stow simulates the complete selected group set before linking any configs
and never adopts or deletes files to resolve conflicts.
Move or back up the paths it reports, then rerun.
Package installs completed before a failure are not rolled back;
the same profile can be retried after fixing the error.

## Testing

```sh
bash tests/check_shell.sh    # Bash syntax and ShellCheck
bash tests/test_manifest.sh
bash tests/test_bootstrap.sh # mocked macOS prerequisites and SSH/HTTPS clones
bash tests/test_install.sh   # mocked managers and a real GNU Stow conflict
./tests/smoke_linux.sh ubuntu-full     # opt-in: real installs in disposable Docker
./tests/smoke_linux.sh ubuntu-remote
./tests/smoke_linux.sh debian-remote
```

See [installer maintenance and smoke tests](./docs/installation.md)
for manifest changes, missing apt packages, and the macOS smoke checklist.

## License / Credits

Big thanks to Bryan Mayo for providing the base repository that this one is forked from.

Licensed under MIT, © Brian Mayo 2025: https://protiumx.dev

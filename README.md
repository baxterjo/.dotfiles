```
    ____        __  _____ __
   / __ \____  / /_/ __(_) /__  _____
  / / / / __ \/ __/ /_/ / / _ \/ ___/
 / /_/ / /_/ / /_/ __/ / /  __(__  )
/_____/\____/\__/_/ /_/_/\___/____/
```

[![shellcheck](https://github.com/baxterjo/.dotfiles/actions/workflows/shell.yml/badge.svg)](https://github.com/baxterjo/.dotfiles/actions/workflows/shell.yml)
[![Debian full E2E](https://github.com/baxterjo/.dotfiles/actions/workflows/installer-e2e-debian-full.yml/badge.svg?branch=main)](https://github.com/baxterjo/.dotfiles/actions/workflows/installer-e2e-debian-full.yml)
[![Debian remote E2E](https://github.com/baxterjo/.dotfiles/actions/workflows/installer-e2e-debian-remote.yml/badge.svg?branch=main)](https://github.com/baxterjo/.dotfiles/actions/workflows/installer-e2e-debian-remote.yml)
[![macOS full E2E](https://github.com/baxterjo/.dotfiles/actions/workflows/installer-e2e-macos-full.yml/badge.svg?branch=main)](https://github.com/baxterjo/.dotfiles/actions/workflows/installer-e2e-macos-full.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

My dotfiles for setting up a development environment on **macOS** or **apt-based Linux**.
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

See [packages.list](./packages.list) for the complete app and CLI inventory.

## Neovim Plugins

Base Config:

- [NvChad](https://nvchad.com/)

Main plugins:

- [Telescope](https://github.com/nvim-telescope/telescope.nvim)
- [Mason](https://github.com/williamboman/mason.nvim)

Plugins are managed with [lazy.nvim](https://github.com/folke/lazy.nvim).
Check all [plugins](./stow/nvim/.config/nvim/lua/plugins).

## Package Manager

Full prefers [Homebrew](https://brew.sh/) on macOS and [Linux](https://docs.brew.sh/Homebrew-on-Linux),
then declared apt, Cargo, or npm alternatives. Remote uses apt only.

## Installing

Review the installer, [packages](./packages.list), [configs](./stow),
and [macOS defaults](./scripts/osx.sh) before running it.

- **Full:** macOS or apt-based Linux with [Homebrew-compatible system requirements](https://docs.brew.sh/Homebrew-on-Linux).
  Run as a regular user with sudo access. Debian 13 is the Linux CI baseline.
- **Remote (`--remote`):** apt-based Linux. Installs Git, GNU Stow, tmux, Neovim,
  and CA certificates system-wide with apt. Links only tmux and Neovim configs in your home directory.
  Some plugins may require newer Neovim.

### New machine

Run from a terminal outside any checkout. Linux needs Bash, curl, and Git.
Review the [bootstrap launcher](https://raw.githubusercontent.com/baxterjo/.dotfiles/main/install.sh), then run the command for your profile:

**Full**

```sh
curl -fsSL https://raw.githubusercontent.com/baxterjo/.dotfiles/main/install.sh | bash -s -- --bootstrap
```

**Remote**

```sh
curl -fsSL https://raw.githubusercontent.com/baxterjo/.dotfiles/main/install.sh | bash -s -- --bootstrap --remote
```

On a fresh Mac, finish the Command Line Tools dialog, then press Enter.
The launcher clones into `~/.dotfiles`; choose HTTPS if GitHub SSH isn't set up.

### Existing checkout or archive

```sh
./install.sh --list           # preview full package candidates without installing
./install.sh                  # full
./install.sh --remote --list  # preview remote candidates
./install.sh --remote         # remote
./install.sh --configs-only   # link all configs without installing packages (requires GNU Stow)
```

Keep the checkout or archive in place: Stow links point into it.
If Stow reports conflicts, back up the reported paths and rerun.

See [installer tests](./tests/README.md) for automated checks and smoke tests.

## License / Credits

Big thanks to Bryan Mayo for providing the base repository that this one is forked from.

Licensed under MIT, © Brian Mayo 2025: https://protiumx.dev

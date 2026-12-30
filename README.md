```
    ____        __  _____ __
   / __ \____  / /_/ __(_) /__  _____
  / / / / __ \/ __/ /_/ / / _ \/ ___/
 / /_/ / /_/ / /_/ __/ / /  __(__  )
/_____/\____/\__/_/ /_/_/\___/____/
```

[![shellcheck](https://github.com/baxterjo/.dotfiles/actions/workflows/shell.yml/badge.svg)](https://github.com/baxterjo/.dotfiles/actions/workflows/shell.yml)
[![Arch full E2E](https://github.com/baxterjo/.dotfiles/actions/workflows/installer-e2e-arch-full.yml/badge.svg?branch=main)](https://github.com/baxterjo/.dotfiles/actions/workflows/installer-e2e-arch-full.yml)
[![Arch remote E2E](https://github.com/baxterjo/.dotfiles/actions/workflows/installer-e2e-arch-remote.yml/badge.svg?branch=main)](https://github.com/baxterjo/.dotfiles/actions/workflows/installer-e2e-arch-remote.yml)
[![Debian full E2E](https://github.com/baxterjo/.dotfiles/actions/workflows/installer-e2e-debian-full.yml/badge.svg?branch=main)](https://github.com/baxterjo/.dotfiles/actions/workflows/installer-e2e-debian-full.yml)
[![Debian remote E2E](https://github.com/baxterjo/.dotfiles/actions/workflows/installer-e2e-debian-remote.yml/badge.svg?branch=main)](https://github.com/baxterjo/.dotfiles/actions/workflows/installer-e2e-debian-remote.yml)
[![macOS full E2E](https://github.com/baxterjo/.dotfiles/actions/workflows/installer-e2e-macos-full.yml/badge.svg?branch=main)](https://github.com/baxterjo/.dotfiles/actions/workflows/installer-e2e-macos-full.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

My dotfiles for setting up a development environment on **macOS**, **Debian-family Linux**, or **Arch Linux**.
Summary:

- Installs all the packages and apps I use
- [stows](https://www.gnu.org/software/stow/) all config files
- Sets all my preferred MacOS configurations

## Apps

Main apps:

- Terminal: [Rex](https://www.superlogical.com/rex)
  OR [Ghostty](https://ghostty.org/) and [tmux](https://github.com/tmux/tmux)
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

## Installing

Review the installer, [packages](./packages.list), [configs](./stow),
and [macOS defaults](./scripts/osx.sh) before running it.

- **Full:** macOS, Debian-family Linux, or Arch Linux with [Homebrew-compatible system requirements](https://docs.brew.sh/Homebrew-on-Linux).
  Run as a regular user with sudo access. Linux uses apt or pacman for prerequisites, then Homebrew for the shared tools.
- **Remote (`--remote`):** Debian-family Linux or Arch Linux. Installs Git, GNU Stow, tmux, Neovim,
  and CA certificates system-wide with apt or pacman (requires root or sudo for missing packages).
  Links only tmux and Neovim configs in your home directory. Some plugins may require newer Neovim.

**Arch Linux:** Enable `core` and `extra` and keep your system and pacman sync databases current
before running either profile. The installer does not refresh databases or upgrade your system.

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

Keep the checkout or archive in place: Stow links point into it. The
[Stow manifest](./stow/packages.list) selects which configs to link and which
packages may link whole directories.

If Stow reports conflicts, back up the reported paths and rerun.

## License / Credits

Big thanks to Bryan Mayo for providing the base repository that this one is forked from.

Licensed under MIT, © Brian Mayo 2025: https://protiumx.dev

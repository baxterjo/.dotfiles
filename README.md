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

For more details check the [apps](./scripts/apps.sh) script.

## Neovim Plugins

Base Config:

- [NvChad](https://nvchad.com/)

Main plugins:

- [Telescope](https://github.com/nvim-telescope/telescope.nvim)
- [Mason](https://github.com/williamboman/mason.nvim)

Plugins are managed with [lazy.nvim](https://github.com/folke/lazy.nvim).
Check all [plugins](./stow/nvim/.config/nvim/lua/plugins).

## Package Manager

This repo uses [homebrew](https://brew.sh/) and [linuxbrew](https://docs.brew.sh/Homebrew-on-Linux) wherever possible to reduce redundancy in the installation scripts.
If hombrew is determined not to be a viable option for installation of an app or CLI, the operating system's default package manager is used.

## CLI

All CLI apps are listed in the [packages](./scripts/packages.sh) script.
CLIs from other sources like `cargo` are listed in [cli](./scripts/cli.sh) script.

## Installing

> [!WARNING]
> Please review the scripts and packages that are installed and settings before running the install script

For a full installation, run the `dotfiles` script:

```sh
# Linux
curl \
    --proto '=https' \
    --tlsv1.2 \
    -fsSL \
    https://raw.githubusercontent.com/baxterjo/.dotfiles/main/dotfiles \
    | bash
```

To install only config:

1. Clone this repository
1. CD into the repository
1. Run

```sh
stow -d stow --verbose 1 --target "${HOME}" "to_stow"
```

## Installing on Remote Machines

To install just tmux, neovim, and their configs on a remote macOS or Debian machine:

```sh
bash -c "$(curl -fsSL https://raw.githubusercontent.com/baxterjo/.dotfiles/main/install-remote.sh)"
```

## Reusing

In order to reuse these scripts, here a summary of files you can change/adapt to your needs:

- `scripts/packages.sh`: all the `homebrew` taps and packages to install
- `scripts/apps.sh`: `homebrew` casks to install
- `scripts/cli.sh`: CLI apps from different sources
- `scripts/osx.sh`: **MacOS** settings
- `scripts/config.sh`: general settings and dotfiles

## Testing Stow

Simulate `stow` links

```sh
stow -nSv nvim
```

## License / Credits

Big thanks to Bryan Mayo for providing the base repository that this one is forked from.

Licensed under MIT, © Brian Mayo 2025: https://protiumx.dev

# Agents

## Purpose

This repository is the shared config setup for me, github user `baxterjo`.
I use it across all of the machines I use for software development and software execution.

The purpose of the `.dotfiles` repository is twofold:

- To make new machine setup quick and painless.
  I should be able to run `install.sh` on a new workstation or `install-remote.sh` on a new remote machine and have all of my configs ready to go after the script executes.
- To sync configuration changes across all machines that have this repository checked out.
  e.g.: When I make a change to my neovim configuration on one machine, I should get it on another after pulling from remote.

## Privacy

This repository is public on github so under NO CIRCUMSTANCES will any secret or machine specific configuration be saved to this repository.
Depending on the application, many configurations have the ability to include an second file for machine local settings.
Those should be used when applicable for machine specific configuration.

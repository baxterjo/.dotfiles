# Agents

## Purpose

This repository is the shared config setup for me, github user `baxterjo`.
I use it across all of the machines I use for software development and software execution.
The repository is meant to be both operating system AND LLM provider agnostic.
It uses Pi as an LLM harness to decouple from an LLM provider as much as possible.

The purpose of the `.dotfiles` repository is twofold:

- To make new machine setup quick and painless.
  I should be able to run `install.sh` on a new workstation or `install.sh --remote` on a new remote machine and have the selected configs ready to go after the script executes.
- To sync configuration changes across all machines that have this repository checked out.
  e.g.: When I make a change to my neovim configuration on one machine, I should get it on another after pulling from remote.

## README.md

The README is for people deciding whether to use these dotfiles and installing them. Limit it to:

- A high-level overview of the apps and plugins.
- How to install the repository: prerequisites, commands, and user-facing options.
- CI status badges.

Do not put implementation details in the README.
Document what users need to run, not how the installer works.
This includes keeping manifest formats, package selection logic, Stow folding and symlink layout, ignore rules, and internal rationale out of the README.
An internal change alone is not a reason to edit the README.
Keep maintainer notes in the relevant code, config, or dedicated documentation instead.

Do not document test internals, development environment setup, or testing baselines in the README.

## Privacy

This repository is public on github so under NO CIRCUMSTANCES will any secret or machine specific configuration be saved to this repository.

## Shared and Local Config

Whenever possible this repository tries to group configuration that is shared between machines.
Depending on the application, many configurations have the ability to include a second file for machine specific settings.
Those should be used when applicable for machine specific configuration.

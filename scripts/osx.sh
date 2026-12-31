#!/usr/bin/env bash

# Apply the full profile's macOS preferences without restarting.
setup_osx() {
  log info 'Configuring macOS defaults...'

  # Avoid creating .DS_Store files on network volumes
  defaults write com.apple.desktopservices DSDontWriteNetworkStores -bool true

  # Finder: show paths, hidden files, and the status bar.
  defaults write com.apple.finder ShowPathbar -bool true
  defaults write com.apple.finder "AppleShowAllFiles" -bool true
  defaults write com.apple.finder "ShowStatusBar" -bool true

  # Finder: allow extension changes without a warning and search the current folder.
  defaults write com.apple.finder FXEnableExtensionChangeWarning -bool false
  defaults write com.apple.finder FXDefaultSearchScope -string "SCcf"

  # Save screenshots in PNG format (other options: BMP, GIF, JPG, PDF, TIFF)
  defaults write com.apple.screencapture type -string "png"

  # Set weekly software update checks
  defaults write com.apple.SoftwareUpdate ScheduleFrequency -int 7

  # Set HOME as the default location for new Finder windows
  # For other paths, use `PfLo` and `file:///full/path/here/`
  defaults write com.apple.finder NewWindowTarget -string "PfHm"
  defaults write com.apple.finder NewWindowTargetPath -string "file:///${HOME}/"

  # Dock: keep it visible, minimize windows into app icons, and hide recent apps.
  defaults write com.apple.dock autohide -bool false
  defaults write com.apple.dock largesize -float 128
  defaults write com.apple.dock "minimize-to-application" -bool true
  defaults write com.apple.dock tilesize -float 40
  defaults write com.apple.dock show-recents -bool false

  # Secondary click in external mouse
  defaults write com.apple.AppleMultitouchMouse MouseButtonMode -string "TwoButton"

  # Disable startup sound
  sudo nvram SystemAudioVolume=%01
}

# Set up the GitHub SSH key only when requested interactively.
# The opt-in variable's value is never used as a passphrase or comment.
setup_github_ssh() {
  # Skip SSH setup without opt-in or terminal input.
  [[ -n ${SSH_PASSPHRASE+x} ]] || return 0
  if [[ ! -t 0 ]]; then
    log warn 'Skipping GitHub SSH setup because it requires an interactive terminal.'
    return 0
  fi

  # Refuse paths that could send keys into the checkout.
  if [[ -L $HOME/.ssh || ! -d $HOME/.ssh ]]; then
    log error 'SSH setup requires ~/.ssh to be a real directory, not a symlink.'
    log info 'Move any existing ~/.ssh symlink or non-directory aside without deleting its target.'
    log info 'Create ~/.ssh with mkdir -m 700 "$HOME/.ssh", restore any existing keys outside the checkout, then rerun the installer.'
    return 1
  fi

  log info 'Setting up GitHub SSH...'
  # Preserve existing key files and let ssh-keygen prompt.
  local key=$HOME/.ssh/id_ed25519
  if [[ ! -e $key && ! -L $key && ! -e $key.pub && ! -L $key.pub ]]; then
    ssh-keygen -t ed25519 -f "$key"
  fi

  # Load the selected key and show how to copy its public half.
  ssh-add --apple-use-keychain "$key"
  log info 'To add your key to GitHub: pbcopy < ~/.ssh/id_ed25519.pub'
}

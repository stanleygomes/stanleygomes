#!/bin/bash
# Installs genesis (private) on a new machine, and runs it:
#   curl -fsSL https://raw.githubusercontent.com/stanleygomes/stanleygomes/master/genesis.sh | bash
#   curl -fsSL https://raw.githubusercontent.com/stanleygomes/stanleygomes/master/genesis.sh | bash -s -- [playbook...]
# The first time, approve a code on github.com/login/device. The machine gets its own key, that only reads genesis,
# and the login of GitHub is thrown away. Lost the machine? Delete its key in the settings of the repository.
set -euo pipefail

main() {
  local repo=stanleygomes/genesis dir=${GENESIS_DIR:-$HOME/.config/genesis} key=$HOME/.ssh/genesis_read hosts=$HOME/.ssh/genesis_hosts
  local remote=git@github.com:$repo.git ssh
  command -v apt-get > /dev/null || { echo "❌ Only Ubuntu and Debian are supported." >&2; exit 1; }

  mkdir -p "$HOME/.ssh"; chmod 700 "$HOME/.ssh"
  # The key of GitHub itself (https://api.github.com/meta), so that nobody in the middle can pretend to be it
  echo "github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl" > "$hosts"
  ssh="ssh -F /dev/null -i '$key' -o IdentitiesOnly=yes -o IdentityAgent=none -o BatchMode=yes -o UserKnownHostsFile='$hosts' -o StrictHostKeyChecking=yes"

  local missing=() tool
  for tool in git gh curl; do command -v "$tool" > /dev/null || missing+=("$tool"); done
  command -v ssh-keygen > /dev/null || missing+=(openssh-client)
  if [ "${#missing[@]}" -gt 0 ]; then sudo apt-get update -qq; sudo apt-get install -y -qq "${missing[@]}"; fi

  can_read() { GIT_SSH_COMMAND=$ssh git ls-remote "$remote" HEAD > /dev/null 2>&1; }
  [ -f "$key" ] || ssh-keygen -q -t ed25519 -N "" -C "genesis $(hostname)" -f "$key"
  if can_read; then
    echo "🔑 This machine already has access to genesis."
  else
    unset GH_TOKEN GITHUB_TOKEN
    # A login apart from the one of the user, if any, and that does not stay in the machine
    GH_CONFIG_DIR=$(mktemp -d); export GH_CONFIG_DIR; trap 'rm -rf "$GH_CONFIG_DIR"' EXIT
    local plain=(); if gh auth login --help 2>&1 | grep -q -- --insecure-storage; then plain=(--insecure-storage); fi
    echo "🔑 Open https://github.com/login/device on any device and type the code below."
    # Without a terminal, gh asks nothing: it only shows the code and waits
    # Without the keyring either: gh would erase there the login that the user already has
    BROWSER=true DBUS_SESSION_BUS_ADDRESS=unix:path=/dev/null GIT_CONFIG_GLOBAL=$GH_CONFIG_DIR/git gh auth login --hostname github.com --git-protocol https --web "${plain[@]}" < /dev/null 2>&1 | sed -u '/clipboard/d;/^ *exit status/d'
    gh api "repos/$repo/keys" -f title="$(hostname) ($USER)" -f key="$(cat "$key.pub")" -F read_only=true > /dev/null \
      || { echo "❌ GitHub did not accept the key of this machine." >&2; exit 1; }
    rm -rf "$GH_CONFIG_DIR"; unset GH_CONFIG_DIR; trap - EXIT
    can_read || { sleep 5; can_read; } || { echo "❌ The key was created, but genesis cannot be read yet. Run it again." >&2; exit 1; }
    echo "✅ Key of this machine created (it only reads genesis)."
  fi

  if [ -d "$dir/.git" ]; then
    git -C "$dir" remote set-url origin "$remote"; git -C "$dir" config core.sshCommand "$ssh"
    git -C "$dir" fetch -q origin
  else
    mkdir -p "$(dirname "$dir")"; git clone -q -c core.sshCommand="$ssh" "$remote" "$dir"
  fi
  # The old `genesis` of the .zshrc read the public address, and hides the command installed by genesis
  if grep -q 'stanleygomes/genesis/refs/heads/master/bootstrap.sh' "$HOME/.zshrc" 2> /dev/null; then
    cp -p "$HOME/.zshrc" "$HOME/.zshrc.before-genesis"; sed -i '/^genesis() {$/,/^}$/d' "$HOME/.zshrc"
  fi

  cd "$HOME"
  git -C "$dir" pull -q --ff-only || echo "⚠️  Local changes in $dir: genesis is going to put them away." >&2
  if { : < /dev/tty; } 2> /dev/null; then exec bash "$dir/bootstrap.sh" "$@" < /dev/tty; else exec bash "$dir/bootstrap.sh" "$@"; fi
}

# Everything in a function: a download cut in the middle runs nothing
main "$@"

#!/usr/bin/env bash
# Copy the bundle to one or more servers over SSH and unpack it into
# ~/.dotfiles-lite. An earlier copy is replaced; its state/ (zoxide, nvim
# history, marks) is kept. Nothing else on the server is changed.
#
#   lite/push.sh user@host1 host2
set -euo pipefail

BUNDLE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/dist/dotfiles-lite.tar.gz"

if [ "$#" -eq 0 ]; then
  echo "Usage: $0 [user@]host [...]" >&2
  exit 2
fi
if [ ! -f "$BUNDLE" ]; then
  echo "No bundle at $BUNDLE; run lite/build.sh first." >&2
  exit 1
fi

for host in "$@"; do
  echo "==> $host"
  ssh "$host" 'set -e
    new="$HOME/.dotfiles-lite.new"
    rm -rf "$new" && mkdir "$new"
    tar xzf - -C "$new" --strip-components=1
    if [ -d "$HOME/.dotfiles-lite" ]; then
      [ -d "$HOME/.dotfiles-lite/state" ] && mv "$HOME/.dotfiles-lite/state" "$new/state"
      rm -rf "$HOME/.dotfiles-lite"
    fi
    mv "$new" "$HOME/.dotfiles-lite"
    head -n 1 "$HOME/.dotfiles-lite/VERSION"' <"$BUNDLE"
done

cat <<'EOF'

On the server:
  . ~/.dotfiles-lite/activate          use it in the current shell
  tmux new -A -s main                  after activate: bundled tmux and config
Or straight from here:
  ssh -t HOST '~/.dotfiles-lite/bin/tmux new -A -s main'
  ssh -t HOST '~/.dotfiles-lite/start'
Remove: rm -rf ~/.dotfiles-lite
EOF

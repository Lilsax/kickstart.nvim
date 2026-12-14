#!/usr/bin/env bash
# Links the files that other tools only read from their own folders back to this repo,
# so everything lives here. Safe to run again; anything already there is kept as *.backup.
set -euo pipefail
NVIM="$(cd "$(dirname "$0")" && pwd)"

link() { # link <file in this repo> <where the tool reads it>
  local src="$NVIM/$1" dst="$2"
  mkdir -p "$(dirname "$dst")"
  if [ -L "$dst" ] && [ "$(readlink "$dst")" = "$src" ]; then
    echo "ok       $dst"
    return
  fi
  if [ -e "$dst" ] || [ -L "$dst" ]; then
    mv "$dst" "$dst.backup"
    echo "backup   $dst.backup"
  fi
  ln -s "$src" "$dst"
  echo "linked   $dst"
}

# Claude Code only loads custom themes from ~/.claude/themes
link claude/themes/nvim-hacker.json "$HOME/.claude/themes/nvim-hacker.json"

# lazygit's own config folder (~/Library/Application Support/lazygit on macOS)
if command -v lazygit >/dev/null; then
  link lazygit/config.yml "$(lazygit --print-config-dir)/config.yml"
else
  echo "skipped  lazygit is not installed"
fi

chmod +x "$NVIM"/claude/*.sh

for tool in nvim claude jq lazygit; do
  command -v "$tool" >/dev/null || echo "missing  $tool"
done
if [ "$NVIM" != "$HOME/.config/nvim" ]; then
  echo "note     the Claude hooks expect this repo at ~/.config/nvim"
fi

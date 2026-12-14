#!/bin/sh
# Claude Code status-line script, used only by Claude sessions started from Neovim
# (see lua/custom/plugins/claudecode.lua). Claude pipes its status JSON (model,
# context used, cost...) on stdin; we save it for the Neovim info bar to read.
# Prints nothing, so Claude's own bottom status line stays empty.
f="$CLAUDE_NVIM_STATUS_FILE"
[ -n "$f" ] || exit 0
cat > "$f.tmp" && mv "$f.tmp" "$f"

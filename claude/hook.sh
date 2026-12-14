#!/bin/sh
# Claude Code hook, used only by Claude sessions started from Neovim
# (see claude/statusline-settings.json). Saves what Claude is doing right now
# (event, tool, file or short command) for the Neovim bar to show.
# Keeps only those few fields, never file contents.
# Must print nothing: some hooks feed their output back to Claude.
f="$CLAUDE_NVIM_STATUS_FILE"
[ -n "$f" ] || { cat >/dev/null; exit 0; }
JQ=$(command -v jq || echo /opt/homebrew/bin/jq)
"$JQ" -c '{
  event: .hook_event_name,
  tool: .tool_name,
  file: (.tool_input.file_path // .tool_input.notebook_path // .tool_input.path),
  command: ((.tool_input.command // "") | .[0:80]),
  pattern: .tool_input.pattern,
  type: .notification_type,
  message: .message,
  ts: now
}' > "$f.activity.tmp" 2>/dev/null && mv "$f.activity.tmp" "$f.activity"
exit 0

# kickstart.nvim, my way

My Neovim config, built on [kickstart.nvim](https://github.com/nvim-lua/kickstart.nvim).
It has an AI coding panel with a live header, Copilot suggestions, and AI-written commit
messages in lazygit, all in hacker green.

## What's inside

- **AI panel.** [Claude Code](https://docs.anthropic.com/en/docs/claude-code) runs in a half-width panel
  on the right, through [claudecode.nvim](https://github.com/coder/claudecode.nvim). It sees the file and
  lines you're on, and it shows its edits as Neovim diffs.
- **Live header.** A 3-row block above the panel shows a walking kitty, what the assistant is doing,
  how much context is used, cost, and session time. It flashes yellow when the assistant needs your OK
  and green when it's done. A pop-up tells you the same when you're in another window.
- **Status bar.** Shows the git branch, the booted iOS simulator, whether Metro is running,
  and the file and lines the assistant can see.
- **A clean, unbranded panel.** Green theme, no tips, plain "Working…" spinner, and no line above the input.
  This only applies to sessions started from Neovim; Claude Code elsewhere keeps its own settings.
- **Copilot.** Grey inline suggestions as you type. It never attaches to files that look like secrets
  (`.env*`, `env.ts`, keystores, `GoogleService-Info.plist`, …).
- **lazygit commit messages.** In the Files panel, `Ctrl-a` suggests 3 commit messages for the staged changes,
  matching the repo's commit style. Pick one, edit it, and press Enter to commit. Files that look like
  secrets are sent by name only.

## Install

You need Neovim 0.11+, git, [Claude Code](https://docs.anthropic.com/en/docs/claude-code) (`claude`),
`jq`, [lazygit](https://github.com/jesseduffield/lazygit), and a terminal with a Nerd Font
(Ghostty ships one). Copilot needs a GitHub Copilot plan.

```bash
git clone https://github.com/Lilsax/kickstart.nvim ~/.config/nvim
~/.config/nvim/setup.sh
nvim
```

`setup.sh` links the two files that other tools only read from their own folders: the green theme
into `~/.claude/themes`, and the lazygit config into lazygit's config folder. Anything already there
is kept as `*.backup`.

Then, inside Neovim, run `:Copilot auth` once to sign in to GitHub.

## Keys

| Key | Where | What it does |
| --- | --- | --- |
| `<leader>ac` | normal | Open or hide the AI panel |
| `Ctrl-]` | panel | Hide the panel |
| `Ctrl-h` / `Ctrl-l` | panel / code | Move between the code and the panel |
| `<leader>af` | normal | Focus the panel |
| `<leader>ar` / `<leader>aC` | normal | Resume a chat / continue the last one |
| `<leader>am` | normal | Pick the model |
| `<leader>ab` | normal | Add the current file to the chat |
| `<leader>as` | visual | Send the selection to the chat (or add a file from neo-tree) |
| `<leader>aa` / `<leader>ad` | normal | Accept / reject a proposed edit |
| `Ctrl-j` / `Ctrl-]` | insert | Accept / dismiss a Copilot suggestion |
| `<leader>tc` | normal | Turn Copilot on or off |
| `Ctrl-a` | lazygit Files panel | Suggest commit messages |

Extra commands: `:ClaudeBarCat [classic|face|kaomoji]` switches the kitty, and `:ClaudeBarDemo`
plays the header's animations.

## Where things are

```text
init.lua                            kickstart base plus my changes
lua/custom/plugins/claudecode.lua   the AI panel
lua/custom/claude_infobar.lua       the header, status bar, kitty and pop-ups
lua/custom/plugins/copilot.lua      Copilot suggestions
claude/statusline-settings.json     settings only for AI sessions started from Neovim
claude/hook.sh, statusline.sh       send the assistant's status to the header
claude/commit-messages.sh           writes the lazygit commit messages
claude/themes/nvim-hacker.json      the green theme (linked into ~/.claude/themes)
lazygit/config.yml                  lazygit's Ctrl-a command (linked into lazygit's folder)
setup.sh                            creates those two links
```

To change the header's height or colour, edit `header_rows()` and `COLOR.header` in
`lua/custom/claude_infobar.lua`.

## Optional: let the assistant see the iOS simulator

```bash
claude mcp add ios-simulator \
  -e IOS_SIMULATOR_MCP_IDB_PATH="$HOME/.local/bin/idb" \
  -e IOS_SIMULATOR_MCP_DEFAULT_OUTPUT_DIR="$HOME/.cache/ios-simulator-mcp" \
  -- npx -y ios-simulator-mcp@2.2.1
```

This needs Facebook's `idb` (`uv tool install fb-idb`) and `idb-companion` (`brew install facebook/fb/idb-companion`).
Run it from the project folder; it's added for that project only.

## Credits

Based on [kickstart.nvim](https://github.com/nvim-lua/kickstart.nvim). Its original guide is in
`:help kickstart` and on the upstream repo.

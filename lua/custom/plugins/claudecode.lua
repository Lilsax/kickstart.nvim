-- Claude Code inside Neovim (same IDE integration the VS Code extension uses)
-- https://github.com/coder/claudecode.nvim
--
-- Claude sees your open file + visual selection, and proposes edits as
-- native Neovim diffs you accept/deny.

return {
  'coder/claudecode.nvim',
  dependencies = { 'folke/snacks.nvim' },
  opts = function()
    local infobar = require 'custom.claude_infobar'
    return {
      -- after <leader>as / <leader>ab (send selection / add buffer), jump into Claude
      focus_after_send = true,
      -- only warnings and errors: no "[ClaudeCode] ... started on port" messages
      log_level = 'warn',
      -- feed Claude's model / context / cost to the info bar (claude/statusline.sh);
      -- only Claude sessions started from Neovim use this, your global settings are untouched
      terminal_cmd = 'claude --settings ' .. vim.fn.stdpath 'config' .. '/claude/statusline-settings.json',
      env = { CLAUDE_NVIM_STATUS_FILE = infobar.status_file },
      terminal = {
        -- run Claude inside Neovim ("auto" would open a Ghostty split instead)
        provider = 'snacks',
        -- half the screen, like the old Ghostty split
        split_width_percentage = 0.5,
        -- bars around the Claude panel (lua/custom/claude_infobar.lua):
        -- top = title + model/context/cost, bottom = git branch + what Claude sees
        snacks_win_opts = {
          -- hacker green inside the panel: Neovim's Claude sessions use Claude's
          -- "dark-ansi" theme (claude/statusline-settings.json), which draws with
          -- the terminal palette; here blue and cyan become greens, for this
          -- terminal only. Red/yellow stay, so errors and warnings still stand out.
          b = {
            terminal_color_4 = '#00d936', -- blue
            terminal_color_12 = '#00ff41', -- bright blue
            terminal_color_6 = '#19c37d', -- cyan
            terminal_color_14 = '#5dffa8', -- bright cyan
          },
          wo = {
            -- the top bar is a taller header window above the panel (custom/claude_infobar.lua),
            -- so no title line on the panel itself
            winbar = '',
            statusline = "%!v:lua.require'custom.claude_infobar'.render_bottom()",
          },
        },
      },
    }
  end,
  config = function(_, opts)
    require('claudecode').setup(opts)
    require('custom.claude_infobar').setup()
  end,
  keys = {
    { '<leader>a', nil, desc = '[A]I assistant' },
    { '<leader>ac', '<cmd>ClaudeCode<cr>', desc = 'Toggle AI [C]hat' },
    -- hide Claude from inside its terminal and jump back to code (reopen with <leader>ac)
    -- terminal mode only: in normal mode <C-]> stays "go to definition".
    -- (not <C-q>: Ghostty quits on Cmd-Q; not <C-,>: Ghostty doesn't send it)
    { '<C-]>', '<cmd>ClaudeCode<cr>', mode = 't', desc = 'Hide AI chat' },
    -- move to the code window on the left, leaving Claude open (<C-l> moves back)
    -- Backspace sends a different key, so it still deletes inside Claude
    { '<C-h>', '<cmd>wincmd h<cr>', mode = 't', desc = 'Focus code window' },
    { '<leader>af', '<cmd>ClaudeCodeFocus<cr>', desc = '[F]ocus AI chat' },
    { '<leader>ar', '<cmd>ClaudeCode --resume<cr>', desc = '[R]esume a chat' },
    { '<leader>aC', '<cmd>ClaudeCode --continue<cr>', desc = '[C]ontinue last chat' },
    { '<leader>am', '<cmd>ClaudeCodeSelectModel<cr>', desc = 'Select AI [M]odel' },
    { '<leader>ab', '<cmd>ClaudeCodeAdd %<cr>', desc = 'Add current [B]uffer' },
    { '<leader>as', '<cmd>ClaudeCodeSend<cr>', mode = 'v', desc = '[S]end selection to AI' },
    {
      '<leader>as',
      '<cmd>ClaudeCodeTreeAdd<cr>',
      desc = 'Add file to AI chat',
      ft = { 'neo-tree' },
    },
    { '<leader>aa', '<cmd>ClaudeCodeDiffAccept<cr>', desc = '[A]ccept diff' },
    { '<leader>ad', '<cmd>ClaudeCodeDiffDeny<cr>', desc = '[D]eny diff' },
  },
}

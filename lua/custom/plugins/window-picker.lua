-- Pick a window by pressing a letter shown on it
-- https://github.com/s1n7ax/nvim-window-picker

return {
  's1n7ax/nvim-window-picker',
  name = 'window-picker',
  event = 'VeryLazy',
  version = '2.*',
  opts = {
    -- big letter drawn in the middle of each window
    hint = 'floating-big-letter',
    selection_chars = 'FJDKSLA;CMRUEIWOQP',
    -- auto-select when there is only one window to choose from
    show_prompt = false,
    filter_rules = {
      include_current_win = false,
      autoselect_one = true,
      bo = {
        -- don't offer sidebars / popups as targets
        filetype = { 'neo-tree', 'neo-tree-popup', 'notify', 'qf', 'fidget' },
        buftype = { 'terminal', 'quickfix', 'prompt' },
      },
    },
  },
  keys = {
    {
      '<leader>w',
      function()
        local win = require('window-picker').pick_window()
        if win then
          vim.api.nvim_set_current_win(win)
        end
      end,
      desc = 'Pick [W]indow',
    },
    {
      '<leader>W',
      function()
        local target = require('window-picker').pick_window()
        if not target then
          return
        end
        -- swap buffers between current window and the picked one
        local cur = vim.api.nvim_get_current_win()
        local cur_buf = vim.api.nvim_win_get_buf(cur)
        local target_buf = vim.api.nvim_win_get_buf(target)
        vim.api.nvim_win_set_buf(cur, target_buf)
        vim.api.nvim_win_set_buf(target, cur_buf)
        vim.api.nvim_set_current_win(target)
      end,
      desc = 'S[W]ap window with picked',
    },
  },
}

-- GitHub Copilot: grey suggested code while you type.
-- First time: run :Copilot auth and finish the GitHub sign-in in the browser.
--   <C-j>  accept the suggestion      <C-]>  dismiss it
--   <leader>tc  turn Copilot on/off

-- Copilot never sees files whose name looks like secrets or config with keys.
local SECRET_NAMES = {
  '^%.env',
  '^env%.[jt]sx?$',
  '%.pem$',
  '%.p8$',
  '%.p12$',
  '%.key$',
  '%.keystore$',
  '%.jks$',
  '%.mobileprovision$',
  '^google%-services%.json$',
  '^googleservice%-info%.plist$',
  'secret',
  'credential',
}

local function looks_secret(bufname)
  local name = vim.fs.basename(bufname or ''):lower()
  for _, pattern in ipairs(SECRET_NAMES) do
    if name:find(pattern) then
      return true
    end
  end
  return false
end

return {
  'zbirenbaum/copilot.lua',
  cmd = 'Copilot',
  event = 'InsertEnter',
  opts = {
    panel = { enabled = false },
    suggestion = {
      auto_trigger = true,
      keymap = {
        accept = '<C-j>',
        accept_word = false,
        accept_line = false,
        next = false,
        prev = false,
        dismiss = '<C-]>',
      },
    },
    should_attach = function(bufnr, bufname)
      if not vim.bo[bufnr].buflisted or vim.bo[bufnr].buftype ~= '' then
        return false
      end
      return not looks_secret(bufname)
    end,
  },
  keys = {
    { '<leader>tc', '<cmd>Copilot toggle<cr>', desc = '[T]oggle [C]opilot' },
  },
}

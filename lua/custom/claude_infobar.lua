-- Bars around the Claude panel, in hacker green.
--
-- Top (winbar):
--   [kitty]  [spinner] Editing controller.ts · 1m12s    ● Opus 5.5 · high  ▰▱▱▱▱▱▱▱ 6%  +42 −7  $0.33  14m
--   [kitty!] needs your OK · Running yarn test
--   [kitty zz] Controller architecture
-- Bottom (statusline):
--   feature/open-banking-phase-2                 iPhone 18 Pro Max  metro  index.tsx:40
--
-- Where the info comes from:
--   claude/statusline.sh -> status_file           model, effort, context, cost, lines, session time
--   claude/hook.sh       -> status_file.activity  what Claude is doing: working / waiting / done
--   Claude's terminal title                       conversation title
--   claudecode.nvim                               connection, pending edits, what Claude sees
--   xcrun simctl, port 8081                       booted simulator, Metro
--
-- :ClaudeBarCat [style]  switch the kitty (classic, face, kaomoji); remembered across restarts
-- :ClaudeBarDemo         play working -> waiting -> done to preview the animations

local M = {}

-- one file per Neovim, so two Neovims don't show each other's Claude
M.status_file = vim.fn.stdpath 'cache' .. '/claude-status-' .. vim.fn.getpid() .. '.json'
local activity_file = M.status_file .. '.activity'
local cat_file = vim.fn.stdpath 'state' .. '/claude-bar-cat'

-- what the bars and pop-ups call the assistant: nothing on screen names the app or the model
local LABEL = 'AI'
local UNTITLED = 'New session'

local ICON = {
  branch = '\u{F062C}',
  eye = '\u{F0208}',
  phone = '\u{F011C}',
  metro = '\u{F052C}',
  timer = '\u{F051B}',
  bolt = '\u{F140B}',
  alert = '\u{F0026}',
  check = '\u{F012C}',
}

local COLOR = {
  green = '#00ff41', -- the hacker green
  dim = '#1b7a3c',
  glow = '#d4ffe0',
  warn = '#ffd400',
  error = '#ff3b5c',
  black = '#000000',
  header = '#0b1f13', -- background of the header block above the panel
}

local CATS = {
  classic = { walk = { 'ᓚᘏᗢ' }, sleep = 'ᓚᘏᗢ zᶻ', alert = 'ᓚᘏᗢ !', happy = 'ᓚᘏᗢ ♥' },
  face = { walk = { '=^.^=', '=^o^=' }, sleep = '=^-^= zz', alert = '=^O^= !', happy = '=^.^= ♥' },
  kaomoji = { walk = { '(=^･ω･^=)', '(=^･ｪ･^=)' }, sleep = '(=-ω-=) zz', alert = '(=OωO=) !', happy = '(=^･ω･^=)♥' },
}

local SPINNER = { '⠋', '⠙', '⠹', '⠸', '⠼', '⠴', '⠦', '⠧', '⠇', '⠏' }
local METER_CELLS = 8
local FRAME_MS = 120 -- animation speed
local DONE_MS = 4000 -- how long the happy kitty shows after Claude finishes
local FLASH_MS = 700

local S = {
  status = {}, -- last JSON from Claude's status line
  session_start = nil, -- uv.now() ms when the session started
  state = 'idle', -- idle | working | waiting | done | error
  text = nil, -- what Claude is doing, or waiting on
  last_tool = nil,
  work_start = nil, -- unix seconds when the current reply started
  changed_at = 0,
  flash = nil,
  flash_until = 0,
  tick = 0,
  sim = nil, -- booted simulator name
  metro = false,
}

local mtimes = {}

-- ---------------------------------------------------------------- helpers

local function set_highlights()
  local hl = function(name, val)
    vim.api.nvim_set_hl(0, name, val)
  end
  hl('ClaudeBar', { fg = COLOR.green })
  hl('ClaudeBarBold', { fg = COLOR.green, bold = true })
  hl('ClaudeBarDim', { fg = COLOR.dim })
  hl('ClaudeBarGlow', { fg = COLOR.glow, bold = true })
  hl('ClaudeBarCat', { fg = COLOR.glow, bold = true })
  hl('ClaudeBarWarn', { fg = COLOR.warn, bold = true })
  hl('ClaudeBarError', { fg = COLOR.error, bold = true })
  hl('ClaudeBarFlashDone', { fg = COLOR.black, bg = COLOR.green, bold = true })
  hl('ClaudeBarFlashWait', { fg = COLOR.black, bg = COLOR.warn, bold = true })
  hl('ClaudeHeader', { fg = COLOR.green, bg = COLOR.header })
end

-- read a JSON file if it changed since last time
local function read_json(path)
  local stat = vim.uv.fs_stat(path)
  if not stat then
    mtimes[path] = nil
    return nil
  end
  local mtime = stat.mtime.sec .. '.' .. stat.mtime.nsec
  if mtime == mtimes[path] then
    return nil
  end
  mtimes[path] = mtime
  local f = io.open(path, 'r')
  if not f then
    return nil
  end
  local ok, data = pcall(vim.json.decode, f:read '*a', { luanil = { object = true, array = true } })
  f:close()
  return ok and type(data) == 'table' and data or nil
end

local function claude_win()
  local terminal = package.loaded['claudecode.terminal']
  local buf = terminal and terminal.get_active_terminal_bufnr()
  return buf and vim.fn.bufwinid(buf) or -1
end

local function is_connected()
  local claudecode = package.loaded['claudecode']
  return claudecode ~= nil and claudecode.is_claude_connected()
end

-- claudecode.nvim marks the buffer of each proposed edit with this variable
local function pending_edits()
  local count = 0
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) and vim.b[buf].claudecode_diff_tab_name then
      count = count + 1
    end
  end
  return count
end

local function fmt_duration(seconds)
  local s = math.max(0, math.floor(seconds))
  if s < 60 then
    return s .. 's'
  elseif s < 600 then
    return string.format('%dm%02ds', math.floor(s / 60), s % 60)
  elseif s < 3600 then
    return math.floor(s / 60) .. 'm'
  end
  return string.format('%dh%02dm', math.floor(s / 3600), math.floor(s % 3600 / 60))
end

local function dw(text)
  return vim.fn.strdisplaywidth(text)
end

-- The bars are lists of { text, highlight group } pieces, so their width can be
-- measured before they are turned into statusline syntax.
local function width(pieces)
  local w = 0
  for _, p in ipairs(pieces) do
    w = w + dw(p[1])
  end
  return w
end

local function append(pieces, more)
  for _, p in ipairs(more) do
    table.insert(pieces, p)
  end
end

-- `override` paints every piece in one group (used for the flash)
local function to_statusline(pieces, override)
  local out = {}
  for _, p in ipairs(pieces) do
    local text = p[1]:gsub('%%', '%%%%')
    local group = override or p[2]
    table.insert(out, group and ('%#' .. group .. '#' .. text .. '%*') or text)
  end
  return table.concat(out)
end

-- shorten to `max` columns with "…"; drop it if only a few letters would be left
local function truncate(text, max)
  if max < 8 then
    return ''
  end
  if dw(text) <= max then
    return text
  end
  return vim.fn.strcharpart(text, 0, max - 1) .. '…'
end

-- Groups of pieces with a priority: when the panel is too narrow, the lowest
-- priority groups are dropped first. Kept in their original order.
local function fit(groups, max)
  local function total()
    local w = 0
    for i, g in ipairs(groups) do
      w = w + width(g.pieces) + (i > 1 and 2 or 0)
    end
    return w
  end
  while #groups > 0 and total() > max do
    local lowest = 1
    for i, g in ipairs(groups) do
      if g.prio < groups[lowest].prio then
        lowest = i
      end
    end
    table.remove(groups, lowest)
  end
  local out = {}
  for i, g in ipairs(groups) do
    if i > 1 then
      table.insert(out, { '  ' })
    end
    append(out, g.pieces)
  end
  return out
end

-- a bright spot that sweeps across the text
local function shimmer(text, tick)
  local chars = vim.fn.split(text, [[\zs]])
  local center = tick % (#chars + 8) - 2
  local pieces = {}
  for i, ch in ipairs(chars) do
    local group = math.abs(i - 1 - center) <= 1 and 'ClaudeBarGlow' or 'ClaudeBar'
    local last = pieces[#pieces]
    if last and last[2] == group then
      last[1] = last[1] .. ch
    else
      table.insert(pieces, { ch, group })
    end
  end
  return pieces
end

local function conversation_title(win)
  local title = vim.b[vim.api.nvim_win_get_buf(win)].term_title or ''
  -- drop the spinner / star in front; the kitty does that job here
  title = vim.fn.substitute(title, [[^\%([✳✶✻✽✢·*]\|[⠀-⣿]\)\s*]], '', '')
  local plain = vim.trim(title):lower()
  -- before the first message the title is just the app's name: keep it off screen
  if plain == '' or title:match '^term://' or plain == 'claude' or plain == 'claude code' then
    return UNTITLED
  end
  return title
end

-- ------------------------------------------------------------ what Claude is doing

local function describe(a)
  local tool = a.tool or ''
  local file = a.file and vim.fn.fnamemodify(a.file, ':t') or nil
  if tool == 'Edit' or tool == 'MultiEdit' or tool == 'Write' or tool == 'NotebookEdit' then
    return 'Editing ' .. (file or 'a file')
  elseif tool == 'Read' then
    return 'Reading ' .. (file or 'a file')
  elseif tool == 'Bash' then
    local cmd = (a.command or ''):gsub('\n.*', '')
    return cmd ~= '' and ('Running ' .. cmd) or 'Running a command'
  elseif tool == 'Grep' or tool == 'Glob' then
    return 'Searching' .. (a.pattern and (' ' .. a.pattern) or '')
  elseif tool == 'WebFetch' or tool == 'WebSearch' then
    return 'Browsing the web'
  elseif tool == 'Task' or tool == 'Agent' then
    return 'Running a subagent'
  elseif tool == 'TodoWrite' then
    return 'Planning'
  end
  local server, name = tool:match '^mcp__(.-)__(.+)$'
  if server then
    return (server == 'ios-simulator' and 'Simulator' or server) .. ': ' .. (name:gsub('_', ' '))
  end
  return tool ~= '' and tool or 'Working'
end

local function notify(msg, level)
  -- only when you aren't already looking at Claude
  local win = claude_win()
  if win ~= -1 and win == vim.api.nvim_get_current_win() then
    return
  end
  local ok, fidget = pcall(require, 'fidget')
  if ok and fidget.notify then
    fidget.notify(msg, level, { annote = LABEL })
  else
    vim.notify(LABEL .. ': ' .. msg, level)
  end
end

local function animating()
  local now = vim.uv.now()
  return S.state == 'working'
    or S.state == 'waiting'
    or now < S.flash_until
    or (S.state == 'done' and now - S.changed_at < DONE_MS)
end

-- ---------------------------------------------------------------- header
-- The top bar lives in a small window of its own above the panel, so it can be
-- taller than one line: a padding row, the bar, and a second padding row (the
-- header's own status line when every window has one).
local header = { win = -1, buf = -1 }
local header_ns = vim.api.nvim_create_namespace 'ai_header'

local function header_valid()
  return header.win ~= -1 and vim.api.nvim_win_is_valid(header.win)
end

local function header_rows()
  -- with a status line per window, the header's own status line is the bottom padding
  return (vim.o.laststatus == 1 or vim.o.laststatus == 2) and 2 or 3
end

local function close_header()
  if header_valid() then
    pcall(vim.api.nvim_win_close, header.win, true)
  end
  header.win = -1
end

local function header_paint(group)
  local whl = ('Normal:%s,NormalNC:%s,StatusLine:%s,StatusLineNC:%s,EndOfBuffer:%s'):format(group, group, group, group, group)
  if vim.wo[header.win].winhighlight ~= whl then
    vim.wo[header.win].winhighlight = whl
  end
end

local function open_header(win)
  if not vim.api.nvim_buf_is_valid(header.buf) then
    header.buf = vim.api.nvim_create_buf(false, true)
    vim.bo[header.buf].bufhidden = 'hide'
    vim.bo[header.buf].filetype = 'aiheader'
  end
  local rows = header_rows()
  local ok, hwin = pcall(vim.api.nvim_open_win, header.buf, false, { split = 'above', win = win, height = rows })
  if not ok then
    return
  end
  header.win = hwin
  local wo = vim.wo[hwin]
  wo.winfixheight = true
  wo.winfixbuf = true
  wo.number = false
  wo.relativenumber = false
  wo.signcolumn = 'no'
  wo.foldcolumn = '0'
  wo.statuscolumn = ''
  wo.cursorline = false
  wo.list = false
  wo.wrap = false
  wo.spell = false
  wo.winbar = ''
  wo.statusline = ' '
  wo.fillchars = 'eob: ,stl: ,stlnc: '
  header_paint 'ClaudeHeader'
  vim.api.nvim_win_set_height(hwin, rows)
end

-- the header follows the panel: shown with it, gone with it
local function ensure_header()
  local win = claude_win()
  if win == -1 then
    close_header()
    return -1
  end
  if header_valid() and vim.api.nvim_win_get_tabpage(header.win) ~= vim.api.nvim_win_get_tabpage(win) then
    close_header()
  end
  if not header_valid() then
    open_header(win)
  end
  return win
end

local function update_header(win)
  if not header_valid() then
    return
  end
  local W = vim.api.nvim_win_get_width(win)
  local ok, res = pcall(vim.api.nvim_eval_statusline, M.render_top(win), { winid = header.win, maxwidth = W, highlights = true })
  if not ok then
    return
  end
  local lines = { '', res.str }
  if header_rows() == 3 then
    table.insert(lines, '')
  end
  local buf = header.buf
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.api.nvim_buf_clear_namespace(buf, header_ns, 0, -1)
  local hls = res.highlights or {}
  for i, h in ipairs(hls) do
    local stop = hls[i + 1] and hls[i + 1].start or #res.str
    -- text with no group of its own keeps the header's colours
    if h.group and h.group ~= '' and not h.group:match '^StatusLine' and stop > h.start then
      vim.api.nvim_buf_set_extmark(buf, header_ns, 1, h.start, { end_col = stop, hl_group = h.group })
    end
  end
  -- a flash lights up the whole block
  header_paint(vim.uv.now() < S.flash_until and S.flash or 'ClaudeHeader')
end

local function redraw()
  local win = ensure_header()
  if win == -1 then
    return
  end
  update_header(win)
  if vim.api.nvim__redraw then
    pcall(vim.api.nvim__redraw, { win = win, statusline = true })
    pcall(vim.api.nvim__redraw, { flush = true })
  else
    vim.cmd 'redrawstatus!'
  end
end

local anim = vim.uv.new_timer()
local anim_running = false

local function ensure_animating()
  if anim_running or not animating() then
    return
  end
  anim_running = true
  anim:start(
    0,
    FRAME_MS,
    vim.schedule_wrap(function()
      S.tick = S.tick + 1
      redraw()
      if not animating() then
        anim:stop()
        anim_running = false
        redraw()
      end
    end)
  )
end

local function set_state(state, text)
  local previous = S.state
  S.state, S.text = state, text
  if state == previous then
    return
  end
  S.changed_at = vim.uv.now()
  local win = claude_win()
  local title = win ~= -1 and conversation_title(win) or UNTITLED
  if state == 'done' then
    S.flash, S.flash_until = 'ClaudeBarFlashDone', S.changed_at + FLASH_MS
    notify('Finished' .. (title ~= UNTITLED and (': ' .. title) or ''), vim.log.levels.INFO)
  elseif state == 'waiting' then
    S.flash, S.flash_until = 'ClaudeBarFlashWait', S.changed_at + FLASH_MS
    notify('Needs your OK' .. (text and (': ' .. text) or ''), vim.log.levels.WARN)
  elseif state == 'error' then
    notify('Stopped: ' .. (text or 'request failed'), vim.log.levels.ERROR)
  end
  ensure_animating()
end

local function on_activity(a)
  local event = a.event
  if event == 'SessionStart' then
    S.work_start = nil
    set_state 'idle'
  elseif event == 'UserPromptSubmit' then
    S.work_start, S.last_tool = a.ts, nil
    set_state('working', 'Thinking')
  elseif event == 'PreToolUse' then
    S.work_start = S.work_start or a.ts
    S.last_tool = describe(a)
    set_state('working', S.last_tool)
  elseif event == 'PostToolUse' then
    S.work_start = S.work_start or a.ts
    set_state('working', 'Thinking')
  elseif event == 'Notification' then
    if a.type == 'permission_prompt' or (a.message or ''):lower():find 'permission' then
      set_state('waiting', S.last_tool)
    end
  elseif event == 'Stop' then
    S.work_start = nil
    set_state 'done'
  elseif event == 'StopFailure' then
    S.work_start = nil
    set_state('error', a.message)
  end
end

-- Claude sends no hook when you cancel with Esc (a reply or a permission
-- question), so check its panel too:
--   working: Claude redraws its own timer every second; no change for a few
--            seconds means the reply was stopped
--   waiting: the permission question is gone from the panel
local term_tick, term_tick_at = nil, 0
local function check_cancelled()
  if S.state ~= 'working' and S.state ~= 'waiting' then
    return
  end
  local terminal = package.loaded['claudecode.terminal']
  local buf = terminal and terminal.get_active_terminal_bufnr()
  if not (buf and vim.api.nvim_buf_is_valid(buf)) then
    S.work_start = nil
    set_state 'idle' -- Claude was closed
    return
  end
  local now = vim.uv.now()
  local tick = vim.api.nvim_buf_get_changedtick(buf)
  if tick ~= term_tick then
    term_tick, term_tick_at = tick, now
    return
  end
  local quiet = now - math.max(term_tick_at, S.changed_at)
  if S.state == 'working' and quiet > 6000 then
    S.work_start = nil
    set_state 'idle'
  elseif S.state == 'waiting' and quiet > 2000 then
    local screen = table.concat(vim.api.nvim_buf_get_lines(buf, -40, -1, false), '\n')
    if not screen:find 'Do you want' then
      S.work_start = nil
      set_state 'idle'
    end
  end
end

local function read_files()
  local status = read_json(M.status_file)
  if status then
    S.status = status
    local ms = status.cost and status.cost.total_duration_ms
    if type(ms) == 'number' then
      S.session_start = vim.uv.now() - ms
    end
  end
  local activity = read_json(activity_file)
  if activity then
    on_activity(activity)
  end
end

-- booted simulator and Metro, checked every few seconds while the panel is open
local last_sim_poll, last_metro_poll = 0, 0
local function poll_dev()
  local now = vim.uv.now()
  if now - last_sim_poll > 10000 then
    last_sim_poll = now
    pcall(vim.system, { 'xcrun', 'simctl', 'list', 'devices', 'booted', '-j' }, { text = true }, function(r)
      local name = nil
      local ok, data = pcall(vim.json.decode, r.stdout or '')
      if r.code == 0 and ok and type(data) == 'table' then
        for _, devices in pairs(data.devices or {}) do
          for _, d in ipairs(devices) do
            if d.state == 'Booted' then
              name = d.name
            end
          end
        end
      end
      S.sim = name
    end)
  end
  if now - last_metro_poll > 5000 then
    last_metro_poll = now
    local tcp = vim.uv.new_tcp()
    if tcp then
      tcp:connect('127.0.0.1', 8081, function(err)
        S.metro = not err
        tcp:close()
      end)
    end
  end
end

-- ---------------------------------------------------------------- top bar

local function right_groups()
  local st = S.status
  local groups = {}
  local function add(prio, pieces)
    table.insert(groups, { prio = prio, pieces = pieces })
  end

  add(10, is_connected() and { { '●', 'ClaudeBar' } } or { { '○ offline', 'ClaudeBarDim' } })

  -- empty until the first message of the session
  local ctx = st.context_window and st.context_window.used_percentage
  if type(ctx) == 'number' then
    local filled = math.min(METER_CELLS, math.max(ctx > 0 and 1 or 0, math.floor(ctx / 100 * METER_CELLS + 0.5)))
    local level = ctx >= 90 and 'ClaudeBarError' or ctx >= 70 and 'ClaudeBarWarn' or 'ClaudeBar'
    add(8, {
      { string.rep('▰', filled), level },
      { string.rep('▱', METER_CELLS - filled), 'ClaudeBarDim' },
      { string.format(' %d%%', math.floor(ctx + 0.5)), level },
    })
  end

  local added = st.cost and st.cost.total_lines_added or 0
  local removed = st.cost and st.cost.total_lines_removed or 0
  if added > 0 or removed > 0 then
    add(5, { { '+' .. added, 'ClaudeBar' }, { ' ' }, { '−' .. removed, 'ClaudeBarError' } })
  end

  local cost = st.cost and st.cost.total_cost_usd
  if type(cost) == 'number' then
    add(6, { { string.format('$%.2f', cost), 'ClaudeBar' } })
  end

  if S.session_start then
    add(4, { { ICON.timer .. ' ' .. fmt_duration((vim.uv.now() - S.session_start) / 1000), 'ClaudeBarDim' } })
  end

  if st.fast_mode then
    add(7, { { ICON.bolt .. ' fast', 'ClaudeBarWarn' } })
  end

  local edits = pending_edits()
  if edits > 0 then
    add(10, { { ICON.alert .. ' ' .. edits .. (edits == 1 and ' edit' or ' edits') .. ' pending', 'ClaudeBarWarn' } })
  end

  return groups
end

function M.render_top(win)
  win = win or vim.g.statusline_winid or 0
  local W = vim.api.nvim_win_get_width(win)
  local now = vim.uv.now()
  local flash = now < S.flash_until and S.flash or nil
  local cat = CATS[M.cat_style] or CATS.classic
  local state = S.state
  if state == 'done' and now - S.changed_at > DONE_MS then
    state = 'idle'
  end

  -- the kitty walks along a fixed-width track, so nothing else moves
  local track = math.max(12, dw(cat.walk[1]) + 6)
  local sprite, pos = cat.sleep, 0
  if state == 'working' then
    sprite = cat.walk[math.floor(S.tick / 2) % #cat.walk + 1]
    pos = S.tick % (track - dw(sprite)) -- stops 1 short of the end, so the width never changes
  elseif state == 'waiting' then
    sprite = S.tick % 6 < 3 and cat.alert or cat.walk[1]
  elseif state == 'done' then
    sprite = cat.happy
  end
  local left = {
    { ' ' .. string.rep(' ', pos) },
    { sprite, 'ClaudeBarCat' },
    { string.rep(' ', math.max(1, track - pos - dw(sprite))) },
  }

  local right = fit(right_groups(), W - width(left) - 16)
  table.insert(right, { ' ' })

  local room = W - width(left) - width(right) - 1
  local main = {}
  if state == 'working' then
    local elapsed = S.work_start and (' · ' .. fmt_duration(os.time() - S.work_start)) or ''
    table.insert(main, { SPINNER[S.tick % #SPINNER + 1] .. ' ', 'ClaudeBar' })
    append(main, shimmer(truncate(S.text or 'Thinking', room - 2 - dw(elapsed)), S.tick))
    table.insert(main, { elapsed, 'ClaudeBarDim' })
  elseif state == 'waiting' then
    append(main, { { ICON.alert .. ' needs your OK', 'ClaudeBarWarn' } })
    if S.text then
      table.insert(main, { truncate(' · ' .. S.text, room - 16), 'ClaudeBarDim' })
    end
  elseif state == 'error' then
    append(main, { { ICON.alert .. ' ', 'ClaudeBarError' }, { truncate(S.text or 'stopped', room - 2), 'ClaudeBarError' } })
  else
    if state == 'done' then
      table.insert(main, { ICON.check .. ' ', 'ClaudeBar' })
    end
    table.insert(main, { truncate(conversation_title(win), room - 2), 'ClaudeBarBold' })
  end

  return to_statusline(left, flash)
    .. to_statusline(main, flash)
    .. (flash and ('%#' .. flash .. '#') or '')
    .. '%='
    .. to_statusline(right, flash)
end

-- ---------------------------------------------------------------- bottom bar

-- What Claude can currently see: the file and line (or selected lines) it gets as context.
local function seen()
  local selection = package.loaded['claudecode.selection']
  local latest = selection and selection.state.latest_selection
  if not (latest and latest.filePath and latest.filePath ~= '') then
    return {}, nil
  end
  local s, e = latest.selection.start.line + 1, latest.selection['end'].line + 1
  -- a whole-line selection ends at column 0 of the line after it
  if latest.selection['end'].character == 0 and e > s then
    e = e - 1
  end
  local where = vim.fn.fnamemodify(latest.filePath, ':t') .. ':' .. s
  if not latest.selection.isEmpty and e > s then
    where = where .. '-' .. e
  end
  return { { ICON.eye .. ' ', 'ClaudeBar' }, { where, 'ClaudeBar' } }, vim.fn.bufnr(latest.filePath)
end

function M.render_bottom(win)
  win = win or vim.g.statusline_winid or 0
  local W = vim.api.nvim_win_get_width(win)
  local seen_pieces, seen_buf = seen()

  local groups = {}
  if S.sim then
    table.insert(groups, { prio = 5, pieces = { { ICON.phone .. ' ' .. S.sim, 'ClaudeBar' } } })
  end
  table.insert(groups, { prio = 6, pieces = { { ICON.metro .. ' metro', S.metro and 'ClaudeBar' or 'ClaudeBarDim' } } })
  if #seen_pieces > 0 then
    table.insert(groups, { prio = 10, pieces = seen_pieces })
  end
  local right = fit(groups, W - 20)
  table.insert(right, { ' ' })

  local branch = seen_buf and seen_buf > 0 and vim.b[seen_buf].gitsigns_head or nil
  if not branch or branch == '' then
    -- no file seen yet: use the branch of any buffer gitsigns knows about
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if vim.b[buf].gitsigns_head and vim.b[buf].gitsigns_head ~= '' then
        branch = vim.b[buf].gitsigns_head
        break
      end
    end
  end
  local left = {}
  if branch then
    left = { { ' ' .. ICON.branch .. ' ', 'ClaudeBar' }, { truncate(branch, W - width(right) - 5), 'ClaudeBar' } }
  end
  return to_statusline(left) .. '%=' .. to_statusline(right)
end

-- ---------------------------------------------------------------- setup

local function cat_names()
  local names = vim.tbl_keys(CATS)
  table.sort(names)
  return names
end

M.cat_style = (function()
  local f = io.open(cat_file, 'r')
  local saved = f and f:read '*l'
  if f then
    f:close()
  end
  return CATS[saved or ''] and saved or 'classic'
end)()

function M.setup()
  set_highlights()
  vim.api.nvim_create_autocmd('ColorScheme', { callback = set_highlights })

  -- Check for new info a few times a second; redraw only when the bars changed.
  -- While Claude works, the animation timer takes over redrawing.
  local last = nil
  local timer = vim.uv.new_timer()
  timer:start(
    0,
    300,
    vim.schedule_wrap(function()
      read_files()
      check_cancelled()
      local had_header = header_valid()
      local win = ensure_header()
      if win == -1 then
        return
      end
      poll_dev()
      if anim_running then
        return
      end
      local now = M.render_top(win) .. M.render_bottom(win)
      if now ~= last or not had_header then
        last = now
        redraw()
      end
    end)
  )

  -- the header goes away with the panel, and never keeps the cursor
  local group = vim.api.nvim_create_augroup('AIHeader', { clear = true })
  vim.api.nvim_create_autocmd('WinClosed', {
    group = group,
    callback = function(ev)
      if tonumber(ev.match) == header.win then
        header.win = -1
        return
      end
      vim.schedule(function()
        if claude_win() == -1 then
          close_header()
        end
      end)
    end,
  })
  vim.api.nvim_create_autocmd('WinEnter', {
    group = group,
    callback = function()
      if not (header_valid() and vim.api.nvim_get_current_win() == header.win) then
        return
      end
      vim.schedule(function()
        local win = claude_win()
        if win ~= -1 then
          vim.api.nvim_set_current_win(win)
        else
          vim.cmd 'wincmd p'
        end
      end)
    end,
  })
  vim.api.nvim_create_autocmd('BufWinEnter', {
    group = group,
    callback = function()
      vim.schedule(redraw)
    end,
  })

  vim.api.nvim_create_user_command('ClaudeBarCat', function(opts)
    local names = cat_names()
    if opts.args ~= '' then
      if not CATS[opts.args] then
        vim.notify('No kitty called ' .. opts.args .. '. Try: ' .. table.concat(names, ', '), vim.log.levels.WARN)
        return
      end
      M.cat_style = opts.args
    else
      local i = vim.fn.index(names, M.cat_style) + 1
      M.cat_style = names[i % #names + 1]
    end
    local f = io.open(cat_file, 'w')
    if f then
      f:write(M.cat_style)
      f:close()
    end
    vim.notify('Bar kitty: ' .. M.cat_style)
    redraw()
  end, { nargs = '?', complete = cat_names, desc = 'Switch the kitty in the AI bar' })

  vim.api.nvim_create_user_command('ClaudeBarDemo', function()
    local t = os.time()
    local steps = {
      { 0, { event = 'UserPromptSubmit', ts = t } },
      { 1500, { event = 'PreToolUse', tool = 'Read', file = 'src/controller.ts', ts = t } },
      { 4000, { event = 'PreToolUse', tool = 'Bash', command = 'yarn test', ts = t } },
      { 4300, { event = 'Notification', type = 'permission_prompt', ts = t } },
      { 7500, { event = 'PostToolUse', tool = 'Bash', ts = t } },
      { 8000, { event = 'PreToolUse', tool = 'Edit', file = 'src/index.tsx', ts = t } },
      { 11000, { event = 'Stop', ts = t } },
    }
    for _, step in ipairs(steps) do
      vim.defer_fn(function()
        on_activity(step[2])
        redraw()
      end, step[1])
    end
  end, { desc = 'Preview the AI bar animations' })

  vim.api.nvim_create_autocmd('VimLeavePre', {
    callback = function()
      timer:stop()
      anim:stop()
      os.remove(M.status_file)
      os.remove(activity_file)
    end,
  })
end

return M

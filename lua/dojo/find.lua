-- ⌘F / ⌘⌥F — a quiet, floating Find & Replace bar docked at the top-right of
-- the editor window, like VS Code, Zed, and Sublime Text.
--
--   ⌘F        open Find (pre-filled with selection if single-line)
--   ⌘⌥F       open Find & Replace
--   ↩ / ⇧↩    next / previous match (in Replace: replace current & advance)
--   ⌘↩ / ⌥↩   replace all matches in one undoable edit
--   Tab       toggle / switch between Find and Replace
--   ⌥C ⌥W ⌥R  toggle Case, Whole word, Regex
--   ↑         recall last search when empty
--   Esc       close and stay at the current match (⌘G / n still continue it)

local M = {}

local api = vim.api
local draw = require("dojo.draw")

local hl_ns = api.nvim_create_namespace("dojo_find_matches")
local ui_ns = api.nvim_create_namespace("dojo_find_ui")

local state ---@type table?
local last_query = ""

function M.highlights()
  local blend = require("dojo.polish").blend
  local bg = draw.color("NormalFloat", "bg") or draw.color("Normal", "bg") or 0x0f1512
  local fg = draw.color("NormalFloat", "fg") or draw.color("Normal", "fg") or 0xd3e6da
  local accent = draw.color("DojoKeyText", "fg") or draw.color("Function", "fg") or fg
  local warn = draw.color("DiagnosticWarn", "fg") or fg
  local set = function(name, spec)
    spec.default = true
    api.nvim_set_hl(0, name, spec)
  end
  set("DojoFindPrompt", { fg = accent, bold = true })
  set("DojoFindCount", { fg = blend(fg, bg, 0.72) })
  set("DojoFindMiss", { fg = blend(warn, bg, 0.75) })
  set("DojoFindOptOff", { fg = blend(fg, bg, 0.34) })
  set("DojoFindOptOn", { fg = accent, bold = true })
  set("DojoFindRule", { fg = blend(fg, bg, 0.16) })
  set("DojoFindHint", { fg = blend(fg, bg, 0.44) })
end

-- Build a Vim regex pattern from the literal/regex query and flags.
---@param query string
---@param opts { case?: boolean, word?: boolean, regex?: boolean }
---@return string
function M.pattern(query, opts)
  opts = opts or {}
  local body = opts.regex and query or ("\\V" .. vim.fn.escape(query, "\\"))
  if opts.word then
    body = "\\<" .. body .. "\\>"
  end
  return (opts.case and "\\C" or "\\c") .. body
end

-- Find all matches in `buf` for `query`. Returns list of { lnum (0-based), col, end_col }.
---@param buf integer
---@param query string
---@param opts { case?: boolean, word?: boolean, regex?: boolean }
---@return table[] matches
---@return boolean valid
function M.scan(buf, query, opts)
  if not query or query == "" or not api.nvim_buf_is_valid(buf) then
    return {}, true
  end
  local pat = M.pattern(query, opts)
  local ok, rx = pcall(vim.regex, pat)
  if not ok or not rx then
    return {}, false
  end
  local matches = {}
  local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
  local limit = 5000
  for row, line in ipairs(lines) do
    local pos = 0
    local len = #line
    while pos <= len do
      local s, e = rx:match_str(line:sub(pos + 1))
      if not s then
        break
      end
      local abs_s = pos + s
      local abs_e = pos + e
      if abs_e > abs_s then
        matches[#matches + 1] = { lnum = row - 1, col = abs_s, end_col = abs_e }
        if #matches >= limit then
          return matches, true
        end
        pos = abs_e
      else
        pos = abs_s + 1
      end
    end
  end
  return matches, true
end

local function clear_matches(buf)
  if buf and api.nvim_buf_is_valid(buf) then
    api.nvim_buf_clear_namespace(buf, hl_ns, 0, -1)
  end
end

local function get_text(buf)
  if not buf or not api.nvim_buf_is_valid(buf) then
    return ""
  end
  return api.nvim_buf_get_lines(buf, 0, 1, false)[1] or ""
end

local function paint_matches(s)
  if not api.nvim_buf_is_valid(s.target_buf) then
    return
  end
  api.nvim_buf_clear_namespace(s.target_buf, hl_ns, 0, -1)
  for index, m in ipairs(s.matches) do
    local group = index == s.current and "CurSearch" or "Search"
    pcall(api.nvim_buf_set_extmark, s.target_buf, hl_ns, m.lnum, m.col, {
      end_col = m.end_col,
      hl_group = group,
      priority = index == s.current and 210 or 200,
    })
  end
end

local function jump_to_current(s)
  local m = s.matches[s.current]
  if not m or not api.nvim_win_is_valid(s.target_win) then
    return
  end
  pcall(api.nvim_win_set_cursor, s.target_win, { m.lnum + 1, m.col })
  api.nvim_win_call(s.target_win, function()
    -- Ensure match is comfortably visible without jolting when already in view.
    local top = vim.fn.line("w0")
    local bot = vim.fn.line("w$")
    if m.lnum + 1 < top + 2 or m.lnum + 1 > bot - 2 then
      vim.cmd("normal! zz")
    end
  end)
end

local function sync_register(s)
  if s.query ~= "" and s.valid then
    pcall(vim.fn.setreg, "/", M.pattern(s.query, s.opts))
    last_query = s.query
  end
end

local function render_chrome(s)
  if not s or not api.nvim_win_is_valid(s.frame_win) then
    return
  end
  local width = s.width
  local lines = {}

  -- Row 1: Find prompt on left, count + flags on right.
  local row1 = draw.line()
  draw.push(row1, " › ", "DojoFindPrompt")
  local count_text, count_hl
  if s.query == "" then
    count_text, count_hl = "", "DojoFindCount"
  elseif not s.valid then
    count_text, count_hl = "invalid", "DojoFindMiss"
  elseif #s.matches == 0 then
    count_text, count_hl = "0/0", "DojoFindMiss"
  else
    count_text, count_hl = ("%d/%d"):format(s.current, #s.matches), "DojoFindCount"
  end

  local flags_w = 10 -- " Aa  W  .* "
  local right_w = draw.width(count_text) + 2 + flags_w
  local input_w = math.max(10, width - 3 - right_w - 1)
  s.input_w = input_w

  draw.push(row1, string.rep(" ", input_w + 1))
  if count_text ~= "" then
    draw.push(row1, count_text, count_hl)
    draw.push(row1, "  ")
  else
    draw.push(row1, "  ")
  end
  draw.push(row1, "Aa", s.opts.case and "DojoFindOptOn" or "DojoFindOptOff")
  draw.push(row1, " ")
  draw.push(row1, "W", s.opts.word and "DojoFindOptOn" or "DojoFindOptOff")
  draw.push(row1, " ")
  draw.push(row1, ".*", s.opts.regex and "DojoFindOptOn" or "DojoFindOptOff")
  draw.push(row1, " ")
  lines[#lines + 1] = row1

  if s.replace then
    local rule = draw.line()
    draw.push(rule, " " .. string.rep("─", math.max(1, width - 2)) .. " ", "DojoFindRule")
    lines[#lines + 1] = rule

    local row2 = draw.line()
    draw.push(row2, " ↳ ", "DojoFindPrompt")
    local hint = "↩ one · ⌘↩ all "
    local rep_w = math.max(10, width - 3 - draw.width(hint) - 1)
    s.replace_w = rep_w
    draw.push(row2, string.rep(" ", rep_w + 1))
    draw.push(row2, hint, "DojoFindHint")
    lines[#lines + 1] = row2
  end

  draw.put(s.frame_buf, ui_ns, lines)

  local footer = s.focus == "replace" and " ↩ replace · ⌘↩ all · ⇥ find · esc "
    or (
      s.replace and " ↩ next · ⇧↩ prev · ⇥ replace · esc "
      or " ↩ next · ⇧↩ prev · ⌥C Aa · ⌥W W · ⇥ replace · esc "
    )
  local height = s.replace and 3 or 1
  local target_w = api.nvim_win_is_valid(s.target_win) and api.nvim_win_get_width(s.target_win) or vim.o.columns
  local col = math.max(0, target_w - width - 2)
  pcall(api.nvim_win_set_config, s.frame_win, {
    relative = "win",
    win = s.target_win,
    row = 0,
    col = col,
    width = width,
    height = height,
    footer = { { footer, "FloatFooter" } },
    footer_pos = "center",
  })
  if s.find_win and api.nvim_win_is_valid(s.find_win) then
    pcall(api.nvim_win_set_config, s.find_win, {
      relative = "win",
      win = s.frame_win,
      row = 0,
      col = 3,
      width = input_w,
      height = 1,
    })
  end
  if s.replace_win and api.nvim_win_is_valid(s.replace_win) then
    pcall(api.nvim_win_set_config, s.replace_win, {
      relative = "win",
      win = s.frame_win,
      row = 2,
      col = 3,
      width = s.replace_w or input_w,
      height = 1,
      hide = not s.replace,
    })
  end
end

-- Nearest match at or after the origin cursor position.
local function pick_nearest(s)
  if #s.matches == 0 then
    s.current = 0
    return
  end
  local cur_lnum = (s.anchor[1] or 1) - 1
  local cur_col = s.anchor[2] or 0
  for index, m in ipairs(s.matches) do
    if m.lnum > cur_lnum or (m.lnum == cur_lnum and m.col >= cur_col) then
      s.current = index
      return
    end
  end
  s.current = 1
end

local function refresh(s, keep_index)
  if not s or not api.nvim_buf_is_valid(s.target_buf) then
    return
  end
  s.query = get_text(s.find_buf)
  s.matches, s.valid = M.scan(s.target_buf, s.query, s.opts)
  if keep_index and #s.matches > 0 then
    s.current = math.max(1, math.min(s.current, #s.matches))
  else
    pick_nearest(s)
  end
  sync_register(s)
  paint_matches(s)
  if #s.matches > 0 then
    jump_to_current(s)
  end
  render_chrome(s)
end

local function step(delta)
  local s = state
  if not s then
    return
  end
  if s.query == "" and last_query ~= "" then
    M.set_query(last_query)
    return
  end
  if #s.matches == 0 then
    return
  end
  s.current = ((s.current - 1 + delta) % #s.matches) + 1
  paint_matches(s)
  jump_to_current(s)
  render_chrome(s)
end

function M.next()
  step(1)
end

function M.prev()
  step(-1)
end

function M.toggle(flag)
  local s = state
  if not s then
    return
  end
  s.opts[flag] = not s.opts[flag]
  refresh(s, false)
end

local function focus_find(s)
  s.focus = "find"
  render_chrome(s)
  if api.nvim_win_is_valid(s.find_win) then
    api.nvim_set_current_win(s.find_win)
    if #api.nvim_list_uis() > 0 then
      vim.cmd("startinsert!")
    end
  end
end

local function focus_replace(s)
  s.replace = true
  s.focus = "replace"
  render_chrome(s)
  if api.nvim_win_is_valid(s.replace_win) then
    api.nvim_set_current_win(s.replace_win)
    if #api.nvim_list_uis() > 0 then
      vim.cmd("startinsert!")
    end
  end
end

--- Replace the currently highlighted match and move to the next one.
function M.replace_one()
  local s = state
  if not s or not api.nvim_buf_is_valid(s.target_buf) or not vim.bo[s.target_buf].modifiable or #s.matches == 0 then
    return false
  end
  local m = s.matches[s.current]
  if not m then
    return false
  end
  local rep = get_text(s.replace_buf)
  api.nvim_buf_set_text(s.target_buf, m.lnum, m.col, m.lnum, m.end_col, { rep })
  s.anchor = { m.lnum + 1, m.col + #rep }
  refresh(s, false)
  return true
end

--- Replace every match in the file as one undoable edit.
function M.replace_all()
  local s = state
  if not s or not api.nvim_buf_is_valid(s.target_buf) or not vim.bo[s.target_buf].modifiable or #s.matches == 0 then
    return 0
  end
  local rep = get_text(s.replace_buf)
  local count = #s.matches
  local lines = api.nvim_buf_get_lines(s.target_buf, 0, -1, false)
  -- Apply from back to front per line so byte offsets stay exact.
  local by_row = {}
  for _, m in ipairs(s.matches) do
    by_row[m.lnum + 1] = by_row[m.lnum + 1] or {}
    table.insert(by_row[m.lnum + 1], m)
  end
  for row, list in pairs(by_row) do
    local line = lines[row]
    for i = #list, 1, -1 do
      local m = list[i]
      line = line:sub(1, m.col) .. rep .. line:sub(m.end_col + 1)
    end
    lines[row] = line
  end
  api.nvim_buf_set_lines(s.target_buf, 0, -1, false, lines)
  refresh(s, false)
  local feel = package.loaded["dojo.feel"]
  if feel and feel.whisper then
    feel.whisper(("✓ Replaced %d %s"):format(count, count == 1 and "match" or "matches"))
  else
    vim.notify(("Replaced %d %s"):format(count, count == 1 and "match" or "matches"), vim.log.levels.INFO, {
      title = require("dojo").name,
    })
  end
  return count
end

function M.close()
  local s = state
  state = nil
  if not s then
    return
  end
  if #api.nvim_list_uis() > 0 then
    pcall(vim.cmd.stopinsert)
  end
  clear_matches(s.target_buf)
  for _, win in ipairs({ s.replace_win, s.find_win, s.frame_win }) do
    if win and api.nvim_win_is_valid(win) then
      pcall(api.nvim_win_close, win, true)
    end
  end
  for _, buf in ipairs({ s.replace_buf, s.find_buf, s.frame_buf }) do
    if buf and api.nvim_buf_is_valid(buf) then
      pcall(api.nvim_buf_delete, buf, { force = true })
    end
  end
  if s.target_win and api.nvim_win_is_valid(s.target_win) then
    pcall(api.nvim_set_current_win, s.target_win)
  end
  pcall(vim.cmd, "nohlsearch")
end

function M.is_open()
  return state ~= nil
end

--- For tests: set the Find query directly.
function M.set_query(text)
  local s = state
  if not s or not api.nvim_buf_is_valid(s.find_buf) then
    return
  end
  api.nvim_buf_set_lines(s.find_buf, 0, -1, false, { text })
  refresh(s, false)
end

--- For tests: set the Replace text directly.
function M.set_replacement(text)
  local s = state
  if not s or not api.nvim_buf_is_valid(s.replace_buf) then
    return
  end
  api.nvim_buf_set_lines(s.replace_buf, 0, -1, false, { text })
  render_chrome(s)
end

--- For tests: current widget state.
function M.peek()
  local s = state
  if not s then
    return nil
  end
  return {
    query = s.query,
    replacement = get_text(s.replace_buf),
    replace = s.replace,
    focus = s.focus,
    count = #s.matches,
    current = s.current,
    opts = vim.deepcopy(s.opts),
    valid = s.valid,
  }
end

local function configure_input_buf(buf)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].filetype = "dojo_find"
  vim.bo[buf].swapfile = false
  vim.b[buf].completion = false
  vim.b[buf].minipairs_disable = true
end

local function keep_single_line(buf, on_change)
  api.nvim_create_autocmd({ "TextChangedI", "TextChanged" }, {
    buffer = buf,
    callback = function()
      if not state then
        return
      end
      if api.nvim_buf_line_count(buf) > 1 then
        local joined = table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), " ")
        api.nvim_buf_set_lines(buf, 0, -1, false, { joined })
      end
      if on_change then
        on_change()
      end
    end,
  })
end

---@param opts? { replace?: boolean, text?: string }
function M.open(opts)
  opts = opts or {}
  if state then
    if opts.text and opts.text ~= "" then
      M.set_query(opts.text)
    end
    if opts.replace then
      focus_replace(state)
    else
      focus_find(state)
    end
    return state.frame_win
  end

  local target_win = api.nvim_get_current_win()
  local target_buf = api.nvim_win_get_buf(target_win)
  if api.nvim_win_get_config(target_win).relative ~= "" then
    for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
      local b = api.nvim_win_get_buf(win)
      if api.nvim_win_get_config(win).relative == "" and vim.bo[b].buftype == "" then
        target_win, target_buf = win, b
        break
      end
    end
  end
  M.highlights()

  local target_w = api.nvim_win_get_width(target_win)
  local width = math.max(32, math.min(54, target_w - 4))
  local anchor = api.nvim_win_get_cursor(target_win)

  local frame_buf = api.nvim_create_buf(false, true)
  vim.bo[frame_buf].bufhidden = "wipe"
  vim.bo[frame_buf].filetype = "dojo_find"
  local find_buf = api.nvim_create_buf(false, true)
  local replace_buf = api.nvim_create_buf(false, true)
  configure_input_buf(find_buf)
  configure_input_buf(replace_buf)

  state = {
    target_win = target_win,
    target_buf = target_buf,
    anchor = anchor,
    width = width,
    replace = opts.replace == true,
    focus = opts.replace and opts.text and opts.text ~= "" and "replace" or "find",
    query = opts.text or "",
    opts = { case = false, word = false, regex = false },
    matches = {},
    current = 0,
    valid = true,
    frame_buf = frame_buf,
    find_buf = find_buf,
    replace_buf = replace_buf,
  }
  local s = state

  local height = s.replace and 3 or 1
  local col = math.max(0, target_w - width - 2)
  s.frame_win = api.nvim_open_win(frame_buf, false, {
    relative = "win",
    win = target_win,
    row = 0,
    col = col,
    width = width,
    height = height,
    style = "minimal",
    border = "rounded",
    footer = " ",
    footer_pos = "center",
    focusable = false,
    zindex = 55,
  })
  vim.wo[s.frame_win].winhighlight = "Normal:NormalFloat,FloatBorder:FloatBorder"
  vim.wo[s.frame_win].wrap = false

  s.find_win = api.nvim_open_win(find_buf, true, {
    relative = "win",
    win = s.frame_win,
    row = 0,
    col = 3,
    width = math.max(10, width - 20),
    height = 1,
    style = "minimal",
    border = "none",
    zindex = 56,
  })
  vim.wo[s.find_win].winhighlight = "Normal:NormalFloat,Search:NormalFloat,CurSearch:NormalFloat,IncSearch:NormalFloat"
  vim.wo[s.find_win].wrap = false

  s.replace_win = api.nvim_open_win(replace_buf, false, {
    relative = "win",
    win = s.frame_win,
    row = 2,
    col = 3,
    width = math.max(10, width - 20),
    height = 1,
    style = "minimal",
    border = "none",
    hide = not s.replace,
    zindex = 56,
  })
  vim.wo[s.replace_win].winhighlight =
    "Normal:NormalFloat,Search:NormalFloat,CurSearch:NormalFloat,IncSearch:NormalFloat"
  vim.wo[s.replace_win].wrap = false

  if s.query ~= "" then
    api.nvim_buf_set_lines(find_buf, 0, -1, false, { s.query })
  end

  local function map(buf, modes, lhs, fn)
    for _, key in ipairs(type(lhs) == "table" and lhs or { lhs }) do
      vim.keymap.set(modes, key, function()
        if state == s then
          fn()
        end
      end, { buffer = buf, silent = true, nowait = true })
    end
  end

  local both = { "i", "n" }
  for _, buf in ipairs({ find_buf, replace_buf }) do
    map(buf, both, { "<Esc>", "<C-c>", "<D-w>" }, M.close)
    map(buf, both, "<D-g>", M.next)
    map(buf, both, { "<D-G>", "<D-S-g>", "<S-CR>" }, M.prev)
    map(buf, both, "<M-c>", function()
      M.toggle("case")
    end)
    map(buf, both, "<M-w>", function()
      M.toggle("word")
    end)
    map(buf, both, "<M-r>", function()
      M.toggle("regex")
    end)
    map(buf, both, "<D-f>", function()
      focus_find(s)
    end)
    map(buf, both, { "<D-M-f>", "<M-D-f>" }, function()
      focus_replace(s)
    end)
    map(buf, both, { "<D-CR>", "<M-CR>", "<C-CR>" }, function()
      if s.replace then
        M.replace_all()
      end
    end)
    -- Close cleanly if the user clicks elsewhere.
    api.nvim_create_autocmd("WinLeave", {
      buffer = buf,
      callback = function()
        vim.schedule(function()
          local cur = api.nvim_get_current_win()
          if state == s and cur ~= s.find_win and cur ~= s.replace_win and cur ~= s.frame_win then
            M.close()
          end
        end)
      end,
    })
  end

  map(find_buf, both, "<CR>", M.next)
  map(find_buf, both, "<Tab>", function()
    focus_replace(s)
  end)
  map(find_buf, both, "<Up>", function()
    if get_text(find_buf) == "" and last_query ~= "" then
      M.set_query(last_query)
      pcall(api.nvim_win_set_cursor, s.find_win, { 1, #last_query })
    end
  end)

  map(replace_buf, both, "<CR>", M.replace_one)
  map(replace_buf, both, { "<Tab>", "<S-Tab>" }, function()
    focus_find(s)
  end)

  keep_single_line(find_buf, function()
    if state == s then
      refresh(s, false)
    end
  end)
  keep_single_line(replace_buf)

  refresh(s, false)
  if s.focus == "replace" then
    focus_replace(s)
  else
    focus_find(s)
  end
  return s.frame_win
end

return M

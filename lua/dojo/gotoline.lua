-- ⌃G — live Go to Line (and optional :column), like Sublime Text, Zed and VS Code.
-- Type a line number (`42` or `42:10`) and the editor scrolls to preview it live;
-- Enter lands there with a gentle highlight pulse; Esc puts you right back.

local M = {}

local api = vim.api
local preview_ns = api.nvim_create_namespace("dojo_gotoline")

local state ---@type table?

---@param text string
---@return integer? line
---@return integer? col
function M.parse(text)
  text = vim.trim(text or "")
  if text == "" then
    return nil, nil
  end
  local line, col = text:match("^(%d+):(%d+)$")
  if line then
    return tonumber(line), tonumber(col)
  end
  local only = text:match("^(%d+)$")
  if only then
    return tonumber(only), nil
  end
  return nil, nil
end

local function clear_preview(s)
  if s and s.target_buf and api.nvim_buf_is_valid(s.target_buf) then
    api.nvim_buf_clear_namespace(s.target_buf, preview_ns, 0, -1)
  end
end

local function clamp_pos(buf, line, col)
  local total = math.max(1, api.nvim_buf_line_count(buf))
  local row = math.max(1, math.min(line, total))
  local text = api.nvim_buf_get_lines(buf, row - 1, row, false)[1] or ""
  local c
  if col then
    c = math.max(0, math.min(col - 1, math.max(#text - 1, 0)))
  else
    c = #(text:match("^%s*") or "")
    if c >= #text and #text > 0 then
      c = #text - 1
    end
  end
  return row, c
end

local function preview(s)
  clear_preview(s)
  if not api.nvim_win_is_valid(s.target_win) or not api.nvim_buf_is_valid(s.target_buf) then
    return
  end
  local text = api.nvim_buf_get_lines(s.buf, 0, 1, false)[1] or ""
  local line, col = M.parse(text)
  if not line then
    api.nvim_win_call(s.target_win, function()
      pcall(vim.fn.winrestview, s.origin)
    end)
    return
  end
  local row, c = clamp_pos(s.target_buf, line, col)
  api.nvim_win_call(s.target_win, function()
    pcall(api.nvim_win_set_cursor, s.target_win, { row, c })
    vim.cmd("normal! zz")
  end)
  pcall(api.nvim_buf_set_extmark, s.target_buf, preview_ns, row - 1, 0, {
    line_hl_group = "Visual",
    priority = 190,
  })
end

local function cleanup(s)
  clear_preview(s)
  if #api.nvim_list_uis() > 0 then
    pcall(vim.cmd.stopinsert)
  end
  if s.win and api.nvim_win_is_valid(s.win) then
    pcall(api.nvim_win_close, s.win, true)
  end
  if s.buf and api.nvim_buf_is_valid(s.buf) then
    pcall(api.nvim_buf_delete, s.buf, { force = true })
  end
  if s.target_win and api.nvim_win_is_valid(s.target_win) then
    pcall(api.nvim_set_current_win, s.target_win)
  end
end

function M.cancel()
  local s = state
  state = nil
  if not s then
    return
  end
  cleanup(s)
  if s.target_win and api.nvim_win_is_valid(s.target_win) then
    api.nvim_win_call(s.target_win, function()
      pcall(vim.fn.winrestview, s.origin)
    end)
  end
end

function M.confirm()
  local s = state
  state = nil
  if not s then
    return
  end
  local text = api.nvim_buf_is_valid(s.buf) and (api.nvim_buf_get_lines(s.buf, 0, 1, false)[1] or "") or ""
  local line, col = M.parse(text)
  cleanup(s)
  if not line or not api.nvim_win_is_valid(s.target_win) or not api.nvim_buf_is_valid(s.target_buf) then
    if s.target_win and api.nvim_win_is_valid(s.target_win) then
      api.nvim_win_call(s.target_win, function()
        pcall(vim.fn.winrestview, s.origin)
      end)
    end
    return
  end
  local row, c = clamp_pos(s.target_buf, line, col)
  pcall(api.nvim_win_set_cursor, s.target_win, { row, c })
  api.nvim_win_call(s.target_win, function()
    vim.cmd("normal! zz")
  end)
  local feel = package.loaded["dojo.feel"]
  if feel and feel.pulse_line then
    feel.pulse_line(s.target_buf, row)
  end
end

function M.is_open()
  return state ~= nil
end

function M.set(text)
  if state and api.nvim_buf_is_valid(state.buf) then
    api.nvim_buf_set_lines(state.buf, 0, -1, false, { text })
    preview(state)
  end
end

function M.open()
  if state then
    return M.cancel()
  end
  local target_win = api.nvim_get_current_win()
  local target_buf = api.nvim_win_get_buf(target_win)
  local total = api.nvim_buf_line_count(target_buf)
  local origin = api.nvim_win_call(target_win, vim.fn.winsaveview)

  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].filetype = "dojo_find"
  vim.bo[buf].swapfile = false
  vim.b[buf].completion = false
  vim.b[buf].minipairs_disable = true

  local width = math.min(34, math.max(24, vim.o.columns - 8))
  local win = api.nvim_open_win(buf, true, {
    relative = "editor",
    row = math.max(1, math.floor(vim.o.lines * 0.14)),
    col = math.floor((vim.o.columns - width) / 2),
    width = width,
    height = 1,
    style = "minimal",
    border = "rounded",
    title = (" Go to line (1–%d) "):format(total),
    title_pos = "center",
    footer = " line or line:col · ↩ go · esc ",
    footer_pos = "center",
    zindex = 60,
  })
  vim.wo[win].winhighlight = "Normal:NormalFloat,FloatBorder:FloatBorder"
  vim.wo[win].wrap = false

  state = { target_win = target_win, target_buf = target_buf, origin = origin, buf = buf, win = win }
  local s = state

  local map = function(lhs, fn)
    for _, key in ipairs(type(lhs) == "table" and lhs or { lhs }) do
      vim.keymap.set({ "i", "n" }, key, function()
        if state == s then
          fn()
        end
      end, { buffer = buf, silent = true, nowait = true })
    end
  end
  map("<CR>", M.confirm)
  map({ "<Esc>", "<C-c>", "<D-w>", "<C-g>" }, M.cancel)

  api.nvim_create_autocmd({ "TextChangedI", "TextChanged" }, {
    buffer = buf,
    callback = function()
      if state ~= s then
        return
      end
      if api.nvim_buf_line_count(buf) > 1 then
        api.nvim_buf_set_lines(buf, 0, -1, false, { api.nvim_buf_get_lines(buf, 0, 1, false)[1] or "" })
      end
      preview(s)
    end,
  })
  api.nvim_create_autocmd("WinLeave", {
    buffer = buf,
    callback = function()
      vim.schedule(function()
        if state == s then
          M.cancel()
        end
      end)
    end,
  })
  if #api.nvim_list_uis() > 0 then
    vim.cmd("startinsert!")
  end
  return win
end

return M

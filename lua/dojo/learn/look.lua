-- How a lesson reads. A step is a plain source file, but in the editor it
-- reads like a page:
--
--   01 · Waits add up                     the title, bright; the number quiet
--   Waits of 0.1 s, 0.2 s and 0.3 s…      the idea, in the text colour
--      fetch a  ┄┄┄┄ 0.1s                 the figure, in its own colours
--   import time                           then the code, as code
--   ── your turn ──────────               your turn and its task stand out
--   ── check ──────────  (folded)         the check stays out of the way
--
-- The comment markers in front of the words are hidden (they come back on
-- the line you edit, in Insert mode), `code` in the words loses its
-- backticks, and line numbers show only beside code. Drawn by a decoration
-- provider, so it follows every edit and costs nothing in other files.

local M = {}

local api = vim.api
local ns = api.nvim_create_namespace("dojo_learn_look")

---@class dojo.learn.Page
---@field leader string          the language's comment marker ("#", "//")
---@field marks table<string, table>  a figure line's text → its colours
---@field tick? integer
---@field roles? table<integer, string>

---@type table<integer, dojo.learn.Page>
local pages = {}

-- Box drawing, arrows, geometric shapes and blocks: a picture an older step
-- drew itself (figures drawn by the editor carry their own colours).
local picture = vim.regex([=[[─-╿←-⇿■-◿▀-▟⟵-⟿]]=])

function M.highlights()
  local blend = require("dojo.polish").blend
  local function get(group, attr)
    return api.nvim_get_hl(0, { name = group, link = false })[attr]
  end
  local bg = get("Normal", "bg") or 0x101010
  local fg = get("Normal", "fg") or 0xd0d0d0
  local accent = get("Function", "fg") or get("Special", "fg") or fg
  local warm = get("DiagnosticWarn", "fg") or get("Number", "fg") or fg
  local ok_color = get("Added", "fg") or get("DiagnosticOk", "fg") or accent
  local set = function(name, spec)
    api.nvim_set_hl(0, name, spec)
  end
  -- The page.
  set("DojoLearnTitle", { fg = blend(fg, 0xffffff, 0.85), bold = true })
  set("DojoLearnNumber", { fg = blend(fg, bg, 0.4) })
  set("DojoLearnIdea", { fg = blend(fg, 0xffffff, 0.9) })
  set("DojoLearnCode", { fg = accent })
  set("DojoLearnPicture", { fg = blend(accent, bg, 0.92) })
  set("DojoLearnTurn", { fg = accent, bold = true })
  set("DojoLearnTask", { fg = fg })
  set("DojoLearnCheck", { fg = blend(fg, bg, 0.4) })
  set("DojoLearnTodo", { fg = warm, bold = true })
  set("DojoLearnAsked", { fg = blend(fg, bg, 0.5) })
  -- Figures.
  set("DojoFigLine", { fg = blend(fg, bg, 0.32) })
  set("DojoFigText", { fg = blend(fg, bg, 0.88) })
  set("DojoFigQuiet", { fg = blend(fg, bg, 0.45) })
  set("DojoFigTitle", { fg = blend(fg, bg, 0.6), bold = true })
  set("DojoFigBar", { fg = accent })
  set("DojoFigWait", { fg = blend(accent, bg, 0.68) })
  set("DojoFigHot", { fg = warm, bold = true })
  -- Around it: the path, the sheet, answers.
  set("DojoLearnQuiet", { fg = blend(fg, bg, 0.45) })
  set("DojoLearnRail", { fg = blend(fg, bg, 0.22) })
  set("DojoLearnText", { fg = fg })
  set("DojoLearnPart", { fg = blend(fg, bg, 0.72) })
  set("DojoLearnAccent", { fg = accent })
  set("DojoLearnPassed", { fg = ok_color })
  set("DojoLearnHere", { fg = blend(fg, 0xffffff, 0.8), bold = true })
  set("DojoLearnTile", { fg = blend(fg, bg, 0.3) })
  set("DojoLearnTileLit", { fg = accent })
  set("DojoAskRail", { fg = accent })
end

local function is_title(body)
  return body:match("^%s*%d+%s*·") ~= nil
end

--- What each line of a step is: "title", "prose", "blank", "figure" (the
--- header), "turn", "task", "check" (the rules and the task under "your
--- turn"); code lines have no role. Rows from 1. Pure; tests call it.
function M.roles(lines, leader)
  local roles = {}
  local n = #leader
  local function comment(text)
    return text ~= nil and n > 0 and text:sub(1, n) == leader
  end
  local row = 1
  if comment(lines[1]) and is_title(lines[1]:sub(n + 1)) then
    roles[1] = "title"
    row = 2
    while comment(lines[row]) do
      local body = lines[row]:sub(n + 1)
      if body:match("^%s*$") then
        roles[row] = "blank"
      elseif body:match("^%s%s") then
        roles[row] = "figure"
      else
        roles[row] = "prose"
      end
      row = row + 1
    end
  end
  local section
  for r = row, #lines do
    local text = lines[r]
    if comment(text) then
      local body = text:sub(n + 1)
      if body:find("── your turn", 1, true) then
        roles[r], section = "turn", "turn"
      elseif body:find("── check", 1, true) then
        roles[r], section = "check", "check"
      elseif section == "turn" and (roles[r - 1] == "turn" or roles[r - 1] == "task") then
        roles[r] = "task"
      end
    end
  end
  return roles
end

--- The colours of one line: { start, end, group } and, for hidden text,
--- { start, end, "" } (byte columns). Pure; tests call it.
function M.spans(line, role, leader, marks)
  local spans = {}
  if not line or line == "" then
    return spans
  end
  local n = #leader
  local function hide(from, to)
    spans[#spans + 1] = { from, to, "" }
  end
  local function words(from, group)
    -- `code` in words: the backticks go, the code takes the accent.
    local col = from
    while true do
      local open = line:find("`", col + 1, true)
      local close = open and line:find("`", open + 1, true)
      if not close then
        break
      end
      if open - 1 > col then
        spans[#spans + 1] = { col, open - 1, group }
      end
      hide(open - 1, open)
      spans[#spans + 1] = { open, close - 1, "DojoLearnCode" }
      hide(close - 1, close)
      col = close
    end
    if col < #line then
      spans[#spans + 1] = { col, #line, group }
    end
  end
  local skip = line:sub(n + 1, n + 1) == " " and n + 1 or n
  if role == "title" then
    hide(0, skip)
    local number = line:match("^%s*%d+%s*·%s*", skip + 1)
    local stop = skip + (number and #number or 0)
    spans[#spans + 1] = { skip, stop, "DojoLearnNumber" }
    spans[#spans + 1] = { stop, #line, "DojoLearnTitle" }
  elseif role == "prose" then
    hide(0, skip)
    words(skip, "DojoLearnIdea")
  elseif role == "task" then
    hide(0, skip)
    words(skip, "DojoLearnTask")
  elseif role == "blank" then
    hide(0, #line)
  elseif role == "figure" then
    hide(0, skip)
    local own = marks and marks[line]
    if own then
      for _, m in ipairs(own) do
        spans[#spans + 1] = { m[1], m[2], m[3] }
      end
    elseif picture:match_str(line) then
      spans[#spans + 1] = { skip, #line, "DojoLearnPicture" }
    else
      words(skip, "DojoLearnIdea")
    end
  elseif role == "turn" then
    hide(0, skip)
    spans[#spans + 1] = { skip, #line, "DojoLearnTurn" }
  elseif role == "check" then
    hide(0, skip)
    spans[#spans + 1] = { skip, #line, "DojoLearnCheck" }
  end
  -- A TODO, in code or words: where you type.
  local todo = line:find("TODO", 1, true)
  if todo then
    spans[#spans + 1] = { todo - 1, todo + 3, "DojoLearnTodo" }
  end
  return spans
end

local function roles_of(buf)
  local page = pages[buf]
  if not page then
    return nil
  end
  local tick = api.nvim_buf_get_changedtick(buf)
  if page.tick ~= tick then
    page.roles = M.roles(api.nvim_buf_get_lines(buf, 0, -1, false), page.leader)
    page.tick = tick
  end
  return page.roles
end
M.roles_of = roles_of

local function decorate(buf, row)
  local page = pages[buf]
  local role = page.roles and page.roles[row + 1]
  local line = api.nvim_buf_get_lines(buf, row, row + 1, false)[1]
  for _, span in ipairs(M.spans(line, role, page.leader, page.marks)) do
    if span[2] > span[1] then
      local opts = { end_col = span[2], ephemeral = true, priority = span[3] == "DojoLearnTodo" and 175 or 165 }
      if span[3] == "" then
        opts.conceal = ""
      else
        opts.hl_group = span[3]
      end
      pcall(api.nvim_buf_set_extmark, buf, ns, row, span[1], opts)
    end
  end
end

--- Read this buffer as a lesson. `marks`: the colours of its figure lines.
function M.attach(buf, leader, marks)
  local fresh = pages[buf] == nil
  pages[buf] = { leader = leader, marks = marks or {} }
  if fresh then
    api.nvim_create_autocmd("BufWipeout", {
      buffer = buf,
      once = true,
      callback = function()
        pages[buf] = nil
      end,
    })
  end
end

function M.attached(buf)
  return pages[buf] ~= nil
end

-- The bar over a step: what's happening, and the keys that move you on.
function M.winbar()
  local buf = api.nvim_win_get_buf(vim.g.statusline_winid or 0)
  local info = vim.b[buf].dojo_learn
  if not info then
    return ""
  end
  local learn = require("dojo.learn")
  local course = learn.course_of(info.dir)
  local step = course and course.steps[info.index]
  local state = learn.writing(buf) and "%#DojoLearnAccent#  writing…"
    or learn.rewriting(buf) and "%#DojoLearnAccent#  rewriting…"
    or (step and step.passed) and "%#DojoLearnPassed#  ✓ passed"
    or ""
  local keys = "%#DojoLearnQuiet#⌘R %#DojoLearnRail#run   %#DojoLearnQuiet#⌘I %#DojoLearnRail#ask   "
    .. "%#DojoLearnQuiet#⇧↩ %#DojoLearnRail#next  "
  return state .. "%=" .. keys
end

-- Line numbers beside code only: the words above read as a page.
function M.statuscolumn()
  local ok, column = pcall(function()
    return require("snacks.statuscolumn").get()
  end)
  column = ok and column or "%l "
  local buf = api.nvim_win_get_buf(vim.g.statusline_winid or 0)
  local roles = pages[buf] and roles_of(buf)
  if roles and roles[vim.v.lnum] then
    column = column:gsub("%%=(%d+) ", function(digits)
      return "%=" .. string.rep(" ", #digits) .. " "
    end)
  end
  return column
end

local WINBAR = "%!v:lua.require'dojo.learn.look'.winbar()"
local STATUSCOLUMN = "%!v:lua.require'dojo.learn.look'.statuscolumn()"

--- Fold the check away (it is for ⌘R, not for reading).
function M.fold(win)
  if not api.nvim_win_is_valid(win) then
    return
  end
  local buf = api.nvim_win_get_buf(win)
  local roles = pages[buf] and roles_of(buf)
  if not roles then
    return
  end
  local first
  for row, role in pairs(roles) do
    if role == "check" and (not first or row < first) then
      first = row
    end
  end
  api.nvim_win_call(win, function()
    if vim.w.dojo_learn_foldmethod == nil then
      vim.w.dojo_learn_foldmethod = vim.wo.foldmethod
    end
    vim.wo.foldmethod = "manual"
    pcall(vim.cmd, "silent! normal! zE")
    local last = api.nvim_buf_line_count(buf)
    if first and last > first then
      pcall(vim.cmd, ("silent! %d,%dfold"):format(first, last))
    end
  end)
end

--- Dress a window for the buffer it shows (a lesson, or not any more).
--- `refold`: the page is new to the window, so fold its check.
local function follow(win, refold)
  if not api.nvim_win_is_valid(win) or api.nvim_win_get_config(win).relative ~= "" then
    return
  end
  local buf = api.nvim_win_get_buf(win)
  local wo = vim.wo[win]
  if vim.b[buf].dojo_learn and pages[buf] then
    wo.winbar = WINBAR
    wo.conceallevel = 2
    wo.concealcursor = "nc"
    wo.statuscolumn = STATUSCOLUMN
    if vim.w[win].dojo_learn_wrap == nil then
      vim.w[win].dojo_learn_wrap = wo.wrap
    end
    wo.wrap = false -- figures never break across lines
    if refold or vim.w[win].dojo_learn_foldmethod == nil then
      M.fold(win)
    end
  else
    if wo.winbar == WINBAR then
      wo.winbar = ""
    end
    if wo.statuscolumn == STATUSCOLUMN then
      wo.statuscolumn = vim.go.statuscolumn
      wo.conceallevel = vim.go.conceallevel
      wo.concealcursor = vim.go.concealcursor
    end
    local before = vim.w[win].dojo_learn_foldmethod
    if before ~= nil then
      wo.foldmethod = before
      vim.w[win].dojo_learn_foldmethod = nil
    end
    local wrap = vim.w[win].dojo_learn_wrap
    if wrap ~= nil then
      wo.wrap = wrap
      vim.w[win].dojo_learn_wrap = nil
    end
  end
end

function M.setup()
  M.highlights()
  api.nvim_set_decoration_provider(ns, {
    on_win = function(_, _, buf)
      if not pages[buf] then
        return false
      end
      roles_of(buf)
      return true
    end,
    on_line = function(_, _, buf, row)
      if pages[buf] then
        decorate(buf, row)
      end
    end,
  })
  local group = api.nvim_create_augroup("DojoLearnLook", { clear = true })
  api.nvim_create_autocmd("ColorScheme", {
    group = group,
    callback = function()
      vim.schedule(M.highlights)
    end,
  })
  api.nvim_create_autocmd("BufWinEnter", {
    group = group,
    callback = function(ev)
      for _, win in ipairs(vim.fn.win_findbuf(ev.buf)) do
        follow(win, true)
      end
    end,
  })
  api.nvim_create_autocmd("WinEnter", {
    group = group,
    callback = function()
      follow(api.nvim_get_current_win(), false)
    end,
  })
end

M.follow = follow
M.ns = ns

return M

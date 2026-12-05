-- The path: a course's steps down the left side, where the file tree would
-- be. One line runs through them, solid through the steps that are written,
-- dotted ahead. ● passed its check, ◉ the step you're on, ○ not written yet
-- (nothing is locked: ↩ on any step opens it, or writes it).

local M = {}

local api = vim.api
local draw = require("dojo.draw")
local ns = api.nvim_create_namespace("dojo_learn_path")

M.WIDTH = 40

local state = {} ---@type { win?: integer, buf?: integer, dir?: string, rows?: table<integer, integer> }

local function line(...)
  local l = draw.line()
  for index = 1, select("#", ...), 2 do
    local text, group = select(index, ...)
    draw.push(l, text, group)
  end
  return l
end

--- The path as lines of text (pure; tests call it).
---@param course table
---@param opts { here?: integer, writing?: integer, planning?: boolean, problem?: string, width?: integer, tick?: integer }
function M.build(course, opts)
  opts = opts or {}
  local width = opts.width or M.WIDTH
  local lines, rows = {}, {}
  local function add(l)
    lines[#lines + 1] = l or draw.line()
    return #lines
  end
  local language = require("dojo.learn.course").language(course)
  local level = require("dojo.learn.course").level(course.level)
  add()
  add(line("  " .. draw.fit(course.title or course.topic, width - 3), "DojoLearnTitle"))
  add(line("  " .. draw.fit(language.name .. " · " .. level.label:lower(), width - 3), "DojoLearnQuiet"))
  add()
  if opts.problem then
    for _, text in ipairs(vim.split(opts.problem, "\n")) do
      add(line("  " .. text, "DojoLearnTodo"))
    end
    add(line("  ↩ try again", "DojoLearnQuiet"))
    return lines, rows
  end
  if opts.planning or #course.steps == 0 then
    add(line("  Planning your path" .. string.rep(".", (opts.tick or 0) % 4), "DojoLearnPart"))
    return lines, rows
  end
  local title_width = width - 9
  for index, step in ipairs(course.steps) do
    local here = index == opts.here
    local writing = index == opts.writing
    local dot, dot_group, title_group
    if writing then
      dot, dot_group, title_group = "◌", "DojoLearnAccent", "DojoLearnText"
    elseif here then
      dot, dot_group, title_group = "◉", step.passed and "DojoLearnPassed" or "DojoLearnHere", "DojoLearnHere"
    elseif step.passed then
      dot, dot_group, title_group = "●", "DojoLearnPassed", "DojoLearnPart"
    elseif step.file then
      dot, dot_group, title_group = "●", "DojoLearnPart", "DojoLearnPart"
    else
      dot, dot_group, title_group = "○", "DojoLearnRail", "DojoLearnQuiet"
    end
    local title = writing and "writing…" or step.title
    if writing and step.title and step.title ~= "…" then
      title = step.title
    end
    local row = add(
      line(
        "  ",
        nil,
        dot,
        dot_group,
        ("  %02d "):format(index),
        here and "DojoLearnHere" or "DojoLearnRail",
        draw.fit(title, title_width):gsub("%s+$", ""),
        title_group
      )
    )
    rows[row] = index
    if writing then
      add(line("  ┆      ", "DojoLearnRail", "writing" .. string.rep(".", (opts.tick or 0) % 4), "DojoLearnAccent"))
    end
    if index < #course.steps then
      local solid = course.steps[index + 1].file ~= nil
      add(line("  " .. (solid and "│" or "┆"), solid and "DojoLearnQuiet" or "DojoLearnRail"))
    end
  end
  add()
  local passed = require("dojo.learn.course").progress(course)
  add(line(("  %d of %d"):format(passed, #course.steps), "DojoLearnQuiet"))
  add()
  add(
    line(
      "  ⇧↩ ",
      "DojoLearnQuiet",
      "next  ",
      "DojoLearnRail",
      "⌘I ",
      "DojoLearnQuiet",
      "ask  ",
      "DojoLearnRail",
      "⌘B ",
      "DojoLearnQuiet",
      "hide",
      "DojoLearnRail"
    )
  )
  return lines, rows
end

function M.is_open()
  return state.win ~= nil and api.nvim_win_is_valid(state.win)
end

function M.dir()
  return M.is_open() and state.dir or nil
end

local function editor_window()
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    local buf = api.nvim_win_get_buf(win)
    if win ~= state.win and api.nvim_win_get_config(win).relative == "" and vim.bo[buf].buftype ~= "terminal" then
      if vim.bo[buf].filetype ~= "dojo_learn_path" and not vim.bo[buf].filetype:match("^snacks_") then
        return win
      end
    end
  end
end

local function step_under_cursor()
  local row = api.nvim_win_get_cursor(state.win)[1]
  local rows = state.rows or {}
  if rows[row] then
    return rows[row]
  end
  for delta = 1, 2 do -- the rail line below a step belongs to it
    if rows[row - delta] then
      return rows[row - delta]
    end
  end
end

local function move(delta)
  local rows = state.rows or {}
  local here = api.nvim_win_get_cursor(state.win)[1]
  local target
  local list = vim.tbl_keys(rows)
  table.sort(list)
  if delta > 0 then
    for _, row in ipairs(list) do
      if row > here then
        target = row
        break
      end
    end
  else
    for i = #list, 1, -1 do
      if list[i] < here then
        target = list[i]
        break
      end
    end
  end
  if target then
    api.nvim_win_set_cursor(state.win, { target, 3 })
  end
end

function M.render(course, opts)
  if not M.is_open() or not course then
    return
  end
  local lines, rows = M.build(course, opts)
  state.rows = rows
  draw.put(state.buf, ns, lines)
  if opts and opts.focus_row ~= false then
    for row, index in pairs(rows) do
      if index == (opts.here or 0) then
        pcall(api.nvim_win_set_cursor, state.win, { row, 3 })
      end
    end
  end
end

function M.hide()
  if M.is_open() then
    pcall(api.nvim_win_close, state.win, true)
  end
  state.win = nil
end

--- Show the path for a course, on the left, keeping focus where it is.
function M.show(dir)
  if M.is_open() then
    state.dir = dir
    return state.win
  end
  -- The path takes the file tree's place.
  for _, picker in ipairs(Snacks.picker.get({ source = "explorer" })) do
    picker:close()
  end
  local previous = api.nvim_get_current_win()
  if not state.buf or not api.nvim_buf_is_valid(state.buf) then
    state.buf = api.nvim_create_buf(false, true)
    vim.bo[state.buf].filetype = "dojo_learn_path"
    vim.bo[state.buf].bufhidden = "hide"
    pcall(api.nvim_buf_set_name, state.buf, "Path")
    local function map(lhs, fn)
      for _, key in ipairs(type(lhs) == "table" and lhs or { lhs }) do
        vim.keymap.set("n", key, fn, { buffer = state.buf, silent = true, nowait = true })
      end
    end
    map({ "<CR>", "l", "<2-LeftMouse>" }, function()
      local index = step_under_cursor()
      local win = editor_window()
      if win then
        api.nvim_set_current_win(win)
      end
      require("dojo.learn").open_step(state.dir, index)
    end)
    map({ "j", "<Down>" }, function()
      move(1)
    end)
    map({ "k", "<Up>" }, function()
      move(-1)
    end)
    map({ "q", "<D-b>" }, function()
      M.hide()
      local win = editor_window()
      if win then
        api.nvim_set_current_win(win)
      end
    end)
    map({ "<S-CR>" }, function()
      require("dojo.learn").next()
    end)
  end
  vim.cmd("topleft vertical " .. M.WIDTH .. "split")
  state.win = api.nvim_get_current_win()
  state.dir = dir
  api.nvim_win_set_buf(state.win, state.buf)
  local wo = vim.wo[state.win]
  wo.number, wo.relativenumber, wo.signcolumn, wo.foldcolumn = false, false, "no", "0"
  wo.statuscolumn, wo.cursorline, wo.wrap, wo.list, wo.spell = "", false, false, false, false
  wo.winfixwidth = true
  wo.winbar = ""
  wo.fillchars = "eob: "
  if api.nvim_win_is_valid(previous) then
    api.nvim_set_current_win(previous)
  end
  return state.win
end

function M.toggle(dir)
  if M.is_open() then
    M.hide()
    return false
  end
  M.show(dir)
  return true
end

return M

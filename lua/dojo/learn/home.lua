-- ⌘K ⌘L — the Learn sheet: "What do you want to learn?" with the caret
-- already there, your courses below as tiles (progress at a glance, the next
-- step named), and a few things to try. Type a topic and ↩, then say how
-- well you know it; or ↓ into your courses and ↩ to carry on.

local M = {}

local api = vim.api
local draw = require("dojo.draw")
local course_mod = require("dojo.learn.course")
local ns = api.nvim_create_namespace("dojo_learn_home")

-- The examples to start from; anything else is one sentence away.
M.suggestions = {
  { topic = "asyncio in Python" },
  { topic = "Two pointers", level = "interview", note = "for interviews" },
  { topic = "Python type hints" },
  { topic = "How a CPU runs things in parallel" },
}

local MARGIN = 3
local TILE_HEIGHT = 5
local INPUT_ROW = 3 -- 1-based line of the sheet where you type

local state

local function line(...)
  local l = draw.line()
  for index = 1, select("#", ...), 2 do
    local text, group = select(index, ...)
    draw.push(l, text, group)
  end
  return l
end

-- Join two drawn lines side by side.
local function beside(a, b, gap)
  local l = draw.line()
  draw.push(l, a.text, nil)
  for _, mark in ipairs(a.marks) do
    table.insert(l.marks, mark)
  end
  draw.push(l, string.rep(" ", gap), nil)
  local offset = #l.text
  l.text = l.text .. b.text
  for _, mark in ipairs(b.marks) do
    table.insert(l.marks, { mark[1] + offset, mark[2] + offset, mark[3] })
  end
  return l
end

local function next_title(course)
  for index, step in ipairs(course.steps) do
    if not step.passed then
      return ("%02d %s"):format(index, step.title)
    end
  end
  return #course.steps > 0 and "all steps passed" or "planning…"
end

-- One course as a tile, `width` cells wide.
local function tile(course, width, lit)
  local inner = width - 4
  local border = lit and "DojoLearnTileLit" or "DojoLearnTile"
  local lines = {}
  lines[1] = line("╭" .. string.rep("─", width - 2) .. "╮", border)
  lines[2] = line(
    "│ ",
    border,
    draw.fit(course.title or course.topic, inner),
    lit and "DojoLearnHere" or "DojoLearnText",
    " │",
    border
  )
  local dots = line("│ ", border)
  local used = 0
  for _, step in ipairs(course.steps) do
    if used >= inner - 10 then
      break
    end
    local group = step.passed and "DojoLearnPassed" or step.file and "DojoLearnPart" or "DojoLearnRail"
    draw.push(dots, step.passed and "●" or step.file and "●" or "○", group)
    used = used + 1
  end
  local passed = course_mod.progress(course)
  local count = #course.steps > 0 and ("  %d of %d"):format(passed, #course.steps) or ""
  draw.push(dots, count, "DojoLearnQuiet")
  draw.push(dots, string.rep(" ", math.max(0, inner - used - draw.width(count))) .. " │", border)
  lines[3] = dots
  lines[4] = line(
    "│ ",
    border,
    "next ",
    "DojoLearnRail",
    draw.fit(next_title(course), inner - 5),
    "DojoLearnPart",
    " │",
    border
  )
  lines[5] = line("╰" .. string.rep("─", width - 2) .. "╯", border)
  return lines
end

local function items()
  local list = {}
  for _, course in ipairs(state.courses) do
    list[#list + 1] = { kind = "course", course = course }
  end
  local have = {}
  for _, course in ipairs(state.courses) do
    have[course_mod.slug(course.topic)] = true
  end
  for _, suggestion in ipairs(M.suggestions) do
    if not have[course_mod.slug(suggestion.topic)] then
      list[#list + 1] = { kind = "suggestion", suggestion = suggestion }
    end
  end
  return list
end

local function build()
  local s = state
  local width = s.width - 2 * MARGIN
  local lines, rows = { draw.line() }, {}
  local function add(l)
    lines[#lines + 1] = l or draw.line()
    return #lines
  end
  local pad = string.rep(" ", MARGIN)
  if s.mode == "level" then
    add(line(pad .. draw.fit(s.topic, width), "DojoLearnTitle"))
    add()
    add(line(pad .. "How well do you know it?", "DojoLearnPart"))
    add()
    for index, level in ipairs(course_mod.levels) do
      local lit = index == s.level
      local row = add(
        line(
          pad,
          nil,
          lit and " ▶ " or "   ",
          "DojoLearnAccent",
          tostring(index) .. "  ",
          "DojoLearnQuiet",
          level.label,
          lit and "DojoLearnHere" or "DojoLearnPart"
        )
      )
      rows[row] = index
    end
    add()
    return lines, rows
  end
  add(line(pad .. "What do you want to learn?", "DojoLearnPart"))
  add(line(pad .. "›", s.sel == 0 and "DojoLearnAccent" or "DojoLearnRail"))
  add()
  local list = s.items
  local courses = vim.tbl_filter(function(item)
    return item.kind == "course"
  end, list)
  if #courses > 0 then
    add(line(pad .. "Your courses", "DojoLearnQuiet"))
    local columns = width >= 60 and 2 or 1
    local gap = 2
    local tile_width = math.floor((width - gap * (columns - 1)) / columns)
    for first = 1, #courses, columns do
      local blocks = {}
      for column = 0, columns - 1 do
        local item = courses[first + column]
        if item then
          local index = first + column
          blocks[#blocks + 1] = { lines = tile(item.course, tile_width, s.sel == index), index = index }
        end
      end
      local top = #lines + 1
      for row = 1, TILE_HEIGHT do
        local l = line(pad)
        for column, block in ipairs(blocks) do
          l = column == 1 and beside(l, block.lines[row], 0) or beside(l, block.lines[row], gap)
        end
        add(l)
      end
      for _, block in ipairs(blocks) do
        rows[top + 1] = rows[top + 1] or {}
        table.insert(rows[top + 1], block.index)
      end
    end
    add()
  end
  local suggestions = vim.tbl_filter(function(item)
    return item.kind == "suggestion"
  end, list)
  if #suggestions > 0 then
    add(line(pad .. "Try", "DojoLearnQuiet"))
    for offset, item in ipairs(suggestions) do
      local index = #courses + offset
      local lit = s.sel == index
      local row = add(
        line(
          pad,
          nil,
          lit and "▶ " or "  ",
          "DojoLearnAccent",
          item.suggestion.topic,
          lit and "DojoLearnHere" or "DojoLearnPart",
          item.suggestion.note and ("  " .. item.suggestion.note) or "",
          "DojoLearnQuiet"
        )
      )
      rows[row] = { index }
    end
    add()
  end
  return lines, rows
end

local function footer()
  local s = state
  local text
  if s.mode == "level" then
    text = " 1 2 3 or ↩ choose · esc back "
  elseif s.sel == 0 then
    text = #s.courses > 0 and " ↩ start · ↓ your courses · esc close "
      or (#s.items > 0 and " ↩ start · ↓ pick one · esc close " or " ↩ start · esc close ")
  else
    text = " ↩ open · ↑ ↓ ← → move · type to start something new · esc close "
  end
  return { { text, "FloatFooter" } }
end

local function render()
  local s = state
  if not s or not api.nvim_win_is_valid(s.win) then
    return
  end
  local lines, rows = build()
  s.rows = rows
  local height = math.max(#lines + 1, 8)
  height = math.min(height, vim.o.lines - 6)
  pcall(api.nvim_win_set_config, s.win, {
    relative = "editor",
    row = math.max(1, math.floor((vim.o.lines - height) / 2) - 1),
    col = math.floor((vim.o.columns - s.width) / 2),
    width = s.width,
    height = height,
    footer = footer(),
    footer_pos = "center",
  })
  draw.put(s.buf, ns, lines)
  -- The caret sits on what is lit.
  if s.mode == "level" then
    for row, index in pairs(rows) do
      if index == s.level then
        pcall(api.nvim_win_set_cursor, s.win, { row, MARGIN + 1 })
      end
    end
  elseif s.sel > 0 then
    for row, list in pairs(rows) do
      for _, index in ipairs(type(list) == "table" and list or { list }) do
        if index == s.sel then
          pcall(api.nvim_win_set_cursor, s.win, { row, MARGIN + 1 })
        end
      end
    end
  end
  -- The input line shows only while you're choosing a topic.
  if s.input_win and api.nvim_win_is_valid(s.input_win) then
    api.nvim_win_set_config(s.input_win, { hide = s.mode ~= "topic" })
  end
end

function M.close()
  local s = state
  state = nil
  if not s then
    return
  end
  vim.cmd.stopinsert()
  for _, win in ipairs({ s.input_win, s.win }) do
    if win and api.nvim_win_is_valid(win) then
      pcall(api.nvim_win_close, win, true)
    end
  end
  for _, buf in ipairs({ s.input_buf, s.buf }) do
    if buf and api.nvim_buf_is_valid(buf) then
      pcall(api.nvim_buf_delete, buf, { force = true })
    end
  end
end

local function typed()
  local s = state
  if not s or not api.nvim_buf_is_valid(s.input_buf) then
    return ""
  end
  return vim.trim(table.concat(api.nvim_buf_get_lines(s.input_buf, 0, -1, false), " "))
end

local function to_input()
  local s = state
  s.sel = 0
  s.mode = "topic"
  render()
  api.nvim_set_current_win(s.input_win)
  vim.cmd("startinsert!")
end

local function to_items(index)
  local s = state
  if #s.items == 0 then
    return
  end
  vim.cmd.stopinsert()
  s.sel = math.max(1, math.min(index or 1, #s.items))
  api.nvim_set_current_win(s.win)
  render()
end

local function begin(topic, level)
  M.close()
  vim.schedule(function()
    require("dojo.learn").start(topic, level)
  end)
end

local function choose_level(topic)
  local s = state
  s.topic = topic
  s.mode = "level"
  s.level = 2
  vim.cmd.stopinsert()
  api.nvim_set_current_win(s.win)
  render()
end

local function accept()
  local s = state
  if s.mode == "level" then
    return begin(s.topic, course_mod.levels[s.level].id)
  end
  if s.sel == 0 then
    local topic = typed()
    if topic == "" then
      return to_items(1)
    end
    -- A course you already have on this: carry on with it.
    for _, course in ipairs(s.courses) do
      if
        course_mod.slug(course.topic) == course_mod.slug(topic)
        or course_mod.slug(course.title or "") == course_mod.slug(topic)
      then
        return begin(course.topic)
      end
    end
    return choose_level(topic)
  end
  local item = s.items[s.sel]
  if not item then
    return
  end
  if item.kind == "course" then
    M.close()
    vim.schedule(function()
      require("dojo.project").open(item.course.dir)
    end)
  elseif item.suggestion.level then
    begin(item.suggestion.topic, item.suggestion.level)
  else
    choose_level(item.suggestion.topic)
  end
end

local function move(delta)
  local s = state
  if s.mode == "level" then
    s.level = math.max(1, math.min(#course_mod.levels, s.level + delta))
    return render()
  end
  local target = s.sel + delta
  if target < 1 then
    return to_input()
  end
  s.sel = math.min(#s.items, target)
  render()
end

-- ↑ ↓ over the tile grid: a whole row of tiles at a time.
local function move_rows(delta)
  local s = state
  local n = #s.courses
  if s.mode == "level" or s.sel == 0 or s.sel > n then
    return move(delta)
  end
  local columns = (s.width - 2 * MARGIN) >= 60 and 2 or 1
  local target = s.sel + delta * columns
  if target > n then
    -- below the last full row: the last tile, or on to the things to try
    target = math.ceil(s.sel / columns) < math.ceil(n / columns) and n or n + 1
  end
  if target < 1 then
    return to_input()
  end
  s.sel = math.min(target, #s.items)
  render()
end

local function back()
  local s = state
  if s.mode == "level" then
    s.mode = "topic"
    return to_input()
  end
  M.close()
end

---@param opts? { text?: string }
function M.open(opts)
  if state then
    M.close()
  end
  opts = opts or {}
  require("dojo.learn.look").highlights()
  local courses = course_mod.list()
  state = {
    courses = courses,
    sel = 0,
    mode = "topic",
    width = math.max(52, math.min(vim.o.columns - 8, 84)),
  }
  local s = state
  s.items = items()
  s.buf = api.nvim_create_buf(false, true)
  vim.bo[s.buf].filetype = "dojo_learn_home"
  vim.bo[s.buf].bufhidden = "wipe"
  s.win = api.nvim_open_win(s.buf, false, {
    relative = "editor",
    row = 2,
    col = 2,
    width = s.width,
    height = 10,
    style = "minimal",
    border = "rounded",
    title = " Learn ",
    title_pos = "center",
    footer = " ",
    footer_pos = "center",
    zindex = 60,
  })
  vim.wo[s.win].winhighlight = "Normal:NormalFloat,FloatBorder:FloatBorder"
  vim.wo[s.win].cursorline = false
  vim.wo[s.win].wrap = false

  s.input_buf = api.nvim_create_buf(false, true)
  vim.bo[s.input_buf].bufhidden = "wipe"
  vim.bo[s.input_buf].filetype = "dojo_learn_input"
  vim.b[s.input_buf].completion = false
  render()
  s.input_win = api.nvim_open_win(s.input_buf, true, {
    relative = "win",
    win = s.win,
    row = INPUT_ROW - 1,
    col = MARGIN + 2,
    width = s.width - MARGIN * 2 - 3,
    height = 1,
    style = "minimal",
    border = "none",
    zindex = 61,
  })
  vim.wo[s.input_win].winhighlight = "Normal:NormalFloat"
  vim.wo[s.input_win].wrap = false
  if opts.text and opts.text ~= "" then
    api.nvim_buf_set_lines(s.input_buf, 0, -1, false, { opts.text })
  end
  vim.cmd("startinsert!")

  local function map(buf, modes, lhs, fn)
    for _, key in ipairs(type(lhs) == "table" and lhs or { lhs }) do
      vim.keymap.set(modes, key, fn, { buffer = buf, silent = true, nowait = true })
    end
  end
  -- Typing a topic.
  map(s.input_buf, { "i", "n" }, "<CR>", accept)
  map(s.input_buf, { "i", "n" }, { "<Esc>", "<C-c>" }, M.close)
  map(s.input_buf, { "i", "n" }, { "<Down>", "<Tab>" }, function()
    to_items(1)
  end)
  -- Pasting several lines: one topic.
  api.nvim_create_autocmd({ "TextChangedI", "TextChanged" }, {
    buffer = s.input_buf,
    callback = function()
      if api.nvim_buf_line_count(s.input_buf) > 1 then
        local text = typed()
        api.nvim_buf_set_lines(s.input_buf, 0, -1, false, { text })
        api.nvim_win_set_cursor(s.input_win, { 1, #text })
      end
    end,
  })
  -- Moving among courses and suggestions, or choosing a level.
  map(s.buf, "n", { "<CR>", "<2-LeftMouse>" }, accept)
  map(s.buf, "n", { "j", "<Down>" }, function()
    move_rows(1)
  end)
  map(s.buf, "n", { "k", "<Up>" }, function()
    move_rows(-1)
  end)
  map(s.buf, "n", { "l", "<Right>", "<Tab>" }, function()
    move(1)
  end)
  map(s.buf, "n", { "h", "<Left>", "<S-Tab>" }, function()
    move(-1)
  end)
  map(s.buf, "n", { "<Esc>", "q" }, back)
  for index = 1, #course_mod.levels do
    map(s.buf, "n", tostring(index), function()
      if s.mode == "level" then
        s.level = index
        accept()
      end
    end)
  end
  -- Anything else typed while among the tiles starts a new topic.
  for _, key in ipairs({ "i", "a", "/", "n", "o" }) do
    map(s.buf, "n", key, to_input)
  end
  api.nvim_create_autocmd("WinLeave", {
    buffer = s.buf,
    callback = function()
      vim.schedule(function()
        local current = api.nvim_get_current_win()
        if state == s and current ~= s.win and current ~= s.input_win then
          M.close()
        end
      end)
    end,
  })
  api.nvim_create_autocmd("WinLeave", {
    buffer = s.input_buf,
    callback = function()
      vim.schedule(function()
        local current = api.nvim_get_current_win()
        if state == s and current ~= s.win and current ~= s.input_win then
          M.close()
        end
      end)
    end,
  })
end

function M.is_open()
  return state ~= nil
end

--- For tests: what the sheet shows.
function M.peek()
  local s = state
  if not s then
    return nil
  end
  return {
    mode = s.mode,
    sel = s.sel,
    level = s.level,
    topic = s.topic,
    typed = typed(),
    items = vim.tbl_map(function(item)
      return item.kind == "course" and ("course:" .. item.course.title) or ("try:" .. item.suggestion.topic)
    end, s.items),
    text = api.nvim_buf_get_lines(s.buf, 0, -1, false),
  }
end

--- For tests: as if typed and ↩ pressed.
function M.type(text)
  api.nvim_buf_set_lines(state.input_buf, 0, -1, false, { text })
end

M.accept = function()
  accept()
end
M.choose = function(index)
  state.level = index
  accept()
end
M.move = move

return M

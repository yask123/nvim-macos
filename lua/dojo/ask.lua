-- ⌘I — ask about the code in front of you (the selection, or around the
-- cursor). Claude answers in a line or three, with a figure when one helps,
-- drawn by the editor (lua/dojo/learn/figure.lua).
--   * In a lesson step, the answer opens under the line you asked about, as
--     a card over the page: the file is left alone. Esc (or your next
--     question) puts it away. ↩ on its own asks for a hint toward "your
--     turn"; "simpler" or "another example" writes the step again instead.
--   * Anywhere else it shows in a card beside the code (y copies it, q or
--     Esc closes it).

local M = {}

local api = vim.api
local ns = api.nvim_create_namespace("dojo_ask")

local WIDTH = 60

local function notify(text, level)
  vim.notify(text, level or vim.log.levels.INFO, { title = "Ask" })
end

-- What the question is about: the selection, or the lines around the cursor
-- with the cursor's line marked.
local function context()
  local mode = vim.fn.mode()
  local buf = api.nvim_get_current_buf()
  if mode:match("^[vVsS\22\19]") then
    local kind = ({ s = "v", S = "V", ["\19"] = "\22" })[mode] or mode
    local from, to = vim.fn.getpos("v"), vim.fn.getpos(".")
    local lines = vim.fn.getregion(from, to, { type = kind })
    local last = math.max(from[2], to[2])
    api.nvim_feedkeys(vim.keycode("<Esc>"), "nx", false)
    return { buf = buf, code = table.concat(lines, "\n"), selected = true, anchor = last }
  end
  local row = api.nvim_win_get_cursor(0)[1]
  local first = math.max(1, row - 30)
  local last = math.min(api.nvim_buf_line_count(buf), row + 30)
  local lines = api.nvim_buf_get_lines(buf, first - 1, last, false)
  for index, text in ipairs(lines) do
    lines[index] = (first + index - 1 == row and "▶ " or "  ") .. text
  end
  return { buf = buf, code = table.concat(lines, "\n"), selected = false, anchor = row }
end

-- An answer as rows of { text, group } chunks ---------------------------------

-- Words, with `code` in the accent and its backticks gone.
local function words(text, group)
  local chunks, col = {}, 1
  while true do
    local open = text:find("`", col, true)
    local close = open and text:find("`", open + 1, true)
    if not close then
      break
    end
    if open > col then
      chunks[#chunks + 1] = { text:sub(col, open - 1), group }
    end
    chunks[#chunks + 1] = { text:sub(open + 1, close - 1), "DojoLearnCode" }
    col = close + 1
  end
  if col <= #text then
    chunks[#chunks + 1] = { text:sub(col), group }
  end
  return chunks
end

-- A figure line and its marks as chunks.
local function figure_chunks(line, marks)
  table.sort(marks, function(a, b)
    return a[2] < b[2]
  end)
  local chunks, col = {}, 0
  for _, m in ipairs(marks) do
    if m[2] > col then
      chunks[#chunks + 1] = { line:sub(col + 1, m[2]), "DojoFigText" }
    end
    if m[3] > m[2] and m[2] >= col then
      chunks[#chunks + 1] = { line:sub(m[2] + 1, m[3]), m[4] }
      col = m[3]
    end
  end
  if col < #line then
    chunks[#chunks + 1] = { line:sub(col + 1), "DojoFigText" }
  end
  return chunks
end

--- The rows of an answer card (pure; tests call it).
function M.rows(answer, width)
  width = width or WIDTH
  local tutor = require("dojo.learn.tutor")
  local rows = {}
  for _, line in ipairs(answer.answer or {}) do
    for _, part in ipairs(tutor.wrap(line, width)) do
      rows[#rows + 1] = words(part, "DojoLearnIdea")
    end
  end
  local lines, marks = require("dojo.learn.figure").render(answer.figures or {}, width - 2)
  if #lines > 0 then
    rows[#rows + 1] = {}
    local by_row = {}
    for _, m in ipairs(marks) do
      by_row[m[1]] = by_row[m[1]] or {}
      table.insert(by_row[m[1]], m)
    end
    for index, line in ipairs(lines) do
      local chunks = figure_chunks(line, by_row[index - 1] or {})
      table.insert(chunks, 1, { "  ", "DojoFigText" })
      rows[#rows + 1] = chunks
    end
  end
  if answer.code and #answer.code > 0 then
    rows[#rows + 1] = {}
    for _, line in ipairs(answer.code) do
      rows[#rows + 1] = { { "  " .. line, "DojoLearnCode" } }
    end
  end
  return rows
end

-- In a lesson: a card under the line ------------------------------------------

local lesson_card ---@type { buf: integer, mark: integer, handle?: table }?

local function clear_lesson_card()
  local card = lesson_card
  lesson_card = nil
  if not card then
    return
  end
  if card.handle then
    card.handle.stop()
  end
  if api.nvim_buf_is_valid(card.buf) then
    pcall(api.nvim_buf_del_extmark, card.buf, ns, card.mark)
    pcall(vim.keymap.del, "n", "<Esc>", { buffer = card.buf })
  end
end

local function draw_lesson_card(card, indent, question, rows)
  if not api.nvim_buf_is_valid(card.buf) then
    return
  end
  local pad = { indent, "Normal" }
  local virt = { { pad } }
  local function add(chunks)
    local line = { pad, { "▎ ", "DojoAskRail" } }
    vim.list_extend(line, chunks)
    virt[#virt + 1] = line
  end
  add({ { question, "DojoLearnAsked" } })
  for _, chunks in ipairs(rows) do
    add(chunks)
  end
  virt[#virt + 1] = { pad }
  local pos = api.nvim_buf_get_extmark_by_id(card.buf, ns, card.mark, {})
  if not pos[1] then
    return
  end
  api.nvim_buf_set_extmark(card.buf, ns, pos[1], 0, { id = card.mark, virt_lines = virt })
  -- Keep the card in sight.
  for _, win in ipairs(vim.fn.win_findbuf(card.buf)) do
    if win == api.nvim_get_current_win() then
      local bottom = vim.fn.line("w$", win)
      local need = pos[1] + 1 + #virt - bottom
      if pos[1] + 1 <= bottom and need > 0 then
        api.nvim_win_call(win, function()
          vim.cmd(("silent! normal! %d\5"):format(math.min(need, vim.fn.line(".", win) - vim.fn.line("w0", win))))
        end)
      end
    end
  end
end

local function into_lesson(ctx, question, course, index)
  clear_lesson_card()
  local buf = ctx.buf
  local anchor = api.nvim_buf_get_lines(buf, ctx.anchor - 1, ctx.anchor, false)[1] or ""
  local indent = anchor:match("^%s*") or ""
  local card = { buf = buf }
  card.mark = api.nvim_buf_set_extmark(buf, ns, ctx.anchor - 1, 0, {})
  lesson_card = card
  draw_lesson_card(card, indent, question, { { { "···", "DojoLearnQuiet" } } })
  vim.keymap.set("n", "<Esc>", function()
    clear_lesson_card()
    vim.cmd("nohlsearch")
  end, { buffer = buf, silent = true, desc = "Put the answer away" })
  local step = course.steps[index]
  card.handle = require("dojo.learn.tutor").ask({
    question = question,
    file = vim.fn.fnamemodify(api.nvim_buf_get_name(buf), ":t"),
    filetype = vim.bo[buf].filetype,
    code = ctx.code,
    selected = ctx.selected,
    course = course,
    step = index,
    asks = step and step.asks,
  }, function(answer, err)
    if lesson_card ~= card then
      return
    end
    card.handle = nil
    if not answer then
      return draw_lesson_card(card, indent, question, { { { "No answer: " .. tostring(err), "DojoLearnQuiet" } } })
    end
    draw_lesson_card(card, indent, question, M.rows(answer))
    -- Kept with the step, so the next question (or a rewrite) knows.
    local fresh = require("dojo.learn").course_of(course.dir)
    local s = fresh and fresh.steps[index]
    if s then
      s.asks = s.asks or {}
      table.insert(s.asks, { question = question, answer = answer.answer })
      while #s.asks > 6 do
        table.remove(s.asks, 1)
      end
      require("dojo.learn.course").save(fresh)
    end
  end)
end

-- Anywhere else: a card beside the code -----------------------------------------

local card

local function close_card()
  if card and api.nvim_win_is_valid(card.win) then
    pcall(api.nvim_win_close, card.win, true)
  end
  if card and card.handle then
    card.handle.stop()
  end
  card = nil
end

local function into_card(ctx, question)
  close_card()
  local width = math.min(WIDTH + 4, vim.o.columns - 6)
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].filetype = "dojo_answer"
  api.nvim_buf_set_lines(buf, 0, -1, false, { " ···" })
  local win = api.nvim_open_win(buf, false, {
    relative = "cursor",
    row = 1,
    col = 0,
    width = width,
    height = 1,
    style = "minimal",
    border = "rounded",
    title = " " .. require("dojo.draw").fit(question, width - 6):gsub("%s+$", "") .. " ",
    title_pos = "left",
    footer = " y copy · q close ",
    footer_pos = "right",
    zindex = 55,
  })
  vim.wo[win].wrap = false
  vim.wo[win].winhighlight = "Normal:NormalFloat"
  card = { win = win, buf = buf, origin = api.nvim_get_current_win(), text = {} }
  local this = card
  local function show(rows)
    if not api.nvim_win_is_valid(win) then
      return
    end
    local lines = {}
    api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    for index, chunks in ipairs(rows) do
      local text, marks = " ", {}
      for _, chunk in ipairs(chunks) do
        marks[#marks + 1] = { #text, #text + #chunk[1], chunk[2] }
        text = text .. chunk[1]
      end
      lines[index] = text
      this.text[index] = text
      rows[index] = marks
    end
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    for index, marks in ipairs(rows) do
      for _, m in ipairs(marks) do
        if m[2] > m[1] and m[3] then
          pcall(api.nvim_buf_set_extmark, buf, ns, index - 1, m[1], { end_col = m[2], hl_group = m[3] })
        end
      end
    end
    pcall(api.nvim_win_set_config, win, { height = math.max(1, math.min(#lines, vim.o.lines - 8)) })
  end
  local function map(lhs, fn)
    vim.keymap.set("n", lhs, fn, { buffer = buf, silent = true, nowait = true })
  end
  map("q", close_card)
  map("<Esc>", close_card)
  map("y", function()
    vim.fn.setreg("+", table.concat(this.text, "\n"))
    notify("Copied the answer")
  end)
  -- The card goes when you move on (but you can step into it to scroll or copy).
  api.nvim_create_autocmd({ "CursorMoved", "InsertEnter", "BufLeave" }, {
    buffer = ctx.buf,
    once = true,
    callback = function()
      vim.schedule(function()
        if card == this and api.nvim_get_current_win() ~= win then
          close_card()
        end
      end)
    end,
  })
  this.handle = require("dojo.learn.tutor").ask({
    question = question,
    file = vim.fn.fnamemodify(api.nvim_buf_get_name(ctx.buf), ":~:."),
    filetype = vim.bo[ctx.buf].filetype,
    code = ctx.code,
    selected = ctx.selected,
  }, function(answer, err)
    if card ~= this then
      return
    end
    this.handle = nil
    if not answer then
      return show({ { { "No answer: " .. tostring(err), "DojoLearnQuiet" } } })
    end
    show(M.rows(answer))
  end)
end

--- ⌘I
function M.open()
  local problem = require("dojo.ai").problem()
  if problem then
    return notify(problem, vim.log.levels.WARN)
  end
  local buf = api.nvim_get_current_buf()
  if vim.bo[buf].buftype ~= "" and not vim.b[buf].dojo_learn then
    return notify("⌘I asks about code: put the cursor in a file first")
  end
  local ctx = context()
  if api.nvim_get_mode().mode:match("^i") then
    vim.cmd.stopinsert()
  end
  local info = vim.b[buf].dojo_learn
  local learn = info and vim.bo[buf].buftype == "" and vim.bo[buf].modifiable
  local course = learn and require("dojo.learn").course_of(info.dir) or nil
  local prompt = learn and "Ask anything, or say “simpler”. ↩ alone: a hint. "
    or (ctx.selected and "Ask about the selection: " or "Ask about this code: ")
  vim.ui.input({ prompt = prompt }, function(question)
    if question == nil then
      return
    end
    question = vim.trim(question)
    if question == "" then
      question = learn and "A hint for my turn, please." or "What does this do?"
    end
    if learn and course and require("dojo.learn").wants_rewrite(question) then
      -- "simpler", "another example", "I don't get it": the step itself is
      -- written again, fresh, instead of growing a note.
      clear_lesson_card()
      return require("dojo.learn").rewrite(info.dir, info.index, question)
    end
    if learn and course then
      into_lesson(ctx, question, course, info.index)
    else
      into_card(ctx, question)
    end
  end)
end

M.close_card = close_card
M.clear_lesson_card = clear_lesson_card

--- For tests: the card under the line, as text.
function M._lesson_card()
  local c = lesson_card
  if not c or not api.nvim_buf_is_valid(c.buf) then
    return nil
  end
  local mark = api.nvim_buf_get_extmark_by_id(c.buf, ns, c.mark, { details = true })
  local rows = {}
  for _, line in ipairs(mark[3] and mark[3].virt_lines or {}) do
    local text = ""
    for _, chunk in ipairs(line) do
      text = text .. chunk[1]
    end
    rows[#rows + 1] = text
  end
  return { row = mark[1], lines = rows, handle = c.handle }
end

return M

-- Figures: the pictures in a lesson, drawn by the editor from a short
-- description the tutor gives (Claude says what to show, never how to draw
-- it), so every picture lines up, fits, and uses one quiet vocabulary:
--
--   timeline  things over time     fetch a  ━━━━━━━━━━ 1s
--                                  fetch b            ━━━━━━━━━━ 1s
--                                           0s        1s        2s
--   array     cells and pointers   ╭───┬───┬───╮
--                                  │ 1 │ 3 │ 4 │
--                                  ╰───┴───┴───╯
--                                    ▲       ▲
--                                    L       R
--   flow      what leads to what   ╭──────╮ await ╭──────╮
--                                  │ main │ ────▶ │ loop │
--   tree      what holds what      fib(3) ├─ fib(2) └─ fib(1)
--   stack     frames, layers       ╭────────╮ ◀ running
--   grid      a table              rows × columns, a cell or two lit
--
-- render() gives plain lines (they live in the file, as comments) and marks
-- ({ row, start, end, group }, byte columns) that colour them.

local M = {}

M.WIDTH = 60

local function width_of(text)
  return vim.fn.strdisplaywidth(text or "")
end

local function fit(text, limit)
  text = tostring(text or ""):gsub("[\n\t]", " ")
  if width_of(text) <= limit then
    return text
  end
  local chars = vim.fn.split(text, "\\zs")
  local out, used = {}, 0
  for _, ch in ipairs(chars) do
    local w = width_of(ch)
    if used + w > limit - 1 then
      break
    end
    out[#out + 1] = ch
    used = used + w
  end
  return table.concat(out) .. "…"
end
M.fit = fit

-- A canvas of cells, each a character and a highlight group.
local Canvas = {}
Canvas.__index = Canvas

local function canvas()
  return setmetatable({ rows = {}, height = 0 }, Canvas)
end

function Canvas:put(row, col, text, group)
  local cells = self.rows[row] or {}
  self.rows[row] = cells
  self.height = math.max(self.height, row + 1)
  for _, ch in ipairs(vim.fn.split(text, "\\zs")) do
    local w = width_of(ch)
    if col >= 0 then
      cells[col] = { ch, group }
      if w == 2 then
        cells[col + 1] = false
      end
    end
    col = col + math.max(w, 1)
  end
  return col
end

function Canvas:get(row, col)
  local cells = self.rows[row]
  local cell = cells and cells[col]
  return cell and cell[1] or nil
end

function Canvas:repeat_(row, from, to, ch, group)
  for col = from, to do
    self:put(row, col, ch, group)
  end
end

--- Lines and marks.
function Canvas:render()
  local lines, marks = {}, {}
  for row = 0, self.height - 1 do
    local cells = self.rows[row] or {}
    local last = -1
    for col, cell in pairs(cells) do
      if cell and cell[1] ~= " " then
        last = math.max(last, col)
      end
    end
    local parts, bytes, span = {}, 0, nil
    for col = 0, last do
      local cell = cells[col]
      if cell ~= false then
        local ch, group = " ", nil
        if cell then
          ch, group = cell[1], cell[2]
        end
        if group and span and span[4] == group and span[3] == bytes then
          span[3] = bytes + #ch
        elseif group and ch ~= " " then
          span = { row, bytes, bytes + #ch, group }
          marks[#marks + 1] = span
        else
          span = nil
        end
        parts[#parts + 1] = ch
        bytes = bytes + #ch
      end
    end
    lines[#lines + 1] = table.concat(parts)
  end
  return lines, marks
end

-- Groups (look.lua gives them colours).
local LINE, TEXT, QUIET, BAR, WAIT, HOT =
  "DojoFigLine", "DojoFigText", "DojoFigQuiet", "DojoFigBar", "DojoFigWait", "DojoFigHot"

local function number(value)
  return tonumber(value) or 0
end

-- Timeline ----------------------------------------------------------------------

local function pretty(n)
  if math.abs(n - math.floor(n + 0.5)) < 1e-9 then
    return tostring(math.floor(n + 0.5))
  end
  return (("%.2f"):format(n):gsub("0+$", ""):gsub("%.$", ""))
end

local function timeline(fig, width, shared)
  local c = canvas()
  local lanes = type(fig.lanes) == "table" and fig.lanes or {}
  local unit = type(fig.unit) == "string" and fit(fig.unit, 4) or ""
  local tmax = shared and shared.tmax or 0
  local label_w, note_w = 0, 0
  for _, lane in ipairs(lanes) do
    label_w = math.max(label_w, width_of(fit(lane.label, 12)))
    note_w = math.max(note_w, lane.note and width_of(fit(lane.note, 9)) + 1 or 0)
    for _, bar in ipairs(type(lane.bars) == "table" and lane.bars or {}) do
      tmax = math.max(tmax, number(bar.to), number(bar.from))
    end
  end
  for _, m in ipairs(type(fig.marks) == "table" and fig.marks or {}) do
    tmax = math.max(tmax, number(m.at))
  end
  if tmax <= 0 then
    tmax = 1
  end
  local x0 = label_w > 0 and label_w + 2 or 0
  local span_w = math.max(12, math.min(44, width - x0 - note_w - 1))
  local scale = span_w / tmax
  local function x(t)
    return x0 + math.floor(number(t) * scale + 0.5)
  end
  -- Ticks: a round step that leaves room for its label, giving 2 to 5
  -- intervals; one that ends exactly on the last time wins, then about 3.
  local step, best
  for _, candidate in ipairs({
    0.01,
    0.02,
    0.05,
    0.1,
    0.2,
    0.25,
    0.5,
    1,
    2,
    5,
    10,
    20,
    25,
    50,
    100,
    200,
    250,
    500,
    1000,
  }) do
    local n = tmax / candidate
    if candidate * scale >= width_of(pretty(candidate) .. unit) + 3 and n >= 2 - 1e-9 and n <= 5 + 1e-9 then
      local exact = math.abs(n - math.floor(n + 0.5)) < 1e-6
      local score = (exact and 0 or 10) + math.abs(n - 3)
      if not best or score <= best + 1e-9 then
        best, step = score, candidate
      end
    end
  end
  step = step or tmax

  local marks = type(fig.marks) == "table" and fig.marks or {}
  local top = #marks > 0 and 1 or 0
  -- Moments: ▾ label, above the lanes, with a faint guide down through them.
  local used = -1
  for _, m in ipairs(marks) do
    local col = x(m.at)
    if col > used then
      c:put(0, col, "▾", HOT)
      used = c:put(0, col + 2, fit(m.label, 14), HOT)
    end
  end

  for index, lane in ipairs(lanes) do
    local row = top + index - 1
    c:put(row, 0, fit(lane.label, 12), TEXT)
    local finish = x0
    for _, bar in ipairs(type(lane.bars) == "table" and lane.bars or {}) do
      local from, to = x(bar.from), x(bar.to)
      if to <= from then
        to = from + 1
      end
      local wait = bar.state == "wait"
      c:repeat_(row, from, to - 1, wait and "┄" or "━", wait and WAIT or BAR)
      local text = type(bar.text) == "string" and vim.trim(bar.text) or ""
      if text ~= "" then
        text = fit(text, math.max(1, to - from - 4))
        local w = width_of(text)
        if to - from >= w + 4 then
          local at = from + math.floor((to - from - w) / 2)
          c:put(row, at - 1, " ", nil)
          c:put(row, at, text, wait and QUIET or TEXT)
          c:put(row, at + w, " ", nil)
        end
      end
      finish = math.max(finish, to)
    end
    if lane.note and lane.note ~= "" then
      c:put(row, finish + 1, fit(lane.note, 9), QUIET)
    end
  end
  -- Guides for the moments, only through empty space.
  for _, m in ipairs(marks) do
    local col = x(m.at)
    for row = top, top + #lanes - 1 do
      local here = c:get(row, col)
      if here == nil or here == " " then
        c:put(row, col, "┊", LINE)
      end
    end
  end
  -- The axis: tick labels under their times.
  local axis = top + #lanes
  local t, last_end = 0, -1
  while t <= tmax + 1e-9 do
    local col = x(t)
    local label = pretty(t) .. unit
    if col > last_end then
      last_end = c:put(axis, col, label, QUIET)
    end
    t = t + step
  end
  if fig.caption and fig.caption ~= "" then
    local caption = fit(fig.caption, width)
    c:put(axis + 1, math.max(0, x(tmax) + width_of(pretty(tmax) .. unit) - width_of(caption)), caption, QUIET)
  end
  return c
end

-- Array -------------------------------------------------------------------------

local function array(fig, width)
  local c = canvas()
  local cells = {}
  for _, cell in ipairs(type(fig.cells) == "table" and fig.cells or {}) do
    cells[#cells + 1] = fit(tostring(cell), 6)
    if #cells == 12 then
      break
    end
  end
  if #cells == 0 then
    cells = { " " }
  end
  local w = 3
  for _, cell in ipairs(cells) do
    w = math.max(w, width_of(cell) + 2)
  end
  while #cells * (w + 1) + 1 > width and w > 3 do
    w = w - 1
  end
  local function center(i) -- 0-based cell index → its middle column
    return 1 + i * (w + 1) + math.floor((w - 1) / 2)
  end
  local hot = {}
  for _, i in ipairs(type(fig.hot) == "table" and fig.hot or {}) do
    hot[number(i)] = true
  end
  local row = 0
  -- Brackets over a run of cells: ┌── label ──┐
  for _, span in ipairs(type(fig.spans) == "table" and fig.spans or {}) do
    local from, to = number(span.from), number(span.to)
    if to < from then
      from, to = to, from
    end
    from, to = math.max(0, from), math.min(#cells - 1, to)
    local a, b = center(from), center(to)
    if b - a >= 2 then
      c:put(row, a, "┌", HOT)
      c:repeat_(row, a + 1, b - 1, "─", HOT)
      c:put(row, b, "┐", HOT)
    else
      c:put(row, a, "↓", HOT)
    end
    local label = fit(span.label or "", 14)
    if label ~= "" then
      local lw = width_of(label)
      local at = b - a >= lw + 4 and (a + math.floor((b - a - lw) / 2)) or (b + 2)
      if at > b then
        c:put(row, at, label, HOT)
      else
        c:put(row, at - 1, " " .. label .. " ", HOT)
      end
    end
    row = row + 1
  end
  if fig.indexed then
    for i = 0, #cells - 1 do
      c:put(row, center(i), tostring(i), QUIET)
    end
    row = row + 1
  end
  local top, mid, bottom = row, row + 1, row + 2
  c:put(top, 0, "╭", LINE)
  c:put(mid, 0, "│", LINE)
  c:put(bottom, 0, "╰", LINE)
  for i, cell in ipairs(cells) do
    local left = 1 + (i - 1) * (w + 1)
    c:repeat_(top, left, left + w - 1, "─", LINE)
    c:repeat_(bottom, left, left + w - 1, "─", LINE)
    local cw = width_of(cell)
    c:put(mid, left + math.floor((w - cw) / 2), cell, hot[i - 1] and HOT or TEXT)
    local edge = left + w
    local last = i == #cells
    c:put(top, edge, last and "╮" or "┬", LINE)
    c:put(mid, edge, "│", LINE)
    c:put(bottom, edge, last and "╯" or "┴", LINE)
  end
  -- Pointers under the cells: ▲ and a name.
  local pointers = {}
  for _, p in ipairs(type(fig.pointers) == "table" and fig.pointers or {}) do
    local at = math.max(0, math.min(#cells - 1, number(p.at)))
    pointers[at] = pointers[at] and (pointers[at] .. "," .. fit(p.label, 8)) or fit(p.label, 8)
  end
  if next(pointers) then
    local arrow, names = bottom + 1, bottom + 2
    local taken = -1
    local order = vim.tbl_keys(pointers)
    table.sort(order)
    for _, at in ipairs(order) do
      local col = center(at)
      c:put(arrow, col, "▲", HOT)
      local name = pointers[at]
      local start = col - math.floor((width_of(name) - 1) / 2)
      local row_of = names
      if start <= taken then
        row_of = names + 1
        c:put(names, col, "│", HOT)
      end
      local stop = c:put(row_of, math.max(0, start), name, HOT)
      if row_of == names then
        taken = stop
      end
    end
  end
  return c
end

-- Flow --------------------------------------------------------------------------

local function flow(fig, width)
  local c = canvas()
  local nodes = {}
  for _, node in ipairs(type(fig.nodes) == "table" and fig.nodes or {}) do
    nodes[#nodes + 1] = fit(type(node) == "table" and node.label or node, 16)
    if #nodes == 5 then
      break
    end
  end
  local edges = type(fig.edges) == "table" and fig.edges or {}
  local function edge(i)
    local e = edges[i]
    return fit(type(e) == "table" and (e.label or "") or (e or ""), 12)
  end
  local hot = {}
  for _, i in ipairs(type(fig.hot) == "table" and fig.hot or {}) do
    hot[number(i)] = true
  end
  local function arrow_len(i)
    return math.max(4, width_of(edge(i)) + 2)
  end
  -- Boxes across, if they fit.
  local boxed = 0
  for i, label in ipairs(nodes) do
    boxed = boxed + width_of(label) + 4 + (i < #nodes and arrow_len(i) + 2 or 0)
  end
  if boxed <= width then
    local col = 0
    for i, label in ipairs(nodes) do
      local w = width_of(label) + 4
      local group = hot[i - 1] and HOT or LINE
      c:put(0, col, "╭" .. string.rep("─", w - 2) .. "╮", group)
      c:put(1, col, "│ ", group)
      c:put(1, col + 2, label, hot[i - 1] and HOT or TEXT)
      c:put(1, col + w - 2, " │", group)
      c:put(2, col, "╰" .. string.rep("─", w - 2) .. "╯", group)
      col = col + w
      if i < #nodes then
        local len = arrow_len(i)
        c:put(1, col + 1, string.rep("─", len - 1), BAR)
        c:put(1, col + len, "▶", BAR)
        if edge(i) ~= "" then
          c:put(0, col + 1 + math.floor((len - width_of(edge(i))) / 2), edge(i), QUIET)
        end
        col = col + len + 2
      end
    end
    return c
  end
  -- Otherwise the words alone, across: a ── label ──▶ b
  local plain = 0
  for i, label in ipairs(nodes) do
    plain = plain + width_of(label) + (i < #nodes and arrow_len(i) + 2 or 0)
  end
  if plain <= width then
    local col = 0
    for i, label in ipairs(nodes) do
      col = c:put(1, col, label, hot[i - 1] and HOT or TEXT)
      if i < #nodes then
        local len = arrow_len(i)
        c:put(1, col + 1, string.rep("─", len - 1), BAR)
        c:put(1, col + len, "▶", BAR)
        if edge(i) ~= "" then
          c:put(0, col + 1 + math.floor((len - width_of(edge(i))) / 2), edge(i), QUIET)
        end
        col = col + len + 2
      end
    end
    return c
  end
  -- Or down, still without boxes.
  local row = 0
  for i, label in ipairs(nodes) do
    c:put(row, 0, label, hot[i - 1] and HOT or TEXT)
    row = row + 1
    if i < #nodes then
      c:put(row, 1, "│", BAR)
      if edge(i) ~= "" then
        c:put(row, 3, edge(i), QUIET)
      end
      c:put(row + 1, 1, "▼", BAR)
      row = row + 2
    end
  end
  return c
end

-- Tree --------------------------------------------------------------------------

local function tree(fig, width)
  local c = canvas()
  local rows = {}
  for _, r in ipairs(type(fig.tree) == "table" and fig.tree or type(fig.rows) == "table" and fig.rows or {}) do
    if type(r) == "table" then
      rows[#rows + 1] =
        { label = fit(r.label, 24), depth = math.max(0, math.floor(number(r.depth))), note = r.note, hot = r.hot }
    end
    if #rows == 14 then
      break
    end
  end
  -- Depths can only grow by one at a time.
  for i = 2, #rows do
    rows[i].depth = math.min(rows[i].depth, rows[i - 1].depth + 1)
  end
  if rows[1] then
    rows[1].depth = 0
  end
  local function has_later_sibling(i, depth)
    for j = i + 1, #rows do
      if rows[j].depth < depth then
        return false
      end
      if rows[j].depth == depth then
        return true
      end
    end
    return false
  end
  local label_end = 0
  for i, r in ipairs(rows) do
    local col = 0
    for depth = 1, r.depth - 1 do
      -- An ancestor at this depth with a sibling still to come keeps its line.
      local ancestor
      for j = i - 1, 1, -1 do
        if rows[j].depth == depth then
          ancestor = j
          break
        end
      end
      if ancestor and has_later_sibling(ancestor, depth) then
        c:put(i - 1, col, "│", LINE)
      end
      col = col + 3
    end
    if r.depth > 0 then
      c:put(i - 1, col, has_later_sibling(i, r.depth) and "├─ " or "└─ ", LINE)
      col = col + 3
    end
    label_end = math.max(label_end, c:put(i - 1, col, r.label, r.hot and HOT or TEXT))
  end
  for i, r in ipairs(rows) do
    if type(r.note) == "string" and r.note ~= "" then
      local at = math.min(label_end + 2, width - 6)
      c:put(i - 1, at, "← " .. fit(r.note, math.max(4, width - at - 2)), HOT)
    end
  end
  return c
end

-- Stack -------------------------------------------------------------------------

local function stack(fig, width)
  local c = canvas()
  local items = {}
  for _, item in ipairs(type(fig.items) == "table" and fig.items or {}) do
    local label = type(item) == "table" and item.label or item
    items[#items + 1] = { label = fit(label, 26), note = type(item) == "table" and item.note or nil }
    if #items == 7 then
      break
    end
  end
  local w = 12
  for _, item in ipairs(items) do
    w = math.max(w, width_of(item.label) + 4)
  end
  local row = 0
  for i, item in ipairs(items) do
    c:put(row, 0, (i == 1 and "╭" or "├") .. string.rep("─", w - 2) .. (i == 1 and "╮" or "┤"), LINE)
    c:put(row + 1, 0, "│ ", LINE)
    c:put(row + 1, 2, item.label, i == 1 and HOT or TEXT)
    c:put(row + 1, w - 1, "│", LINE)
    if type(item.note) == "string" and item.note ~= "" then
      c:put(row + 1, w + 1, "◀ " .. fit(item.note, math.max(4, width - w - 3)), i == 1 and HOT or QUIET)
    end
    row = row + 2
  end
  if #items > 0 then
    c:put(row, 0, "╰" .. string.rep("─", w - 2) .. "╯", LINE)
  end
  return c
end

-- Grid --------------------------------------------------------------------------

local function grid(fig)
  local c = canvas()
  local columns = {}
  for _, col in ipairs(type(fig.columns) == "table" and fig.columns or {}) do
    columns[#columns + 1] = fit(tostring(col), 12)
  end
  local rows = {}
  for _, r in ipairs(type(fig.rows) == "table" and fig.rows or {}) do
    if type(r) == "table" then
      local cells = {}
      for _, cell in ipairs(type(r.cells) == "table" and r.cells or {}) do
        cells[#cells + 1] = fit(tostring(cell), 12)
      end
      rows[#rows + 1] = { label = r.label and fit(tostring(r.label), 14) or nil, cells = cells }
    end
    if #rows == 9 then
      break
    end
  end
  local ncols = #columns
  for _, r in ipairs(rows) do
    ncols = math.max(ncols, #r.cells)
  end
  local label_w = 0
  for _, r in ipairs(rows) do
    label_w = math.max(label_w, width_of(r.label or ""))
  end
  local widths = {}
  for j = 1, ncols do
    local w = width_of(columns[j] or "")
    for _, r in ipairs(rows) do
      w = math.max(w, width_of(r.cells[j] or ""))
    end
    widths[j] = w
  end
  local hot = {}
  for _, h in ipairs(type(fig.lit) == "table" and fig.lit or type(fig.hot) == "table" and fig.hot or {}) do
    if type(h) == "table" then
      hot[number(h.row) .. ":" .. number(h.col)] = true
    end
  end
  local x0 = label_w > 0 and label_w + 3 or 0
  local function col_x(j)
    local x = x0
    for k = 1, j - 1 do
      x = x + widths[k] + 3
    end
    return x
  end
  local row = 0
  if #columns > 0 then
    for j, name in ipairs(columns) do
      c:put(row, col_x(j), name, QUIET)
    end
    row = row + 1
    local stop = col_x(ncols) + (widths[ncols] or 0)
    if label_w > 0 then
      c:repeat_(row, 0, label_w, "─", LINE)
      c:put(row, label_w + 1, "┼", LINE)
      c:repeat_(row, label_w + 2, stop, "─", LINE)
    else
      c:repeat_(row, 0, stop, "─", LINE)
    end
    row = row + 1
  end
  for i, r in ipairs(rows) do
    if label_w > 0 then
      c:put(row, 0, r.label or "", QUIET)
      c:put(row, label_w + 1, "│", LINE)
    end
    for j = 1, ncols do
      local cell = r.cells[j] or ""
      c:put(row, col_x(j), cell, hot[(i - 1) .. ":" .. (j - 1)] and HOT or TEXT)
    end
    row = row + 1
  end
  return c
end

local kinds = { timeline = timeline, array = array, flow = flow, tree = tree, stack = stack, grid = grid }
M.kinds = vim.tbl_keys(kinds)
table.sort(M.kinds)

--- One figure: lines and marks (rows from 0). Unknown kinds draw nothing.
function M.render_one(fig, width, shared)
  local draw = type(fig) == "table" and kinds[fig.kind]
  if not draw then
    return {}, {}
  end
  local ok, c = pcall(draw, fig, width or M.WIDTH, shared)
  if not ok then
    return {}, {}
  end
  return c:render()
end

--- Several figures, one under the other (a title over each when there are
--- two, a blank line between). Timelines share one scale, so a before and
--- an after line up.
function M.render(figs, width)
  width = width or M.WIDTH
  if type(figs) == "table" and figs.kind then
    figs = { figs }
  end
  figs = type(figs) == "table" and figs or {}
  local shared = { tmax = 0 }
  for _, fig in ipairs(figs) do
    if type(fig) == "table" and fig.kind == "timeline" then
      for _, lane in ipairs(type(fig.lanes) == "table" and fig.lanes or {}) do
        for _, bar in ipairs(type(lane.bars) == "table" and lane.bars or {}) do
          shared.tmax = math.max(shared.tmax, number(bar.to))
        end
      end
    end
  end
  local lines, marks = {}, {}
  for _, fig in ipairs(figs) do
    local fig_lines, fig_marks = M.render_one(fig, width, shared)
    if #fig_lines > 0 then
      if #lines > 0 then
        lines[#lines + 1] = ""
      end
      if type(fig.title) == "string" and fig.title ~= "" and #figs > 1 then
        local title = fit(fig.title, width)
        marks[#marks + 1] = { #lines, 0, #title, "DojoFigTitle" }
        lines[#lines + 1] = title
      end
      local offset = #lines
      vim.list_extend(lines, fig_lines)
      for _, m in ipairs(fig_marks) do
        marks[#marks + 1] = { m[1] + offset, m[2], m[3], m[4] }
      end
    end
  end
  return lines, marks
end

return M

-- ⌘K ⌘V / :VimCraft — Interactive Vim Craft Studio inside Code.
--
-- Tactile, zero-prose, 15-second micro-drills built on real syntax-highlighted
-- buffers. No nagging, no lockouts, 100% offline, instant feedback and soft
-- harmonic chime the moment your hands nail each move.

local M = {}

local api = vim.api
local draw = require("dojo.draw")

local menu_ns = api.nvim_create_namespace("dojo_craft_menu")
local brief_ns = api.nvim_create_namespace("dojo_craft_brief")
local stage_ns = api.nvim_create_namespace("dojo_craft_stage")
local key_ns = api.nvim_create_namespace("dojo_craft_keys")

M.file = vim.fn.stdpath("state") .. "/dojo-craft.json"

---@class dojo.CraftDrill
---@field id string
---@field track string
---@field title string
---@field keys string        the Vim move being practiced
---@field idea string        one crisp mental-model sentence
---@field hint string        gentle nudge if asked (g?)
---@field ft string          filetype for real syntax highlighting
---@field start string[]     initial buffer lines
---@field cursor integer[]   { row (1-based), col (0-based) }
---@field expected? string[] target buffer lines (edit drills)
---@field target? integer[]  target { row, col } (motion drills)
---@field par integer        target keystroke count

---@type dojo.CraftDrill[]
M.drills = {
  -- Track 1: Flow (first 60 seconds)
  {
    id = "flow_insert",
    track = "Flow",
    title = "Step in and type",
    keys = "i  Esc",
    idea = "i starts typing before the cursor; Esc returns to Normal mode.",
    hint = 'Press i, type "hello", then press Esc.',
    ft = "python",
    start = { 'greeting = ""' },
    cursor = { 1, 12 },
    expected = { 'greeting = "hello"' },
    par = 7,
  },
  {
    id = "flow_append",
    track = "Flow",
    title = "Type at the end of a line",
    keys = "A",
    idea = "Capital A jumps straight to the end of the line and starts typing.",
    hint = "Press A, type : and press Esc.",
    ft = "python",
    start = { "def ready(user)" },
    cursor = { 1, 0 },
    expected = { "def ready(user):" },
    par = 3,
  },
  {
    id = "flow_open_below",
    track = "Flow",
    title = "Open a new line below",
    keys = "o",
    idea = "o opens a fresh indented line underneath — from anywhere on the line.",
    hint = "Press o, type return total, then Esc.",
    ft = "python",
    start = { "def sum_all(xs):", "    total = sum(xs)" },
    cursor = { 2, 4 },
    expected = { "def sum_all(xs):", "    total = sum(xs)", "    return total" },
    par = 14,
  },
  {
    id = "flow_words",
    track = "Flow",
    title = "Hop across words",
    keys = "w  b  e",
    idea = "w hops to the next word, b goes back, e lands at a word's end.",
    hint = "Tap w three times to land on the glowing letter.",
    ft = "python",
    start = { "result = compute_fast(items, limit)" },
    cursor = { 1, 0 },
    target = { 1, 22 }, -- 'i' in items
    par = 4,
  },
  {
    id = "flow_line_ends",
    track = "Flow",
    title = "Jump to line start or end",
    keys = "^  $",
    idea = "^ jumps to the first character of the line; $ jumps to the very end.",
    hint = "Press $ to land on the closing bracket.",
    ft = "python",
    start = { "    score = max(left, right)" },
    cursor = { 1, 4 },
    target = { 1, 27 }, -- ')'
    par = 1,
  },

  -- Track 2: Clean Cuts
  {
    id = "cut_char",
    track = "Clean Cuts",
    title = "Snip one typo",
    keys = "x",
    idea = "x deletes the single character under the cursor — no Insert mode needed.",
    hint = "Move to the extra 't' and press x.",
    ft = "python",
    start = { "retturn value" },
    cursor = { 1, 0 },
    expected = { "return value" },
    par = 3,
  },
  {
    id = "cut_line",
    track = "Clean Cuts",
    title = "Delete a whole line",
    keys = "dd",
    idea = "dd cuts the entire current line cleanly, without leaving a blank gap.",
    hint = "Press dd on the debug print line.",
    ft = "python",
    start = { "def greet(name):", '    print("DEBUG")', '    return f"Hi, {name}"' },
    cursor = { 2, 4 },
    expected = { "def greet(name):", '    return f"Hi, {name}"' },
    par = 2,
  },
  {
    id = "cut_duplicate",
    track = "Clean Cuts",
    title = "Copy and paste a line",
    keys = "yy  p",
    idea = "yy yanks (copies) the line; p pastes it cleanly on the line below.",
    hint = "Press yy then p to duplicate the retry line.",
    ft = "python",
    start = { "steps = [", '    "retry",', "]" },
    cursor = { 2, 4 },
    expected = { "steps = [", '    "retry",', '    "retry",', "]" },
    par = 3,
  },
  {
    id = "cut_replace",
    track = "Clean Cuts",
    title = "Swap one character in place",
    keys = "r{c}",
    idea = "r{c} replaces one character in place and stays in Normal mode.",
    hint = "Move to the 0 and press r1.",
    ft = "python",
    start = { "version = 0" },
    cursor = { 1, 10 },
    expected = { "version = 1" },
    par = 2,
  },
  {
    id = "cut_join",
    track = "Clean Cuts",
    title = "Join the line below",
    keys = "J",
    idea = "Capital J pulls the line below up onto this one with a clean single space.",
    hint = "Press J from line 1.",
    ft = "python",
    start = { "total = base", "+ bonus" },
    cursor = { 1, 0 },
    expected = { "total = base + bonus" },
    par = 1,
  },

  -- Track 3: Vim Grammar (Verb + Noun)
  {
    id = "gram_dw",
    track = "Vim Grammar",
    title = "Delete a word",
    keys = "dw",
    idea = "Verb + noun: d (delete) + w (word) cuts the word and its space.",
    hint = "Press dw on the word 'old'.",
    ft = "python",
    start = { "mode = old fast" },
    cursor = { 1, 7 },
    expected = { "mode = fast" },
    par = 2,
  },
  {
    id = "gram_ciw",
    track = "Vim Grammar",
    title = "Change inner word (anywhere inside it)",
    keys = "ciw",
    idea = "ciw replaces the whole word from anywhere inside it.",
    hint = "Right where you are, press ciw, type swift, then Esc.",
    ft = "python",
    start = { "engine = sluggish_v1" },
    cursor = { 1, 13 }, -- middle of sluggish_v1
    expected = { "engine = swift" },
    par = 9,
  },
  {
    id = "gram_ci_quote",
    track = "Vim Grammar",
    title = "Change inside quotes",
    keys = 'ci"',
    idea = 'ci" clears inside the quotes on this line and starts typing.',
    hint = 'From anywhere on the line, press ci", type phosphor, then Esc.',
    ft = "python",
    start = { 'theme = "default_dark"' },
    cursor = { 1, 0 },
    expected = { 'theme = "phosphor"' },
    par = 12,
  },
  {
    id = "gram_ci_paren",
    track = "Vim Grammar",
    title = "Change inside parentheses",
    keys = "ci(",
    idea = "ci( clears everything inside (…) and puts your caret right inside.",
    hint = "Press ci(, type user_id, then Esc.",
    ft = "python",
    start = { "fetch(old_token, retry=True)" },
    cursor = { 1, 10 },
    expected = { "fetch(user_id)" },
    par = 11,
  },
  {
    id = "gram_dt",
    track = "Vim Grammar",
    title = "Delete up to a character",
    keys = "dt,",
    idea = "t{c} means till c — dt, deletes cleanly up to the comma.",
    hint = "Press dt, to remove the extra text before the comma.",
    ft = "python",
    start = { "items = [first_legacy_name, second]" },
    cursor = { 1, 14 }, -- at _legacy_name
    expected = { "items = [first, second]" },
    par = 3,
  },
  {
    id = "gram_di_brace",
    track = "Vim Grammar",
    title = "Empty a block inside braces",
    keys = "di{",
    idea = "di{ empties everything inside { … }, leaving the braces intact.",
    hint = "Put yourself anywhere inside the braces and press di{.",
    ft = "javascript",
    start = { "const config = { debug: true, verbose: 1 }" },
    cursor = { 1, 20 },
    expected = { "const config = {}" },
    par = 3,
  },

  -- Track 4: Precision Jumps
  {
    id = "prec_find_char",
    track = "Precision",
    title = "Seek a character, then repeat",
    keys = "f{c}  ;",
    idea = "f{c} jumps to the next c on this line; ; repeats the jump.",
    hint = "Press f, then ; to land on the second comma.",
    ft = "python",
    start = { "coords = (12, 48, 96, 128)" },
    cursor = { 1, 0 },
    target = { 1, 16 }, -- second comma
    par = 3,
  },
  {
    id = "prec_bracket",
    track = "Precision",
    title = "Bounce to the matching bracket",
    keys = "%",
    idea = "% jumps straight between matching (), [], and {} — even across lines.",
    hint = "Press % on the opening brace.",
    ft = "javascript",
    start = {
      "function run(x) {",
      "  const doubled = x * 2",
      "  return doubled + 1",
      "}",
    },
    cursor = { 1, 16 },
    target = { 4, 0 },
    par = 1,
  },
  {
    id = "prec_star",
    track = "Precision",
    title = "Jump to the next copy of this word",
    keys = "*",
    idea = "* searches forward for the exact word under your cursor.",
    hint = "Press * on 'token' to jump straight to its next occurrence.",
    ft = "python",
    start = {
      "token = load()",
      "header = build_header()",
      "send(header, token)",
    },
    cursor = { 1, 0 },
    target = { 3, 13 }, -- 't' in token
    par = 1,
  },
  {
    id = "prec_bounds",
    track = "Precision",
    title = "Jump to the bottom of the file",
    keys = "G  gg",
    idea = "G jumps to the last line; gg jumps back to the very first line.",
    hint = "Press G to reach the final return line.",
    ft = "python",
    start = {
      "def pipeline(data):",
      "    step1 = clean(data)",
      "    step2 = parse(step1)",
      "    step3 = score(step2)",
      "    return step3",
    },
    cursor = { 1, 0 },
    target = { 5, 4 },
    par = 1,
  },

  -- Track 5: Superpowers
  {
    id = "super_dot",
    track = "Superpowers",
    title = "Repeat your last edit",
    keys = ".",
    idea = "The dot (.) replays your entire last edit with one keypress.",
    hint = "Use cw -> let on line 1, Esc, then j and press . on line 2.",
    ft = "javascript",
    start = { "var width = 10", "var height = 20" },
    cursor = { 1, 0 },
    expected = { "let width = 10", "let height = 20" },
    par = 8,
  },
  {
    id = "super_comment",
    track = "Superpowers",
    title = "Toggle a comment natively",
    keys = "gcc",
    idea = "gcc comments or uncomments the current line (the Vim native cousin of ⌘/).",
    hint = "Press gcc on line 2 to uncomment it.",
    ft = "python",
    start = { "def start():", "    # run_server()" },
    cursor = { 2, 4 },
    expected = { "def start():", "    run_server()" },
    par = 3,
  },
  {
    id = "super_surround_add",
    track = "Superpowers",
    title = "Wrap a word in quotes",
    keys = 'sa iw "',
    idea = 'Surround add: sa + iw + " wraps the word in quotes.',
    hint = 'Press s a i w " on the word ready.',
    ft = "python",
    start = { "status = ready" },
    cursor = { 1, 9 },
    expected = { 'status = "ready"' },
    par = 5,
  },
  {
    id = "super_surround_del",
    track = "Superpowers",
    title = "Strip surrounding quotes",
    keys = 'sd "',
    idea = 'Surround delete: sd" removes the pair of quotes around your cursor.',
    hint = 'Press s d " while inside the quotes.',
    ft = "python",
    start = { 'port = "8080"' },
    cursor = { 1, 9 },
    expected = { "port = 8080" },
    par = 3,
  },
  {
    id = "super_surround_rep",
    track = "Superpowers",
    title = "Swap quotes in one move",
    keys = "sr \" '",
    idea = "Surround replace: sr + old + new swaps both delimiters at once.",
    hint = "Press s r \" ' while inside the quotes.",
    ft = "python",
    start = { 'label = "calm"' },
    cursor = { 1, 10 },
    expected = { "label = 'calm'" },
    par = 4,
  },
}

-- Persistence -----------------------------------------------------------------

local progress ---@type table<string, { best?: integer, solved?: boolean }>?

local function load_progress()
  if progress then
    return progress
  end
  progress = {}
  local ok, lines = pcall(vim.fn.readfile, M.file)
  if ok then
    local decoded, data = pcall(vim.json.decode, table.concat(lines, "\n"))
    if decoded and type(data) == "table" then
      progress = data
    end
  end
  return progress
end

local function save_progress()
  if not progress then
    return
  end
  vim.fn.mkdir(vim.fs.dirname(M.file), "p")
  pcall(vim.fn.writefile, { vim.json.encode(progress) }, M.file)
end

function M.stats()
  local data = load_progress()
  local solved = 0
  for _, drill in ipairs(M.drills) do
    if data[drill.id] and data[drill.id].solved then
      solved = solved + 1
    end
  end
  return solved, #M.drills
end

local function next_unsolved()
  local data = load_progress()
  for index, drill in ipairs(M.drills) do
    if not (data[drill.id] and data[drill.id].solved) then
      return index
    end
  end
  return 1
end

-- Colours ---------------------------------------------------------------------

function M.highlights()
  local blend = require("dojo.polish").blend
  local bg = draw.color("NormalFloat", "bg") or draw.color("Normal", "bg") or 0x0f1512
  local fg = draw.color("NormalFloat", "fg") or draw.color("Normal", "fg") or 0xd3e6da
  local accent = draw.color("DojoKeyText", "fg") or draw.color("Function", "fg") or 0x5ef2a0
  local ok_col = draw.color("Added", "fg") or draw.color("DiagnosticOk", "fg") or accent
  local warm = draw.color("DiagnosticWarn", "fg") or draw.color("Number", "fg") or fg
  local set = function(name, spec)
    api.nvim_set_hl(0, name, spec)
  end
  set("DojoCraftTitle", { fg = blend(fg, 0xffffff, 0.88), bold = true })
  set("DojoCraftTrack", { fg = blend(fg, bg, 0.55), bold = true })
  set("DojoCraftKeys", { fg = accent, bold = true })
  set("DojoCraftIdea", { fg = blend(fg, bg, 0.82) })
  set("DojoCraftMuted", { fg = blend(fg, bg, 0.44) })
  set("DojoCraftRail", { fg = blend(fg, bg, 0.24) })
  set("DojoCraftSolved", { fg = ok_col, bold = true })
  set("DojoCraftDoneDot", { fg = ok_col })
  set("DojoCraftHint", { fg = warm })
  set("DojoCraftTarget", { fg = bg, bg = accent, bold = true })
  set("DojoCraftTrail", { fg = blend(accent, bg, 0.85) })
  set("DojoCraftSel", { fg = blend(fg, 0xffffff, 0.92), bg = draw.color("Visual", "bg") or blend(accent, bg, 0.22) })
end

-- Studio state ----------------------------------------------------------------

local state ---@type table?

local function close_stage_wins(s)
  if s.key_active then
    vim.on_key(nil, key_ns)
    s.key_active = false
  end
  for _, win in ipairs({ s.stage_win, s.brief_win }) do
    if win and api.nvim_win_is_valid(win) then
      pcall(api.nvim_win_close, win, true)
    end
  end
  for _, buf in ipairs({ s.stage_buf, s.brief_buf }) do
    if buf and api.nvim_buf_is_valid(buf) then
      pcall(api.nvim_buf_delete, buf, { force = true })
    end
  end
  s.stage_win, s.brief_win, s.stage_buf, s.brief_buf = nil, nil, nil, nil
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
  close_stage_wins(s)
  if s.frame_snacks and s.frame_snacks:valid() then
    pcall(function()
      s.frame_snacks:close()
    end)
  elseif s.frame_win and api.nvim_win_is_valid(s.frame_win) then
    pcall(api.nvim_win_close, s.frame_win, true)
  end
  if s.frame_buf and api.nvim_buf_is_valid(s.frame_buf) then
    pcall(api.nvim_buf_delete, s.frame_buf, { force = true })
  end
  if s.origin_win and api.nvim_win_is_valid(s.origin_win) then
    pcall(api.nvim_set_current_win, s.origin_win)
  end
end

function M.is_open()
  return state ~= nil
end

-- Menu view -------------------------------------------------------------------

local function render_menu(s)
  if not s or not api.nvim_win_is_valid(s.frame_win) then
    return
  end
  local data = load_progress()
  local solved, total = M.stats()
  local width = s.width
  local lines = {}
  local row_to_drill = {}

  local function add(l)
    lines[#lines + 1] = l or draw.line()
    return #lines
  end

  add()
  -- Header with progress dots.
  local hdr = draw.line()
  draw.push(hdr, "   ")
  for _, drill in ipairs(M.drills) do
    local done = data[drill.id] and data[drill.id].solved
    draw.push(hdr, done and "●" or "○", done and "DojoCraftDoneDot" or "DojoCraftRail")
  end
  draw.push(hdr, ("   %d of %d"):format(solved, total), "DojoCraftMuted")
  add(hdr)
  add()

  -- Group by track in order.
  local tracks, seen = {}, {}
  for index, drill in ipairs(M.drills) do
    if not seen[drill.track] then
      seen[drill.track] = { name = drill.track, items = {} }
      tracks[#tracks + 1] = seen[drill.track]
    end
    table.insert(seen[drill.track].items, { index = index, drill = drill })
  end

  local keys_w = 14
  local name_w = math.max(24, width - 4 - 3 - 2 - keys_w - 1)
  for t_idx, track in ipairs(tracks) do
    local t_done = 0
    for _, item in ipairs(track.items) do
      if data[item.drill.id] and data[item.drill.id].solved then
        t_done = t_done + 1
      end
    end
    local tl = draw.line()
    draw.push(tl, "   " .. track.name, "DojoCraftTrack")
    draw.push(tl, ("  %d/%d"):format(t_done, #track.items), "DojoCraftMuted")
    add(tl)

    for _, item in ipairs(track.items) do
      local d = item.drill
      local done = data[d.id] and data[d.id].solved
      local lit = item.index == s.sel
      local row_l = draw.line()
      draw.push(row_l, "  ")
      local base = lit and "DojoCraftSel" or nil
      local dot = done and " ✓ " or " · "
      draw.push(row_l, dot, lit and "DojoCraftSel" or (done and "DojoCraftDoneDot" or "DojoCraftRail"))
      draw.push(row_l, draw.fit(d.title, name_w), base or (done and "DojoCraftMuted" or "DojoCraftIdea"))
      draw.push(row_l, "  ", base)
      draw.push(row_l, draw.fit(d.keys, keys_w) .. " ", lit and "DojoCraftSel" or "DojoCraftKeys")
      local row_num = add(row_l)
      row_to_drill[row_num] = item.index
    end
    if t_idx < #tracks then
      add()
    end
  end
  add()

  s.row_to_drill = row_to_drill
  draw.put(s.frame_buf, menu_ns, lines)

  -- Place cursor on the lit row so scrolling stays smooth.
  for row_num, d_idx in pairs(row_to_drill) do
    if d_idx == s.sel then
      pcall(api.nvim_win_set_cursor, s.frame_win, { row_num, 3 })
      break
    end
  end
  pcall(api.nvim_win_set_config, s.frame_win, {
    title = { { " Vim Craft ", "FloatTitle" } },
    title_pos = "center",
    footer = { { " ↩ start drill · j k move · q or esc close ", "FloatFooter" } },
    footer_pos = "center",
  })
end

-- Drill stage -----------------------------------------------------------------

local function format_key(typed)
  if not typed or typed == "" then
    return nil
  end
  if typed:byte(1) == 0x80 then
    local name = vim.fn.keytrans(typed)
    if name:find("Mouse") or name:find("Scroll") or name:find("Ignore") then
      return nil
    end
    local pretty = {
      ["<CR>"] = "↩",
      ["<Esc>"] = "Esc",
      ["<BS>"] = "⌫",
      ["<Tab>"] = "⇥",
      ["<Space>"] = "␣",
    }
    return pretty[name] or name
  end
  if typed == "\27" then
    return "Esc"
  elseif typed == "\13" then
    return "↩"
  elseif typed == " " then
    return "␣"
  elseif typed:byte(1) >= 32 and typed:byte(1) < 127 then
    return typed
  end
end

local function render_brief(s)
  if not s or not s.brief_win or not api.nvim_win_is_valid(s.brief_win) then
    return
  end
  local d = M.drills[s.drill_index]
  local inner = s.width - 4
  local lines = {}
  local function add(l)
    lines[#lines + 1] = l or draw.line()
  end

  -- Line 1: index · title    keys    live trail
  local h1 = draw.line()
  local head = ("%02d · %s"):format(s.drill_index, d.title)
  local trail = table.concat(s.trail, " ")
  if draw.width(trail) > 22 then
    trail = "… " .. trail:sub(-18)
  end
  local right = d.keys .. (trail ~= "" and ("   " .. trail) or "")
  local gap = math.max(2, inner - draw.width(head) - draw.width(right))
  draw.push(h1, "  ")
  draw.push(h1, ("%02d · "):format(s.drill_index), "DojoCraftMuted")
  draw.push(h1, d.title, "DojoCraftTitle")
  draw.push(h1, string.rep(" ", gap))
  draw.push(h1, d.keys, "DojoCraftKeys")
  if trail ~= "" then
    draw.push(h1, "   ")
    draw.push(h1, trail, "DojoCraftTrail")
  end
  add(h1)

  -- Line 2: one-line mental model
  local h2 = draw.line()
  draw.push(h2, "  " .. draw.fit(d.idea, inner):gsub("%s+$", ""), "DojoCraftIdea")
  add(h2)
  add()

  -- Line 4: Goal preview (target text or target location)
  local h4 = draw.line()
  draw.push(h4, "  Goal  ", "DojoCraftMuted")
  if d.expected then
    local preview = table.concat(d.expected, "  ↵  ")
    draw.push(h4, draw.fit(preview, inner - 8):gsub("%s+$", ""), "DojoCraftSolved")
  elseif d.target then
    local line = d.start[d.target[1]] or ""
    local ch = line:sub(d.target[2] + 1, d.target[2] + 1)
    draw.push(
      h4,
      ("Land the cursor on the glowing `%s` (line %d, col %d)"):format(
        ch ~= "" and ch or "spot",
        d.target[1],
        d.target[2] + 1
      ),
      "DojoCraftIdea"
    )
  end
  add(h4)

  -- Line 5: status (solved celebration, hint, or subtle nudge)
  local h5 = draw.line()
  if s.solved then
    local pace = s.key_count <= d.par + 1 and "clean!" or "solved!"
    draw.push(
      h5,
      ("  ✓  %s  (%d %s · par %d)   —   press ↩ for next drill"):format(
        pace:sub(1, 1):upper() .. pace:sub(2),
        s.key_count,
        s.key_count == 1 and "key" or "keys",
        d.par
      ),
      "DojoCraftSolved"
    )
  elseif s.show_hint then
    draw.push(h5, "  Hint  ", "DojoCraftHint")
    draw.push(h5, draw.fit(d.hint, inner - 8):gsub("%s+$", ""), "DojoCraftIdea")
  else
    draw.push(h5, "  Type below — g? for a hint, ⌥R to reset, q for menu", "DojoCraftMuted")
  end
  add(h5)

  -- Line 6: hairline rule separating brief from real code stage
  local rule = draw.line()
  draw.push(rule, "  " .. string.rep("─", math.max(1, inner)), "DojoCraftRail")
  add(rule)

  draw.put(s.brief_buf, brief_ns, lines)
end

local function paint_stage_target(s)
  if not s.stage_buf or not api.nvim_buf_is_valid(s.stage_buf) then
    return
  end
  api.nvim_buf_clear_namespace(s.stage_buf, stage_ns, 0, -1)
  local d = M.drills[s.drill_index]
  if d.target and not s.solved then
    local r, c = d.target[1] - 1, d.target[2]
    local line = api.nvim_buf_get_lines(s.stage_buf, r, r + 1, false)[1] or ""
    if c < #line then
      pcall(api.nvim_buf_set_extmark, s.stage_buf, stage_ns, r, c, {
        end_col = c + 1,
        hl_group = "DojoCraftTarget",
        priority = 220,
      })
    end
  end
end

local function check_solved(s)
  if not s or s.solved or not s.stage_buf or not api.nvim_buf_is_valid(s.stage_buf) then
    return false
  end
  local d = M.drills[s.drill_index]
  local ok = false
  if d.expected then
    local now = api.nvim_buf_get_lines(s.stage_buf, 0, -1, false)
    ok = vim.deep_equal(now, d.expected)
  elseif d.target then
    local pos = api.nvim_win_get_cursor(s.stage_win)
    ok = pos[1] == d.target[1] and pos[2] == d.target[2]
  end
  if not ok then
    return false
  end
  s.solved = true
  local data = load_progress()
  local rec = data[d.id] or {}
  rec.solved = true
  if not rec.best or s.key_count < rec.best then
    rec.best = s.key_count
  end
  data[d.id] = rec
  save_progress()

  -- Leave insert mode gently so pressing ↩ advances immediately.
  if api.nvim_get_mode().mode:match("^[iR]") then
    vim.cmd.stopinsert()
  end
  paint_stage_target(s)
  render_brief(s)
  local feel = package.loaded["dojo.feel"]
  if feel and feel.pulse_line then
    feel.pulse_line(s.stage_buf, api.nvim_win_get_cursor(s.stage_win)[1])
  end
  pcall(function()
    local sfx = require("sfx")
    if sfx.opts and sfx.opts.enabled then
      sfx.emit("run_ok")
    end
  end)
  return true
end

local open_drill

local function back_to_menu(s)
  if #api.nvim_list_uis() > 0 then
    pcall(vim.cmd.stopinsert)
  end
  close_stage_wins(s)
  s.view = "menu"
  s.sel = s.drill_index or s.sel or 1
  if api.nvim_win_is_valid(s.frame_win) then
    api.nvim_set_current_win(s.frame_win)
    render_menu(s)
  end
end

open_drill = function(s, index)
  index = ((index - 1) % #M.drills) + 1
  close_stage_wins(s)
  s.view = "drill"
  s.drill_index = index
  s.sel = index
  s.solved = false
  s.show_hint = false
  s.key_count = 0
  s.trail = {}

  local d = M.drills[index]
  local brief_h = 6
  local stage_h = math.max(5, s.height - brief_h - 1)

  -- Clear frame behind the stage panes.
  draw.put(s.frame_buf, menu_ns, {})
  pcall(api.nvim_win_set_config, s.frame_win, {
    title = { { (" Vim Craft · %s "):format(d.track), "FloatTitle" } },
    title_pos = "center",
    footer = { { " ⇥ next drill · ⇧⇥ prev · g? hint · ⌥R reset · q menu ", "FloatFooter" } },
    footer_pos = "center",
  })

  s.brief_buf = api.nvim_create_buf(false, true)
  vim.bo[s.brief_buf].bufhidden = "wipe"
  vim.bo[s.brief_buf].filetype = "dojo_craft"
  s.brief_win = api.nvim_open_win(s.brief_buf, false, {
    relative = "win",
    win = s.frame_win,
    row = 1,
    col = 0,
    width = s.width,
    height = brief_h,
    style = "minimal",
    border = "none",
    focusable = false,
    zindex = 59,
  })
  vim.wo[s.brief_win].winhighlight = "Normal:NormalFloat"
  vim.wo[s.brief_win].wrap = false

  s.stage_buf = api.nvim_create_buf(false, true)
  vim.bo[s.stage_buf].bufhidden = "wipe"
  vim.bo[s.stage_buf].swapfile = false
  vim.b[s.stage_buf].completion = false
  vim.b[s.stage_buf].minipairs_disable = true
  api.nvim_buf_set_lines(s.stage_buf, 0, -1, false, vim.deepcopy(d.start))
  vim.bo[s.stage_buf].filetype = d.ft

  s.stage_win = api.nvim_open_win(s.stage_buf, true, {
    relative = "win",
    win = s.frame_win,
    row = brief_h + 1,
    col = 2,
    width = s.width - 4,
    height = stage_h,
    style = "minimal",
    border = "none",
    zindex = 60,
  })
  local wo = vim.wo[s.stage_win]
  wo.winhighlight = "Normal:NormalFloat"
  wo.number = true
  wo.relativenumber = false
  wo.cursorline = true
  wo.signcolumn = "no"
  wo.wrap = false

  pcall(api.nvim_win_set_cursor, s.stage_win, d.cursor)
  paint_stage_target(s)
  render_brief(s)

  local map = function(modes, lhs, fn)
    for _, key in ipairs(type(lhs) == "table" and lhs or { lhs }) do
      vim.keymap.set(modes, key, function()
        if state == s then
          fn()
        end
      end, { buffer = s.stage_buf, silent = true, nowait = true })
    end
  end

  map("n", "q", function()
    back_to_menu(s)
  end)
  map({ "n", "i" }, "<D-w>", M.close)
  map({ "n", "i" }, "<D-k><D-v>", M.close)
  map({ "n", "i" }, { "<M-r>", "<D-r>" }, function()
    open_drill(s, index)
  end)
  map("n", "<Tab>", function()
    open_drill(s, index + 1)
  end)
  map("n", "<S-Tab>", function()
    open_drill(s, index - 1)
  end)
  map("n", "g?", function()
    s.show_hint = true
    render_brief(s)
  end)
  vim.keymap.set("n", "<CR>", function()
    if state == s and s.solved then
      open_drill(s, index + 1)
      return ""
    end
    return "<CR>"
  end, { buffer = s.stage_buf, expr = true, silent = true, nowait = true })

  -- Live goal check on every edit or cursor move.
  local grp = api.nvim_create_augroup("DojoCraftStage", { clear = true })
  api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "CursorMoved", "CursorMovedI" }, {
    group = grp,
    buffer = s.stage_buf,
    callback = function()
      if state == s then
        check_solved(s)
      end
    end,
  })

  -- Live keystroke trail while practicing inside the stage buffer.
  s.key_active = true
  vim.on_key(function(_, typed)
    if state ~= s or not s.stage_buf or api.nvim_get_current_buf() ~= s.stage_buf or s.solved then
      return
    end
    local label = format_key(typed)
    if not label then
      return
    end
    s.key_count = s.key_count + 1
    s.trail[#s.trail + 1] = label
    if #s.trail > 8 then
      table.remove(s.trail, 1)
    end
    vim.schedule(function()
      if state == s and s.view == "drill" then
        render_brief(s)
      end
    end)
  end, key_ns)
end

-- Public entrypoints ----------------------------------------------------------

--- For tests: inspect current Vim Craft state.
function M.peek()
  local s = state
  if not s then
    return nil
  end
  local d = s.drill_index and M.drills[s.drill_index] or nil
  return {
    view = s.view,
    sel = s.sel,
    drill = d and d.id or nil,
    solved = s.solved,
    key_count = s.key_count,
    stage_buf = s.stage_buf,
    stage_win = s.stage_win,
  }
end

--- For tests: jump straight into a drill by index.
function M.start_drill(index)
  if state then
    open_drill(state, index)
  end
end

--- Open Vim Craft (optionally directly into drill `index`).
---@param index? integer
function M.open(index)
  if state then
    if index then
      open_drill(state, index)
      return state.frame_win
    end
    return M.close()
  end
  M.highlights()
  local origin_win = api.nvim_get_current_win()
  local width = math.max(64, math.min(vim.o.columns - 6, 88))
  local height = math.max(18, math.min(vim.o.lines - 5, 28))

  local frame_snacks = Snacks.win({
    width = width,
    height = height,
    border = "rounded",
    backdrop = 55,
    title = " Vim Craft ",
    title_pos = "center",
    footer = " ",
    footer_pos = "center",
    enter = true,
    fixbuf = true,
    zindex = 58,
    bo = { filetype = "dojo_craft", modifiable = false },
    wo = {
      cursorline = false,
      wrap = false,
      number = false,
      relativenumber = false,
      signcolumn = "no",
    },
    on_close = function()
      if state and state.frame_snacks == frame_snacks then
        M.close()
      end
    end,
  })
  local frame_buf = frame_snacks.buf
  local frame_win = frame_snacks.win

  state = {
    origin_win = origin_win,
    frame_snacks = frame_snacks,
    frame_buf = frame_buf,
    frame_win = frame_win,
    width = width,
    height = height,
    view = "menu",
    sel = next_unsolved(),
  }
  local s = state

  local map = function(lhs, fn)
    for _, key in ipairs(type(lhs) == "table" and lhs or { lhs }) do
      vim.keymap.set("n", key, function()
        if state == s and s.view == "menu" then
          fn()
        end
      end, { buffer = frame_buf, silent = true, nowait = true })
    end
  end
  map({ "q", "<Esc>", "<D-w>", "<D-k><D-v>" }, M.close)
  map({ "j", "<Down>", "<Tab>" }, function()
    s.sel = math.min(#M.drills, s.sel + 1)
    render_menu(s)
  end)
  map({ "k", "<Up>", "<S-Tab>" }, function()
    s.sel = math.max(1, s.sel - 1)
    render_menu(s)
  end)
  map("g", function()
    s.sel = 1
    render_menu(s)
  end)
  map("G", function()
    s.sel = #M.drills
    render_menu(s)
  end)
  map({ "<CR>", "<Space>", "l", "<2-LeftMouse>" }, function()
    open_drill(s, s.sel)
  end)
  map("<LeftMouse>", function()
    local m = vim.fn.getmousepos()
    if m.winid ~= s.frame_win then
      return M.close()
    end
    local idx = s.row_to_drill and s.row_to_drill[m.line]
    if idx then
      s.sel = idx
      render_menu(s)
    end
  end)

  if index then
    open_drill(s, index)
  else
    render_menu(s)
  end
  return frame_win
end

return M

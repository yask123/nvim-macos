-- Craft & ergonomics test: floating Find & Replace, live Go to Line, ambient
-- Vim Whisper, interactive Vim Craft drills, Tab/Shift-Tab in Select mode,
-- smart ⌘←, multi-cursor ⌘K ⌘D / ⌘U, tactile feel, and studio themes.

local function equal(actual, expected, label)
  assert(
    vim.deep_equal(actual, expected),
    label .. ": expected " .. vim.inspect(expected) .. ", got " .. vim.inspect(actual)
  )
end

local function flush()
  vim.api.nvim_feedkeys("", "x", false)
end

local function page(lines, cursor)
  vim.cmd("enew!")
  vim.bo.buftype = "nofile"
  vim.bo.shiftwidth = 2
  vim.bo.expandtab = true
  vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
  vim.api.nvim_win_set_cursor(0, cursor or { 1, 0 })
end

local function text()
  return vim.api.nvim_buf_get_lines(0, 0, -1, false)
end

local function run()
  vim.api.nvim_exec_autocmds("User", { pattern = "VeryLazy" })
  vim.wait(200)
  pcall(vim.api.nvim_del_augroup_by_name, "wk")
  pcall(function()
    require("which-key.buf").get = function() end
  end)
  pcall(function()
    require("which-key.triggers").attach = function() end
  end)

  ---------------------------------------------------------------------------
  -- 1. Floating Find & Replace (⌘F / ⌘⌥F)
  local find = require("dojo.find")
  page({ "alpha beta Alpha", "gamma alpha_2", "delta alpha" }, { 1, 0 })
  local target_buf = vim.api.nvim_get_current_buf()
  local function target_lines()
    return vim.api.nvim_buf_get_lines(target_buf, 0, -1, false)
  end
  find.open()
  assert(find.is_open(), "find bar opens")
  find.set_query("alpha")
  local view = find.peek()
  equal({ view.count, view.current }, { 4, 1 }, "case-insensitive live scan finds all 4")
  find.toggle("case")
  equal(find.peek().count, 3, "case-sensitive toggle narrows to 3")
  find.toggle("word")
  equal(find.peek().count, 2, "whole-word toggle skips alpha_2")
  find.next()
  equal(find.peek().current, 2, "next steps to match 2")
  find.prev()
  equal(find.peek().current, 1, "prev returns to match 1")
  find.set_replacement("omega")
  assert(find.replace_one(), "replace_one replaces current match")
  equal(target_lines()[1], "omega beta Alpha", "first whole-word lowercase alpha replaced")
  equal(find.peek().count, 1, "one match remains")
  find.toggle("case")
  find.toggle("word")
  find.set_query("alpha")
  find.set_replacement("Z")
  equal(find.replace_all(), 3, "replace_all replaces all 3 remaining matches")
  equal(target_lines(), { "omega beta Z", "gamma Z_2", "delta Z" }, "buffer updated cleanly")
  find.close()
  assert(not find.is_open(), "find bar closes cleanly")
  assert(vim.fn.getreg("/"):find("alpha", 1, true), "@/ keeps the last search for ⌘G / n")

  ---------------------------------------------------------------------------
  -- 2. Live Go to Line (⌃G)
  local gotoline = require("dojo.gotoline")
  equal({ gotoline.parse("42") }, { 42, nil }, "parse line")
  equal({ gotoline.parse("12:5") }, { 12, 5 }, "parse line:col")
  equal(gotoline.parse("abc"), nil, "non-number rejected")
  page({ "  line one", "  line two", "  line three", "  line four" }, { 1, 2 })
  gotoline.open()
  assert(gotoline.is_open(), "go-to-line opens")
  gotoline.set("4")
  equal(vim.api.nvim_win_get_cursor(vim.fn.win_getid(vim.fn.winnr("#")))[1], 4, "live previews line 4")
  gotoline.cancel()
  assert(not gotoline.is_open(), "cancel closes go-to-line")
  equal(vim.api.nvim_win_get_cursor(0)[1], 1, "cancel restores original line")
  gotoline.open()
  gotoline.set("3:5")
  gotoline.confirm()
  equal(vim.api.nvim_win_get_cursor(0), { 3, 4 }, "confirm lands on line 3, col 5")

  ---------------------------------------------------------------------------
  -- 3. Mac Ergonomics: smart ⌘←, Tab/Shift-Tab in Select mode
  local mac = require("dojo.mac")
  page({ "    indented_code()" }, { 1, 10 })
  mac.home()
  equal(vim.api.nvim_win_get_cursor(0), { 1, 4 }, "first ⌘← goes to first non-blank")
  mac.home()
  equal(vim.api.nvim_win_get_cursor(0), { 1, 0 }, "second ⌘← goes to column 0")
  mac.home()
  equal(vim.api.nvim_win_get_cursor(0), { 1, 4 }, "third ⌘← toggles back to indent")

  page({ "one", "two", "three" }, { 1, 0 })
  mac.select_line()
  flush()
  mac.select_line()
  flush()
  equal(vim.fn.mode(), "S", "⌘L twice selects two whole lines in Select mode")
  mac.indent(1)
  flush()
  equal(text(), { "  one", "  two", "three" }, "Tab indents selected lines")
  equal(vim.fn.mode(), "S", "selection stays active for another Tab")
  mac.indent(-1)
  flush()
  equal(text(), { "one", "two", "three" }, "Shift-Tab outdents selected lines")
  vim.cmd("normal! \27")

  ---------------------------------------------------------------------------
  -- 4. Multi-cursor: ⌘K ⌘D skip + ⌘U soft-undo (while ⌘U stays unbound globally)
  local actions = require("dojo.actions")
  local mc = require("multicursor-nvim")
  page({ "foo 1", "foo 2", "foo 3" }, { 1, 1 })
  actions.add_next_occurrence()
  actions.add_next_occurrence()
  equal(mc.numCursors(), 2, "⌘D adds second cursor")
  actions.skip_next_occurrence()
  equal(mc.numCursors(), 2, "⌘K ⌘D skips current and keeps 2 cursors")
  mc.clearCursors()
  vim.cmd("normal! \27")
  assert(
    mac.unbound_chord(vim.keycode("<D-u>"), vim.keycode("<D-u>"), "n"),
    "⌘U stays unbound outside multi-cursor sessions"
  )

  ---------------------------------------------------------------------------
  -- 5. Ambient Vim Whisper + graduation
  local whisper = require("dojo.whisper")
  whisper.file = vim.fn.tempname() .. ".json"
  whisper.set(true)
  whisper.hint_for("<D-/>")
  equal(whisper.status(), "⌘/  →  gcc", "whispers the Vim way after ⌘/")
  for _ = 1, whisper.graduate_after do
    whisper.record_native("comment")
  end
  assert(whisper.mastered("comment"), "native uses graduate the skill")
  whisper.clear()
  whisper.hint_for("<D-/>")
  equal(whisper.status(), "", "graduated skills are no longer whispered")
  whisper.set(false)
  whisper.hint_for("<D-p>")
  equal(whisper.status(), "", "silent when Vim hints are off")
  whisper.set(true)

  ---------------------------------------------------------------------------
  -- 6. Interactive Vim Craft studio (all 25 drills valid + live solve check)
  local craft = require("dojo.craft")
  craft.file = vim.fn.tempname() .. ".json"
  assert(#craft.drills >= 20, "plenty of Vim Craft drills: " .. #craft.drills)
  local ids = {}
  for _, d in ipairs(craft.drills) do
    assert(type(d.id) == "string" and not ids[d.id], "unique drill id: " .. tostring(d.id))
    ids[d.id] = true
    assert(d.expected or d.target, "drill needs expected or target: " .. d.id)
    assert(d.cursor[1] >= 1 and d.cursor[1] <= #d.start, "valid cursor row: " .. d.id)
    if d.target then
      assert(d.target[1] >= 1 and d.target[1] <= #d.start, "valid target row: " .. d.id)
      assert(d.target[2] < #(d.start[d.target[1]] or ""), "valid target col: " .. d.id)
    end
  end
  craft.open()
  assert(craft.is_open(), "Vim Craft opens")
  equal(craft.peek().view, "menu", "starts on track menu")
  -- Solve edit drill (#7: cut_line / dd)
  craft.start_drill(7)
  local st = craft.peek()
  equal({ st.view, st.drill, st.solved }, { "drill", "cut_line", false }, "drill opens unsolved")
  vim.api.nvim_buf_set_lines(st.stage_buf, 0, -1, false, craft.drills[7].expected)
  vim.api.nvim_exec_autocmds("TextChanged", { buffer = st.stage_buf })
  assert(craft.peek().solved, "matching expected lines solves the edit drill immediately")
  -- Solve motion drill (#5: flow_line_ends / $)
  craft.start_drill(5)
  st = craft.peek()
  equal({ st.drill, st.solved }, { "flow_line_ends", false }, "motion drill opens unsolved")
  vim.api.nvim_win_set_cursor(st.stage_win, craft.drills[5].target)
  vim.api.nvim_exec_autocmds("CursorMoved", { buffer = st.stage_buf })
  assert(craft.peek().solved, "landing on target solves the motion drill immediately")
  local solved, total = craft.stats()
  equal({ solved, total }, { 2, #craft.drills }, "solved progress persisted")
  craft.close()
  assert(not craft.is_open(), "Vim Craft closes cleanly")

  ---------------------------------------------------------------------------
  -- 7. Tactile Feel + Studio Themes (Phosphor Paper & Ember)
  local feel = require("dojo.feel")
  feel.whisper("✓ Saved", 1500, true)
  equal(feel.status(), "✓ Saved", "feel status whisper shows")
  for _, name in ipairs({ "phosphor", "phosphor-paper", "ember" }) do
    vim.cmd.colorscheme(name)
    equal(vim.g.colors_name, name, "studio theme loads: " .. name)
    assert(vim.api.nvim_get_hl(0, { name = "DojoFindPrompt", link = false }).fg, name .. " defines DojoFindPrompt")
    assert(vim.api.nvim_get_hl(0, { name = "DojoPulse", link = false }).bg, name .. " defines DojoPulse")
  end
  vim.cmd.colorscheme("phosphor")

  io.stdout:write(
    ("Craft test passed (find/replace, gotoline, mac ergonomics, whisper, %d Vim Craft drills, themes)\n"):format(
      #craft.drills
    )
  )
  io.stdout:flush()
end

local ok, err = xpcall(run, debug.traceback)
if not ok then
  io.stderr:write(err .. "\n")
  os.exit(1)
end
os.exit(0)

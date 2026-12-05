-- Learn: a course from the sheet to its second step, against a stand-in
-- `claude` (tests/fixtures/claude) that answers in the real one's formats.
-- Also: the path, how a step reads, ⌘I in a lesson and in other code, and the
-- run that checks a step.

local function equal(actual, expected, label)
  assert(
    vim.deep_equal(actual, expected),
    label .. ": expected " .. vim.inspect(expected) .. ", got " .. vim.inspect(actual)
  )
end

local function wait_for(label, condition, ms)
  assert(vim.wait(ms or 10000, condition, 20), "timed out waiting for " .. label)
end

local function run()
  -- (No resizing: without a UI, changing 'columns' corrupts Neovim 0.12's memory.)
  vim.api.nvim_exec_autocmds("User", { pattern = "VeryLazy" })
  vim.wait(200)
  pcall(vim.api.nvim_del_augroup_by_name, "wk")
  pcall(function()
    require("which-key.buf").get = function() end
  end)
  pcall(function()
    require("which-key.triggers").attach = function() end
  end)

  local config = vim.fn.stdpath("config")
  local temp = vim.fs.dirname(vim.fn.tempname())
  vim.fn.mkdir(temp, "p")
  local root = vim.uv.fs_realpath(temp) .. "/learn-" .. vim.uv.hrtime()
  vim.fn.mkdir(root, "p")
  vim.g.dojo_learn_dir = root
  vim.g.dojo_learn_prefetch = false -- written ahead: tested on its own, below
  local bin = root .. "/bin"
  vim.fn.mkdir(bin, "p")
  vim.uv.fs_symlink(config .. "/tests/fixtures/claude", bin .. "/claude")
  local log = root .. "/claude.log"
  vim.env.FAKE_CLAUDE_LOG = log
  vim.env.PATH = bin .. ":" .. vim.env.PATH

  local course_mod = require("dojo.learn.course")
  local tutor = require("dojo.learn.tutor")
  local learn = require("dojo.learn")
  local look = require("dojo.learn.look")

  ---------------------------------------------------------------------------
  -- Small parts.
  equal(course_mod.slug("asyncio in Python!"), "asyncio-in-python", "a topic's folder name")
  equal(
    course_mod.file_name({ language = "python" }, 3, "gather: many at once"),
    "03_gather_many_at_once.py",
    "a step's file name"
  )
  equal(course_mod.file_name({ language = "rust" }, 1, "Ownership"), "01_ownership.rs", "in its language")
  equal(tutor.title_of("# 01 · The event loop, demystified"), "The event loop, demystified", "the title of a step")
  equal(tutor.title_of("// 12 - Trees"), "Trees", "with other separators")
  equal(tutor.title_of("# not a title"), nil, "a line that isn't a title")
  equal(tutor.tidy_code("```python\nx = 1\n# ─ your turn ─\n```\n", "#"), {
    "x = 1",
    "# ── your turn " .. string.rep("─", 27),
  }, "fences come off, the rules are drawn one way")
  equal(tutor.wrap("a `bb` c dd", 6), { "a `bb` c", "dd" }, "backticks don't count toward the width")
  -- A lesson, laid out: title, idea, figure, then the code.
  local laid, laid_marks = tutor.assemble({ language = "python" }, 3, {
    title = "Waits add up",
    idea = { "Three waits in a row take `3` seconds." },
    figures = { { kind = "array", cells = { "1", "2" }, pointers = { { at = 1, label = "hi" } } } },
    code = "x = 1",
  })
  equal(vim.list_slice(laid, 1, 5), {
    "# 03 · Waits add up",
    "#",
    "# Three waits in a row take `3` seconds.",
    "#",
    "#   ╭───┬───╮",
  }, "a step's page")
  equal(laid[#laid], "x = 1", "ends with its code")
  assert(
    laid_marks["#   ╭───┬───╮"]
      and laid_marks["#   ╭───┬───╮"][1][3] == "DojoFigLine",
    "figure lines carry their colours"
  )
  -- Figures fit and line up.
  local figure = require("dojo.learn.figure")
  local tl = figure.render({
    kind = "timeline",
    unit = "s",
    lanes = {
      { label = "a", bars = { { from = 0, to = 1, state = "wait" } }, note = "1s" },
      { label = "b", bars = { { from = 1, to = 2, state = "work", text = "go" } } },
    },
  })
  equal(#tl, 3, "a timeline: a row per lane, then the times")
  assert(tl[3]:match("^%s*0s") and tl[3]:find("2s", 1, true), "the axis runs from 0 to the end: " .. tl[3])
  for _, l in ipairs(tl) do
    assert(vim.fn.strdisplaywidth(l) <= figure.WIDTH, "fits: " .. l)
  end
  local fl = figure.render({ kind = "flow", nodes = { "main", "loop" }, edges = { "await" } })
  equal(fl[2], "│ main │ ──────▶ │ loop │", "a flow, boxed when it fits")
  local tr = figure.render({
    kind = "tree",
    tree = { { label = "f(3)", depth = 0 }, { label = "f(2)", depth = 1 }, { label = "f(1)", depth = 1 } },
  })
  equal(tr, { "f(3)", "├─ f(2)", "└─ f(1)" }, "a tree")
  equal(figure.render({ kind = "nonsense" }), {}, "an unknown kind draws nothing")
  local plan = {
    title = "T",
    language = "klingon",
    about = "a",
    steps = { { title = " One ", gist = "g" }, { title = "" }, "junk" },
  }
  local scratch = { topic = "t", steps = {} }
  assert(tutor.accept_plan(scratch, plan), "a plan is accepted")
  equal(
    { scratch.language, #scratch.steps, scratch.steps[1].title },
    { "python", 1, "One" },
    "cleaned: known language, real steps"
  )
  assert(not tutor.accept_plan(scratch, { steps = {} }), "an empty plan is not")

  -- How a step reads.
  local roles = look.roles({
    "# 02 · gather",
    "#",
    "# Two things at once.",
    "#   ╭──╮",
    "",
    "x = 1  # a comment",
    "# ── your turn ──",
    "# Make it 2.",
    "y = 0  # TODO",
    "# ── check ──",
    "print('✓')",
  }, "#")
  equal(roles, {
    [1] = "title",
    [2] = "blank",
    [3] = "prose",
    [4] = "figure",
    [7] = "turn",
    [8] = "task",
    [10] = "check",
  }, "what each line is")
  local function groups(line, role, marks)
    return vim.tbl_map(function(span)
      return span[3]
    end, look.spans(line, role, "#", marks))
  end
  equal(groups("# 02 · gather", "title"), { "", "DojoLearnNumber", "DojoLearnTitle" }, "the title: marker hidden")
  equal(
    groups("# Uses `await` here.", "prose"),
    { "", "DojoLearnIdea", "", "DojoLearnCode", "", "DojoLearnIdea" },
    "words: `code` loses its backticks"
  )
  equal(
    groups("#   ╭──╮", "figure", { ["#   ╭──╮"] = { { 4, 13, "DojoFigLine" } } }),
    { "", "DojoFigLine" },
    "a figure's own colours"
  )
  equal(groups("#  old ──▶ picture", "figure"), { "", "DojoLearnPicture" }, "an older picture still glows")
  equal(groups("y = 0  # TODO", nil), { "DojoLearnTodo" }, "the TODO in code")
  equal(groups("x = '──▶'", nil), {}, "code is left alone")

  ---------------------------------------------------------------------------
  -- No Claude at hand: a plain sentence, nothing breaks.
  vim.env.DOJO_AI = "off"
  assert(require("dojo.ai").problem():find("Claude Code", 1, true), "says how to get Claude")
  vim.env.DOJO_AI = nil
  equal(require("dojo.ai").engine(), "cli", "the claude command is found")

  ---------------------------------------------------------------------------
  -- The sheet: a topic, a level, and the course starts.
  local home = require("dojo.learn.home")
  home.open()
  local seen = home.peek()
  equal(seen.mode, "topic", "the sheet opens ready to type")
  equal(seen.items, {
    "try:asyncio in Python",
    "try:Two pointers",
    "try:Python type hints",
    "try:How a CPU runs things in parallel",
  }, "the examples to try")
  home.type("Pointers in C")
  home.accept()
  equal(home.peek().mode, "level", "then: how well do you know it?")
  home.choose(3)
  assert(not home.is_open(), "the sheet closes")
  local dir = root .. "/pointers-in-c"
  wait_for("the first step", function()
    return vim.uv.fs_stat(dir .. "/01_first_idea.py") ~= nil and next(learn._jobs()) == nil
  end)
  equal(vim.fn.getcwd(), dir, "the course is the project")
  local course = learn.course_of(dir)
  equal(
    { course.title, course.level, #course.steps, course.steps[1].file },
    { "Pointers", "interview", 3, "01_first_idea.py" },
    "planned and written"
  )
  local text = vim.fn.readfile(dir .. "/01_first_idea.py")
  equal(text[1], "# 01 · First idea", "the file starts with its title (no fence)")
  equal(
    text[#text],
    "print('✓ f works' if f() == 2 else '… not yet: f should return 2')",
    "and ends with its check"
  )
  equal(vim.fn.expand("%:t"), "01_first_idea.py", "the step is open in the editor")
  equal(vim.b.dojo_learn, { dir = dir, index = 1 }, "and knows it is step 1")
  assert(vim.api.nvim_get_current_line():find("TODO", 1, true), "the cursor waits at the TODO")
  assert(vim.wo.winbar:find("dojo.learn.look", 1, true), "the step has its bar")
  equal({ vim.wo.conceallevel, vim.wo.foldmethod }, { 2, "manual" }, "reads as a page, the check folded")
  local check_row = vim.fn.search("── check", "n")
  equal(vim.fn.foldclosed(check_row), check_row, "the check is folded away")
  equal(learn.course_of(dir).steps[1].lesson.figures[1].kind, "array", "what the figure showed is kept")
  equal(text[3], "# One idea, in a line, with `code`.", "the idea under the title")
  equal(vim.fn.maparg("<S-CR>", "n", false, true).desc, "Next step", "⇧↩ moves on")
  local path = require("dojo.learn.path")
  assert(path.is_open() and path.dir() == dir, "the path is on the left")
  local prompts = vim.tbl_map(vim.json.decode, vim.fn.readfile(log))
  assert(prompts[1].prompt:find("preparing for coding interviews", 1, true), "the level reaches the plan")
  assert(prompts[2].system:find("You write one step", 1, true), "then the step")
  assert(
    prompts[2].prompt:find("01 · First idea — see it  ← write this one", 1, true),
    "which is told where on the path it is"
  )

  -- The path, as drawn.
  local lines, rows = path.build(course, { here = 1 })
  local drawn = table.concat(
    vim.tbl_map(function(l)
      return l.text
    end, lines),
    "\n"
  )
  for _, expected in ipairs({
    "Pointers",
    "Python · preparing for interviews",
    "◉  01 First idea",
    "○  02 Second idea",
    "0 of 3",
  }) do
    assert(drawn:find(expected, 1, true), "the path shows " .. expected .. "\n" .. drawn)
  end
  equal(vim.tbl_count(rows), 3, "a row per step")

  ---------------------------------------------------------------------------
  -- Running the step: ✓ marks it passed.
  vim.api.nvim_exec_autocmds("User", {
    pattern = "DojoRunFinished",
    data = { file = dir .. "/01_first_idea.py", code = 0, output = { "a b c", "… not yet: f should return 2" } },
  })
  equal(learn.course_of(dir).steps[1].passed, nil, "not yet is not passed")
  vim.api.nvim_exec_autocmds("User", {
    pattern = "DojoRunFinished",
    data = { file = dir .. "/01_first_idea.py", code = 0, output = { "a b c", "✓ f works" } },
  })
  equal(learn.course_of(dir).steps[1].passed, true, "✓ is")
  assert(
    learn.course_of(dir).steps[1].output:find("✓ f works", 1, true),
    "and what it printed is kept for the next step"
  )

  ---------------------------------------------------------------------------
  -- ⇧↩ with a direction: a step of their own, then the path follows.
  local input = vim.ui.input
  vim.ui.input = function(opts, done)
    assert(opts.prompt:find("02 · Second idea", 1, true), "the prompt names the planned next step")
    done("my way")
  end
  learn.next()
  vim.ui.input = input
  wait_for("the steered step", function()
    return next(learn._jobs()) == nil and vim.uv.fs_stat(dir .. "/02_their_own_way.py") ~= nil
  end)
  wait_for("the path to follow", function()
    return learn.course_of(dir).steps[3] and learn.course_of(dir).steps[3].title == "Deeper still"
  end)
  local steps = vim.tbl_map(function(step)
    return step.title
  end, learn.course_of(dir).steps)
  equal(steps, { "First idea", "Their own way", "Deeper still", "Wrap up" }, "their step, then the re-planned rest")
  prompts = vim.tbl_map(vim.json.decode, vim.fn.readfile(log))
  local step2 = prompts[3].prompt
  assert(step2:find("they asked to go here: “my way”", 1, true), "the direction reaches the tutor")
  assert(
    step2:find("Their step 01, as they left it", 1, true) and step2:find("✓ f works", 1, true),
    "with their last step and what it printed"
  )
  equal(vim.fn.expand("%:t"), "02_their_own_way.py", "and the new step is open")

  -- ⇧↩ to a step that exists already opens it; nothing is written.
  vim.cmd.edit(vim.fn.fnameescape(dir .. "/01_first_idea.py"))
  local calls = #vim.fn.readfile(log)
  learn.next()
  equal(vim.fn.expand("%:t"), "02_their_own_way.py", "the next written step opens")
  equal(#vim.fn.readfile(log), calls, "without asking Claude")

  ---------------------------------------------------------------------------
  -- ⌘I in a lesson: the answer opens under the line, and the file is left alone.
  local ask = require("dojo.ask")
  vim.fn.search("print('a b c')")
  local anchor = vim.fn.line(".")
  local page = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  vim.ui.input = function(_, done)
    done("why?")
  end
  ask.open()
  vim.ui.input = input
  wait_for("the answer", function()
    local shown = ask._lesson_card()
    return shown and not shown.handle and #shown.lines > 3
  end)
  local shown = ask._lesson_card()
  equal(shown.row, anchor - 1, "under the line asked about")
  equal(
    vim.list_slice(shown.lines, 2, 4),
    { "▎ why?", "▎ The loop runs one thing at a time.", "▎ await hands it over." },
    "the question, then the answer (backticks gone)"
  )
  assert(table.concat(shown.lines, "\n"):find("│ a │ ─", 1, true), "with its figure")
  equal(vim.api.nvim_buf_get_lines(0, 0, -1, false), page, "the file is untouched")
  equal(learn.course_of(dir).steps[2].asks[1].question, "why?", "the question is kept with the step")
  vim.api.nvim_feedkeys(vim.keycode("<Esc>"), "x", false)
  equal(ask._lesson_card(), nil, "Esc puts it away")

  -- ⌘I "simpler": the step is written again from scratch, in place, and one
  -- undo brings the old version back.
  equal(learn.wants_rewrite("can you pick a simple eg"), true, "“a simple eg” rewrites")
  equal(learn.wants_rewrite("this is very verbose"), true, "“verbose” rewrites")
  equal(learn.wants_rewrite("I don't get it"), true, "“I don't get it” rewrites")
  equal(learn.wants_rewrite("why do we need join?"), false, "a question gets a note")
  equal(learn.wants_rewrite("why is this simpler than threads?"), false, "a comparison is a question")
  local before = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  vim.ui.input = function(_, done)
    done("this is very verbose, simpler please")
  end
  ask.open()
  vim.ui.input = input
  wait_for("the rewrite", function()
    return next(learn._jobs()) == nil and vim.api.nvim_buf_get_lines(0, 0, 1, false)[1] == "# 02 · Simpler now"
  end)
  equal(vim.fn.expand("%:t"), "02_their_own_way.py", "same file, same name")
  equal(learn.course_of(dir).steps[2].title, "Simpler now", "the path takes the new title")
  assert(not vim.bo.modified, "saved")
  equal(vim.fn.readfile(dir .. "/02_their_own_way.py")[1], "# 02 · Simpler now", "on disk too")
  equal(vim.fn.foldclosed(vim.fn.search("── check", "n")) > 0, true, "its check folded again")
  vim.cmd("silent undo")
  equal(vim.api.nvim_buf_get_lines(0, 0, -1, false), before, "one undo brings the old step back")
  vim.cmd("silent redo")
  prompts = vim.tbl_map(vim.json.decode, vim.fn.readfile(log))
  local rewrite = prompts[#prompts].prompt
  assert(
    rewrite:find("This is step 02 as it is now:", 1, true) and rewrite:find("- why?", 1, true),
    "the tutor sees the step as it was, and what they asked"
  )
  assert(rewrite:find("“this is very verbose, simpler please”", 1, true), "and what they asked")

  -- ⌘I anywhere else: a card, and the file is left alone.
  local plain = root .. "/plain.py"
  vim.fn.writefile({ "x = 1", "y = x + 1" }, plain)
  vim.cmd.edit(vim.fn.fnameescape(plain))
  vim.ui.input = function(_, done)
    done("")
  end
  ask.open()
  vim.ui.input = input
  local card
  wait_for("the card", function()
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      local buf = vim.api.nvim_win_get_buf(win)
      if vim.bo[buf].filetype == "dojo_answer" then
        local shown = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
        if #shown >= 4 then
          card = shown
          return true
        end
      end
    end
  end)
  equal(card[1], " The loop runs one thing at a time.", "the answer is in the card")
  equal(vim.api.nvim_buf_get_lines(0, 0, -1, false), { "x = 1", "y = x + 1" }, "and the code is untouched")
  prompts = vim.tbl_map(vim.json.decode, vim.fn.readfile(log))
  assert(prompts[#prompts].prompt:find("Their question: What does this do?", 1, true), "↩ alone asks what it does")
  ask.close_card()

  ---------------------------------------------------------------------------
  -- Written ahead: once a step is open, the next is written quietly, and
  -- ⇧↩ then opens it without waiting (or still goes where they say).
  vim.g.dojo_learn_prefetch = nil
  vim.cmd.edit(vim.fn.fnameescape(dir .. "/02_their_own_way.py"))
  learn.open_step(dir, 2)
  wait_for("the draft", function()
    return next(learn._jobs()) == nil and type(learn.course_of(dir).steps[3].draft) == "table"
  end)
  equal(learn.course_of(dir).steps[3].file, nil, "a draft is not a file yet")
  calls = #vim.fn.readfile(log)
  vim.ui.input = function(opts, done)
    assert(opts.prompt:find("03 · Deeper still", 1, true), "⇧↩ still offers to go elsewhere")
    done("")
  end
  learn.next()
  vim.ui.input = input
  equal(vim.fn.expand("%:t"), "03_third_idea.py", "the next step opens at once")
  equal(vim.api.nvim_buf_get_lines(0, 0, 1, false)[1], "# 03 · Third idea", "numbered where it lands")
  wait_for("the one after, written ahead", function()
    return next(learn._jobs()) == nil
  end)
  equal(#vim.fn.readfile(log), calls + 1, "only the step after it was asked for")
  vim.g.dojo_learn_prefetch = false

  ---------------------------------------------------------------------------
  -- The sheet again: the course is a tile now, and the examples follow.
  home.open()
  equal(home.peek().items[1], "course:Pointers", "your course comes first")
  assert(table.concat(home.peek().text, "\n"):find("1 of", 1, true), "with its progress")
  home.close()

  vim.fn.delete(root, "rf")
  io.stdout:write("Learn test passed (sheet, plan, steps, steering, run check, ask)\n")
  io.stdout:flush()
end

local ok, err = xpcall(run, debug.traceback)
if not ok then
  io.stderr:write(err .. "\n")
  os.exit(1)
end
os.exit(0)

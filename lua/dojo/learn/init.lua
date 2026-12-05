-- Learn: courses on anything, taught one small step at a time inside the
-- editor (⌘K ⌘L, ⌘P then ?, or :Learn asyncio).
--
-- You say what you want to learn and how well you know it. Claude plans a
-- short path (lua/dojo/learn/tutor.lua), then writes each step as a real
-- source file into ~/Learn/<topic>/: the idea in a line or two, a figure
-- (described by Claude, drawn by figure.lua), a tiny worked example, then one
-- small thing for you to type. ⌘R runs it and the step checks itself; ⇧↩
-- goes on (the next step is written ahead while you work), and you can say
-- where to go instead; ⌘I asks about anything on the page.
--
--   course.lua  the folder and course.json     path.lua    the steps, on the left
--   tutor.lua   prompts and Claude calls       look.lua    how a step reads
--   figure.lua  the figures                    home.lua    the Learn sheet (⌘K ⌘L)

local M = {}

local api = vim.api
local course_mod = require("dojo.learn.course")
local tutor = require("dojo.learn.tutor")
local path = require("dojo.learn.path")
local look = require("dojo.learn.look")

local courses = {} ---@type table<string, table>  dir → course, as last loaded or changed
local jobs = {} ---@type table<string, { handle: table, index?: integer, buf?: integer, kind: string }>
local ticker

local function notify(text, level)
  vim.notify(text, level or vim.log.levels.INFO, { title = "Learn" })
end

function M.course_of(dir)
  if not dir then
    return nil
  end
  courses[dir] = courses[dir] or course_mod.load(dir)
  return courses[dir]
end

local function save(course)
  courses[course.dir] = course
  course_mod.save(course)
end

--- The buffer a step is being written into, if any.
function M.writing(buf)
  for _, job in pairs(jobs) do
    if job.kind == "step" and job.buf == buf then
      return true
    end
  end
  return false
end

function M.busy(dir)
  return jobs[dir] ~= nil and jobs[dir].kind ~= "draft"
end

--- The step in this buffer is being written again.
function M.rewriting(buf)
  for _, job in pairs(jobs) do
    if job.kind == "rewrite" and job.buf == buf then
      return true
    end
  end
  return false
end

-- The path panel ------------------------------------------------------------

local function here_of(course)
  local buf = api.nvim_get_current_buf()
  local info = vim.b[buf].dojo_learn
  if info and info.dir == course.dir then
    return info.index
  end
  return course.current
end

local function refresh(dir)
  local course = M.course_of(dir)
  if not course or path.dir() ~= dir then
    return
  end
  local job = jobs[dir]
  path.render(course, {
    here = here_of(course),
    writing = job and (job.kind == "step" or job.kind == "rewrite") and job.index or nil,
    planning = job and job.kind == "plan",
    problem = course.problem,
    tick = M.tick,
    focus_row = false,
  })
end
M.refresh = refresh

-- While Claude works, the path's dots count along.
local function keep_ticking()
  if ticker then
    return
  end
  ticker = vim.uv.new_timer()
  ticker:start(450, 450, function()
    vim.schedule(function()
      local busy = false
      for dir in pairs(jobs) do
        busy = busy or M.busy(dir)
      end
      if not busy then
        if ticker then
          ticker:stop()
          ticker:close()
          ticker = nil
        end
        return
      end
      M.tick = (M.tick or 0) + 1
      for dir in pairs(jobs) do
        refresh(dir)
      end
    end)
  end)
end

-- The window a step goes in: the editor, never the path, a terminal or a float.
local function editor_window()
  local current = api.nvim_get_current_win()
  local function fits(win)
    local buf = api.nvim_win_get_buf(win)
    return api.nvim_win_get_config(win).relative == ""
      and vim.bo[buf].buftype ~= "terminal"
      and vim.bo[buf].filetype ~= "dojo_learn_path"
      and not vim.bo[buf].filetype:match("^snacks_")
  end
  if fits(current) then
    return current
  end
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if fits(win) then
      return win
    end
  end
  vim.cmd("botright vnew")
  return api.nvim_get_current_win()
end

-- A step's buffer: keys and look ------------------------------------------------

local function dress(buf, course, index)
  vim.b[buf].dojo_learn = { dir = course.dir, index = index }
  local step = course.steps[index]
  local marks = {}
  if step and type(step.lesson) == "table" then
    -- The figures' colours, drawn again from what the tutor described.
    local ok, _, drawn = pcall(tutor.assemble, course, index, {
      title = step.lesson.title or step.title,
      idea = step.lesson.idea,
      figures = step.lesson.figures,
    })
    marks = ok and drawn or {}
  end
  look.attach(buf, course_mod.language(course).comment, marks)
  local opts = { buffer = buf, silent = true, desc = "Next step" }
  vim.keymap.set({ "n", "i", "x" }, "<S-CR>", function()
    if api.nvim_get_mode().mode:match("^i") then
      vim.cmd.stopinsert()
    end
    vim.schedule(M.next)
  end, opts)
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    look.follow(win, true)
  end
end

--- Dress a step's file when it is opened any other way (⌘P, the tree, a session).
local function on_read(ev)
  local dir = course_mod.find(ev.match)
  if not dir then
    return
  end
  local course = M.course_of(dir)
  local index = course and course_mod.step_of(course, ev.match)
  if index then
    dress(ev.buf, course, index)
  end
end

-- Writing a step ----------------------------------------------------------------

-- Put the cursor where the learner types: the TODO under "your turn".
local function to_your_turn(win, buf)
  local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
  local turn
  for row, text in ipairs(lines) do
    if text:find("your turn", 1, true) then
      turn = row
    elseif turn and text:find("TODO", 1, true) then
      pcall(api.nvim_win_set_cursor, win, { row, (text:find("TODO", 1, true) or 1) - 1 })
      api.nvim_win_call(win, function()
        vim.cmd("normal! zz")
      end)
      return
    end
  end
  pcall(api.nvim_win_set_cursor, win, { turn or 1, 0 })
end

-- A rewritten step replaces the old one as an ordinary edit of its file, so
-- one ⌘Z (u) brings the old version back. Saved without formatting, like a
-- new step: the tutor's layout is deliberate.
local function replace_text(file, lines)
  local file_buf = vim.fn.bufadd(file)
  vim.fn.bufload(file_buf)
  api.nvim_buf_set_lines(file_buf, 0, -1, false, lines)
  local autoformat = vim.b[file_buf].autoformat
  vim.b[file_buf].autoformat = false
  api.nvim_buf_call(file_buf, function()
    pcall(vim.cmd, "silent write")
  end)
  vim.b[file_buf].autoformat = autoformat
  return file_buf
end

--- A written lesson becomes the step's file and opens: in `win` (where its
--- page was waiting, if `placeholder`), or where it already is (a rewrite).
local function finish_step(course, index, placeholder, win, lesson, rewrite)
  local step = course.steps[index]
  local lines = tutor.assemble(course, index, lesson)
  step.title = lesson.title
  step.lesson = { title = lesson.title, idea = lesson.idea, figures = lesson.figures }
  step.draft = nil
  rewrite = rewrite and step.file ~= nil and vim.uv.fs_stat(course.dir .. "/" .. step.file) ~= nil
  -- A rewrite keeps its file (and its name); a new step gets one.
  if not rewrite then
    step.file = course_mod.file_name(course, index, lesson.title)
  else
    step.passed, step.output, step.asks = nil, nil, nil -- a new version, not yet run
  end
  local file = course.dir .. "/" .. step.file
  local file_buf
  if rewrite then
    file_buf = replace_text(file, lines)
  else
    vim.fn.writefile(lines, file)
  end
  course.current = index
  course.problem = nil
  save(course)
  -- The written file replaces the page that waited for it, so it is an
  -- ordinary file from now on: auto-save, the language server, ⌘R.
  local show_in
  if placeholder then
    show_in = api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win) == placeholder and win or nil
  elseif not rewrite and api.nvim_win_is_valid(win) then
    show_in = win
  end
  if show_in then
    api.nvim_win_call(show_in, function()
      vim.cmd.edit(vim.fn.fnameescape(file))
    end)
    file_buf = api.nvim_win_get_buf(show_in)
    dress(file_buf, course, index)
    to_your_turn(show_in, file_buf)
  elseif file_buf then
    dress(file_buf, course, index)
  end
  if placeholder and api.nvim_buf_is_valid(placeholder) then
    pcall(api.nvim_buf_delete, placeholder, { force = true })
  end
  pcall(function()
    require("sfx").emit("save")
  end)
end

-- While a step is written, its page waits in the editor: which step, and
-- what it will show.
local waiting = api.nvim_create_namespace("dojo_learn_waiting")

local function placeholder(course, index, title, gist)
  local win = editor_window()
  api.nvim_set_current_win(win)
  local buf = api.nvim_create_buf(true, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].undolevels = -1
  vim.b[buf].completion = false
  pcall(api.nvim_buf_set_name, buf, ("Learn: step %02d"):format(index))
  local before = api.nvim_win_get_buf(win)
  api.nvim_win_set_buf(win, buf)
  vim.b[buf].dojo_learn = { dir = course.dir, index = index }
  look.follow(win, true)
  vim.bo[buf].modifiable = false
  -- The empty page the window had (a new window, a fresh start) goes.
  if
    api.nvim_buf_is_valid(before)
    and api.nvim_buf_get_name(before) == ""
    and vim.bo[before].buftype == ""
    and not vim.bo[before].modified
    and #vim.fn.win_findbuf(before) == 0
  then
    pcall(api.nvim_buf_delete, before, { force = true })
  end
  api.nvim_buf_set_extmark(buf, waiting, 0, 0, {
    virt_lines = {
      { { "", "Normal" } },
      { { ("  %02d · "):format(index), "DojoLearnNumber" }, { title, "DojoLearnTitle" } },
      { { "  " .. gist, "DojoLearnQuiet" } },
      { { "", "Normal" } },
      { { "  writing…", "DojoLearnAccent" } },
    },
  })
  return buf, win
end

-- A rewrite keeps the old page in view, with a line over it, until the new
-- one is ready.
local function overlay(buf, text)
  if not api.nvim_buf_is_valid(buf) then
    return nil
  end
  return api.nvim_buf_set_extmark(buf, waiting, 0, 0, {
    virt_lines = { { { "  " .. text, "DojoLearnAccent" } }, { { "", "Normal" } } },
    virt_lines_above = true,
  })
end

local function show_problem(job, err)
  if job.buf and api.nvim_buf_is_valid(job.buf) and vim.bo[job.buf].buftype == "nofile" then
    pcall(api.nvim_buf_clear_namespace, job.buf, waiting, 0, -1)
    vim.bo[job.buf].modifiable = true
    api.nvim_buf_set_lines(job.buf, 0, -1, false, {
      "",
      "  Couldn't write this step: " .. tostring(err),
      "",
      "  ⇧↩ tries again.",
    })
    vim.bo[job.buf].modifiable = false
  else
    notify("Couldn't write this step: " .. tostring(err), vim.log.levels.WARN)
  end
end

--- The next step, written quietly ahead of time, so ⇧↩ opens it at once.
--- (Kept as a draft until then: ⇧↩ can still be steered elsewhere.)
function M.prefetch(course, index)
  local step = course and course.steps[index]
  if
    not step
    or step.file
    or step.draft
    or jobs[course.dir]
    or vim.g.dojo_learn_prefetch == false
    or require("dojo.ai").problem()
  then
    return
  end
  local job = { kind = "draft", index = index }
  jobs[course.dir] = job
  job.handle = tutor.write_step(course, index, {}, function(lesson, err)
    if jobs[course.dir] ~= job then
      return
    end
    jobs[course.dir] = nil
    local fresh = M.course_of(course.dir) or course
    if job.kind == "step" then
      -- They asked for it while it was being written: it opens now.
      if not lesson then
        course.problem = "Couldn't write this step:\n" .. tostring(err)
        save(fresh)
        refresh(course.dir)
        return show_problem(job, err)
      end
      finish_step(fresh, index, job.buf, job.win, lesson, false)
      refresh(course.dir)
      return M.prefetch(fresh, index + 1)
    end
    if lesson and fresh.steps[index] and not fresh.steps[index].file then
      fresh.steps[index].draft = lesson
      save(fresh)
    end
  end)
end

local function stop_draft(dir)
  local job = jobs[dir]
  if job and job.kind == "draft" then
    job.handle.stop()
    jobs[dir] = nil
  end
end

--- Write step `index` and open it. With `steer`, a new step goes in at
--- `index` toward what the learner asked for. With `opts.rewrite`, step
--- `index` is written again from scratch the way they asked ("simpler",
--- "another example"), in place.
---@param opts? { rewrite?: string }
function M.write(course, index, steer, opts)
  opts = opts or {}
  local running = jobs[course.dir]
  if running and running.kind == "draft" and running.index == index and not steer and not opts.rewrite then
    -- Already being written ahead: wait for that one, in view.
    running.kind = "step"
    local step = course.steps[index]
    running.buf, running.win = placeholder(course, index, step.title, step.gist or "")
    course.current = index
    save(course)
    keep_ticking()
    return refresh(course.dir)
  end
  stop_draft(course.dir)
  if jobs[course.dir] then
    return notify("Still writing step " .. ("%02d"):format(jobs[course.dir].index or 0) .. "…")
  end
  local problem = require("dojo.ai").problem()
  if problem then
    return notify(problem, vim.log.levels.WARN)
  end
  if steer then
    table.insert(course.steps, index, { title = "…", gist = steer, steer = steer })
  end
  if not course.steps[index] then
    table.insert(course.steps, index, { title = "…", gist = "", steer = "what comes next" })
  end
  local step = course.steps[index]
  if course.steps[index + 1] then
    course.steps[index + 1].draft = nil -- it was built on this step as it was
  end
  -- Written ahead already: it opens at once.
  if not steer and not opts.rewrite and type(step.draft) == "table" then
    local lesson = step.draft
    finish_step(course, index, nil, editor_window(), lesson, false)
    refresh(course.dir)
    return M.prefetch(course, index + 1)
  end
  course.current = index
  save(course)

  local job = { kind = opts.rewrite and "rewrite" or "step", index = index }
  if opts.rewrite then
    job.buf = api.nvim_get_current_buf()
    job.win = api.nvim_get_current_win()
    overlay(job.buf, ("Writing %02d again · %s…"):format(index, opts.rewrite))
  else
    job.buf, job.win = placeholder(course, index, steer or step.title, steer and "" or (step.gist or ""))
  end
  jobs[course.dir] = job
  keep_ticking()
  refresh(course.dir)
  job.handle = tutor.write_step(course, index, {
    steer = steer,
    rewrite = opts.rewrite,
    asks = step.asks,
  }, function(lesson, err)
    if jobs[course.dir] == job then
      jobs[course.dir] = nil
    end
    if opts.rewrite and api.nvim_buf_is_valid(job.buf) then
      pcall(api.nvim_buf_clear_namespace, job.buf, waiting, 0, -1)
    end
    if not lesson then
      if not opts.rewrite then
        course.problem = "Couldn't write this step:\n" .. tostring(err)
        save(course)
      end
      refresh(course.dir)
      return show_problem(job, err)
    end
    finish_step(course, index, not opts.rewrite and job.buf or nil, job.win, lesson, opts.rewrite ~= nil)
    refresh(course.dir)
    if steer then
      -- The rest of the path follows where they went, quietly.
      tutor.replan(course, index, function(plan)
        local fresh = M.course_of(course.dir)
        if plan and type(plan.steps) == "table" and #plan.steps > 0 and fresh then
          local keep = vim.list_slice(fresh.steps, 1, index)
          for _, s in ipairs(plan.steps) do
            if type(s.title) == "string" and s.title ~= "" then
              keep[#keep + 1] = { title = s.title, gist = s.gist or "" }
            end
          end
          -- Steps already written after this one stay, in front of the new plan.
          for i = index + 1, #fresh.steps do
            if fresh.steps[i].file then
              table.insert(keep, index + 1, fresh.steps[i])
            end
          end
          fresh.steps = keep
          save(fresh)
          refresh(fresh.dir)
          M.prefetch(fresh, index + 1)
        end
      end)
    else
      M.prefetch(course, index + 1)
    end
  end)
end

-- Planning --------------------------------------------------------------------

local function plan(course, after)
  stop_draft(course.dir)
  if jobs[course.dir] then
    return
  end
  local problem = require("dojo.ai").problem()
  if problem then
    course.problem = problem
    save(course)
    return refresh(course.dir)
  end
  course.problem = nil
  local job = { kind = "plan" }
  jobs[course.dir] = job
  keep_ticking()
  refresh(course.dir)
  job.handle = tutor.plan(course, function(result, err)
    if jobs[course.dir] == job then
      jobs[course.dir] = nil
    end
    if not result or not tutor.accept_plan(course, result) then
      course.problem = "Couldn't plan this course:\n" .. tostring(err or "the plan came back empty")
      save(course)
      return refresh(course.dir)
    end
    save(course)
    refresh(course.dir)
    if after then
      after(course)
    end
  end)
end

-- Opening -------------------------------------------------------------------------

--- Open step `index` of a course: its file if written, otherwise write it now.
function M.open_step(dir, index)
  local course = M.course_of(dir)
  if not course then
    return
  end
  if course.problem and #course.steps == 0 then
    return plan(course, function(c)
      M.write(c, 1)
    end)
  end
  if not index then
    return
  end
  local file = course_mod.path_of(course, index)
  if file and vim.uv.fs_stat(file) then
    local win = editor_window()
    api.nvim_set_current_win(win)
    vim.cmd.edit(vim.fn.fnameescape(file))
    course.current = index
    save(course)
    refresh(dir)
    return M.prefetch(course, index + 1)
  end
  local job = jobs[dir]
  if job and job.kind == "step" and job.index == index and job.buf and api.nvim_buf_is_valid(job.buf) then
    api.nvim_win_set_buf(editor_window(), job.buf)
    return
  end
  M.write(course, index)
end

--- In a course folder: the path on the left and the step you were on.
function M.resume(dir)
  local course = M.course_of(dir)
  if not course then
    return
  end
  path.show(dir)
  if M.busy(dir) then
    return refresh(dir)
  end
  if #course.steps == 0 then
    refresh(dir)
    return plan(course, function(c)
      M.write(c, 1)
    end)
  end
  local index = course_mod.next_index(course)
  local current = api.nvim_get_current_buf()
  local info = vim.b[current].dojo_learn
  if not (info and info.dir == dir) then
    M.open_step(dir, index)
  end
  refresh(dir)
end

--- Start learning a topic (or carry on, if there is a course on it already).
function M.start(topic, level)
  topic = vim.trim(topic or "")
  if topic == "" then
    return
  end
  local dir = course_mod.dir_for(topic)
  local existing = course_mod.is_course(dir)
  if not existing then
    courses[dir] = nil
    local course = course_mod.create(topic, level or "basics")
    courses[course.dir] = course
    dir = course.dir
  else
    dir = vim.uv.fs_realpath(dir) or dir
  end
  -- A course is a project of its own: the window becomes the course.
  -- project.open sees course.json and calls resume (lua/dojo/project.lua).
  require("dojo.project").open(dir)
end

--- ⇧↩: on to the next step. When it isn't written yet, you can say where to go.
function M.next()
  local buf = api.nvim_get_current_buf()
  local info = vim.b[buf].dojo_learn
  local dir = info and info.dir or path.dir() or course_mod.find(vim.fn.getcwd())
  local course = M.course_of(dir)
  if not course then
    return notify("⇧↩ moves through a lesson. ⌘K ⌘L starts one.")
  end
  if M.busy(dir) then
    return notify("Still writing…")
  end
  if #course.steps == 0 then
    return M.resume(dir)
  end
  if vim.bo[buf].modified and vim.bo[buf].buftype == "" then
    pcall(vim.cmd, "silent write")
  end
  local index = (info and info.index or course.current or 1)
  if course.problem and info and not course_mod.path_of(course, index) then
    return M.write(course, index) -- the step that failed to write: try again
  end
  local target = index + 1
  local after = course.steps[target]
  if after and after.file and vim.uv.fs_stat(course.dir .. "/" .. after.file) then
    return M.open_step(dir, target)
  end
  local prompt = after and ("Next: %02d · %s   ↩, or say where to go: "):format(target, after.title)
    or "That was the last step. Where to next? "
  vim.ui.input({ prompt = prompt }, function(answer)
    if answer == nil then
      return
    end
    answer = vim.trim(answer)
    if answer == "" then
      if after then
        return M.write(course, target)
      end
      return M.write(course, target, "the next thing worth learning, building on this")
    end
    M.write(course, target, answer)
  end)
end

--- Write a step again, from scratch, the way the learner asked.
function M.rewrite(dir, index, request)
  local course = M.course_of(dir)
  if not course or not course.steps[index] then
    return
  end
  local buf = api.nvim_get_current_buf()
  if vim.bo[buf].modified and vim.bo[buf].buftype == "" then
    pcall(vim.cmd, "silent write") -- what they had goes into the file, so undo can bring it back
  end
  M.write(course, index, nil, { rewrite = request ~= "" and request or "simpler, please" })
end

--- The question asks for the step itself to change, not for an answer about it.
function M.wants_rewrite(text)
  local t = (" " .. (text or ""):lower() .. " "):gsub("[%p]", " ")
  if t:find(" than ") then
    return false -- "why is this simpler than threads": a question
  end
  for _, pattern in ipairs({
    " simpl",
    " easier ",
    " rewrite",
    " redo ",
    " re do ",
    " start over",
    " shorter",
    " less text",
    " less words",
    " fewer words",
    " too long",
    " too much",
    " too wordy",
    " too complicated",
    " too complex",
    " too verbose",
    " verbose",
    " confus",
    " don t get",
    " dont get",
    " don t understand",
    " dont understand",
    " lost ",
    " another example",
    " different example",
    " other example",
    " another eg",
    " simple eg",
    " relatable",
    " more intuitive",
    " eli5",
    " like i m 5",
    " like im 5",
    " like i am 5",
    " like a kid",
    " like a child",
    " explain simpler",
    " explain it again",
    " explain again",
    " from scratch",
    " plainer",
    " clearer",
  }) do
    if t:find(pattern, 1, true) then
      return true
    end
  end
  return false
end

-- Running a step -------------------------------------------------------------

local function on_run(ev)
  local data = ev.data or {}
  local dir = course_mod.find(data.file)
  local course = M.course_of(dir)
  local index = course and course_mod.step_of(course, data.file)
  if not index then
    return
  end
  local output = table.concat(data.output or {}, "\n")
  local step = course.steps[index]
  step.output = output:sub(-2000)
  local passed = false
  for _, line in ipairs(data.output or {}) do
    if line:match("^%s*✓") then
      passed = true
    end
  end
  if passed and not step.passed then
    step.passed = true
  end
  save(course)
  refresh(dir)
  if passed then
    require("config.runner").note("✓  ⇧↩ next step")
  end
end

-- Setup ------------------------------------------------------------------------

function M.setup()
  look.setup()
  local group = api.nvim_create_augroup("DojoLearn", { clear = true })
  api.nvim_create_autocmd("BufReadPost", { group = group, callback = on_read })
  api.nvim_create_autocmd("User", { group = group, pattern = "DojoRunFinished", callback = on_run })
  -- The path follows the step in front of you.
  api.nvim_create_autocmd("BufEnter", {
    group = group,
    callback = function(ev)
      local info = vim.b[ev.buf].dojo_learn
      if info and path.dir() == info.dir then
        local course = M.course_of(info.dir)
        if course and course.current ~= info.index and not M.busy(info.dir) then
          course.current = info.index
          save(course)
        end
        refresh(info.dir)
      end
    end,
  })
  -- A course changed on disk (another window, a git checkout): read it again.
  api.nvim_create_autocmd("DirChanged", {
    group = group,
    callback = function()
      for dir in pairs(courses) do
        if not M.busy(dir) then
          stop_draft(dir)
          courses[dir] = nil
        end
      end
      if path.is_open() and path.dir() ~= course_mod.find(vim.fn.getcwd()) then
        path.hide()
      end
    end,
  })
end

--- ⌘K ⌘L: the Learn sheet.
function M.home(text)
  require("dojo.learn.home").open({ text = text })
end

--- For tests.
function M._jobs()
  return jobs
end

function M._forget()
  courses = {}
end

return M

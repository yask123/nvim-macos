-- What the tutor is asked, and how. Three conversations with Claude, each
-- answered in a fixed shape (JSON), never free text:
--   plan   the path: 5–8 steps, each one idea, said as a claim;
--   step   one step: the idea in a line or two, a figure that shows it, and
--          the program (a tiny example, then one small thing to type);
--   ask    an answer to a question: a line or three, a figure when it helps.
-- Claude says what to show; the editor lays it out and draws the figures
-- (figure.lua), so every page has the same calm shape and nothing sprawls.

local M = {}

local ai = require("dojo.ai")
local course_mod = require("dojo.learn.course")
local figure = require("dojo.learn.figure")

M.models = {
  plan = "opus",
  step = "opus",
  ask = "opus",
}

local function model(kind)
  return (vim.g.dojo_learn_models or {})[kind] or M.models[kind]
end

local function str(value)
  return type(value) == "string" and vim.trim(value) or ""
end

-- The plan -------------------------------------------------------------------

M.plan_system = [[
You plan a short course that a tutor teaches one small step at a time inside a code editor. Each step teaches one idea: a line or two, a picture, a tiny runnable example, then one small thing for the learner to type.

Plan the path so the learner builds the right mental model, one piece at a time. Step 1 gives the core picture everything else hangs on. Each step adds exactly one idea to the ones before. The last step uses them together on something real but small.

Fields:
- title: the course, at most 5 words, plain ("asyncio in Python", "Two pointers").
- language: the language the steps are written in; Python unless the subject belongs to another language or the learner asked for one.
- about: what they'll be able to do at the end, at most 12 words.
- steps: 5 to 8 steps, in teaching order. title: the step's idea said as a short claim, at most 5 words ("Waits add up", "await hands over the turn", "gather runs them together"), never a topic name ("Introduction to await", "Advanced tasks"). gist: what they will see happen when they run it, at most 10 words.

Pitch it at the learner's level: no step on what they already know. For interview preparation, every step is one pattern, in the order interviews use them, with a problem to solve against tests.
]]

M.plan_schema = {
  type = "object",
  additionalProperties = false,
  required = { "title", "language", "about", "steps" },
  properties = {
    title = { type = "string" },
    language = { type = "string", enum = vim.tbl_keys(course_mod.languages) },
    about = { type = "string" },
    steps = {
      type = "array",
      items = {
        type = "object",
        additionalProperties = false,
        required = { "title", "gist" },
        properties = { title = { type = "string" }, gist = { type = "string" } },
      },
    },
  },
}

table.sort(M.plan_schema.properties.language.enum)

function M.plan_prompt(course)
  return ("What they want to learn: %s\nTheir level: %s\n"):format(course.topic, course_mod.level(course.level).says)
end

--- Clean a plan from Claude into steps the course can use.
function M.accept_plan(course, plan)
  if type(plan) ~= "table" or type(plan.steps) ~= "table" then
    return false
  end
  local steps = {}
  for _, step in ipairs(plan.steps) do
    if type(step) == "table" and str(step.title) ~= "" and #steps < 12 then
      steps[#steps + 1] = { title = str(step.title), gist = str(step.gist) }
    end
  end
  if #steps == 0 then
    return false
  end
  course.title = str(plan.title) ~= "" and str(plan.title) or course.topic
  course.language = course_mod.languages[plan.language] and plan.language or "python"
  course.about = str(plan.about)
  course.steps = steps
  course.current = 1
  return true
end

function M.plan(course, callback)
  return ai.json({
    system = M.plan_system,
    prompt = M.plan_prompt(course),
    schema = M.plan_schema,
    model = model("plan"),
  }, callback)
end

-- Steering: after the learner says where to go, the rest of the path follows.
M.replan_schema = {
  type = "object",
  additionalProperties = false,
  required = { "steps" },
  properties = { steps = M.plan_schema.properties.steps },
}

function M.replan(course, after, callback)
  local lines = {
    ("Course: %s (%s). The learner is %s."):format(course.title, course.about, course_mod.level(course.level).says),
    "",
    "Steps they have so far:",
  }
  for index = 1, after do
    local step = course.steps[index]
    lines[#lines + 1] = ("%02d · %s — %s"):format(index, step.title, step.gist or "")
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "The rest of the path as it was planned:"
  for index = after + 1, #course.steps do
    local step = course.steps[index]
    lines[#lines + 1] = ("· %s — %s"):format(step.title, step.gist or "")
  end
  local steer = course.steps[after] and course.steps[after].steer
  if steer then
    lines[#lines + 1] = ""
    lines[#lines + 1] = ("Their last step went where they asked: “%s”."):format(steer)
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] =
    "Plan the rest of the path from here: 2 to 7 steps, keeping the planned ones that still make sense, in the order that now teaches best."
  return ai.json({
    system = M.plan_system,
    prompt = table.concat(lines, "\n"),
    schema = M.replan_schema,
    model = model("plan"),
  }, callback)
end

-- Figures, as Claude describes them -------------------------------------------

-- JSON text, not a Lua table, so the fields keep this order.
M.figure_schema = [[
{"type":"object","additionalProperties":false,"required":["kind"],"properties":{
"kind":{"type":"string","enum":["timeline","array","flow","tree","stack","grid"]},
"title":{"type":"string"},
"unit":{"type":"string"},
"lanes":{"type":"array","items":{"type":"object","additionalProperties":false,"required":["label","bars"],"properties":{
  "label":{"type":"string"},
  "bars":{"type":"array","items":{"type":"object","additionalProperties":false,"required":["from","to","state"],"properties":{
    "from":{"type":"number"},"to":{"type":"number"},"state":{"type":"string","enum":["work","wait"]},"text":{"type":"string"}}}},
  "note":{"type":"string"}}}},
"marks":{"type":"array","items":{"type":"object","additionalProperties":false,"required":["at","label"],"properties":{"at":{"type":"number"},"label":{"type":"string"}}}},
"cells":{"type":"array","items":{"type":"string"}},
"pointers":{"type":"array","items":{"type":"object","additionalProperties":false,"required":["at","label"],"properties":{"at":{"type":"integer"},"label":{"type":"string"}}}},
"spans":{"type":"array","items":{"type":"object","additionalProperties":false,"required":["from","to","label"],"properties":{"from":{"type":"integer"},"to":{"type":"integer"},"label":{"type":"string"}}}},
"indexed":{"type":"boolean"},
"nodes":{"type":"array","items":{"type":"string"}},
"edges":{"type":"array","items":{"type":"string"}},
"hot":{"type":"array","items":{"type":"integer"}},
"tree":{"type":"array","items":{"type":"object","additionalProperties":false,"required":["label","depth"],"properties":{"label":{"type":"string"},"depth":{"type":"integer"},"note":{"type":"string"}}}},
"items":{"type":"array","items":{"type":"object","additionalProperties":false,"required":["label"],"properties":{"label":{"type":"string"},"note":{"type":"string"}}}},
"columns":{"type":"array","items":{"type":"string"}},
"rows":{"type":"array","items":{"type":"object","additionalProperties":false,"required":["label","cells"],"properties":{"label":{"type":"string"},"cells":{"type":"array","items":{"type":"string"}}}}},
"lit":{"type":"array","items":{"type":"object","additionalProperties":false,"required":["row","col"],"properties":{"row":{"type":"integer"},"col":{"type":"integer"}}}},
"caption":{"type":"string"}}}]]

M.figure_guide = [[
Figures. Pick the kind that shows the idea; fill only that kind's fields. Labels are short (at most 12 characters) and use the code's own names.
- timeline: what happens over time. unit ("s", "ms", "min"). lanes, at most 4: {label, bars, note}. A bar {from, to, state, text}: state "work" (busy computing) or "wait" (sleeping, waiting on the network or a disk); text, optional, a word written on the bar. note: shown where the lane ends ("1s", "done"). marks: moments {at, label} ("await"). caption: one short line under it ("total 3s").
- array: a list. cells (at most 10, each at most 4 characters). pointers {at, label} (indices from 0), spans {from, to, label} (a bracket over cells), hot (indices to light up), indexed (show indices, only when they matter).
- flow: what leads to what, left to right. nodes (at most 4, each at most 12 characters), edges (a label of at most 8 characters for each arrow between nodes, "" for none), hot (nodes to light up).
- tree: what contains or calls what. tree: [{label, depth, note}] in order, the root at depth 0; note marks a node ("again", "cached").
- stack: frames or layers, top first. items [{label, note}].
- grid: a table. columns (headers), rows [{label, cells}], lit [{row, col}] (cells to light up, from 0).
Two figures only for a before/after that is the point (then give each a title, at most 20 characters); timelines side by side share one time scale.]]

-- A step ---------------------------------------------------------------------

M.step_schema = ([[
{"type":"object","additionalProperties":false,"required":["aim","title","idea","figures","code"],"properties":{
"aim":{"type":"string"},
"title":{"type":"string"},
"idea":{"type":"array","items":{"type":"string"}},
"figures":{"type":"array","items":%s},
"code":{"type":"string"}}}]]):format(M.figure_schema)

-- What a good step looks like, for size and tone (not subject).
M.example_step = [[
{"aim":"A dict finds a value by its key in one step, however big it is.",
"title":"A dict jumps to the key",
"idea":["A list checks items one by one until it finds yours.","A dict jumps straight to the key: one step, any size."],
"figures":[{"kind":"flow","nodes":["\"ana\"","hash","slot 3","42"],"edges":["","","read"],"hot":[3]}],
"code":"ages = {\"ana\": 42, \"bo\": 7}\nprint(ages[\"ana\"])          # 42, one step\n\n# ── your turn ──\n# Count how often each word appears.\nwords = [\"tea\", \"jam\", \"tea\"]\ncounts = {}  # TODO\n\n# ── check ──\nok = counts == {\"tea\": 2, \"jam\": 1}\nprint(\"✓ counted with a dict\" if ok else f\"… not yet: got {counts}\")"}]]

function M.step_system(course)
  local language = course_mod.language(course)
  local c = language.comment
  local text = ([[
You write one step of a course that teaches inside a code editor. The learner reads the step, runs it (⌘R, with %s), then types one small change. A step teaches ONE idea so that it clicks in about ten seconds of reading. Less on the page is better, as long as the idea lands.

You give the parts; the editor lays them out and draws the figures from your description. You never draw.

Teach like the best teacher you know:
- aim: first, for yourself (the learner never sees it): the one thing that must click in this step, the mental model, in one sentence. Everything else serves it.
- title: that idea as a short claim, at most 5 words ("Waits add up", "await hands over the turn").
- idea: the same thing said to the learner, plainly and concretely: 1 or 2 lines, each at most 60 characters. Numbers over adjectives ("Three 1-second waits in a row take 3 seconds", not "blocking is slow"). Names from the code in `backticks`. No jargon unless this step teaches it, and then the line says what it means.
- figures: the picture of that same idea, labelled with the code's own names, so a glance at it explains the step. Usually one.
- code: the %s program under the idea and the figure. It runs as it is, in under a second, with no input. In this order:
  1. The worked example: at most 10 lines. The smallest real code where the idea happens, printing the proof (the times, the result, the order) with the figure's names. A real use of the subject, kept tiny (pages fetched with a 0.1 s sleep standing in for the network), never a made-up story.
  2. The comment line `%s ── your turn ──`, then ONE comment line of at most 60 characters asking for a small change that uses the idea, then the code they change, with a TODO where they type. 1 to 4 lines to type. Never copy-typing, never a quiz.
  3. The comment line `%s ── check ──`, then at most 6 lines that print a line starting "✓ " and a few words when it's right, or "… not yet: " and what's off. It never gives the answer away. Running the file untouched must not crash.
  At most 3 other comments, each at the end of a line, at most 30 characters, only where the eye needs pointing.

Never: a greeting, praise, "let's", a recap, fun facts, history, look-aheads, a second example, warnings, filler ("simply", "just", "basically", "note that").
Code is correct and idiomatic: never show a habit a later step will warn against (no time.sleep inside async code).
Build on the steps before: keep their names and example world where it helps. Never mention an earlier step's unfinished task.

%s

A good step, for size and tone only. Never reuse its subject, names, figure or task:
%s]]):format(language.runs, language.name, c, c, M.figure_guide, M.example_step)
  if course.level == "new" then
    text = text
      .. "\n\nThis learner is new to the subject: start from what they can picture, and keep each step to the smallest idea that moves them on.\n"
  elseif course.level == "basics" then
    text = text .. "\n\nThis learner knows the basics: skip what's obvious, but keep the examples just as small.\n"
  elseif course.level == "interview" then
    text = text
      .. [[


This learner is preparing for coding interviews. Each step is one pattern. The figure shows the pointers or the structure on a small input (5 to 8 items) at the moment that matters. The worked example solves a small problem with the pattern and ends with a comment giving time and space ("O(n) time, O(1) space"). The your-turn is a real interview problem in one line, with a function stub; the check runs it on 4 to 6 cases, edge cases included, and names the case that failed.
]]
  end
  return text
end

local function clip(text, limit)
  if #text <= limit then
    return text
  end
  return text:sub(1, limit) .. "\n… (cut)"
end

local function read_file(path)
  local ok, lines = pcall(vim.fn.readfile, path)
  return ok and table.concat(lines, "\n") or nil
end

---@param opts { steer?: string, rewrite?: string, asks?: table }
function M.step_prompt(course, index, opts)
  opts = opts or {}
  local lines = {
    ("Course: %s. %s"):format(course.title, course.about or ""),
    ("The learner is %s."):format(course_mod.level(course.level).says),
    "",
    "The path:",
  }
  for i, step in ipairs(course.steps) do
    local mark = ""
    if i == index then
      mark = "  ← write this one"
    elseif step.passed then
      mark = "  (done, check passed)"
    elseif step.file then
      mark = "  (written)"
    end
    local title = (i == index and opts.steer) and "(their choice, below)" or step.title
    local gist = (i == index and not opts.steer and str(step.gist) ~= "") and (" — " .. step.gist) or ""
    lines[#lines + 1] = ("%02d · %s%s%s"):format(i, title, gist, mark)
  end
  local previous = course.steps[index - 1]
  local text = previous and course_mod.path_of(course, index - 1) and read_file(course_mod.path_of(course, index - 1))
  if text and not opts.rewrite then
    lines[#lines + 1] = ""
    lines[#lines + 1] = ("Their step %02d, as they left it:"):format(index - 1)
    lines[#lines + 1] = clip(text, 6000)
    lines[#lines + 1] = ""
    if previous.output and previous.output ~= "" then
      lines[#lines + 1] = "What it printed the last time they ran it:"
      lines[#lines + 1] = clip(previous.output, 1200)
    else
      lines[#lines + 1] = "They haven't run it."
    end
  end
  if opts.steer then
    lines[#lines + 1] = ""
    lines[#lines + 1] = ("For this step they asked to go here: “%s”. Write that step, with a title of its own."):format(
      opts.steer
    )
  end
  local current = opts.rewrite and course_mod.path_of(course, index) and read_file(course_mod.path_of(course, index))
  if current then
    lines[#lines + 1] = ""
    lines[#lines + 1] = ("This is step %02d as it is now:"):format(index)
    lines[#lines + 1] = clip(current, 6000)
    local asks = opts.asks or {}
    if #asks > 0 then
      lines[#lines + 1] = ""
      lines[#lines + 1] = "What they asked about it:"
      for _, ask in ipairs(asks) do
        lines[#lines + 1] = "- " .. ask.question
      end
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = (
      "It didn't click. They asked: “%s”. Write step %02d again from scratch: the same idea, done the way "
      .. "they asked, with a plainer example and less to read. Don't mention the old version."
    ):format(opts.rewrite, index)
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = ("Write step %02d now."):format(index)
  return table.concat(lines, "\n")
end

--- A step from Claude, cleaned: nil and a reason if it can't be used.
function M.accept_step(lesson)
  if type(lesson) ~= "table" then
    return nil, "the step came back empty"
  end
  local clean = { title = str(lesson.title), idea = {}, figures = {}, code = "" }
  clean.title = clean.title:gsub("^%d+%s*[·%.:%-]?%s*", "")
  if clean.title == "" then
    return nil, "the step came back without a title"
  end
  for _, line in ipairs(type(lesson.idea) == "table" and lesson.idea or { lesson.idea }) do
    if str(line) ~= "" and #clean.idea < 3 then
      clean.idea[#clean.idea + 1] = str(line)
    end
  end
  for _, fig in ipairs(type(lesson.figures) == "table" and lesson.figures or {}) do
    if type(fig) == "table" and fig.kind and #clean.figures < 2 then
      clean.figures[#clean.figures + 1] = fig
    end
  end
  clean.code = type(lesson.code) == "string" and lesson.code or ""
  if vim.trim(clean.code) == "" then
    return nil, "the step came back without its code"
  end
  return clean
end

--- Code as it goes in the file: no fences, no tabs gone wild, the two
--- section rules drawn the same way every time.
function M.tidy_code(code, comment)
  local lines = vim.split((code or ""):gsub("\r", ""), "\n", { plain = true })
  while #lines > 0 and vim.trim(lines[1]) == "" do
    table.remove(lines, 1)
  end
  if lines[1] and lines[1]:match("^%s*```") then
    table.remove(lines, 1)
  end
  while #lines > 0 and vim.trim(lines[#lines]) == "" do
    table.remove(lines)
  end
  if lines[#lines] and lines[#lines]:match("^%s*```%s*$") then
    table.remove(lines)
  end
  local leader = vim.pesc(comment)
  for i, line in ipairs(lines) do
    line = line:gsub("%s+$", "")
    local indent, body = line:match("^(%s*)" .. leader .. "%s*(.*)$")
    if body and body:find("─", 1, true) then
      local name = body:gsub("─", ""):gsub("^%s+", ""):gsub("%s+$", "")
      if name == "your turn" or name == "check" then
        line = indent .. comment .. " ── " .. name .. " " .. string.rep("─", math.max(3, 36 - #name))
      end
    end
    lines[i] = line
  end
  return lines
end

local function wrap(text, width)
  local out, line = {}, ""
  for word in text:gmatch("%S+") do
    if line ~= "" and vim.fn.strdisplaywidth(((line .. " " .. word):gsub("`", ""))) > width then
      out[#out + 1] = line
      line = word
    else
      line = line == "" and word or (line .. " " .. word)
    end
  end
  if line ~= "" then
    out[#out + 1] = line
  end
  return out
end
M.wrap = wrap

--- The file for a step: its lines, and the colours of its figure lines
--- (a map from a line's text to its marks: { start, end, group }).
function M.assemble(course, index, lesson)
  local c = course_mod.language(course).comment
  local lines, marks = {}, {}
  local function add(text)
    lines[#lines + 1] = text
  end
  add(("%s %02d · %s"):format(c, index, lesson.title))
  add(c)
  for _, idea in ipairs(lesson.idea or {}) do
    for _, line in ipairs(wrap(idea, 66)) do
      add(c .. " " .. line)
    end
  end
  local fig_lines, fig_marks = figure.render(lesson.figures or {}, figure.WIDTH)
  if #fig_lines > 0 then
    add(c)
    local base = #lines
    local prefix = c .. "   "
    for _, line in ipairs(fig_lines) do
      add(line == "" and c or (prefix .. line))
    end
    for _, m in ipairs(fig_marks) do
      local text = lines[base + m[1] + 1]
      marks[text] = marks[text] or {}
      table.insert(marks[text], { m[2] + #prefix, m[3] + #prefix, m[4] })
    end
  end
  if lesson.code then
    add("")
    vim.list_extend(lines, M.tidy_code(lesson.code, c))
  end
  return lines, marks
end

function M.write_step(course, index, opts, callback)
  return ai.json({
    system = M.step_system(course),
    prompt = M.step_prompt(course, index, opts),
    schema = M.step_schema,
    model = model("step"),
  }, function(value, err)
    if not value then
      return callback(nil, err)
    end
    local lesson, problem = M.accept_step(value)
    callback(lesson, problem)
  end)
end

--- The title in a step's first line ("# 03 · await, step by step" → "await, step by step").
function M.title_of(line)
  local rest = (line or ""):match("^%s*[#/%-%*;]+%s*%d+%s*(.-)%s*$")
  if not rest then
    return nil
  end
  -- The separator: "·" (two bytes, so not in a character class), ".", ":" or "-".
  rest = rest:gsub("^·%s*", ""):gsub("^[%.:%-]%s*", "")
  return rest ~= "" and rest or nil
end

-- Asking -----------------------------------------------------------------------

M.ask_schema = ([[
{"type":"object","additionalProperties":false,"required":["answer","figures"],"properties":{
"answer":{"type":"array","items":{"type":"string"}},
"figures":{"type":"array","items":%s},
"code":{"type":"string"}}}]]):format(M.figure_schema)

M.ask_system = ([[
You answer a learner's question about the code in front of them, inside their code editor, the way a great tutor would: so that it clicks, in as few words as that takes.

- answer: 1 to 3 lines, each at most 60 characters. Line 1 answers the question itself, directly. Add a line only if it is needed for it to click. Plain words; names from the code in `backticks`; the code's own values over adjectives.
- figures: when the question is how, why or what happens, one small figure that shows it, labelled with the code's names. Otherwise none.
- code: at most 3 lines, only when a line of code says it better than words. Otherwise leave it out.

If the question shows a misunderstanding, line 1 fixes that misunderstanding. If they ask again about the same thing, it didn't click: try another angle and a different figure, never the same words. For a hint toward their turn: the smallest nudge that gets them moving, never the solution.

Never: a greeting, praise of the question, restating it, a recap, hedging, filler ("simply", "just", "basically", "note that").

%s]]):format(M.figure_guide)

---@param ctx { question: string, file: string, filetype: string, code: string, selected?: boolean, course?: table, step?: integer, asks?: table }
function M.ask_prompt(ctx)
  local lines = {}
  if ctx.course then
    local step = ctx.step and ctx.course.steps[ctx.step]
    lines[#lines + 1] = ("They are learning %s (%s)%s."):format(
      ctx.course.title,
      course_mod.level(ctx.course.level).says,
      step and (", on step " .. ("%02d · %s"):format(ctx.step, step.title)) or ""
    )
    if step and step.output and step.output ~= "" then
      lines[#lines + 1] = "The last time they ran it, it printed:"
      lines[#lines + 1] = clip(step.output, 1200)
    end
  end
  lines[#lines + 1] = ("File: %s (%s)"):format(
    ctx.file ~= "" and ctx.file or "untitled",
    ctx.filetype ~= "" and ctx.filetype or "text"
  )
  lines[#lines + 1] = ctx.selected and "The code they selected:"
    or "The code around their cursor (the line they are on is marked ▶):"
  lines[#lines + 1] = clip(ctx.code, 9000)
  local asks = ctx.asks or {}
  if #asks > 0 then
    lines[#lines + 1] = ""
    lines[#lines + 1] = "What they asked before, and your answers:"
    for _, ask in ipairs(asks) do
      lines[#lines + 1] = "Q: " .. ask.question
      lines[#lines + 1] = "A: " .. table.concat(ask.answer or {}, " ")
    end
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "Their question: " .. ctx.question
  return table.concat(lines, "\n")
end

--- An answer, cleaned: { answer = { lines }, figures = {…}, code = { lines } }.
function M.accept_answer(value)
  if type(value) ~= "table" then
    return nil, "no answer"
  end
  local answer = { answer = {}, figures = {}, code = {} }
  for _, line in ipairs(type(value.answer) == "table" and value.answer or { value.answer }) do
    if str(line) ~= "" and #answer.answer < 4 then
      answer.answer[#answer.answer + 1] = str(line)
    end
  end
  for _, fig in ipairs(type(value.figures) == "table" and value.figures or {}) do
    if type(fig) == "table" and fig.kind and #answer.figures < 2 then
      answer.figures[#answer.figures + 1] = fig
    end
  end
  if type(value.code) == "string" and vim.trim(value.code) ~= "" then
    for _, line in ipairs(M.tidy_code(value.code, "#")) do
      if #answer.code < 4 then
        answer.code[#answer.code + 1] = line
      end
    end
  end
  if #answer.answer == 0 then
    return nil, "the answer came back empty"
  end
  return answer
end

function M.ask(ctx, callback)
  return ai.json({
    system = M.ask_system,
    prompt = M.ask_prompt(ctx),
    schema = M.ask_schema,
    model = model("ask"),
  }, function(value, err)
    if not value then
      return callback(nil, err)
    end
    callback(M.accept_answer(value))
  end)
end

return M

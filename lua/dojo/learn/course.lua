-- A course is a folder: ~/Learn/<topic>/, holding course.json (the path and
-- where you are on it) and one source file per step (01_event_loop.py, …).
-- Plain files: run them, change them, keep them in git, open the folder in
-- any editor.

local M = {}

M.VERSION = 1

M.languages = {
  python = { ext = "py", comment = "#", name = "Python", runs = "python3 (3.12 or newer)" },
  javascript = { ext = "js", comment = "//", name = "JavaScript", runs = "node" },
  typescript = { ext = "ts", comment = "//", name = "TypeScript", runs = "tsx" },
  ruby = { ext = "rb", comment = "#", name = "Ruby", runs = "ruby" },
  go = { ext = "go", comment = "//", name = "Go", runs = "go run (package main)" },
  rust = { ext = "rs", comment = "//", name = "Rust", runs = "rustc on this one file" },
  swift = { ext = "swift", comment = "//", name = "Swift", runs = "swift on this one file" },
  c = { ext = "c", comment = "//", name = "C", runs = "cc -std=c17" },
  cpp = { ext = "cpp", comment = "//", name = "C++", runs = "c++ -std=c++20" },
  java = { ext = "java", comment = "//", name = "Java", runs = "java on this one file (single-file source)" },
  shell = { ext = "sh", comment = "#", name = "Shell", runs = "bash" },
}

M.levels = {
  { id = "new", label = "New to it", says = "new to this subject" },
  { id = "basics", label = "Know the basics", says = "knows the basics and wants to go further" },
  { id = "interview", label = "Preparing for interviews", says = "preparing for coding interviews" },
}

function M.level(id)
  for _, level in ipairs(M.levels) do
    if level.id == id then
      return level
    end
  end
  return M.levels[2]
end

function M.language(course)
  return M.languages[course.language or "python"] or M.languages.python
end

--- Where courses live: ~/Learn, unless vim.g.dojo_learn_dir (or
--- $DOJO_LEARN_DIR) says otherwise.
function M.root()
  local dir = vim.g.dojo_learn_dir or vim.env.DOJO_LEARN_DIR
  return (dir and dir ~= "") and dir or (vim.env.HOME .. "/Learn")
end

--- "asyncio in Python!" → "asyncio-in-python"
function M.slug(text, limit)
  local slug = (text or ""):lower():gsub("[^%w]+", "-"):gsub("^%-+", ""):gsub("%-+$", "")
  slug = slug:sub(1, limit or 40):gsub("%-+$", "")
  return slug ~= "" and slug or "course"
end

function M.dir_for(topic)
  return M.root() .. "/" .. M.slug(topic)
end

local function file_of(dir)
  return dir .. "/course.json"
end

function M.is_course(dir)
  return dir ~= nil and vim.uv.fs_stat(file_of(dir)) ~= nil
end

--- The course a path belongs to (the folder itself, or a file in it).
function M.find(path)
  if not path or path == "" then
    return nil
  end
  local dir = vim.fn.isdirectory(path) == 1 and path or vim.fs.dirname(path)
  dir = vim.uv.fs_realpath(dir) or dir
  return M.is_course(dir) and dir or nil
end

function M.load(dir)
  local ok, lines = pcall(vim.fn.readfile, file_of(dir))
  if not ok then
    return nil
  end
  local decoded, course = pcall(vim.json.decode, table.concat(lines, "\n"))
  if not decoded or type(course) ~= "table" then
    return nil
  end
  course.dir = vim.uv.fs_realpath(dir) or dir
  course.steps = type(course.steps) == "table" and course.steps or {}
  course.current = tonumber(course.current) or 1
  return course
end

function M.save(course)
  course.updated = os.time()
  local copy = vim.deepcopy(course)
  copy.dir = nil
  vim.fn.mkdir(course.dir, "p")
  local text = vim.json.encode(copy)
  pcall(vim.fn.writefile, { text }, file_of(course.dir))
end

--- A new course for a topic, written to disk (the path comes later).
function M.create(topic, level)
  local dir = M.dir_for(topic)
  vim.fn.mkdir(dir, "p")
  local course = {
    version = M.VERSION,
    topic = topic,
    title = topic,
    level = level,
    language = "python",
    about = "",
    steps = {},
    current = 1,
    created = os.time(),
    dir = vim.uv.fs_realpath(dir) or dir,
  }
  M.save(course)
  return course
end

--- Every course, most recently used first.
function M.list()
  local root = M.root()
  local courses = {}
  local handle = vim.uv.fs_scandir(root)
  while handle do
    local name, kind = vim.uv.fs_scandir_next(handle)
    if not name then
      break
    end
    if kind == "directory" or kind == "link" then
      local course = M.load(root .. "/" .. name)
      if course then
        courses[#courses + 1] = course
      end
    end
  end
  table.sort(courses, function(a, b)
    return (a.updated or 0) > (b.updated or 0)
  end)
  return courses
end

--- "02_coroutines-are-paused.py"
function M.file_name(course, index, title)
  return ("%02d_%s.%s"):format(index, M.slug(title, 28):gsub("%-", "_"), M.language(course).ext)
end

function M.path_of(course, index)
  local step = course.steps[index]
  return step and step.file and (course.dir .. "/" .. step.file) or nil
end

--- The step a file is, if any.
function M.step_of(course, path)
  local name = vim.fs.basename(path or "")
  for index, step in ipairs(course.steps) do
    if step.file == name then
      return index
    end
  end
  return nil
end

function M.progress(course)
  local passed, written = 0, 0
  for _, step in ipairs(course.steps) do
    if step.passed then
      passed = passed + 1
    end
    if step.file then
      written = written + 1
    end
  end
  return passed, written, #course.steps
end

--- The step to go on with: the first one not yet passed after the last one
--- you were on, else the one you were on.
function M.next_index(course)
  return math.max(1, math.min(course.current or 1, #course.steps))
end

return M

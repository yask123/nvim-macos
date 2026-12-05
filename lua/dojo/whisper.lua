-- Ambient Vim osmosis: zero popups, zero nagging.
--
-- 1. When you use a Mac shortcut that has a clean Vim equivalent (e.g. ⌘/ → gcc,
--    ⌘⇧K → dd, ⌘P → Space Space), the status bar quietly whispers the Vim way
--    for a few seconds and fades back to silence.
-- 2. As you start using Vim motions natively, Code notices and stops whispering
--    the ones you already know — your status bar grows quieter as you level up.
-- 3. While you wait mid-operator (`d…`, `c…`, `y…`) or mid-chord (`⌘K…`), a
--    three-word calm cue reminds you what finishes it.
--
-- Toggle anytime with ⌘K H or Settings (⌘,).

local M = {}

local api = vim.api
local uv = vim.uv
local ns = api.nvim_create_namespace("dojo_whisper")

M.file = vim.fn.stdpath("state") .. "/dojo-mastery.json"
M.duration_ms = 4500
M.graduate_after = 3 -- native uses before Code stops whispering that one

local current ---@type { text: string, kind: "hint"|"pending"|"celebrate", expires: integer }?
local timer ---@type uv.uv_timer_t?
local mastery ---@type table<string, integer>?
local last_keys = "" -- tiny rolling ring for detecting native Vim combos

-- Mac chord → quiet Vim hint (kept crisp and readable).
M.pairs = {
  ["<D-p>"] = { mac = "⌘P", vim = "Space Space", skill = "find_file" },
  ["<D-P>"] = { mac = "⌘⇧P", vim = "Space :", skill = "palette" },
  ["<D-S-p>"] = { mac = "⌘⇧P", vim = "Space :", skill = "palette" },
  ["<D-b>"] = { mac = "⌘B", vim = "Space e", skill = "explorer" },
  ["<D-f>"] = { mac = "⌘F", vim = "/", skill = "search" },
  ["<D-F>"] = { mac = "⌘⇧F", vim = "Space /", skill = "grep" },
  ["<D-S-f>"] = { mac = "⌘⇧F", vim = "Space /", skill = "grep" },
  ["<D-/>"] = { mac = "⌘/", vim = "gcc", skill = "comment" },
  ["<D-K>"] = { mac = "⌘⇧K", vim = "dd", skill = "delete_line" },
  ["<D-S-k>"] = { mac = "⌘⇧K", vim = "dd", skill = "delete_line" },
  ["<D-CR>"] = { mac = "⌘↩", vim = "o", skill = "open_below" },
  ["<D-S-CR>"] = { mac = "⌘⇧↩", vim = "O", skill = "open_above" },
  ["<D-]>"] = { mac = "⌘]", vim = ">>", skill = "indent" },
  ["<D-[>"] = { mac = "⌘[", vim = "<<", skill = "outdent" },
  ["<D-z>"] = { mac = "⌘Z", vim = "u", skill = "undo" },
  ["<D-Z>"] = { mac = "⌘⇧Z", vim = "Ctrl-r", skill = "redo" },
  ["<D-S-z>"] = { mac = "⌘⇧Z", vim = "Ctrl-r", skill = "redo" },
  ["<D-d>"] = { mac = "⌘D", vim = "Ctrl-n", skill = "multicursor" },
  ["<D-l>"] = { mac = "⌘L", vim = "V", skill = "visual_line" },
  ["<D-s>"] = { mac = "⌘S", vim = ":w", skill = "save" },
  ["<D-w>"] = { mac = "⌘W", vim = "Space b d", skill = "close" },
  ["<F12>"] = { mac = "F12", vim = "gd", skill = "definition" },
  ["<S-F12>"] = { mac = "⇧F12", vim = "gr", skill = "references" },
  ["<F2>"] = { mac = "F2", vim = "Space c r", skill = "rename" },
  ["<D-.>"] = { mac = "⌘.", vim = "Space c a", skill = "code_action" },
  ["<D-r>"] = { mac = "⌘R", vim = "Space r r", skill = "run" },
}

-- Quiet cue while Vim waits for the rest of an operator.
local operator_cues = {
  d = 'delete…  w word · d line · i" quotes',
  c = 'change…  iw word · i" quotes · $ end',
  y = "copy…  y line · iw word · ap block",
  g = "go…  g top · d def · r refs · cc comment",
  z = "fold…  a toggle · z centre · M overview",
}

local function load_mastery()
  if mastery then
    return mastery
  end
  mastery = {}
  local ok, lines = pcall(vim.fn.readfile, M.file)
  if ok then
    local decoded, data = pcall(vim.json.decode, table.concat(lines, "\n"))
    if decoded and type(data) == "table" then
      mastery = data
    end
  end
  return mastery
end

local function save_mastery()
  if not mastery then
    return
  end
  vim.fn.mkdir(vim.fs.dirname(M.file), "p")
  pcall(vim.fn.writefile, { vim.json.encode(mastery) }, M.file)
end

function M.enabled()
  return require("dojo.settings").get("vim_hints", true) ~= false
end

function M.set(on)
  require("dojo.settings").set("vim_hints", on == true)
  if not on then
    M.clear()
  end
end

function M.toggle()
  local on = not M.enabled()
  M.set(on)
  vim.notify("Vim hints " .. (on and "on" or "off"), vim.log.levels.INFO, { title = require("dojo").name })
end

function M.mastered(skill)
  return (load_mastery()[skill] or 0) >= M.graduate_after
end

--- Record a native Vim skill usage; after `graduate_after` uses we stop whispering it.
function M.record_native(skill)
  local data = load_mastery()
  local prev = data[skill] or 0
  if prev < M.graduate_after then
    data[skill] = prev + 1
    save_mastery()
  end
end

function M.clear()
  current = nil
  if timer then
    timer:stop()
  end
  pcall(vim.cmd, "redrawstatus")
end

local function schedule_clear(ms)
  timer = timer or assert(uv.new_timer())
  timer:stop()
  timer:start(
    ms,
    0,
    vim.schedule_wrap(function()
      if current and uv.now() >= current.expires - 20 then
        current = nil
        pcall(vim.cmd, "redrawstatus")
      end
    end)
  )
end

--- Show a soft whisper in the status bar for `ms` milliseconds.
function M.say(text, ms, kind)
  if not text or text == "" then
    return
  end
  local duration = ms or M.duration_ms
  current = { text = text, kind = kind or "hint", expires = uv.now() + duration }
  schedule_clear(duration)
  vim.schedule(function()
    pcall(vim.cmd, "redrawstatus")
  end)
end

--- Offer a Vim-way whisper for a Mac chord (silent if hints are off or skill is mastered).
function M.hint_for(lhs)
  if not M.enabled() then
    return
  end
  local pair = M.pairs[lhs]
  if not pair or M.mastered(pair.skill) then
    return
  end
  M.say(pair.mac .. "  →  " .. pair.vim, M.duration_ms, "hint")
end

--- Status-bar text right now: pending operator cue first, otherwise active whisper.
function M.status()
  local mode = api.nvim_get_mode().mode
  if M.enabled() and mode:sub(1, 2) == "no" then
    local op = vim.v.operator
    if op and operator_cues[op] then
      return operator_cues[op]
    end
  end
  if current then
    if uv.now() >= current.expires then
      current = nil
      return ""
    end
    return current.text
  end
  return ""
end

-- Notice native Vim combos quietly so hints graduate automatically.
local native_patterns = {
  { "gcc$", "comment" },
  { "dd$", "delete_line" },
  { "gd$", "definition" },
  { "gr$", "references" },
  { ">>$", "indent" },
  { "<<$", "outdent" },
}

local function on_key(key, typed)
  if not typed or typed == "" then
    return
  end
  local mode = api.nvim_get_mode().mode
  local m = mode:sub(1, 1)

  -- Detect Mac chords directly from typed special keys.
  if typed:byte(1) == 0x80 then
    local name = vim.fn.keytrans(typed)
    if M.pairs[name] then
      vim.schedule(function()
        M.hint_for(name)
      end)
      return
    end
    if name == "<D-k>" and M.enabled() then
      vim.schedule(function()
        M.say("⌘K…  ⌘S shortcuts · ⌘T theme · ⌘L learn · ⌘V vim", 2000, "pending")
      end)
    end
    return
  end

  if m ~= "n" then
    last_keys = ""
    return
  end
  -- Track short Normal-mode sequences for auto-graduation.
  if #typed == 1 and typed:byte(1) >= 32 and typed:byte(1) < 127 then
    last_keys = (last_keys .. typed):sub(-6)
    if typed == "/" then
      M.record_native("search")
    elseif typed == "u" then
      M.record_native("undo")
    elseif typed == "o" then
      M.record_native("open_below")
    elseif typed == "O" then
      M.record_native("open_above")
    else
      for _, pat in ipairs(native_patterns) do
        if last_keys:match(pat[1]) then
          M.record_native(pat[2])
          last_keys = ""
          break
        end
      end
    end
  end
end

function M.setup()
  vim.on_key(function(key, typed)
    pcall(on_key, key, typed)
  end, ns)
  api.nvim_create_autocmd("ModeChanged", {
    group = api.nvim_create_augroup("DojoWhisperMode", { clear = true }),
    pattern = { "*:no*", "no*:*" },
    callback = function()
      pcall(vim.cmd, "redrawstatus")
    end,
  })
end

return M

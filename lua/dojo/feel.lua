-- Tactile micro-feedback: subtle, calm, instant cues that make editing feel alive
-- without cursor trails, particles, or popups.
--
--   * Yank shimmer: copied text softly glows for 180 ms in the theme's accent.
--   * Landing pulse: far jumps (> 20 lines, ⌃G, F12) briefly tint the destination
--     line for 220 ms so your eye locks on immediately.
--   * Quiet confirmations: explicit ⌘S shows "✓ Saved" and ⌘R shows "✓ 0.14s"
--     in the status bar for a moment, then fades back to calm silence.

local M = {}

local api = vim.api
local uv = vim.uv

local pulse_ns = api.nvim_create_namespace("dojo_feel_pulse")
local autosaving = false
local notice ---@type { text: string, expires: integer, ok: boolean }?
local notice_timer ---@type uv.uv_timer_t?
local last_pos = {} ---@type table<integer, { buf: integer, row: integer }>

function M.highlights()
  local blend = require("dojo.polish").blend
  local get = function(group, attr)
    return api.nvim_get_hl(0, { name = group, link = false })[attr]
  end
  local bg = get("Normal", "bg")
  local fg = get("Normal", "fg")
  if not bg or not fg then
    api.nvim_set_hl(0, "DojoPulse", { link = "Visual", default = true })
    api.nvim_set_hl(0, "DojoYank", { link = "Visual", default = true })
    return
  end
  local accent = get("DojoKeyText", "fg") or get("Function", "fg") or fg
  api.nvim_set_hl(0, "DojoPulse", { bg = blend(accent, bg, 0.15) })
  api.nvim_set_hl(0, "DojoYank", { bg = blend(accent, bg, 0.24) })
end

--- Gently highlight a single line for `ms` milliseconds, then clear cleanly.
function M.pulse_line(buf, row, ms)
  if not buf or not api.nvim_buf_is_valid(buf) then
    return
  end
  local total = api.nvim_buf_line_count(buf)
  if not row or row < 1 or row > total then
    return
  end
  api.nvim_buf_clear_namespace(buf, pulse_ns, 0, -1)
  local mark = pcall(api.nvim_buf_set_extmark, buf, pulse_ns, row - 1, 0, {
    line_hl_group = "DojoPulse",
    priority = 180,
  })
  if not mark then
    return
  end
  vim.defer_fn(function()
    if api.nvim_buf_is_valid(buf) and vim.v.exiting == vim.NIL then
      api.nvim_buf_clear_namespace(buf, pulse_ns, 0, -1)
    end
  end, ms or 220)
end

--- Quiet transient confirmation in the status bar (never a toast).
function M.whisper(text, ms, ok)
  if not text or text == "" then
    return
  end
  local duration = ms or 2000
  notice = { text = text, expires = uv.now() + duration, ok = ok ~= false }
  notice_timer = notice_timer or assert(uv.new_timer())
  notice_timer:stop()
  notice_timer:start(
    duration,
    0,
    vim.schedule_wrap(function()
      if notice and uv.now() >= notice.expires - 20 then
        notice = nil
        pcall(vim.cmd, "redrawstatus")
      end
    end)
  )
  vim.schedule(function()
    pcall(vim.cmd, "redrawstatus")
  end)
end

--- Active confirmation text for the status bar, or "".
function M.status()
  if not notice then
    return ""
  end
  if uv.now() >= notice.expires then
    notice = nil
    return ""
  end
  return notice.text
end

function M.status_ok()
  return notice ~= nil and notice.ok
end

function M.setup()
  M.highlights()
  local group = api.nvim_create_augroup("DojoFeel", { clear = true })

  api.nvim_create_autocmd("ColorScheme", {
    group = group,
    callback = function()
      vim.schedule(M.highlights)
    end,
  })

  -- Tactile yank highlight in the theme's own accent (replaces harsh yellow).
  api.nvim_create_autocmd("TextYankPost", {
    group = group,
    callback = function()
      if vim.v.event.operator == "y" then
        pcall(vim.hl.on_yank, { higroup = "DojoYank", timeout = 180 })
      end
    end,
  })

  -- Far-jump landing pulse (e.g. gg, G, gd, Ctrl-o, * across > 20 lines).
  api.nvim_create_autocmd("CursorMoved", {
    group = group,
    callback = function(ev)
      if vim.bo[ev.buf].buftype ~= "" then
        return
      end
      local win = api.nvim_get_current_win()
      if api.nvim_win_get_config(win).relative ~= "" then
        return
      end
      local row = api.nvim_win_get_cursor(win)[1]
      local prev = last_pos[win]
      last_pos[win] = { buf = ev.buf, row = row }
      if prev and prev.buf == ev.buf and math.abs(row - prev.row) >= 20 then
        M.pulse_line(ev.buf, row, 220)
      end
    end,
  })

  api.nvim_create_autocmd("WinClosed", {
    group = group,
    callback = function(ev)
      last_pos[tonumber(ev.match) or -1] = nil
    end,
  })

  -- Quiet "✓ Saved" in the status bar on explicit save (never auto-save).
  api.nvim_create_autocmd("User", {
    group = group,
    pattern = "AutoSaveWritePre",
    callback = function()
      autosaving = true
    end,
  })
  api.nvim_create_autocmd("User", {
    group = group,
    pattern = "AutoSaveWritePost",
    callback = function()
      autosaving = false
    end,
  })
  api.nvim_create_autocmd("BufWritePost", {
    group = group,
    callback = function(ev)
      if not autosaving and vim.bo[ev.buf].buftype == "" and api.nvim_buf_get_name(ev.buf) ~= "" then
        M.whisper("✓ Saved", 1600, true)
      end
    end,
  })

  -- Quiet timing whisper when a ⌘R run finishes.
  api.nvim_create_autocmd("User", {
    group = group,
    pattern = "DojoRunFinished",
    callback = function(ev)
      local data = ev.data or {}
      if data.stopped then
        return
      end
      local elapsed = data.elapsed_ms
          and (data.elapsed_ms >= 1000 and ("%.1fs"):format(data.elapsed_ms / 1000) or ("%dms"):format(data.elapsed_ms))
        or nil
      if data.code == 0 then
        M.whisper(elapsed and ("✓ Passed · " .. elapsed) or "✓ Passed", 2800, true)
      else
        M.whisper(
          elapsed and ("✕ Exit " .. tostring(data.code) .. " · " .. elapsed) or ("✕ Exit " .. tostring(data.code)),
          3200,
          false
        )
      end
    end,
  })
end

return M

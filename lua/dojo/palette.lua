-- ⌘⇧P — every Dojo action, searchable by name, macOS chord, or Vim keys.
-- Each row teaches its shortcut, so the palette slowly makes itself obsolete.

local M = {}

local align = function(text, width)
  return Snacks.picker.util.align(text, width, { truncate = true })
end

local extras = {
  {
    desc = "Rewrite this lesson step, simpler",
    run = function()
      local info = vim.b.dojo_learn
      if info then
        require("dojo.learn").rewrite(info.dir, info.index, "simpler, with a more everyday example")
      else
        vim.notify("Open a lesson step first (⌘K ⌘L)", vim.log.levels.INFO, { title = "Learn" })
      end
    end,
  },
  {
    desc = "Revert file (take the version on disk)",
    vim = ":e!",
    run = function()
      require("dojo.actions").revert_file()
    end,
  },
  {
    desc = "Toggle relative line numbers",
    vim = "Space u L",
    run = function()
      require("dojo.actions").toggle_relativenumber()
    end,
  },
  {
    desc = "Sort lines (alphabetically)",
    vim = ":sort",
    run = function()
      require("dojo.actions").sort_lines()
    end,
  },
  {
    desc = "Trim trailing whitespace",
    run = function()
      require("dojo.actions").trim_whitespace()
    end,
  },
  {
    desc = "Close other files",
    vim = "Space b o",
    run = function()
      require("dojo.actions").close_other_files()
    end,
  },
  {
    desc = "Reveal in Finder",
    run = function()
      require("dojo.actions").reveal_in_finder()
    end,
  },
  {
    desc = "Copy path of this file",
    run = function()
      require("dojo.actions").copy_path()
    end,
  },
  {
    desc = "Show Log (what went wrong, word for word)",
    vim = ":messages",
    run = function()
      require("dojo.actions").show_log()
    end,
  },
  {
    desc = "All Neovim commands…",
    vim = ":",
    run = function()
      Snacks.picker.commands()
    end,
  },
  {
    desc = "Search every keymap…",
    vim = "Space s k",
    run = function()
      Snacks.picker.keymaps()
    end,
  },
  {
    desc = "Plugins (Lazy)",
    vim = "Space l",
    run = function()
      vim.cmd("Lazy")
    end,
  },
  {
    desc = "Health check",
    vim = ":checkhealth",
    run = function()
      vim.cmd("checkhealth")
    end,
  },
}

function M.items(opts)
  opts = opts or {}
  local items = {}
  local function add(entry, group)
    table.insert(items, {
      text = table.concat({ entry.desc, entry.mac or "", entry.vim or "", group or "" }, " "),
      entry = entry,
      group = group,
    })
  end
  for _, group in ipairs(require("dojo.keys")) do
    for _, section in ipairs(group.sections) do
      for _, entry in ipairs(section.items) do
        if not entry.hidden and (entry.run or opts.lessons) then
          add(entry, group.name)
        end
      end
    end
  end
  for _, entry in ipairs(extras) do
    add(entry, "More")
  end
  return items
end

function M.open(opts)
  opts = opts or {}
  Snacks.picker({
    title = opts.lessons and "Shortcuts & Lessons" or "Command Palette",
    items = M.items(opts),
    layout = { preset = "vscode", layout = { width = 0.5, min_width = 90 } },
    matcher = { frecency = true },
    format = function(item)
      local entry = item.entry
      -- Fixed columns: what it does · macOS chord · the Vim way · group.
      local mac = entry.mac or ""
      local vim_way = (entry.vim and entry.vim ~= mac) and entry.vim or ""
      local group = item.group or ""
      return {
        { align(entry.desc, 42), entry.run and "SnacksPickerLabel" or "Normal" },
        { align(mac, 12), "DojoKeyText" },
        { "  " },
        { align(vim_way, 16), "DojoVimText" },
        { "  " },
        { group, "SnacksPickerComment" },
      }
    end,
    confirm = function(picker, item)
      picker:close()
      if not item then
        return
      end
      local entry = item.entry
      if entry.run then
        vim.schedule(entry.run)
      else
        vim.notify(entry.vim .. "   " .. entry.desc, vim.log.levels.INFO, { title = "Vim lesson" })
      end
    end,
  })
end

return M

-- Dojo plugin specs: welcome screen, completion, typing sounds.

-- The welcome screen: a quiet wordmark, the projects you were last in (1-9
-- opens one, Enter opens the first), then a few actions.
local header = vim.trim((require("dojo").name:lower():gsub(".", "%0 "))) -- "c o d e"
local welcome_width = 46

-- Your recent projects as rows: the folder's name, then where it lives.
local function recent_projects()
  local entries = require("dojo.recent").list(5)
  local name_width = 0
  for _, entry in ipairs(entries) do
    name_width = math.max(name_width, vim.fn.strdisplaywidth(entry.name))
  end
  name_width = math.min(name_width, 24) + 3
  local rows = {}
  for index, entry in ipairs(entries) do
    local name = Snacks.picker.util.align(entry.name, name_width, { truncate = true })
    local _, where = require("dojo.recent").label(entry.path, welcome_width - name_width - 3)
    rows[index] = {
      desc = { { name, hl = "SnacksDashboardDesc" }, { where, hl = "SnacksDashboardDir" } },
      key = tostring(index),
      action = function()
        require("dojo.project").open(entry.path)
      end,
    }
  end
  return rows
end

return {
  -- Welcome screen, pickers, explorer, scroll.
  {
    "folke/snacks.nvim",
    opts = function(_, opts)
      local project = function(fn)
        return function()
          require("dojo.project")[fn]()
        end
      end
      opts.scroll = { enabled = vim.g.neovide == nil } -- Neovide animates scrolling itself
      opts.image = { enabled = vim.g.neovide == nil } -- kitty graphics: Ghostty yes, Neovide no
      opts.styles = vim.tbl_deep_extend("force", opts.styles or {}, { zen = { width = 100 } })
      -- The terminal panel is labelled plainly, not "1: term://~/project//4242".
      opts.terminal = vim.tbl_deep_extend("force", opts.terminal or {}, {
        win = { wo = { winbar = "%#Comment#  Terminal" } },
      })
      opts.picker = opts.picker or {}
      -- One Esc closes a picker, as in any Mac app (not "leave typing, then close").
      opts.picker.win = vim.tbl_deep_extend("force", opts.picker.win or {}, {
        input = { keys = { ["<Esc>"] = { "cancel", mode = { "n", "i" } } } },
      })
      opts.picker.sources = vim.tbl_deep_extend("force", opts.picker.sources or {}, {
        projects = { dev = require("dojo.project").dev_dirs },
        -- A quiet file tree: no title or search line until you start searching.
        -- Press / in the tree to search; the line hides again when you leave it.
        explorer = {
          layout = { hidden = { "input" }, auto_hide = { "input" }, layout = { width = 32, min_width = 28 } },
        },
      })
      opts.dashboard = {
        width = welcome_width,
        preset = {
          header = header,
          keys = {
            { key = "o", desc = "Open Folder…", action = project("choose_folder") },
            { key = "n", desc = "New File", action = ":lua require('dojo.actions').new_file()" },
            { key = "r", desc = "Recent Files", action = ":lua Snacks.picker.recent()" },
            { key = "l", desc = "Learn Something…", action = ":lua require('dojo.actions').learn()" },
            { key = "v", desc = "Practice Vim", action = ":VimCraft" },
            { key = "p", desc = "Review a Pull Request…", action = ":lua require('dojo.actions').review()" },
            { key = "?", desc = "Keyboard Shortcuts", action = ":Dojo" },
            { key = ",", desc = "Settings", action = ":lua require('dojo.actions').settings()" },
            { key = "q", desc = "Quit", action = ":qa" },
          },
        },
        sections = {
          { section = "header", padding = 3 },
          { title = "Recent Projects", padding = 2, recent_projects },
          { section = "keys", gap = 0, padding = 2 },
          {
            align = "center",
            text = {
              { "⌘P", hl = "SnacksDashboardKey" },
              { " find   ", hl = "SnacksDashboardFooter" },
              { "⌘O", hl = "SnacksDashboardKey" },
              { " open   ", hl = "SnacksDashboardFooter" },
              { "⌘K ⌘V", hl = "SnacksDashboardKey" },
              { " vim   ", hl = "SnacksDashboardFooter" },
              { "⌘K ⌘S", hl = "SnacksDashboardKey" },
              { " shortcuts", hl = "SnacksDashboardFooter" },
            },
          },
        },
      }
    end,
  },

  -- Completion that feels like VS Code: Tab or Enter accepts, docs pop up.
  {
    "saghen/blink.cmp",
    opts = {
      enabled = function()
        return vim.bo.buftype ~= "prompt" and vim.b.completion ~= false
      end,
      keymap = {
        preset = "super-tab",
        ["<CR>"] = { "accept", "fallback" },
        -- While typing a call: every way to call it (lua/dojo/signature.lua).
        ["<C-k>"] = {
          function()
            require("dojo.signature").toggle_all()
            return true
          end,
        },
      },
      completion = {
        menu = { scrollbar = false },
        documentation = { auto_show = true, auto_show_delay_ms = 200 },
      },
      -- What a call takes is Dojo's own one-line hint (lua/dojo/signature.lua).
      -- blink's window lists raw type-stub overloads (map's _T1@__new__ ...).
      -- ⌘K ⌘I on a name shows its real documentation.
      signature = { enabled = false },
    },
  },
  -- Suggestions from the language server, file paths and words in the file.
  -- No snippet packs (they fuzzy-match everything: "Ani" → assertNotIn) and
  -- no grey preview text. A function, so it replaces LazyVim's lists.
  {
    "saghen/blink.cmp",
    opts = function(_, opts)
      opts.sources.default = { "lsp", "path", "buffer" }
      opts.completion.ghost_text = { enabled = false }
      -- Match what you typed, not near-misses ("Ani" → Animal, not AF_UNIX).
      opts.fuzzy = vim.tbl_deep_extend("force", opts.fuzzy or {}, {
        max_typos = function()
          return 0
        end,
      })
      -- A short list; words from the file only when nothing better matches.
      opts.completion.list = vim.tbl_deep_extend("force", opts.completion.list or {}, { max_items = 30 })
      opts.completion.menu = vim.tbl_deep_extend("force", opts.completion.menu or {}, { max_height = 8 })
      opts.sources.providers = vim.tbl_deep_extend("force", opts.sources.providers or {}, {
        buffer = { score_offset = -3 },
      })
    end,
  },

  -- One signature hint (Dojo's), not two.
  {
    "folke/noice.nvim",
    opts = { lsp = { signature = { enabled = false } } },
  },

  ---------------------------------------------------------------------------
  -- Typing sounds: a tiny Swift daemon (sfx/nvsfx.swift) fed over a pipe.
  -- Builds itself on first use (swiftc + python3, ~3 s, async).
  -- Only runs with a UI attached; NVIM_SFX=0 or SSH turns it off.
  ---------------------------------------------------------------------------
  {
    dir = vim.fn.stdpath("config") .. "/sfx",
    name = "sfx",
    lazy = false,
    cond = function()
      return #vim.api.nvim_list_uis() > 0
    end,
    -- Soft mechanical typing, plus small game-style cues that share one key
    -- (D major pentatonic): a coin on save (⌘S / :w, never auto-save), a
    -- "stage clear" when a run succeeds, a gentle bonk when it fails, a
    -- power-up when you open a project, a sparkle on copy.
    opts = {
      volume = 0.3,
      idle_suspend = 20,
      buffer_frames = 256,
      events = {
        typing = true,
        enter = true,
        backspace = true,
        save = true,
        run = true,
        start = true,
        yank = true,
        mode = false,
        visual = false,
        quit = false,
        paste = false,
        undo = false,
      },
    },
    config = function(_, opts)
      -- Off stays off and volume stays where you left it (⌘K M, or Settings).
      local saved_vol = require("dojo.settings").get("sound_volume")
      if type(saved_vol) == "number" and saved_vol >= 0.05 and saved_vol <= 1.0 then
        opts.volume = saved_vol
      end
      if require("dojo.settings").get("sound") == false then
        opts.enabled = false
      end
      require("sfx").setup(opts)
      Snacks.toggle
        .new({
          id = "sfx",
          name = "Sound Effects",
          get = function()
            return require("sfx").opts.enabled
          end,
          set = function(enabled)
            require("dojo.sfx").set(enabled)
          end,
        })
        :map("<leader>uM")
    end,
  },
}

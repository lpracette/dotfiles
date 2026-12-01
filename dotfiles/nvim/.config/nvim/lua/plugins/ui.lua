return {
  { 'nvim-tree/nvim-web-devicons' },
  {
    'willothy/nvim-cokeline',
    dependencies = 'nvim-tree/nvim-web-devicons',
    config = function()
      local left_cap, right_cap = '\238\130\188', '\238\130\190' -- U+E0BC / U+E0BE (trapezoid tab caps)

      -- vscode.colors already returns the right light/dark variant, so
      -- these tabs always match what's on screen.
      local colors
      local function refresh_colors() colors = require('vscode.colors').get_colors() end
      refresh_colors()
      -- auto-dark-mode re-applies the colorscheme on light/dark switch
      vim.api.nvim_create_autocmd('ColorScheme', { callback = refresh_colors })

      local history = require('cokeline.history')

      -- Previous-window tab, mirroring tmux: vscSelection is vscode's
      -- own "selected but not focused" color.
      local function is_previous(buffer)
        if buffer.is_focused then return false end
        local last = history:last()
        return last ~= nil and last.number == buffer.number
      end

      -- vscTabOther (vscode's real "unfocused tab" shade) instead of
      -- vscCursorDarkDark, which was nearly identical to the fill
      -- color and made inactive tabs barely readable.
      local function tab_bg(buffer)
        if buffer.is_focused then return colors.vscBlue end
        if is_previous(buffer) then return colors.vscSelection end
        return colors.vscTabOther
      end
      local function tab_fg(buffer)
        if buffer.is_focused then return colors.vscBack end
        return colors.vscFront
      end
      local function tab_bold(buffer) return buffer.is_focused or is_previous(buffer) end
      local function fill_bg() return colors.vscBack end

      require('cokeline').setup({
        fill_hl = 'TabLineFill',
        default_hl = {
          fg = tab_fg,
          bg = tab_bg,
          bold = tab_bold,
        },
        components = {
          {
            -- Gap between tabs.
            text = ' ',
            bg = fill_bg,
          },
          {
            -- E0BC/E0BE are half-cell diagonal triangles, painted in
            -- `fg` over a `bg`-filled cell -- opposite of rounded caps,
            -- where `fg` is the tab's own color.
            text = left_cap,
            fg = fill_bg,
            bg = tab_bg,
          },
          {
            text = function(buffer) return ' ' .. buffer.number .. ' ' end,
          },
          {
            text = function(buffer) return ' ' .. buffer.devicon.icon .. ' ' end,
            fg = function(buffer)
              if buffer.is_focused or is_previous(buffer) then return tab_fg(buffer) end
              return buffer.devicon.color
            end,
          },
          {
            text = function(buffer) return buffer.filename .. ' ' end,
          },
          {
            text = ' \239\128\141 ', -- U+F00D nf-fa-times
            fg = tab_fg,
            on_click = function(_, _, _, _, buffer) buffer:delete() end,
          },
          {
            text = ' ',
          },
          {
            -- Closing cap, mirrors the opening one.
            text = right_cap,
            fg = fill_bg,
            bg = tab_bg,
          },
        },
      })

      local map = vim.api.nvim_set_keymap
      map('n', '<S-Tab>', '<Plug>(cokeline-focus-prev)', { silent = true })
      map('n', '<Tab>', '<Plug>(cokeline-focus-next)', { silent = true })
    end,
  },
  {
    'nvim-lualine/lualine.nvim',
    dependencies = 'nvim-tree/nvim-web-devicons',
    opts = {
      sections = {
        lualine_x = { 'encoding', 'fileformat', 'filetype' },
        lualine_c = {
          {
            function() return require('dap').status() end,
            icon = { '', color = { fg = '#e7c664' } }, -- nerd icon.
            cond = function()
              if not package.loaded.dap then return false end
              local session = require('dap').session()
              return session ~= nil
            end,
          },
        },
      },
    },
  },
  {
    'nvim-treesitter/nvim-treesitter',
    branch = 'main',
    build = ':TSUpdate',
    config = function()
      local languages = {
        'bash',
        'css',
        'dockerfile',
        'go',
        'html',
        'javascript',
        'json',
        'latex',
        'lua',
        'markdown',
        'python',
        'regex',
        'toml',
        'tsx',
        'typescript',
        'vim',
        'yaml',
      }
      require 'nvim-treesitter'.install { languages }
      vim.filetype.add({ extension = { prompt = 'markdown' } })
      vim.api.nvim_create_autocmd('FileType', {
        pattern = languages,
        callback = function()
          -- syntax highlighting, provided by Neovim
          vim.treesitter.start()
          -- indentation, provided by nvim-treesitter
          vim.bo.indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
          -- -- folds, provided by Neovim, use lsp instead
          -- vim.wo.foldexpr = 'v:lua.vim.treesitter.foldexpr()'
        end,
      })
    end,
  },

  -- git signs highlights text that has changed since the list
  -- git commit, and also lets you interactively stage & unstage
  -- hunks in a commit.
  {
    'lewis6991/gitsigns.nvim',
    opts = {
      signs = {
        add = { text = '▎' },
        change = { text = '▎' },
        delete = { text = '' },
        topdelete = { text = '' },
        changedelete = { text = '▎' },
        untracked = { text = '▎' },
      },
      signs_staged = {
        add = { text = '▎' },
        change = { text = '▎' },
        delete = { text = '' },
        topdelete = { text = '' },
        changedelete = { text = '▎' },
      },
      on_attach = function(buffer)
        local gs = package.loaded.gitsigns

        local function map(mode, l, r, desc) vim.keymap.set(mode, l, r, { buffer = buffer, desc = desc }) end

        -- stylua: ignore start
        map("n", "]h", function()
          if vim.wo.diff then
            vim.cmd.normal({ "]c", bang = true })
          else
            gs.nav_hunk("next")
          end
        end, "Next Hunk")
        map("n", "[h", function()
          if vim.wo.diff then
            vim.cmd.normal({ "[c", bang = true })
          else
            gs.nav_hunk("prev")
          end
        end, "Prev Hunk")
        map("n", "]H", function() gs.nav_hunk("last") end, "Last Hunk")
        map("n", "[H", function() gs.nav_hunk("first") end, "First Hunk")
        map({ "n", "v" }, "<leader>ghs", ":Gitsigns stage_hunk<CR>", "Stage Hunk")
        map({ "n", "v" }, "<leader>ghr", ":Gitsigns reset_hunk<CR>", "Reset Hunk")
        map("n", "<leader>ghS", gs.stage_buffer, "Stage Buffer")
        map("n", "<leader>ghu", gs.undo_stage_hunk, "Undo Stage Hunk")
        map("n", "<leader>ghR", gs.reset_buffer, "Reset Buffer")
        map("n", "<leader>ghp", gs.preview_hunk_inline, "Preview Hunk Inline")
        map("n", "<leader>ghb", function() gs.blame_line({ full = true }) end, "Blame Line")
        map("n", "<leader>ghB", function() gs.blame() end, "Blame Buffer")
        map("n", "<leader>ghd", gs.diffthis, "Diff This")
        map("n", "<leader>ghD", function() gs.diffthis("~") end, "Diff This ~")
        map({ "o", "x" }, "ih", ":<C-U>Gitsigns select_hunk<CR>", "GitSigns Select Hunk")

        Snacks.toggle({
          name = 'Git Signs',
          get = function() return require('gitsigns.config').config.signcolumn end,
          set = function(state) require('gitsigns').toggle_signs(state) end,
        }):map('<leader>uG')
      end,
    },
  },

  -- Outline
  {
    'hedyhli/outline.nvim',
    lazy = true,
    cmd = { 'Outline', 'OutlineOpen' },
    keys = { { '<leader>l', '<cmd>Outline<CR>', desc = 'Toggle outline' } },
    opts = {},
  },

  -- Folds
  {
    'kevinhwang91/nvim-ufo',
    dependencies = { 'kevinhwang91/promise-async' },
    opts = {
      provider_selector = function(_, _, _) return { 'lsp', 'indent' } end,
    },
    config = function(_, opts)
      vim.o.foldcolumn = '1'
      vim.o.foldlevel = 99
      vim.o.foldenable = true
      require('ufo').setup(opts)
    end,
  },
}

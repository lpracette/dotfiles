return {
  {
    'tpope/vim-fugitive',
    dependencies = {
      { 'tpope/vim-rhubarb' },
    },
    opts = {},
    config = function()
      -- Visual mode: Search Google for selected text
      vim.keymap.set('x', '<leader>sG', 'y<Esc>:GBrowse https://www.google.com/search?q=<C-R>"<CR>', { desc = 'Google selected text' })

      -- Normal mode: Open file|line|col and copy GitHub link with GBrowse
      vim.keymap.set('n', '<leader>gj', function()
        local line = vim.fn.getline('.')
        local file, lnum, col = string.match(line, '([^|]+)|(%d+)%s*col%s*(%d+)')
        if file and lnum and col then
          vim.cmd('edit ' .. file)
          vim.api.nvim_win_set_cursor(0, { tonumber(lnum), tonumber(col) - 1 })
          vim.cmd('GBrowse!')
        else
          vim.notify('No file|line|col pattern found on this line', vim.log.levels.WARN)
        end
      end, { desc = 'Open file|line|col and copy GitHub link with GBrowse' })
    end,
  },
  {
    'sindrets/diffview.nvim',
    dependencies = { 'nvim-lua/plenary.nvim' },
    cmd = {
      'DiffviewOpen',
      'DiffviewClose',
      'DiffviewToggleFiles',
      'DiffviewFocusFiles',
      'DiffviewFileHistory',
      'DiffviewRefresh',
    },
    keys = {
      { '<leader>gd', '<cmd>DiffviewOpen<cr>', desc = 'Diffview: open' },
      { '<leader>gD', '<cmd>DiffviewFileHistory %<cr>', desc = 'Diffview: file history' },
      { '<leader>gH', '<cmd>DiffviewFileHistory<cr>', desc = 'Diffview: repo history' },
      { '<leader>gQ', '<cmd>DiffviewClose<cr>', desc = 'Diffview: close' },
    },
    opts = {
      enhanced_diff_hl = false,
      view = {
        default = {
          disable_diagnostics = true,
          winbar_info = false,
        },
        merge_tool = {
          disable_diagnostics = true,
        },
        file_history = {
          disable_diagnostics = true,
          winbar_info = false,
        },
      },
      hooks = {
        -- Trim buffer-local work so opening a file from the panel stays snappy
        diff_buf_read = function(bufnr)
          vim.bo[bufnr].swapfile = false
          pcall(vim.diagnostic.enable, false, { bufnr = bufnr })
          for _, client in ipairs(vim.lsp.get_clients({ bufnr = bufnr })) do
            pcall(vim.lsp.buf_detach_client, bufnr, client.id)
          end
          pcall(vim.treesitter.stop, bufnr)
        end,
      },
      keymaps = {
        file_panel = {
          { 'n', 'cc', '<Cmd>Git commit <bar> wincmd J<CR>', { desc = 'Commit staged changes' } },
          { 'n', 'ca', '<Cmd>Git commit --amend <bar> wincmd J<CR>', { desc = 'Amend the last commit' } },
          { 'n', 'c<space>', ':Git commit ', { desc = 'Populate command line with :Git commit ' } },
        },
      },
    },
  },
  {
    'pwntester/octo.nvim',
    cmd = 'Octo',
    init = function()
      -- Visual version of octo's <localleader><space> in the file panel: mark the selected files viewed
      vim.api.nvim_create_autocmd('FileType', {
        pattern = 'octo_panel',
        callback = function(ev)
          vim.keymap.set('x', '<localleader><space>', function()
            local files = require('octo.reviews').get_current_layout().file_panel.files
            local from, to = vim.fn.line('v'), vim.fn.line('.')
            for line = math.min(from, to), math.max(from, to) do
              local f = files[line - 1] -- line 1 is the "Files changed" header
              if f and f.viewed_state ~= 'VIEWED' then f:toggle_viewed() end
            end
            vim.api.nvim_feedkeys(vim.keycode('<Esc>'), 'n', false)
          end, { buffer = ev.buf, desc = 'Octo: mark selected files viewed' })
        end,
      })
    end,
    opts = {
      picker = 'snacks',
      enable_builtin = true,
      use_local_fs = true, -- right side of reviews is the real file, so the LSP attaches (needs the PR branch checked out)
    },
    keys = {
      {
        '<leader>op',
        '<CMD>Octo pr list<CR>',
        desc = 'List GitHub PullRequests',
      },
      {
        '<leader>on',
        '<CMD>Octo notification list<CR>',
        desc = 'List GitHub Notifications',
      },
      {
        '<leader>os',
        function() require('octo.utils').create_base_search_command { include_current_repo = true } end,
        desc = 'Search GitHub',
      },
      {
        -- Octo has no generated-file filter: mark them viewed so ]u / [u skip them
        '<leader>og',
        function()
          local layout = require('octo.reviews').get_current_layout()
          if not layout then return vim.notify('Not in an Octo review', vim.log.levels.WARN) end
          local paths = vim.tbl_map(function(f) return f.path end, layout.files)
          local r = vim.system(vim.list_extend({ 'git', 'check-attr', 'linguist-generated', '--' }, paths), { text = true }):wait()
          if r.code ~= 0 then return vim.notify('git check-attr: ' .. r.stderr, vim.log.levels.ERROR) end
          local generated = {}
          for path, value in r.stdout:gmatch('([^\n]+): linguist%-generated: (%S+)') do
            generated[path] = value == 'true' or value == 'set'
          end
          local n = 0
          for _, f in ipairs(layout.files) do
            if generated[f.path] and f.viewed_state ~= 'VIEWED' then
              f:toggle_viewed()
              n = n + 1
            end
          end
          vim.notify(('Marking %d generated file(s) as viewed'):format(n))
        end,
        desc = 'Octo: mark linguist-generated files as viewed',
      },
    },
    dependencies = {
      'nvim-lua/plenary.nvim',
      'folke/snacks.nvim',
      'nvim-tree/nvim-web-devicons', -- optional if file_panel.icons is a function
    },
  },
}

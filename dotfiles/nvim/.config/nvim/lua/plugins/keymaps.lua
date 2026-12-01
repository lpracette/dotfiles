return {
  { 'vim-utils/vim-husk' },
  { 'tpope/vim-surround' },
  { 'tpope/vim-repeat' },
  { 'tpope/vim-abolish' },
  {
    'smart-splits-nvim/smart-splits.nvim',
    dependencies = {
      { 'smart-splits-nvim/backend-tmux', main = 'smart-splits-backend-tmux' },
    },
    config = function()
      local splits = require('smart-splits')

      splits.setup({
        mux = { backend = 'smart-splits-backend-tmux' },
        move = {
          -- Only reached at the edge of both Vim and tmux: hand off to AeroSpace.
          at_edge = function(ctx)
            vim.fn.system('aerospace focus --boundaries all-monitors-outer-frame ' .. ctx.direction)
          end,
        },
      })

      -- resizing splits
      -- these keymaps will also accept a range,
      -- for example `10<M-h>` will `resize_left` by `(10 * config.default_amount)`
      vim.keymap.set('n', '<M-h>', splits.resize_left)
      vim.keymap.set('n', '<M-j>', splits.resize_down)
      vim.keymap.set('n', '<M-k>', splits.resize_up)
      vim.keymap.set('n', '<M-l>', splits.resize_right)
      -- moving between splits
      vim.keymap.set('n', '<C-h>', splits.move_cursor_left)
      vim.keymap.set('n', '<C-j>', splits.move_cursor_down)
      vim.keymap.set('n', '<C-k>', splits.move_cursor_up)
      vim.keymap.set('n', '<C-l>', splits.move_cursor_right)
    end,
  },
  {
    'folke/which-key.nvim',
    event = 'VeryLazy',
    opts = {
      -- your configuration comes here
      -- or leave it empty to use the default settings
      -- refer to the configuration section below
    },
    keys = {
      {
        '<leader>?',
        function() require('which-key').show({ global = false }) end,
        desc = 'Buffer Local Keymaps (which-key)',
      },
    },
  },
}

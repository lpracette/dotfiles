return {
  -- Automatically switch between light and dark mode based on system settings
  {
    'f-person/auto-dark-mode.nvim',
    opts = {
      set_dark_mode = function()
        vim.o.background = 'dark'
        vim.cmd.colorscheme(vim.g.colors_name or 'vscode')
      end,
      set_light_mode = function()
        vim.o.background = 'light'
        vim.cmd.colorscheme(vim.g.colors_name or 'vscode')
      end,
    },
  },

  -- cokeline reads its tab colors from vscode.colors
  {
    'Mofiqul/vscode.nvim',
    lazy = false,
    priority = 1000,
    config = function() vim.cmd.colorscheme('vscode') end,
  },
}

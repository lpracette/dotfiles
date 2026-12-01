return {
  'rusagaib/oas-preview.nvim',
  opts = {
    api_route = 'http://127.0.0.1',
    port = '1111', -- up-to-you
    ui = 'swagger', -- "swagger", "redoc", "stoplight"
    auto_open_url = true, -- false to disable it, default is true
    os = vim.fn.has('mac') == 1 and 'mac' or 'linux', -- plugin default "unix" matches no branch, so the browser open command is nil and jobstart errors
  },
  ft = { 'yaml' },
  keys = {
    { '<leader>ps', ':OASPreview<CR>', 'OpenAPI Preview' },
  },
}

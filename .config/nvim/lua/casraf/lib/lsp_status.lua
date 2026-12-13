local M = {}

M.lsp_supported = function()
  local bufnr = vim.api.nvim_get_current_buf()
  local clients = vim.lsp.get_clients({ bufnr = bufnr })
  if not clients or vim.tbl_isempty(clients) then
    return '× LSP'
  end

  -- The in-process C++ actions server attaches to every C++ buffer, so it says nothing
  -- about whether a real language server is running.
  local cpp_actions = require('casraf.lib.cpp_actions').name

  local supported = {}
  for _, client in ipairs(clients) do
    if client.name ~= cpp_actions and type(client.supports_method) == 'function' and (
          client:supports_method('textDocument/codeAction', bufnr) or
          client:supports_method('textDocument/rename', bufnr)
        ) then
      table.insert(supported, client.name)
    end
  end

  if #supported == 0 then
    return '× LSP'
  end

  return '✓ LSP'
end

return M

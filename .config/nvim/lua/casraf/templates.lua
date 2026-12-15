-- Starting content for files that open empty, keyed by filename glob. A template is a
-- list of lines, or a function from the file's path to one.
--
-- Tokens filled in from the file's path, for /src/actor/player.hpp:
--   {{dirname}}   actor
--   {{filename}}  player.hpp
--   {{name}}      player
--   {{ext}}       hpp
-- {{cursor}} marks where the cursor lands, the last line when a template has none.
-- Any other {{token}} stays as written.

local function namespace(...)
  local lines = { ... }
  vim.list_extend(lines, { 'namespace {{dirname}} {', '', '{{cursor}}', '', '} // namespace {{dirname}}' })
  return lines
end

local header_exts = { 'h', 'hpp', 'hh', 'hxx' }

-- A source file includes its own header first, so the header is checked for the
-- includes it needs on its own.
local function source(path)
  local root = vim.fn.fnamemodify(path, ':r')
  for _, ext in ipairs(header_exts) do
    if vim.uv.fs_stat(root .. '.' .. ext) then
      return namespace('#include "{{name}}.' .. ext .. '"', '')
    end
  end
  return namespace()
end

local templates = {
  ['*.{h,hh,hpp,hxx}'] = namespace('#pragma once', '', ''),
  ['*.{cpp,cc,cxx}'] = source,
}

local function tokens(path)
  return {
    dirname = vim.fn.fnamemodify(path, ':h:t'),
    filename = vim.fn.fnamemodify(path, ':t'),
    name = vim.fn.fnamemodify(path, ':t:r'),
    ext = vim.fn.fnamemodify(path, ':e'),
  }
end

local group = vim.api.nvim_create_augroup('casraf_templates', { clear = true })

for pattern, template in pairs(templates) do
  -- Oil writes a new file to disk as soon as its buffer is saved, so opening it fires
  -- BufReadPost on an empty file rather than BufNewFile.
  vim.api.nvim_create_autocmd({ 'BufNewFile', 'BufReadPost' }, {
    group = group,
    pattern = pattern,
    callback = function(args)
      local buf = args.buf
      if vim.api.nvim_buf_line_count(buf) > 1 or vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] ~= '' then
        return
      end

      local path = vim.api.nvim_buf_get_name(buf)
      local values = tokens(path)
      local template_lines = type(template) == 'function' and template(path) or template
      local cursor = { #template_lines, 0 }
      local lines = {}
      for i, line in ipairs(template_lines) do
        line = line:gsub('{{(%w+)}}', function(token)
          return values[token]
        end)
        local col = line:find('{{cursor}}', 1, true)
        if col then
          cursor = { i, col - 1 }
          line = line:gsub('{{cursor}}', '', 1)
        end
        lines[i] = line
      end

      vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
      vim.api.nvim_win_set_cursor(0, cursor)
    end,
  })
end

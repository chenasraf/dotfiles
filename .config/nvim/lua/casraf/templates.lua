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

-- Where clangd and the GCC check (casraf.plugins.cpp) find a project's flags.
local flag_files = { 'compile_flags.txt', 'compile_commands.json', 'build/compile_commands.json',
  '.cache/gcc/compile_commands.json' }

-- The -I directories of the nearest project with a flags file, resolved against the
-- project root.
local function include_dirs(file)
  for dir in vim.fs.parents(file) do
    local dirs = {}
    for _, name in ipairs(flag_files) do
      local f = io.open(dir .. '/' .. name)
      if f then
        for inc in f:read('*a'):gmatch('%-I[%s",]*([^%s",]+)') do
          if inc:sub(1, 1) ~= '/' then
            inc = dir .. '/' .. inc
          end
          table.insert(dirs, vim.uv.fs_realpath(inc))
        end
        f:close()
      end
    end
    if #dirs > 0 then
      return dirs
    end
  end
  return {}
end

-- The path a project includes the header by: relative to the deepest include
-- directory holding it, else to the nearest src/ or include/ above it, else its name.
local function include_path(header)
  header = vim.uv.fs_realpath(header) or header
  local best
  for _, dir in ipairs(include_dirs(header)) do
    if header:sub(1, #dir + 1) == dir .. '/' and (not best or #dir > #best) then
      best = dir
    end
  end
  if not best then
    for dir in vim.fs.parents(header) do
      local base = vim.fs.basename(dir)
      if base == 'src' or base == 'include' then
        best = dir
        break
      end
    end
  end
  return best and header:sub(#best + 2) or vim.fs.basename(header)
end

-- A source file includes its own header first, so the header is checked for the
-- includes it needs on its own.
local function source(path)
  local root = vim.fn.fnamemodify(path, ':r')
  for _, ext in ipairs(header_exts) do
    local header = root .. '.' .. ext
    if vim.uv.fs_stat(header) then
      return namespace('#include "' .. include_path(header) .. '"', '')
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

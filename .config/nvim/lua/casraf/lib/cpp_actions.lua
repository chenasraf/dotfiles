-- "Add `_field` to constructor": a code action on a C++ data member that adds a parameter
-- to one of its class's constructors and initializes the member from it. An in-class
-- definition is edited in place; a declaration is edited together with its out-of-class
-- definition, wherever that lives.
--
-- Neovim lists code actions only from language servers, so the action comes from an
-- in-process one (its `cmd` is a Lua function) attached to C++ buffers beside clangd.

local M = {}

M.name = 'cpp_actions'
local COMMAND = 'cpp_actions.add_member_to_constructor'

-- Searched beside a header for its out-of-class definitions before asking clangd, which
-- finds them only once its index covers the source file.
local SOURCE_EXTS = { 'cpp', 'cc', 'cxx', 'mm' }

local CLASS_TYPES = { class_specifier = true, struct_specifier = true }
local PARAM_TYPES = {
  parameter_declaration = true,
  optional_parameter_declaration = true,
  variadic_parameter_declaration = true,
}
local SCALAR_NODES = { primitive_type = true, sized_type_specifier = true }

-- Names in the file that are cheap to copy, beyond what the type's spelling gives away.
local SCALAR_QUERY = [[
  (enum_specifier name: (type_identifier) @name body: (enumerator_list))
  (type_definition type: [(primitive_type) (sized_type_specifier)] declarator: (type_identifier) @name)
  (alias_declaration name: (type_identifier) @name type: (type_descriptor type: [(primitive_type) (sized_type_specifier)]))
]]
local DEFINITION_QUERY = [[
  (function_definition declarator: (function_declarator declarator: (qualified_identifier))) @def
]]

local get_text = vim.treesitter.get_node_text

local queries = {}
local function query(src)
  queries[src] = queries[src] or vim.treesitter.query.parse('cpp', src)
  return queries[src]
end

local function tree_root(buf)
  local parser = vim.treesitter.get_parser(buf, 'cpp', { error = false })
  return parser and parser:parse()[1]:root()
end

local function load(path)
  local buf = vim.fn.bufadd(path)
  vim.fn.bufload(buf)
  return buf
end

local function strip_args(s)
  return (s:gsub('%b<>', ''):gsub('%s+', ''))
end

local function children(node, types)
  local out = {}
  for child in node:iter_children() do
    if child:named() and (not types or types[child:type()]) then
      table.insert(out, child)
    end
  end
  return out
end

local function lsp_range(sr, sc, er, ec)
  return { start = { line = sr, character = sc }, ['end'] = { line = er, character = ec } }
end

local function insert_at(row, col, text)
  return { range = lsp_range(row, col, row, col), newText = text }
end

local function inner_declarator(node)
  return node:field('declarator')[1] or node:named_child(0)
end

-- Members ---------------------------------------------------------------------------------

local function is_static(decl, src)
  for _, n in ipairs(children(decl, { storage_class_specifier = true, type_qualifier = true })) do
    local t = get_text(n, src)
    if t == 'static' or t == 'constexpr' then
      return true
    end
  end
  return false
end

-- The member a declarator names, for the kinds a constructor parameter can initialize
-- directly: plain, pointer and reference members. Arrays and methods give nil.
local function member_name(declarator, src)
  local d = declarator
  while d and (d:type() == 'pointer_declarator' or d:type() == 'reference_declarator') do
    d = inner_declarator(d)
  end
  return d and d:type() == 'field_identifier' and get_text(d, src) or nil
end

-- Every non-static member's position in the class, arrays included, so a new initializer
-- can go where declaration order puts it and -Wreorder stays quiet.
local function member_order(body, src)
  local order, n = {}, 0
  for _, decl in ipairs(children(body, { field_declaration = true })) do
    if not is_static(decl, src) then
      for _, d in ipairs(decl:field('declarator')) do
        local id = d
        while id and id:type() ~= 'field_identifier' and id:type() ~= 'function_declarator' do
          id = inner_declarator(id)
        end
        if id and id:type() == 'field_identifier' then
          n = n + 1
          order[get_text(id, src)] = n
        end
      end
    end
  end
  return order
end

-- `_field`, `m_field`, `mField` and `field_` all take a parameter named `field`.
local function param_name(member)
  local camel = member:match('^m(%u.*)$')
  local name = camel and camel:sub(1, 1):lower() .. camel:sub(2)
    or member:gsub('^m_', ''):gsub('^_+', ''):gsub('_+$', '')
  return name ~= '' and name or member
end

local function scalar_names(root, src)
  local names = {}
  for _, node in query(SCALAR_QUERY):iter_captures(root, src) do
    names[get_text(node, src)] = true
  end
  return names
end

-- Pointers and references keep the member's declared type, scalars go by value and
-- everything else by const reference.
local function param_type(decl, declarator, src, scalars)
  local cv = {}
  for _, q in ipairs(children(decl, { type_qualifier = true })) do
    local t = get_text(q, src)
    if t == 'const' or t == 'volatile' then
      table.insert(cv, t)
    end
  end
  local type_node = decl:field('type')[1]
  local base = get_text(type_node, src)

  local suffix = ''
  local d = declarator
  while d:type() ~= 'field_identifier' do
    suffix = suffix .. (d:type() == 'pointer_declarator' and '*' or get_text(d, src):match('^&&?'))
    d = inner_declarator(d)
  end
  if suffix ~= '' then
    table.insert(cv, base)
    return table.concat(cv, ' ') .. suffix
  end

  local bare = base:gsub('^::', ''):gsub('^std::', '')
  if SCALAR_NODES[type_node:type()] or scalars[base]
      or bare:match('_t$') or bare:match('^[usif]%d+$')
      or bare == 'string_view' or bare == 'byte' then
    return base
  end
  return 'const ' .. base .. '&'
end

-- Constructors ----------------------------------------------------------------------------

local function params_of(list, src)
  local params = children(list, PARAM_TYPES)
  if #params == 1 and get_text(params[1], src) == 'void' then
    return {}
  end
  return params
end

-- A parameter's type without its name or default, so a declaration and its definition
-- compare equal however each spells its parameters.
local function param_sig(param, src)
  local text = get_text(param, src)
  local base = select(3, param:start())
  local d = param:field('declarator')[1]
  local stop = select(3, (d or param:field('type')[1] or param):end_()) - base
  local id = d
  while id and id:type() ~= 'identifier' do
    id = inner_declarator(id)
  end
  if id then
    local from, to = select(3, id:start()) - base, select(3, id:end_()) - base
    text = text:sub(1, from) .. text:sub(to + 1, stop)
  else
    text = text:sub(1, stop)
  end
  return (text:gsub('%s+', ''))
end

local function sigs(params, src)
  return vim.tbl_map(function(p) return param_sig(p, src) end, params)
end

local function initializers(def, src)
  local list = children(def, { field_initializer_list = true })[1]
  local out = {}
  if list then
    for _, fi in ipairs(children(list, { field_initializer = true })) do
      table.insert(out, { name = strip_args(get_text(fi:named_child(0), src)), node = fi })
    end
  end
  return list, out
end

local function initializes(def, name, src)
  local _, inits = initializers(def, src)
  for _, i in ipairs(inits) do
    if i.name == name then
      return true
    end
  end
  return false
end

-- Copy and move constructors, deleted ones and delegating ones can't take a member.
local function usable(node, cname, params, src)
  if #children(node, { delete_method_clause = true }) > 0 then
    return false
  end
  if #params == 1 then
    local sig = strip_args(param_sig(params[1], src):gsub('^const', ''):gsub('const(&+)$', '%1'))
    if sig == cname .. '&' or sig == cname .. '&&' then
      return false
    end
  end
  return node:type() == 'declaration' or not initializes(node, cname, src)
end

local function class_constructors(body, cname, src)
  local ctors = {}
  for _, child in ipairs(children(body)) do
    local node = child
    if child:type() == 'template_declaration' then
      node = children(child, { function_definition = true, declaration = true })[1]
    end
    local fd = node and (node:type() == 'function_definition' or node:type() == 'declaration')
      and node:field('declarator')[1]
    local id = fd and fd:type() == 'function_declarator' and fd:field('declarator')[1]
    if id and id:type() == 'identifier' and get_text(id, src) == cname then
      local list = fd:field('parameters')[1]
      local params = params_of(list, src)
      if usable(node, cname, params, src) then
        table.insert(ctors, { node = node, declarator = fd, list = list, params = params })
      end
    end
  end
  return ctors
end

-- Out-of-class definitions ----------------------------------------------------------------

local function defines(def, cname, sig, src)
  local fd = def:field('declarator')[1]
  local name, scope = fd:field('declarator')[1], nil
  while name and name:type() == 'qualified_identifier' do
    scope, name = name:field('scope')[1], name:field('name')[1]
  end
  return scope ~= nil and name ~= nil and name:type() == 'identifier'
    and get_text(name, src) == cname and strip_args(get_text(scope, src)) == cname
    and vim.deep_equal(sigs(params_of(fd:field('parameters')[1], src), src), sig)
end

local function search(buf, cname, sig)
  local root = tree_root(buf)
  if not root then
    return nil
  end
  for _, node in query(DEFINITION_QUERY):iter_captures(root, buf) do
    if defines(node, cname, sig, buf) then
      return node
    end
  end
end

local function clangd_definition(buf, ctor, cname, sig)
  local client = vim.lsp.get_clients({ bufnr = buf, name = 'clangd' })[1]
  if not client then
    return nil
  end
  local row, col = ctor.declarator:field('declarator')[1]:start()
  local line = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1]
  local res = client:request_sync('textDocument/definition', {
    textDocument = { uri = vim.uri_from_bufnr(buf) },
    position = { line = row, character = vim.str_utfindex(line, client.offset_encoding, col, false) },
  }, 2000, buf)
  local result = res and res.result
  if not result then
    return nil
  end
  if result.uri or result.targetUri then
    result = { result }
  end
  for _, loc in ipairs(result) do
    local b = load(vim.uri_to_fname(loc.uri or loc.targetUri))
    local def = search(b, cname, sig)
    if def then
      return b, def
    end
  end
end

local function find_definition(buf, cname, ctor)
  local sig = sigs(ctor.params, buf)
  local def = search(buf, cname, sig)
  if def then
    return buf, def
  end
  local stem = vim.api.nvim_buf_get_name(buf):match('^(.*)%.[^./]+$')
  for _, ext in ipairs(SOURCE_EXTS) do
    local path = stem and stem .. '.' .. ext
    if path and vim.uv.fs_stat(path) then
      local b = load(path)
      def = search(b, cname, sig)
      if def then
        return b, def
      end
    end
  end
  return clangd_definition(buf, ctor, cname, sig)
end

-- Edits -----------------------------------------------------------------------------------

-- A required parameter can't follow a defaulted one, so it goes before the first default.
local function insert_index(params)
  for i, p in ipairs(params) do
    if p:type() == 'optional_parameter_declaration' then
      return i
    end
  end
  return #params + 1
end

local function param_edit(list, params, at, param)
  if #params == 0 then
    local sr, sc = list:start()
    local er, ec = list:end_()
    return { range = lsp_range(sr, sc + 1, er, ec - 1), newText = param }
  end
  if at > #params then
    local r, c = params[#params]:end_()
    return insert_at(r, c, ', ' .. param)
  end
  local r, c = params[at]:start()
  return insert_at(r, c, param .. ', ')
end

local function init_edit(def, name, init, order, src)
  local list, inits = initializers(def, src)
  if list and #inits > 0 then
    for _, i in ipairs(inits) do
      if order[i.name] and order[i.name] > order[name] then
        local r, c = i.node:start()
        return insert_at(r, c, init .. ', ')
      end
    end
    local r, c = inits[#inits].node:end_()
    return insert_at(r, c, ', ' .. init)
  end

  local r, c = def:field('declarator')[1]:end_()
  if not def:field('body')[1] then
    -- `= default`: the initializer needs a body to sit on.
    local er, ec = def:end_()
    return { range = lsp_range(r, c, er, ec), newText = ' : ' .. init .. ' {}' }
  end
  local line = vim.api.nvim_buf_get_lines(src, r, r + 1, false)[1]
  return insert_at(r, c, ' : ' .. init .. (line:sub(c + 1, c + 1) == '{' and ' ' or ''))
end

-- The action ------------------------------------------------------------------------------

-- The member declaration at a position and the constructors that could take it.
local function analyze(buf, line, col)
  local root = tree_root(buf)
  local decl = root and root:named_descendant_for_range(line, col, line, col)
  while decl and decl:type() ~= 'field_declaration' do
    decl = decl:parent()
  end
  local body = decl and decl:parent()
  local class = body and body:parent()
  if not (class and CLASS_TYPES[class:type()]) or is_static(decl, buf) then
    return nil
  end
  local name_node = class:field('name')[1]
  if not name_node then
    return nil
  end
  local cname = strip_args(get_text(name_node, buf))

  local members, at_cursor = {}, nil
  for _, d in ipairs(decl:field('declarator')) do
    local name = member_name(d, buf)
    if name then
      table.insert(members, { declarator = d, name = name })
      if vim.treesitter.is_in_node_range(d, line, col) then
        at_cursor = members[#members]
      end
    end
  end
  if at_cursor then
    members = { at_cursor }
  end

  return {
    root = root,
    decl = decl,
    body = body,
    cname = cname,
    members = members,
    ctors = class_constructors(body, cname, buf),
  }
end

local function code_actions(params)
  local uri = params.textDocument.uri
  local buf = vim.uri_to_bufnr(uri)
  local pos = params.range.start
  local info = analyze(buf, pos.line, pos.character)
  if not info then
    return {}
  end
  local actions = {}
  for mi, m in ipairs(info.members) do
    for ci, c in ipairs(info.ctors) do
      if c.node:type() == 'declaration' or not initializes(c.node, m.name, buf) then
        local title = ('Add `%s` to constructor'):format(m.name)
        if #info.ctors > 1 then
          title = ('%s `%s%s`'):format(title, info.cname, (get_text(c.list, buf):gsub('%s+', ' ')))
        end
        table.insert(actions, {
          title = title,
          kind = 'refactor.rewrite',
          command = {
            title = title,
            command = COMMAND,
            arguments = { { uri = uri, line = pos.line, col = pos.character, member = mi, ctor = ci } },
          },
        })
      end
    end
  end
  return actions
end

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = 'C++ actions' })
end

function M.run(command)
  local a = command.arguments[1]
  local buf = vim.uri_to_bufnr(a.uri)
  local info = analyze(buf, a.line, a.col)
  local m = info and info.members[a.member]
  local c = info and info.ctors[a.ctor]
  if not (m and c) then
    return notify('The member or constructor has changed; run the action again', vim.log.levels.WARN)
  end

  local pname = param_name(m.name)
  local param = param_type(info.decl, m.declarator, buf, scalar_names(info.root, buf)) .. ' ' .. pname
  local at = insert_index(c.params)

  local changes = {}
  local function add(b, edit)
    local uri = vim.uri_from_bufnr(b)
    changes[uri] = changes[uri] or {}
    table.insert(changes[uri], edit)
  end

  local def_buf, def = buf, c.node
  if c.node:type() == 'declaration' then
    def_buf, def = find_definition(buf, info.cname, c)
    if not def then
      return notify(('No definition found for %s%s'):format(info.cname, get_text(c.list, buf)),
        vim.log.levels.WARN)
    end
    add(buf, param_edit(c.list, c.params, at, param))
  end
  if initializes(def, m.name, def_buf) then
    return notify(('That constructor already initializes `%s`'):format(m.name), vim.log.levels.WARN)
  end

  local def_list = def:field('declarator')[1]:field('parameters')[1]
  add(def_buf, param_edit(def_list, params_of(def_list, def_buf), at, param))
  add(def_buf, init_edit(def, m.name, ('%s(%s)'):format(m.name, pname), member_order(info.body, buf), def_buf))
  vim.lsp.util.apply_workspace_edit({ changes = changes }, 'utf-8')

  if def_buf ~= buf then
    notify(('Updated %s'):format(vim.fn.fnamemodify(vim.api.nvim_buf_get_name(def_buf), ':~:.')))
  end
end

-- The server ------------------------------------------------------------------------------

function M.server(dispatchers)
  local closing = false
  local next_id = 0
  return {
    request = function(method, params, callback)
      next_id = next_id + 1
      local err, result
      if method == 'initialize' then
        result = {
          capabilities = {
            positionEncoding = 'utf-8',
            codeActionProvider = { codeActionKinds = { 'refactor.rewrite' } },
          },
          serverInfo = { name = M.name },
        }
      elseif method == 'textDocument/codeAction' then
        local ok, res = pcall(code_actions, params)
        if ok then
          result = res
        else
          result = {}
          notify(res, vim.log.levels.ERROR)
        end
      elseif method ~= 'shutdown' then
        err = vim.lsp.rpc_response_error(vim.lsp.protocol.ErrorCodes.MethodNotFound)
      end
      -- The client records a request only after this returns, so the reply waits a tick.
      vim.schedule(function() callback(err, result) end)
      return true, next_id
    end,
    notify = function(method)
      if method == 'exit' then
        closing = true
        dispatchers.on_exit(0, 0)
      end
      return true
    end,
    is_closing = function() return closing end,
    terminate = function()
      if not closing then
        closing = true
        dispatchers.on_exit(0, 0)
      end
    end,
  }
end

M.config = {
  name = M.name,
  cmd = M.server,
  commands = { [COMMAND] = M.run },
}

return M

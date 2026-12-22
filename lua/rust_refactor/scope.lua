local M = {}
local api = vim.api

-- Positions are zero-based byte offsets, with an exclusive end.
function M.visual(buf)
  local mode = vim.fn.visualmode()
  assert(mode == 'v' or mode == 'V', 'Select characters or lines, not a block')
  local a, b = api.nvim_buf_get_mark(buf, '<'), api.nvim_buf_get_mark(buf, '>')
  local line = api.nvim_buf_get_lines(buf, b[1] - 1, b[1], false)[1]
  local finish = math.min(b[2], #line)
  if mode == 'V' then
    a[2], finish = 0, #line
  elseif vim.o.selection ~= 'exclusive' and finish < #line then
    finish = finish + #vim.fn.strcharpart(line:sub(finish + 1), 0, 1)
  end
  return { a[1] - 1, a[2], b[1] - 1, finish }
end

local function enclosing(root, row, col)
  local node = root:named_descendant_for_range(row, col, row, col)
  while node and node:type() ~= 'function_item' do
    node = node:parent()
  end
  return node
end

function M.capture(buf, range, strict)
  assert(vim.bo[buf].filetype == 'rust', 'Open a Rust buffer first')
  local root = vim.treesitter.get_parser(buf, 'rust'):parse()[1]:root()
  local cursor = api.nvim_win_get_cursor(0)
  local row, col = cursor[1] - 1, cursor[2]
  if range then
    local selected =
      table.concat(api.nvim_buf_get_text(buf, range[1], range[2], range[3], range[4], {}), '\n')
    assert(selected:find('%S'), 'Empty selection')
    local leading = selected:match('^%s*')
    local _, count = leading:gsub('\n', '')
    row = range[1] + count
    col = (count == 0 and range[2] or 0) + #leading:match('[^\n]*$')
  end
  local fn = enclosing(root, row, col)
  assert(fn and not fn:has_error(), 'Place the cursor or selection inside a valid Rust function')
  local body = fn:field('body')[1]
  local sr, sc, er, ec = body:range()
  local fr, fc = fn:start()
  local source = vim.treesitter.get_node_text(fn, buf)
  local offsets = { [fr] = -fc }
  local row_index = fr
  for pos in source:gmatch('()\n') do
    row_index = row_index + 1
    offsets[row_index] = pos
  end
  local function offset(r, c)
    assert(offsets[r], 'Select code within one function body')
    return offsets[r] + c
  end
  local left, right = offset(sr, sc + 1), offset(er, ec - 1)
  local focus = source:sub(left + 1, right)
  local target = { sr, sc + 1, er, ec - 1 }
  if range then
    local a, b = offset(range[1], range[2]), offset(range[3], range[4])
    assert(a >= left and b <= right, 'Select code within one function body')
    focus = source:sub(a + 1, b)
    if strict then
      left, right, target = a, b, range
    end
  end
  return {
    buf = buf,
    tick = api.nvim_buf_get_changedtick(buf),
    target = target,
    source = source,
    focus = focus,
    original = source:sub(left + 1, right),
    before = source:sub(1, left),
    after = source:sub(right + 1),
    strict = strict,
    body_start = offset(sr, sc),
  }
end

function M.validate(ctx, result)
  assert(type(result) == 'table', 'Invalid Ollama response')
  if result.replacement == '' then
    return
  end
  local code = result.replacement
  -- Some models echo the original signature. Only unwrap an exact match.
  if not ctx.strict and type(code) == 'string' then
    code = vim.trim(code)
    if vim.startswith(code, ctx.before) and vim.endswith(code, ctx.after) then
      code = code:sub(#ctx.before + 1, -#ctx.after - 1)
    end
  end
  assert(
    type(code) == 'string'
      and code:find('%S')
      and not code:find('%z')
      and not code:match('^%s*```')
      and not code:match('^%s*fn%s'),
    'Invalid replacement'
  )
  local index, bound = ctx.focus:match('for%s+([%w_]+)%s+in%s+0%s*%.%.%s*([%w_]+)%s*{')
  if index and ctx.focus:find('%[%s*' .. index .. '%s*%]') then
    assert(
      not code:find('%.take%s*%(%s*' .. bound .. '%s*%)')
        or ctx.original:find('%.take%s*%(%s*' .. bound .. '%s*%)'),
      'Rejected take() because it can silently truncate an indexed range'
    )
  end
  local fallback = ctx.focus:match('None%s*=>%s*([^,}]+)')
  if
    fallback
    and fallback:find('[%(%/%*%+%%%-]')
    and code:find('%.unwrap_or%s*%(')
    and not ctx.original:find('%.unwrap_or%s*%(')
  then
    error('Rejected eager fallback evaluation. Use unwrap_or_else for computed defaults')
  end
  local original = ctx.original
  assert(original:find('%S'), 'Empty function body')
  local prefix, suffix = original:match('^%s*'), original:match('%s*$')
  local indent = prefix:match('[^\n]*$')
  code = vim.trim(code)
  -- The model returns a fragment with relative indentation.
  if indent ~= '' then
    code = code:gsub('\n([^\n])', '\n' .. indent .. '%1')
  end
  code = prefix .. code .. suffix
  if code == original then
    return
  end
  local candidate = ctx.before .. code .. ctx.after
  local root = vim.treesitter.get_string_parser(candidate, 'rust'):parse()[1]:root()
  local fn = root:named_child(0)
  assert(
    not root:has_error()
      and root:named_child_count() == 1
      and fn:type() == 'function_item'
      and select(3, fn:end_()) == #candidate
      and select(3, fn:field('body')[1]:start()) == ctx.body_start,
    'Rejected invalid Rust or a change outside the function body'
  )
  return code, candidate
end

function M.current(ctx)
  return api.nvim_buf_is_loaded(ctx.buf) and api.nvim_buf_get_changedtick(ctx.buf) == ctx.tick
end

function M.apply(ctx, code)
  assert(M.current(ctx), 'Buffer changed. Run RustRefactor again')
  local t = ctx.target
  api.nvim_buf_set_text(ctx.buf, t[1], t[2], t[3], t[4], vim.split(code, '\n', { plain = true }))
end
return M

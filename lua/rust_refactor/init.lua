local api = vim.api
local scope = require('rust_refactor.scope')
local M = {}
local config =
  { model = 'qwen2.5-coder:7b', timeout = 90000, scope = 'function', port = 11434, keymaps = true }
local pending, preview

local function notify(msg, level)
  vim.notify('Rust Refactor: ' .. tostring(msg), level or vim.log.levels.INFO)
end

local function guarded(fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then
    notify(err, vim.log.levels.ERROR)
  end
end

function M.cancel()
  if pending then
    vim.fn.jobstop(pending)
    pending = nil
  end
  local old = preview
  preview = nil
  if old then
    for _, win in ipairs(old.windows) do
      if api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win) == old.buffers[win] then
        api.nvim_win_close(win, false)
      end
    end
    if api.nvim_win_is_valid(old.origin) then
      api.nvim_set_current_win(old.origin)
    end
  end
end

local request
local function show(ctx, result)
  assert(scope.current(ctx), 'Buffer changed. Run Rust Refactor again')
  local code, candidate = scope.validate(ctx, result)
  if not code then
    return notify('No changes suggested')
  end
  M.cancel()
  local view = { windows = {}, buffers = {}, origin = api.nvim_get_current_win() }
  preview = view

  local function feedback()
    vim.ui.input({ prompt = 'Revise suggestion > ' }, function(text)
      if preview ~= view or not text or vim.trim(text) == '' then
        return
      end
      local next_ctx = vim.tbl_extend('force', ctx, {
        previous = result.replacement,
        feedback = (ctx.feedback and ctx.feedback .. '\n' or '') .. vim.trim(text),
      })
      guarded(request, next_ctx, true)
    end)
  end

  local function pane(title, source)
    local win = api.nvim_get_current_win()
    table.insert(view.windows, win)
    local buf = api.nvim_get_current_buf()
    view.buffers[win] = buf
    vim.bo[buf].buflisted = false
    vim.bo[buf].buftype = 'nofile'
    vim.bo[buf].bufhidden = 'wipe'
    vim.bo[buf].swapfile = false
    api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(source, '\n', { plain = true }))
    vim.bo[buf].modifiable = false
    vim.bo[buf].syntax = 'rust'
    vim.wo.winbar = ' Rust Refactor · ' .. title
    vim.wo.number = false
    vim.wo.relativenumber = false
    vim.cmd('diffthis')
    vim.wo.foldenable = false
    vim.wo.foldcolumn = '0'
    vim.wo.wrap = false
    local function key(k, fn)
      vim.keymap.set('n', k, fn, { buffer = buf, nowait = true, silent = true })
    end
    key('y', function()
      M.cancel()
      guarded(scope.apply, ctx, code)
    end)
    key('f', feedback)
    key('<leader>rm', M.choose_model)
    key('r', function()
      ctx.retry = true
      guarded(request, ctx, true)
    end)
    key('<Tab>', function()
      local other = view.windows[win == view.windows[1] and 2 or 1]
      if api.nvim_win_is_valid(other) then
        api.nvim_set_current_win(other)
      end
    end)
    for _, k in ipairs({ 'q', 'n', '<Esc>' }) do
      key(k, M.cancel)
    end
    api.nvim_create_autocmd('WinClosed', {
      pattern = tostring(win),
      once = true,
      callback = function()
        vim.schedule(function()
          if preview == view then
            M.cancel()
          end
        end)
      end,
    })
  end

  vim.cmd('tabnew')
  pane('Original', ctx.source)
  vim.cmd('rightbelow vnew')
  pane(ctx.strict and 'Suggested selection' or 'Suggested function', candidate)
  vim.cmd('diffupdate')
  local first = (vim.text and vim.text.diff or vim.diff)(
    ctx.source .. '\n',
    candidate .. '\n',
    { result_type = 'indices' }
  )[1]
  if first then
    api.nvim_win_set_cursor(0, { math.max(1, first[3]), 0 })
    vim.cmd('normal! zz')
  end
  vim.cmd('syncbind')
  api.nvim_set_current_win(view.windows[2])
  local reason = type(result.explanation) == 'string' and result.explanation:gsub('%s+', ' ') or ''
  vim.wo[view.windows[1]].statusline = ' y accept   n reject   f feedback   r retry   Tab swap'
  vim.wo[view.windows[2]].statusline = ' ' .. reason:gsub('%%', '%%%%')
  notify('y accept   n reject   f feedback   r retry   Tab swap')
end

request = function(ctx, revision)
  assert(scope.current(ctx), 'Buffer changed. Run Rust Refactor again')
  local selected = (ctx.strict or ctx.focus ~= ctx.original) and ctx.focus or ''
  local size = #ctx.source + #selected + #(ctx.previous or '') + #(ctx.feedback or '')
  assert(size <= 7500, 'Request too large for the configured context')
  if not revision then
    M.cancel()
  end
  if pending then
    vim.fn.jobstop(pending)
    pending = nil
  end
  local job
  job = require('rust_refactor.ollama').request(ctx, config, function(ok, result)
    if pending ~= job then
      return
    end
    pending = nil
    if ok then
      guarded(show, ctx, result)
    else
      notify(result, vim.log.levels.ERROR)
    end
  end)
  pending = job
  notify('Waiting for ' .. config.model .. ' …  :RustRefactorCancel to stop')
end

function M.run(mode, range)
  guarded(function()
    local buf = api.nvim_get_current_buf()
    if mode == 'visual' or mode == 'strict' then
      range = scope.visual(buf)
    end
    local strict = mode == 'strict' or (range ~= nil and config.scope == 'selection')
    request(scope.capture(buf, range, strict))
  end)
end

function M.options()
  return vim.deepcopy(config)
end

function M.setup(opts)
  local next_config = vim.tbl_extend('force', config, opts or {})
  assert(
    type(next_config.port) == 'number'
      and next_config.port % 1 == 0
      and next_config.port >= 1
      and next_config.port <= 65535,
    'Invalid Ollama port'
  )
  assert(type(next_config.timeout) == 'number' and next_config.timeout > 0, 'Invalid timeout')
  assert(
    type(next_config.model) == 'string'
      and next_config.model ~= ''
      and not next_config.model:match('cloud$'),
    'Choose a local model'
  )
  assert(next_config.scope == 'function' or next_config.scope == 'selection', 'Invalid edit scope')
  config = next_config
end

function M.choose_model()
  local job = vim.fn.jobstart({
    'curl',
    '-q',
    '-fsS',
    '--noproxy',
    '*',
    '--max-time',
    '5',
    'http://127.0.0.1:' .. config.port .. '/api/tags',
  }, {
    stdout_buffered = true,
    on_stdout = vim.schedule_wrap(function(_, data)
      guarded(function()
        local ok, reply = pcall(vim.json.decode, table.concat(data, '\n'))
        assert(ok and type(reply.models) == 'table', 'Cannot list models. Is Ollama running?')
        local models = {}
        for _, entry in ipairs(reply.models) do
          if
            not entry.remote_model
            and not entry.remote_host
            and not entry.name:match('cloud$')
          then
            table.insert(models, entry.name)
          end
        end
        assert(#models > 0, 'No local models installed')
        table.sort(models)
        vim.ui.select(
          models,
          { prompt = 'Rust Refactor model (current ' .. config.model .. ')' },
          function(model)
            if model then
              config.model = model
              notify('Using ' .. model .. ' for this session')
            end
          end
        )
      end)
    end),
  })
  if job <= 0 then
    notify('Could not start curl', vim.log.levels.ERROR)
  end
end

function M.attach(buf)
  if not config.keymaps or vim.bo[buf].buftype ~= '' then
    return
  end
  local function map(mode, key, action, desc)
    if
      vim.api.nvim_buf_call(buf, function()
        return vim.fn.maparg(key, mode) == ''
      end)
    then
      vim.keymap.set(mode, key, action, { buffer = buf, silent = true, desc = desc })
    end
  end
  map(
    'x',
    '<leader>ri',
    ":<C-u>lua require('rust_refactor').run('visual')<CR>",
    'Rust Refactor selection with function context'
  )
  map(
    'x',
    '<leader>rs',
    ":<C-u>lua require('rust_refactor').run('strict')<CR>",
    'Rust Refactor selection only'
  )
  map('n', '<leader>rm', M.choose_model, 'Choose local Rust Refactor model')
  map('n', '<leader>rf', function()
    M.run()
  end, 'Rust Refactor function')
end
return M

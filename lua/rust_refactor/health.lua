local M = {}
function M.check()
  local h = vim.health or require('health')
  local start = h.start or h.report_start
  local ok = h.ok or h.report_ok
  local err = h.error or h.report_error
  local warn = h.warn or h.report_warn
  start('Rust Refactor')
  if vim.fn.has('nvim-0.9.4') == 1 then
    ok('Neovim version supported')
  else
    err('Use Neovim 0.9.4 or newer')
  end
  local loaded = pcall(function()
    local parser = vim.treesitter.get_string_parser('fn demo() {}', 'rust')
    assert(parser:parse()[1])
  end)
  if loaded then
    ok('Rust parser loaded')
  else
    err('Install a compatible Rust Tree-sitter parser and restart Neovim')
  end
  if vim.fn.executable('curl') == 0 then
    return err('Install curl and add it to PATH')
  end
  ok('curl found')
  local opts = require('rust_refactor').options()
  local response = vim.fn.system({
    'curl',
    '-q',
    '-fsS',
    '--noproxy',
    '*',
    '--max-time',
    '3',
    'http://127.0.0.1:' .. opts.port .. '/api/tags',
  })
  local parsed, data = pcall(vim.json.decode, response)
  if vim.v.shell_error ~= 0 or not parsed or type(data) ~= 'table' or not data.models then
    return warn(
      'Cannot reach Ollama on port ' .. opts.port .. '. Start Ollama or set port in setup().'
    )
  end
  ok('Ollama reachable')
  for _, entry in ipairs(data.models) do
    if entry.name == opts.model or entry.name == opts.model .. ':latest' then
      return ok('Installed model: ' .. entry.name)
    end
  end
  warn('Select an installed model with :RustRefactorModel or run ollama pull ' .. opts.model)
end
return M

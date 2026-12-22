if vim.g.loaded_rust_refactor then
  return
end
vim.g.loaded_rust_refactor = true
local api = vim.api
api.nvim_create_autocmd('FileType', {
  pattern = 'rust',
  callback = function(ev)
    require('rust_refactor').attach(ev.buf)
  end,
})
api.nvim_create_user_command('RustRefactor', function(opts)
  local range
  if opts.range > 0 then
    range = { opts.line1 - 1, 0, opts.line2 - 1, #vim.fn.getline(opts.line2) }
  end
  require('rust_refactor').run('command', range)
end, { range = true, desc = 'Preview idiomatic Rust for a function or line range' })
api.nvim_create_user_command('RustRefactorCancel', function()
  require('rust_refactor').cancel()
end, {})
api.nvim_create_user_command('RustRefactorModel', function()
  require('rust_refactor').choose_model()
end, { desc = 'Choose an installed Ollama model for this session' })
-- A plugin manager may load us after the initial FileType event.
for _, buf in ipairs(api.nvim_list_bufs()) do
  if api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == 'rust' then
    require('rust_refactor').attach(buf)
  end
end

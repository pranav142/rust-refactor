-- Run from the checkout root. Do not load a user's init.lua or other plugins.
local ok, err = xpcall(function()
  vim.opt.runtimepath:prepend(vim.fn.getcwd())
  if vim.env.RUST_REFACTOR_RUNTIME then
    vim.opt.runtimepath:prepend(vim.env.RUST_REFACTOR_RUNTIME)
  else
    for _, path in
      ipairs(vim.fn.globpath(vim.o.packpath, 'pack/*/start/*/parser/rust.*', false, true))
    do
      vim.opt.runtimepath:append(vim.fn.fnamemodify(path, ':h:h'))
    end
  end
  dofile('tests/test.lua')
  dofile('tests/bench.lua')
end, debug.traceback)
if not ok then
  print(err)
  vim.cmd('cquit 1')
end
vim.cmd('quitall!')

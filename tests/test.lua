vim.g.mapleader = ' '
vim.cmd('runtime plugin/rust_refactor.lua')
local scope = require('rust_refactor.scope')
local api = vim.api
local buf = api.nvim_get_current_buf()
vim.bo.filetype = 'rust'
local lines = {
  'fn sum(values: &[i32], n: usize) -> i32 {',
  '    let mut sum = 0;',
  '    for i in 0..n { sum += values[i]; }',
  '    sum',
  '}',
  'fn other() {}',
}
api.nvim_buf_set_lines(buf, 0, -1, false, lines)
local ctx = scope.capture(buf, { 2, 0, 2, #lines[3] }, false)
local function check(c, s)
  return scope.validate(c, { replacement = s })
end
local code = check(ctx, 'values[..n].iter().sum()')
assert(code == '\n    values[..n].iter().sum()\n', code)
assert(check(ctx, ctx.before .. code .. ctx.after) == code)
assert(not pcall(check, ctx, 'fn renamed() { 1 }'))
assert(not pcall(check, ctx, '0 } fn evil() {'))
assert(not pcall(check, ctx, 'let = ;'))
assert(not pcall(check, ctx, 'values.iter().take(n).sum()'))
assert(not pcall(scope.capture, buf, { 2, 0, 5, 3 }, true))
local saved_request = require('rust_refactor.ollama').request
local count, last = 0, nil
require('rust_refactor.ollama').request = function(c, _, cb)
  count = count + 1
  last = c
  vim.schedule(function()
    cb(true, {
      replacement = c.feedback and 'values[..n].iter().copied().sum()'
        or c.strict and 'sum += values[..n].iter().sum::<i32>();'
        or 'values[..n].iter().sum()',
      explanation = 'Use sum',
    })
  end)
  return 123 + count
end
local function keys(s)
  api.nvim_feedkeys(api.nvim_replace_termcodes(s, true, false, true), 'xt', false)
end
local function waitpreview(old)
  assert(
    vim.wait(500, function()
      return (not old or not api.nvim_win_is_valid(old))
        and vim.wo.diff
        and #api.nvim_tabpage_list_wins(0) == 2
    end),
    'missing preview'
  )
end
keys('3GV ri')
waitpreview()
local right = api.nvim_get_current_win()
assert(not vim.bo.modifiable and vim.fn.getline(2) == '    values[..n].iter().sum()')
keys('<Tab>')
assert(vim.wo.diff and not vim.bo.modifiable and vim.fn.getline(2) == lines[2])
assert(api.nvim_win_get_position(0)[2] < api.nvim_win_get_position(right)[2])
local input = vim.ui.input
vim.ui.input = function(_, cb)
  cb(nil)
end
keys('f')
assert(count == 1)
vim.ui.input = function(_, cb)
  cb('Use copied()')
end
keys('f')
vim.ui.input = input
waitpreview(right)
assert(last.feedback == 'Use copied()' and last.previous == 'values[..n].iter().sum()')
assert(vim.fn.getline(2) == '    values[..n].iter().copied().sum()')
right = api.nvim_get_current_win()
keys('r')
waitpreview(right)
assert(last.feedback == 'Use copied()')
keys('n')
assert(#api.nvim_list_tabpages() == 1 and not vim.wo.diff)
assert(count == 3 and vim.deep_equal(lines, api.nvim_buf_get_lines(buf, 0, -1, false)))
-- Closing one pane manually should clean up its sibling and restore the source.
keys('3GV ri')
waitpreview()
vim.cmd('close')
assert(vim.wait(500, function()
  return api.nvim_get_current_buf() == buf
end))
assert(#api.nvim_list_tabpages() == 1)
keys('3GV rs')
waitpreview()
keys('y')
assert(vim.fn.getline(3) == '    sum += values[..n].iter().sum::<i32>();', vim.fn.getline(3))
assert(vim.fn.getline(2) == lines[2])
assert(not pcall(scope.apply, ctx, code))
keys('u')
assert(vim.deep_equal(lines, api.nvim_buf_get_lines(buf, 0, -1, false)))
keys('2G rf')
waitpreview()
keys('y')
assert(vim.fn.getline(4) == lines[6])
assert(vim.fn.getline(2) == '    values[..n].iter().sum()')
api.nvim_buf_set_lines(
  buf,
  0,
  -1,
  false,
  { 'impl T {', '    fn method(&self) {', '        let π = 1;', '    }', '}' }
)
keys('3G0fπv<Esc>')
local method = scope.capture(buf, scope.visual(buf), true)
assert(method.original == 'π', method.original)
assert(check(method, 'number') == 'number')
assert(not pcall(check, method, 'fn bad() {}'))
assert(not scope.validate(method, { replacement = '' }))
api.nvim_buf_set_lines(buf, 0, -1, false, { 'fn outer() {', '    fn inner() { let x = 1; }', '}' })
api.nvim_win_set_cursor(0, { 2, 18 })
assert(scope.capture(buf).source == 'fn inner() { let x = 1; }')
require('rust_refactor.ollama').request = saved_request
local ollama = require('rust_refactor.ollama')
local revision = vim.tbl_extend(
  'force',
  ctx,
  { previous = 'values[..n].iter().sum()', feedback = 'Please use fold' }
)
local payload = ollama.payload(revision, { model = 'test:7b' })
assert(payload.model == 'test:7b')
local prompt = payload.messages[2].content
assert(prompt:find(revision.previous, 1, true) and prompt:find(revision.feedback, 1, true))
assert(not prompt:find('zero-initialized', 1, true))
assert(require('rust_refactor.examples')(revision) == '')
assert(require('rust_refactor.examples')({ strict = true, focus = 'return false' }) == '')
assert(vim.fn.exists(':RustRefactorModel') == 2)
if vim.env.RUST_REFACTOR_MODEL then
  local chosen
  local select_model = vim.ui.select
  vim.ui.select = function(models, _, cb)
    chosen = vim.tbl_contains(models, vim.env.RUST_REFACTOR_MODEL)
    cb(chosen and vim.env.RUST_REFACTOR_MODEL or nil)
  end
  vim.cmd('RustRefactorModel')
  assert(vim.wait(6000, function()
    return chosen ~= nil
  end) and chosen, 'Model missing from picker')
  vim.ui.select = select_model
  local answer
  saved_request(
    revision,
    { model = vim.env.RUST_REFACTOR_MODEL, timeout = 90000 },
    function(ok, result)
      answer = { ok, result }
    end
  )
  assert(vim.wait(95000, function()
    return answer ~= nil
  end))
  assert(answer[1], answer[2])
  print('Feedback response', answer[2].replacement)
  local ok, code = pcall(scope.validate, revision, answer[2])
  vim.g.rust_refactor_feedback_passed = ok
    and code ~= nil
    and code:find('.fold(', 1, true) ~= nil
    and code:find('values[..n]', 1, true) ~= nil
end

-- Respect another configuration's leader and pre-existing buffer-local mapping.
local plugin = require('rust_refactor')
local original = plugin.options()
assert(not pcall(plugin.setup, { port = 65536 }))
assert(not pcall(plugin.setup, { scope = 'file' }))
assert(vim.deep_equal(original, plugin.options()))
vim.g.mapleader = ','
vim.cmd('enew!')
vim.keymap.set('n', ',rf', '<Nop>', { buffer = true })
vim.bo.filetype = 'rust'
assert(vim.fn.maparg(',rf', 'n') == '<Nop>')
assert(vim.fn.maparg(',ri', 'x') ~= '')
plugin.setup({ keymaps = false })
vim.cmd('enew!')
vim.bo.filetype = 'rust'
assert(vim.fn.maparg(',ri', 'x') == '')
plugin.setup(original)
print('Rust Refactor editor tests passed')

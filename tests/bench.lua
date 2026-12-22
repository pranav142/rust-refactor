local scope = require('rust_refactor.scope')
local api = vim.api
local buf = api.nvim_get_current_buf()
vim.bo.filetype = 'rust'
local model = vim.env.RUST_REFACTOR_MODEL
local cases = dofile('tests/cases.lua')
local alternatives = {
  ok_or = 'maybe.ok_or_else(|| 7)',
  default = 'item.unwrap_or_else(|| 42)',
  flatten = 'xs.into_iter().filter_map(|v| v).collect()',
  position = 'xs.iter().position(|&v| v == 2)',
}
local passed, reviewed = 0, 0
local tests = {}
for _, case in ipairs(cases) do
  local name, sig, body, expected, args = unpack(case)
  local source = 'fn demo' .. sig .. ' { ' .. body .. ' }'
  api.nvim_buf_set_lines(buf, 0, -1, false, { source })
  api.nvim_win_set_cursor(0, { 1, 4 })
  local ctx = scope.capture(buf)
  local function validate(replacement)
    local _, candidate = scope.validate(ctx, { replacement = replacement })
    assert(candidate)
    return candidate
  end
  assert(require('rust_refactor.examples')(ctx) ~= '', 'Missing guidance for ' .. name)
  if name == 'lazy' then
    assert(not pcall(validate, 'item.unwrap_or(60 / (d + 1))'))
  end
  for i, variant in ipairs({ expected, alternatives[name] }) do
    local reference = validate(variant)
    local test = {
      '#[test] fn ' .. name .. '_' .. i .. '() {',
      source,
      (reference:gsub('fn demo', 'fn revised', 1)),
    }
    for _, arg in ipairs(args) do
      table.insert(
        test,
        ('assert_eq!(std::panic::catch_unwind(|| demo(%s)).ok(),std::panic::catch_unwind(|| revised(%s)).ok());'):format(
          arg,
          arg
        )
      )
    end
    table.insert(test, '}')
    vim.list_extend(tests, test)
  end
  if model then
    local done
    require('rust_refactor.ollama').request(
      ctx,
      { model = model, timeout = 90000 },
      function(ok, result)
        done = { ok, result }
      end
    )
    assert(vim.wait(95000, function()
      return done ~= nil
    end))
    assert(done[1], done[2])
    local replacement = done[2].replacement
    local valid, actual = pcall(validate, replacement)
    if valid then
      replacement = actual:sub(#ctx.before + 1, -#ctx.after - 1)
    end
    local exact = valid and replacement:gsub('%s', '') == expected:gsub('%s', '')
    local alt = valid
      and alternatives[name]
      and replacement:gsub('%s', '') == alternatives[name]:gsub('%s', '')
    if exact then
      passed = passed + 1
    elseif alt then
      reviewed = reviewed + 1
    end
    print(
      name,
      exact and 'MATCH' or alt and 'ALTERNATIVE' or valid and 'REVIEW' or 'INVALID',
      replacement
    )
  end
end
if model then
  print(
    model,
    passed .. '/' .. #cases .. ' reference matches, ' .. reviewed .. ' tested alternatives'
  )
end
-- Only execute hand-written fixtures, never untrusted model output.
local path = vim.fn.tempname() .. (vim.fn.has('win32') == 1 and '.exe' or '')
vim.fn.writefile(tests, path .. '.rs')
local output = vim.fn.system({
  'rustc',
  '--edition=2021',
  '--test',
  path .. '.rs',
  '--crate-name',
  'rust_refactor_tests',
  '-o',
  path,
})
assert(vim.v.shell_error == 0, output)
output = vim.fn.system({ path })
assert(vim.v.shell_error == 0, output)
print(output)
vim.fn.delete(path)
vim.fn.delete(path .. '.rs')
if model then
  assert(vim.g.rust_refactor_feedback_passed, 'Feedback did not preserve the bounded fold')
  assert(passed + reviewed == #cases, 'Inspect live suggestions marked REVIEW or INVALID')
end

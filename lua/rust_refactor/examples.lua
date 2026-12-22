-- Choose one small analogy. Sending every example encourages copying unrelated code.
local rules = {
  {
    'match.-Ok.-=>%s*Ok.-Err.-=>%s*Err%([^%)]-[%+%*%-]',
    'match r { Ok(v) => Ok(v), Err(e) => Err(e * 2) }',
    'r.map_err(|e| e * 2)',
    'Transform errors only if success passes through unchanged.',
  },
  {
    'match.-Some.-=>.-%.parse.-None%s*=>%s*None',
    'match input { Some(t) => t.parse::<u64>().ok(), None => None }',
    'input.and_then(|t| t.parse::<u64>().ok())',
    'Flatten nested optional computations.',
  },
  {
    'match.-Some.-=>%s*Ok.-None%s*=>%s*Err',
    'match opt { Some(x) => Ok(x), None => Err(4) }',
    'opt.ok_or(4)',
    'Use ok_or_else for a computed error.',
  },
  {
    'match.-Some.-None%s*=>[^}]*%(',
    'match opt { Some(x) => x, None => make_default() }',
    'opt.unwrap_or_else(make_default)',
    'The fallback must remain lazy. Pass a closure if arguments are required.',
  },
  {
    'if let Ok',
    'for t in words { if let Ok(v) = t.parse::<u64>() { numbers.push(v); } }',
    'words.iter().filter_map(|t| t.parse::<u64>().ok()).collect()',
    'Skip failed parses only if the loop did.',
  },
  {
    'if let Some',
    'for opt in options { if let Some(y) = opt { result.push(y); } }',
    'options.into_iter().flatten().collect()',
    'For owned options preserve ownership and order.',
  },
  {
    'return Err',
    'let y = match res { Ok(a) => a, Err(e) => return Err(e) };',
    'let y = res?;',
    'Keep statements after error propagation.',
  },
  {
    'match.-Some.-=>%s*Some',
    'match opt { Some(x) => Some(x * 4), None => None }',
    'opt.map(|x| x * 4)',
    'Transform only the Some branch.',
  },
  {
    'match.-Some.-=>%s*true',
    'match opt { Some(_) => true, None => false }',
    'opt.is_some()',
    'Check the direction of the boolean.',
  },
  {
    'match.-Some.-None%s*=>',
    'match opt { Some(x) => x, None => 9 }',
    'opt.unwrap_or(9)',
    'Use unwrap_or_else for a computed fallback to preserve laziness.',
  },
  {
    'match.-Ok.-=>%s*Ok',
    'match res { Ok(x) => Ok(x - 1), Err(e) => Err(e) }',
    'res.map(|x| x - 1)',
    'Pass errors through unchanged.',
  },
  {
    'match.-=>%s*true.-_.*=>%s*false',
    'match tag { 1 | 3 => true, _ => false }',
    'matches!(tag, 1 | 3)',
    'Preserve guards and patterns.',
  },
  {
    'return Some%(%w+%).-None',
    'for &v in data { if v == 4 { return Some(v); } } None',
    'data.iter().copied().find(|&v| v == 4)',
    'For copied values use copied before find. For an index use position.',
  },
  {
    'return false',
    'for &v in data { if v < 1 { return false; } } true',
    'data.iter().all(|&v| v >= 1)',
    'Negate the rejection predicate. Empty input returns true.',
  },
  {
    'return true',
    'for &v in data { if v == 1 { return true; } } false',
    'data.iter().any(|&v| v == 1)',
    'Keep the success predicate. Empty input returns false.',
  },
  {
    'if .-%.push%(',
    'for &v in data { if v < 5 { result.push(v * 2); } }',
    'data.iter().copied().filter(|&v| v < 5).map(|v| v * 2).collect()',
    'Replace a fresh vector plus loop and tail expression together.',
  },
  {
    '%.push%(',
    'for &v in data { result.push(v + 1); }',
    'data.iter().map(|&v| v + 1).collect()',
    'Preserve order. Only replace fresh vector initialization and its tail expression together.',
  },
  {
    'if .-%+=%s*1%s*;',
    'for &v in data { if v != 0 { total += 1; } }',
    'data.iter().filter(|&&v| v != 0).count()',
    'count returns usize. A filter over slice.iter() receives a double reference.',
  },
  {
    '%*=',
    'let mut total = 1; for &v in data { total *= v; } total',
    'data.iter().product()',
    'Keep multiplicative identity on empty input.',
  },
  {
    'for .-=%s*[%w_]+%s*[%*%+%-]',
    'let mut s = 1; for &v in data { s = s * 3 - v; } s',
    'data.iter().fold(1, |s, &v| s * 3 - v)',
    'Keep the initial state and operation order.',
  },
  {
    '%+=',
    'let mut total = 0; for &v in data { total += v; } total',
    'data.iter().sum()',
    'Keep any range restrictions and the accumulator type.',
  },
  {
    'if .-{%s*true%s*}%s*else%s*{%s*false',
    'if a != b { true } else { false }',
    'a != b',
    'Use the condition directly.',
  },
}

return function(ctx)
  if ctx.feedback or ctx.strict then
    return ''
  end
  local body = ctx.focus:gsub('%s+', ' ')
  local fallback = body:match('None%s*=>%s*([^,}]+)')
  if
    fallback
    and fallback:find('[%(%/%*%+%%%-]')
    and body:match('Some%s*%((%w+)%)%s*=>%s*%1%s*,')
  then
    return 'Preserve lazy evaluation. Use .unwrap_or_else(|| '
      .. vim.trim(fallback)
      .. ') so the fallback runs only on None.'
  end
  if body:find('0%.%.%w+%.len%(%)') and body:find('return Some') then
    return 'For an index search, e.g. data[i] > 4 returning Some(i), use data.iter().position(|&v| v > 4).'
  end
  for _, r in ipairs(rules) do
    if body:find(r[1]) then
      local hint = ('Analogous example only: %s becomes %s. %s'):format(r[2], r[3], r[4])
      local collection = body:match('for%s+&?[%w_]+%s+in%s+([%a_][%w_]*)%s*{')
      if collection and r[3]:find('.fold(', 1, true) then
        hint = hint:gsub('data', collection)
      end
      return hint
    end
  end
  return ''
end

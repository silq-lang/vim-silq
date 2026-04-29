" indent/silq.vim — Indentation for Silq
"
" Mirrors the logic of silq-mode.el:
"   - tabs for structural indentation, spaces for alignment
"   - then/else align to their matching if using (base, align) pairs
"   - else chains align to the outermost if of the cascade
"   - closing delimiters align with their opener's line
"
" Because Vim's indentexpr collapses (base, align) into a single integer,
" lines requiring alignment (then/else) are handled via a custom <CR> mapping
" and == operator that write the tab+space prefix directly.

if exists("b:did_indent")
  finish
endif
let b:did_indent = 1

setlocal indentexpr=GetSilqIndent(v:lnum)
setlocal indentkeys=o,O,0{,0},0),0],!^F,=then,=else
setlocal autoindent
setlocal nosmartindent
setlocal tabstop=4
setlocal shiftwidth=4
setlocal expandtab!   " use real tabs

" ─── Helpers ────────────────────────────────────────────────────────────────

function! s:InStringOrComment(lnum, col)
  return synIDattr(synID(a:lnum, a:col, 1), 'name') =~# '\%(String\|Comment\)'
endfunction

function! SilqInStringOrComment()
  return synIDattr(synID(line('.'), col('.'), 1), 'name') =~# '\%(String\|Comment\)'
endfunction

function! s:PrevSignificantLine(lnum)
  let l = a:lnum - 1
  while l > 0
    let txt = getline(l)
    if txt !~# '^\s*\%($\|//\|/\*\|/+\)'
      return l
    endif
    let l -= 1
  endwhile
  return 0
endfunction

function! s:Stripped(lnum)
  return substitute(getline(a:lnum), '^\s*', '', '')
endfunction

" Return [base, align] where base is tabs*shiftwidth and align is extra spaces.
function! s:LineIndentSpec(lnum)
  let txt = getline(a:lnum)
  let sw  = shiftwidth()
  let tabs = 0
  let i = 0
  while i < len(txt) && txt[i] ==# "\t"
    let tabs += 1
    let i += 1
  endwhile
  let spaces = 0
  while i < len(txt) && txt[i] ==# ' '
    let spaces += 1
    let i += 1
  endwhile
  return [tabs * sw, spaces]
endfunction

" ─── Delimiter matching ──────────────────────────────────────────────────────

function! s:MatchingOpenIndent(lnum)
  call cursor(a:lnum, 1)
  call search('\S', 'W', a:lnum)
  let close = getline(a:lnum)[col('.')-1]
  let pairs = {'}': ['{','}'], ')': ['(', ')'], ']': ['[',']']}
  if !has_key(pairs, close)
    return -1
  endif
  let [op, cl] = pairs[close]
  let openpos = searchpairpos(escape(op,'['), '', escape(cl,']'), 'bnW',
        \ 'SilqInStringOrComment()')
  if openpos[0] == 0
    return -1
  endif
  return indent(openpos[0])
endfunction

function! s:ContainingBraceIndent(lnum)
  call cursor(a:lnum, 1)
  let openpos = searchpairpos('{', '', '}', 'bnW',
        \ 'SilqInStringOrComment()')
  if openpos[0] == 0 | return -1 | endif
  return indent(openpos[0])
endfunction

function! s:ContainingParenIndent(lnum)
  call cursor(a:lnum, 1)
  let openpos = searchpairpos('(\|\[', '', ')\|\]', 'bnW',
        \ 'SilqInStringOrComment()')
  if openpos[0] == 0 | return -1 | endif
  return indent(openpos[0])
endfunction

" ─── if-anchor search ───────────────────────────────────────────────────────

" Returns [base, align] pointing at the `if` token, or [] if not found.
" If the `if` is preceded by `else` on the same line, returns the line's own
" [base, align] (align to line start, not the `if` token).
function! s:MatchingIfAnchor(lnum)
  let sw = shiftwidth()
  let l  = a:lnum - 1
  while l > 0
    let txt = getline(l)
    let col = 0
    let found_col = -1
    while 1
      let c = match(txt, '\<if\>', col)
      if c < 0 | break | endif
      if !s:InStringOrComment(l, c+1)
        let found_col = c
      endif
      let col = c + 1
    endwhile
    if found_col >= 0
      let before = strpart(txt, 0, found_col)
      if before =~# '\<else\>\s*$'
        return s:LineIndentSpec(l)
      else
        let [base, existing_align] = s:LineIndentSpec(l)
        let indent_bytes = matchend(txt, '^\s*')
        let indent_col = strdisplaywidth(strpart(txt, 0, indent_bytes))
        let token_col  = strdisplaywidth(strpart(txt, 0, found_col))
        let token_offset = token_col - indent_col
        return [base, existing_align + token_offset]
      endif
    endif
    let l -= 1
  endwhile
  return []
endfunction

" ─── nested-if detection ────────────────────────────────────────────────────

function! s:LineIsNestedIfOpener(lnum)
  let stripped = s:Stripped(a:lnum)
  if stripped !~# '^\<\%(then\|else\)\>'
    return 0
  endif
  let txt = getline(a:lnum)
  let col = 0
  while 1
    let c = match(txt, '\<if\>', col)
    if c < 0 | return 0 | endif
    if !s:InStringOrComment(a:lnum, c+1)
      return 1
    endif
    let col = c + 1
  endwhile
endfunction

function! s:FirstIfAnchorOnLine(lnum)
  let txt = getline(a:lnum)
  let col = 0
  while 1
    let c = match(txt, '\<if\>', col)
    if c < 0 | return [] | endif
    if !s:InStringOrComment(a:lnum, c+1)
      let [base, existing_align] = s:LineIndentSpec(a:lnum)
      let txt2 = getline(a:lnum)
      let indent_bytes2 = matchend(txt2, '^\s*')
      let indent_col = strdisplaywidth(strpart(txt2, 0, indent_bytes2))
      let token_col  = strdisplaywidth(strpart(txt2, 0, c))
      let token_offset = token_col - indent_col
      return [base, existing_align + token_offset]
    endif
    let col = c + 1
  endwhile
endfunction

" Return [base, align] for the last `if` token on lnum not in string/comment.
function! s:LastIfAnchorOnLine(lnum)
  let txt = getline(a:lnum)
  let col = 0
  let last = []
  while 1
    let c = match(txt, '\<if\>', col)
    if c < 0 | break | endif
    if !s:InStringOrComment(a:lnum, c+1)
      let [base, existing_align] = s:LineIndentSpec(a:lnum)
      let indent_bytes = matchend(txt, '^\s*')
      let indent_col = strdisplaywidth(strpart(txt, 0, indent_bytes))
      let token_col  = strdisplaywidth(strpart(txt, 0, c))
      let token_offset = token_col - indent_col
      let last = [base, existing_align + token_offset]
    endif
    let col = c + 1
  endwhile
  return last
endfunction

" Return 1 if lnum contains `then if` or `else if` (inline nested-if opener).
function! s:LineHasOpenNestedIf(lnum)
  let txt = getline(a:lnum)
  let col = 0
  let last_if_col = -1
  while 1
    let c = match(txt, '\<if\>', col)
    if c < 0 | break | endif
    if !s:InStringOrComment(a:lnum, c+1)
      let last_if_col = c
    endif
    let col = c + 1
  endwhile
  if last_if_col < 0 | return 0 | endif
  let before = strpart(txt, 0, last_if_col)
  return before =~# '\<\%(then\|else\)\>\s*$'
endfunction

" ─── cascade anchor ─────────────────────────────────────────────────────────

function! s:MatchingCascadeAnchor(lnum)
  let depth = 0
  let l = s:PrevSignificantLine(a:lnum)
  while l > 0
    if s:LineIsNestedIfOpener(l)
      " starts with then/else and contains an if
      let depth += 1
    elseif s:LineHasOpenNestedIf(l)
      " contains `then if` or `else if` inline (e.g. `y := if c then if c`)
      if depth == 0
        return s:FirstIfAnchorOnLine(l)
      else
        let depth -= 1
      endif
    elseif s:Stripped(l) =~# '^\<\%(then\|else\)\>'
      if depth > 0
        let depth -= 1
      endif
    else
      let anchor = s:FirstIfAnchorOnLine(l)
      if !empty(anchor)
        if depth == 0
          return anchor
        else
          let depth -= 1
        endif
      endif
    endif
    let l = s:PrevSignificantLine(l)
  endwhile
  return []
endfunction

" ─── Core indent calculation ─────────────────────────────────────────────────
"
" Returns either:
"   a List  [base, align]  — needs tab+space rendering
"   an Int                 — plain column, let Vim handle it

function! s:CalcIndent(lnum)
  let sw = shiftwidth()

  if a:lnum <= 1 | return 0 | endif

  let col1 = match(getline(a:lnum), '\S') + 1
  if col1 > 0 && s:InStringOrComment(a:lnum, col1)
    return indent(a:lnum)
  endif

  let stripped = s:Stripped(a:lnum)
  let prev = s:PrevSignificantLine(a:lnum)

  " closing delimiter
  if stripped =~# '^[}\])]'
    let m = s:MatchingOpenIndent(a:lnum)
    return m >= 0 ? m : 0
  endif

  " then
  if stripped =~# '^\<then\>'
    let anchor = s:MatchingIfAnchor(a:lnum)
    if !empty(anchor) | return anchor | endif
    return prev > 0 ? indent(prev) : 0
  endif

  " else
  if stripped =~# '^\<else\>'
    if prev > 0 && s:Stripped(prev) =~# '^\<then\>' && s:LineIsNestedIfOpener(prev)
      let anchor = s:MatchingIfAnchor(a:lnum)
      if !empty(anchor) | return anchor | endif
    else
      let anchor = s:MatchingCascadeAnchor(a:lnum)
      if !empty(anchor) | return anchor | endif
      let anchor = s:MatchingIfAnchor(a:lnum)
      if !empty(anchor) | return anchor | endif
    endif
    return prev > 0 ? indent(prev) : 0
  endif

  " if after assignment
  if stripped =~# '^\<if\>'
    if prev > 0
      let prevtxt = getline(prev)
      if prevtxt =~# ':=\s*$' || prevtxt =~# '[^:!<>=]=\s*$'
        return indent(prev) + sw
      endif
    endif
    let brace = s:ContainingBraceIndent(a:lnum)
    if brace >= 0 | return brace + sw | endif
    let paren = s:ContainingParenIndent(a:lnum)
    if paren >= 0 | return paren + sw | endif
    return 0
  endif

  " inside ( or [
  let paren = s:ContainingParenIndent(a:lnum)
  if paren >= 0 | return paren + sw | endif

  " inside {
  let brace = s:ContainingBraceIndent(a:lnum)
  if brace >= 0 | return brace + sw | endif

  return prev > 0 ? indent(prev) : 0
endfunction

" ─── Apply indent to a line ──────────────────────────────────────────────────

" Write the correct tab+space prefix for line lnum.
function! s:ApplyIndent(lnum)
  let sw     = shiftwidth()
  let result = s:CalcIndent(a:lnum)

  if type(result) == type([])
    let [base, align] = result
    let tabs   = base / sw
    let prefix = repeat("\t", tabs) . repeat(" ", align)
  else
    let col    = result
    let tabs   = col / sw
    let spaces = col % sw
    let prefix = repeat("\t", tabs) . repeat(" ", spaces)
  endif

  let old = getline(a:lnum)
  let new = substitute(old, '^\s*', prefix, '')
  if old !=# new
    call setline(a:lnum, new)
  endif
endfunction

" ─── indentexpr entry point ──────────────────────────────────────────────────
"
" For then/else we return -1 so Vim leaves the line alone; we handle those
" lines ourselves via the <CR> mapping and == mapping below.

function! GetSilqIndent(lnum)
  let result = s:CalcIndent(a:lnum)
  if type(result) == type([])
    return -1
  endif
  return result
endfunction

" ─── <CR> mapping ────────────────────────────────────────────────────────────

function! SilqNewlineAndIndent()
  call s:ApplyIndent(line('.'))
endfunction

inoremap <buffer> <CR> <CR><C-o>:call SilqNewlineAndIndent()<CR>

" ─── == re-indent mapping ────────────────────────────────────────────────────

function! SilqReindentLine()
  call s:ApplyIndent(line('.'))
endfunction

nnoremap <buffer> == :call SilqReindentLine()<CR>

" ─── = operator (range reindent) ─────────────────────────────────────────────

function! SilqReindentRange() range
  for l in range(a:firstline, a:lastline)
    call s:ApplyIndent(l)
  endfor
endfunction

command! -buffer -range SilqReindent <line1>,<line2>call SilqReindentRange()
vnoremap <buffer> = :SilqReindent<CR>

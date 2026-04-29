" syntax/silq.vim — Syntax highlighting for Silq

if exists("b:current_syntax")
  finish
endif

" Keywords
syntax keyword silqKeyword
  \ as assert coerce const dat def do else false for forget if import in
  \ lambda let lifted mfree moved once Pi pun qfree quantum repeat return
  \ spent then true typeof while wild with

" Line comments: // ...
syntax match silqLineComment "//.*$"

" Block comments: /* ... */ (non-nesting)
syntax region silqBlockComment start="/\*" end="\*/" contains=silqBlockComment

" Nested block comments: /+ ... +/
syntax region silqNestedComment start="/+" end="+/" contains=silqNestedComment

" Strings
syntax region silqString start=/"/ end=/"/ skip=/\\"/

" Apostrophe-primed identifiers (e.g. x', x'', treated as part of identifier)
syntax match silqIdent "\<\w\+'\+"

highlight default link silqKeyword     Keyword
highlight default link silqLineComment Comment
highlight default link silqBlockComment Comment
highlight default link silqNestedComment Comment
highlight default link silqString      String
highlight default link silqIdent       Identifier

let b:current_syntax = "silq"

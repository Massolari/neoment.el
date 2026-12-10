# Tasks

## 1. Word-boundary underscore emphasis

- [x] 1.1 In `neoment-markdown.el`, add `neoment-markdown--underscore-emphasis` as described in design.md (opening `_` not preceded by `[:alnum:]`, closing `_` not followed by `[:alnum:]` or `_`, character after the closer not consumed), remove the two `_` entries from `neoment-markdown--patterns`, and call the new function from `neoment-markdown--apply-patterns` between the `__` and `*` entries; verify `make compile` passes with no warnings.
- [x] 1.2 Add cases to `neoment-markdown-to-html-cases` in `test/neoment-markdown-test.el` for every new spec scenario (`my_var_name here`, `an _italic_ word, (_this_).`, `_my_var_`, `_a_ _b_`, `my*var*name`), plus `[a_b_c](u)` link text staying unformatted and `` `x` _y_ @a_b:s `` (code, emphasis and a mention together); verify `make test` passes, including all existing cases.
- [x] 1.3 Run `make lint` and verify it reports no new issues.

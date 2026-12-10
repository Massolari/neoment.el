# Tasks

## 1. Mention regexp

- [x] 1.1 In `neoment-markdown.el`, set `neoment-markdown-mention-regexp` to the user id grammar of design Decision 1 (localpart `[a-zA-Z0-9._=/+-]`; server = dot-separated `[a-zA-Z0-9-]` labels or a bracketed IPv6 literal; optional `:` and digits port) and update its docstring. Add a test in `test/neoment-markdown-test.el` that the whole match of the regexp is `@bob:s` for `hi @bob:s, there` and for trailing `.`, `!`, `?`, `)`, `:`, `;`; `@bob:matrix.org` for `@bob:matrix.org.`; `@first.last:matrix.org` for `@first.last:matrix.org.`; `@a=b+c:s` for `@a=b+c:s`; `@bob:host:8448` for `@bob:host:8448.`; `@bob:[::1]:8448` for `@bob:[::1]:8448)`; and `@bob:s` for `@bob:s\nok` in a buffer using the standard syntax table. Verify with `make test`.

## 2. Markdown conversion

- [x] 2.1 In `neoment-markdown-to-html`, move the markdown link step before the mention step, so mentions are set aside only outside links. Add `neoment-markdown-to-html-cases` entries for `[x](https://matrix.to/#/@bob:s)` → `<a href="https://matrix.to/#/@bob:s">x</a>` and `hi @foo_bar:s, *there*` → `hi @foo_bar:s, <em>there</em>`; the existing cases must still pass. Verify with `make test`.
- [x] 2.2 Give `neoment-markdown-to-html` an optional MENTION-FUNCTION argument: when restoring a `{{MENTIONn}}` placeholder, use its result on the mention text instead of the text. Document it in the docstring. Add a test that a function returning `<b>%s</b>` wraps `@bob:s` in `hi @bob:s, x` but not in `` `@bob:s` ``. Verify with `make test`.

## 3. Compose

- [x] 3.1 In `neoment-compose.el`, change `neoment-compose--html-with-mentions` to pass its link-or-plain lambda to `neoment-markdown-to-html` instead of running `neoment-markdown--gsub` over the HTML. Add tests in `test/neoment-compose-test.el` for the new `message-compose` scenarios: mention followed by `,` (and `.`, `!`, `?`, `)`, `:`, `;`) is linked and in `m.mentions`; `@bob:matrix.org.` and `@carol:host:8448!`; `@first.last:s,` is linked and in `m.mentions`; a mention at the end of a line gives `...</a><br />there`; `` run `@bob:s` `` gives `run <code>@bob:s</code>` and no `m.mentions`; `[profile](https://matrix.to/#/@bob:s)` gives a single link and no `m.mentions`. Existing mention tests must still pass. Verify with `make test`.
- [x] 3.2 Add a test for `neoment-compose--unnamed-mentions` that a stored mention `@bob:s` is named (not returned) when the content is `thanks @bob:s.`. Verify with `make test`.

## 4. Integration

- [x] 4.1 Run `make all` (compile with warnings as errors, lint, tests) and verify it passes.

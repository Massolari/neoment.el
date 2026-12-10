# Tasks

## 1. Mention pills back to user ids

- [x] 1.1 In `neoment-markdown.el`, add a function (design Decision 3, e.g. `neoment-markdown-unlink-mentions`) that replaces each markdown link `[text](https://matrix.to/#/ID)` by ID when ID, percent-decoded, matches `neoment-markdown-mention-regexp` in full; other links are unchanged. Add tests in `test/neoment-markdown-test.el`: `hi [Alice](https://matrix.to/#/@alice:s), x` → `hi @alice:s, x`; `[A](https://matrix.to/#/%40alice%3As)` → `@alice:s`; `[here](https://matrix.to/#/#room:s)`, `[e](https://matrix.to/#/!r:s/$e)` and `[x](https://example.com/@alice:s)` unchanged; two pills on one line both replaced. Verify with `make test`.

## 2. Edit prefill

- [x] 2.1 In `neoment-compose.el`, add the edit-text helper of design Decision 2 (plain content when there is no formatted content or it equals `(car (neoment-compose--html-with-mentions content room-id))`; otherwise `neoment-room--body-text` passed through the function of 1.1), with a `declare-function` for `neoment-room--body-text`. Use it in `neoment-compose-open` for the prefill, keeping the filename-equals-plain-content check and the non-empty-lines rule. Verify the existing `neoment-compose-edit-prefill-and-cancel` and `neoment-compose-edit-attachment-prefill` tests still pass with `make test`.
- [x] 2.2 Add tests in `test/neoment-compose-test.el` for the "Edit text" scenarios: `see <strong>docs</strong>` with body `see docs` prefills `see **docs**`; a body whose own HTML equals its formatted content (`my_var here`, and `hi @alice:s` with Alice known) prefills the body unchanged; no formatted content prefills the body; the pill message prefills `hi @alice:s, see *this*`; a neoment message `hi @alice:s` whose pill text is an old display name prefills `hi @alice:s`; a `#room:s` matrix.to link stays a link; an `<mx-reply>` fallback is not prefilled; an attachment message `a.png` with body `nice view` and `formatted_body` `<em>nice</em> view` prefills `*nice* view`, and one with body `a.png` and a `formatted_body` still opens empty. Verify with `make test`.
- [x] 2.3 Add an end-to-end test in `test/neoment-actions-test.el` (using `neoment-actions-test-edit-prefill` / `neoment-actions-test-edit-send` with events carrying `format` and `formatted_body`): editing an own message `see <strong>docs</strong>` and sending the prefill unchanged sends `m.new_content.formatted_body` `see <strong>docs</strong>`; editing an own message with an `@alice:s` pill (Alice a member with a display name) and sending unchanged lists `@alice:s` in `m.new_content.m.mentions.user_ids`. Verify with `make test`.

## 3. Integration

- [x] 3.1 Run `make all` (compile with warnings as errors, lint, tests) and verify it passes.

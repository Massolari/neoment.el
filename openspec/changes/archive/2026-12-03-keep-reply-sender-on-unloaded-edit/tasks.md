# Tasks

## 1. Content builder

- [x] 1.1 Add a `:kept-mentions` keyword to `neoment-compose-message-content` (`neoment-compose.el`): append its user ids to the mentions after the body mentions and reply sender, skipping duplicates, non-strings and the current user, before `m.new_content` and the top-level difference are built; document it in the docstring. Verify with an ERT test calling the function directly with `:replace "$m" :kept-mentions '("@bob:s") :replaced-mentions '("@bob:s")` on `hi @alice:s`: `m.new_content.m.mentions.user_ids` is `["@alice:s" "@bob:s"]`, top-level is `["@alice:s"]`.
- [x] 1.2 Pass `:kept-mentions` through `neoment-compose-send` unchanged (signature and docstring). Verify by byte-compiling with `make compile` without warnings.

## 2. Send-and-close

- [x] 2.1 In `neoment-compose-send-and-close`, when editing and the edited message's `replying-to` is a placeholder and its stored mentions are a list, compute the kept mentions: the stored mentions whose ids are not matched by `neoment-markdown-mention-regexp` in the message's `neoment-message-content`; pass them as `:kept-mentions`. Leave the loaded-quote and non-reply paths unchanged. Verify with the tests in 3.1.

## 3. Tests

- [x] 3.1 In `test/neoment-compose-test.el`, add ERT tests (using `neoment-compose-test-edit` with a `:placeholder t` quote, extending the helper to set the edited body when needed) for each new scenario in the delta spec: unloaded edit keeps `@bob:s` with top-level `[]`; keeps it after a new body mention `@alice:s` (top-level `["@alice:s"]`); drops a removed body mention (`hi @alice:s` with mentions `("@alice:s" "@bob:s")` edited to `hi` gives `["@bob:s"]`). Verify they fail before 2.1 and pass after.
- [x] 3.2 Add an ERT test for the issue's sequence: edit a reply with mentions `("@bob:s")` while the quote is a placeholder (server accepts), then fill the quote (sender `@bob:s`, `placeholder` nil) and edit again on the same message struct; the second request's top-level `m.mentions.user_ids` is `[]` and its `m.new_content` mentions are `["@bob:s"]`. Verify it passes.
- [x] 3.3 Run `make test` and `make lint`; all tests, including the existing `neoment-compose-edit-no-reply-no-mentions` and edit/reply tests, pass and lint is clean.

# Tasks

Closes #46.

## 1. Untracked redaction updates the quote

- [x] 1.1 Add an ERT test in `test/neoment-events-test.el`: `$reply` quotes `$orig`, `neoment-room-set-tracked room nil`, then a redaction of `$orig` arrives. Assert the quote is `was_redacted` with the redaction text, `pending_events` is empty, and the room is marked as changed. Verify that it fails on the current code.
- [x] 1.2 In the untracked `(null target)` branch of `neoment-events--handle-redaction` (`neoment-events.el`), call `(neoment-events--refresh-reply room redacts event)`. Verify that test 1.1 and the existing "Untracked room drops relations…" test pass.
- [x] 1.3 Add an ERT test: untracked room keeps `$h` (`hello`) with the applied edit `$he` (`hi`), `$reply` quotes `$h` and shows `hi`, then a redaction of `$he` arrives. Assert `$h` and the quote both show `hello`, `pending_events` is empty, and the room is marked as changed. Verify that it fails on the current code and after 1.2 alone (the `redacts` id is the edit's, not the cache key).
- [x] 1.4 In the same branch's applied-edit case, when `neoment-events--revert-edit` returns non-nil, call `(neoment-events--refresh-reply room (neoment-message-effective-id message))` (the original id, which is the cache key) and keep returning the revert result. Verify that test 1.3 and the existing `neoment-events-redact-edit-untracked-room` test pass.

## 2. Adding the replied message refreshes the quote

- [x] 2.1 Add ERT tests: (a) `$reply` quotes `$orig`, the room is untracked then tracked again, and a server-redacted `$orig` (empty content, `unsigned.redacted_because`) is handled. The quote is then `was_redacted`. (b) `$reply` quotes `$orig`, then `$orig` arrives with a bundled `m.replace` from the same sender with body `new`. The quote then shows `new`. Verify that (a) fails on the current code.
- [x] 2.2 In the new-message branch of `neoment-events--handle-message`, after the message is added and its bundled `m.replace` is handled, call `(neoment-events--refresh-reply room (alist-get 'event_id event))`. Verify that tests 2.1 pass.

## 3. Review follow-ups

- [x] 3.1 Add ERT tests: redacting the edit `$e` shown by the quote of an unloaded `$orig` reverts the quote to `question`, in a tracked room (then loading `$orig` keeps it right) and in an untracked room; redacting another edit changes nothing; a quote filled from the room's edited `$orig` reverts after the room is untracked and the shown edit is redacted. Verify that they fail on the current code.
- [x] 3.2 Extract `neoment-events--save-original` and `neoment-events--restore-original` from `apply-edit`/`revert-edit`. In `refresh-reply`, save the quote's original and record `:edit-id` when an edit is applied to it. In `fill-message`, copy `original` and `edit-data` (with the source's id as `:edit-id`). Add `neoment-events--revert-reply-edit` and call it from both `(null target)` branches of `handle-redaction` when no message matches. Verify that 3.1 passes.
- [x] 3.3 Make `neoment-events-reply-quote-bundled-edit` reopen the room, reload `$reply` with `$orig`, then untrack and redact the bundled edit. Verify that it fails without 3.2.
- [x] 3.4 Add ERT tests: a quote whose fetch failed (`:failed`) is filled when `$orig` loads, and `:failed` is cleared; a fetch answered after `$orig` loaded leaves the quote alone. In `refresh-reply`, fill a placeholder quote when the room stores the message, clearing `:failed` and `:waiting`; in the fetch callback, keep a quote that is no longer a placeholder. Verify that both tests fail before the change and pass after.
- [x] 3.5 Call `refresh-reply` once in the untracked branch of `handle-redaction`, after the `cond`, keyed by `(if message (neoment-message-effective-id message) redacts)`. Guard the per-message refresh in `handle-message` with a non-empty reply cache.
- [x] 3.6 Parameterize `neoment-events-test-reply-fetch` with `:target` and `:ts`, and use it in `neoment-events-reply-quote-untracked-redacted-edit`.

## 4. Integration

- [x] 4.1 Run `make test` and verify that the full suite passes, including the existing `reply-quote` and async-reply tests.
- [x] 4.2 Run `openspec validate fix-stale-reply-quotes --strict` and verify that it passes.

## Workflow follow-up

- Reference "Closes #46" in the PR description.
- Archive the change after review and sync the `matrix-events` delta.

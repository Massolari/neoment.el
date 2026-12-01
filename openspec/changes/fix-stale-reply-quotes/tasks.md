# Tasks

Closes #46.

## 1. Untracked redaction updates the quote

- [ ] 1.1 Add an ERT test in `test/neoment-events-test.el`: `$reply` quotes `$orig`, `neoment-room-set-tracked room nil`, then a redaction of `$orig` arrives. Assert the quote is `was_redacted` with the redaction text, `pending_events` is empty, and the room is marked as changed. Verify that it fails on the current code.
- [ ] 1.2 In the untracked `(null target)` branch of `neoment-events--handle-redaction` (`neoment-events.el`), call `(neoment-events--refresh-reply room redacts event)`. Verify that test 1.1 and the existing "Untracked room drops relations…" test pass.
- [ ] 1.3 Add an ERT test: untracked room keeps `$h` (`hello`) with the applied edit `$he` (`hi`), `$reply` quotes `$h` and shows `hi`, then a redaction of `$he` arrives. Assert `$h` and the quote both show `hello`, `pending_events` is empty, and the room is marked as changed. Verify that it fails on the current code and after 1.2 alone (the `redacts` id is the edit's, not the cache key).
- [ ] 1.4 In the same branch's applied-edit case, when `neoment-events--revert-edit` returns non-nil, call `(neoment-events--refresh-reply room (neoment-message-effective-id message))` (the original id, which is the cache key) and keep returning the revert result. Verify that test 1.3 and the existing `neoment-events-redact-edit-untracked-room` test pass.

## 2. Adding the replied message refreshes the quote

- [ ] 2.1 Add ERT tests: (a) `$reply` quotes `$orig`, the room is untracked then tracked again, and a server-redacted `$orig` (empty content, `unsigned.redacted_because`) is handled. The quote is then `was_redacted`. (b) `$reply` quotes `$orig`, then `$orig` arrives with a bundled `m.replace` from the same sender with body `new`. The quote then shows `new`. Verify that (a) fails on the current code.
- [ ] 2.2 In the new-message branch of `neoment-events--handle-message`, after the message is added and its bundled `m.replace` is handled, call `(neoment-events--refresh-reply room (alist-get 'event_id event))`. Verify that tests 2.1 pass.

## 3. Integration

- [ ] 3.1 Run `make test` and verify that the full suite passes, including the existing `reply-quote` and async-reply tests.
- [ ] 3.2 Run `openspec validate fix-stale-reply-quotes --strict` and verify that it passes.

## Workflow follow-up

- Reference "Closes #46" in the PR description.
- Archive the change after review and sync the `matrix-events` delta.

# Tasks

## 1. Drop a room's reply quotes on untrack

- [x] 1.1 In neoment-client.el, add `neoment-client-room-untracked-functions` (abnormal hook, docstring: functions called with a room when it stops being tracked) next to `neoment-client-reset-hook`, and run it with `run-hook-with-args` from `neoment-room-set-tracked` in the untracked branch, after the room's tables are cleared. Verify `make compile` has no warnings.
- [x] 1.2 In neoment-events.el, add `neoment-events-forget-room-replies (room)` in the Replies section: when the cache is non-empty, collect keys with prefix `"<room-id> "` in `maphash`, skipping the entry whose `:message` is `eq` to the `replying_to` of `neoment-room-last-message`, and `remhash` them afterwards. Register it with `(add-hook 'neoment-client-room-untracked-functions #'neoment-events-forget-room-replies)` beside the existing reset-hook registration. Verify `make compile` and `make lint` pass.
- [x] 1.3 In test/neoment-events-test.el, add tests for the scenarios "Closing a buffer drops the room's reply quotes" (newest message not a reply: entries of `!r:s` gone, an entry of another room such as `!r:s2`/`!o:s` kept, guarding the prefix match), "Closing a buffer keeps the kept message's quote" and "Reopening the room fetches the reply again" (newest message not a reply; second request to `neoment-events-test-orig-url` after untrack/retrack). Verify with `make test`; the existing #46 untracked-quote tests must pass unchanged.

## 2. Guard late reply fetches

- [x] 2.1 In `neoment-events--fetch-reply`'s callback, treat the entry under KEY as absent unless its `:message` is `eq` to PLACEHOLDER, and make the final branch's `remhash` conditional on owning the entry. Verify existing reply tests (`neoment-events-late-reply-*`, transient/404 fetch tests) still pass with `make test`.
- [x] 2.2 Add tests for "Late fetch after the buffer was closed" (newer non-reply message; callback after untrack: no error, no cache entry), "Late fetch fills the kept message's quote" and "Late fetch does not touch the entry of the reopened room" (newer non-reply message; old callback invoked with a 404, a transient error, and a success after untrack/retrack and a new reply: new entry still cached with the new reply in `:waiting`, no `:failed`, placeholder still a placeholder), using `neoment-events-test-capture-api` as the late-reply tests do. Verify with `make test`.

## 3. Review follow-ups

- [x] 3.1 In `neoment-events-forget-room-replies`, trim the kept entry's `:waiting` to the kept message when it is waiting, nil otherwise; add tests (trimmed list, late 404/success still update the kept message, retrack reuses the entry and adds new waiters, a filled kept quote waits for nothing).
- [x] 3.2 Run `neoment-client-room-untracked-functions` after `is-tracked` is set to nil in `neoment-room-set-tracked`.
- [x] 3.3 In `neoment-events--fetch-reply`, fix the guard comment (dropped, or dropped and created again) and wrap the final branch's body in one `(when entry ...)`; keep `neoment-client-mark-room-changed` unconditional.
- [x] 3.4 Document `:failed` in the `neoment-events--reply-cache` docstring.
- [x] 3.5 Add tests: the kept quote follows an edit and a redaction after untracking (`neoment-events-untrack-kept-quote-follows-changes`), and killing a room buffer runs `neoment-room--on-kill` and drops the room's entries (`neoment-room-kill-drops-reply-quotes` in test/neoment-room-test.el).

## 4. Integration

- [x] 4.1 Run `make all` (compile, lint, test) and verify it passes; run `openspec validate drop-reply-cache-on-untrack --strict` and verify it passes.

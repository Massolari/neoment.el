# Tasks

## 1. Resolve the shown quote from the room

- [x] 1.1 Add `neoment-room-replied-message (room message)` to `neoment-client.el` (design D1): the room's message stored under the quote's id, else the quote, else nil; add unit tests in `test/neoment-events-test.el` for loaded, unloaded and no-reply cases, and verify they pass
- [x] 1.2 Use it in `neoment-room--message-lines` (`neoment-room.el`) for the quote header, body and placeholder check; keep `neoment-room-goto-replied` on the quote's id. Add a room test where the reply's cached quote says `old` but the room stores `$orig` showing `new`, and verify the rendered quote line shows `new`; verify `neoment-actions-goto-replied` still passes, plus a case where the loaded target shows an applied edit (lands on `$orig`)
- [x] 1.3 Use it in the edit-of-a-reply branch of `neoment-compose.el` (`replied` for `:reply-sender` and `:kept-mentions`); verify the compose tests for loaded/unloaded replied messages (`neoment-compose-edit-*reply*`, `neoment-compose-edit-after-replied-message-loads`) pass
- [x] 1.4 Verify the spec scenario "Quote shows a pending edit released when the message loads" as a test (`neoment-events-reply-quote-pending-edit-released-on-load`): the edit kept pending is released by `neoment-events-handle-multiple`, the rendered quote is the live `$orig` showing `new`, and after untracking the cached quote shows `new`

## 2. Snapshot quotes when a loaded target leaves the room

- [x] 2.1 Add `neoment-client-messages-removing-functions` to `neoment-client.el` and run it with ROOM and the messages about to be removed, before removal, in `neoment-room-set-tracked` (both directions) and in the untracked branch of `neoment-room-add-message` (design D2); verify with a test that records the hook's arguments for each of the three paths, and that tracking the room again fills a cached quote from the kept message (`neoment-events-reply-quote-retrack-fills-from-kept-message`)
- [x] 2.2 In `neoment-events.el`, hook a function that fills the cache entry of each removed message (key = room id + effective id) with `neoment-events--fill-message` and clears `:failed` and `:waiting`; verify the spec scenarios "Closing the buffer keeps the loaded message's version" and "Untracked room replaces its kept replied message" as tests, and that `neoment-events-reply-quote-loaded-then-unloaded-redacted-edit` and `neoment-events-reply-quote-filled-ignores-older-edit` pass

## 3. Remove loaded-target syncing

- [x] 3.1 Narrow `neoment-events--refresh-reply` to targets the room does not store (early return when `neoment-room-get-message` finds EVENT-ID; drop the fill-from-message branch) and update its docstring (design D3); verify the unloaded-target tests (`neoment-events-reply-quote-unloaded-target`, `-unloaded-redacted-edit`, `-untracked-redaction`, `-untracked-unloaded-redacted-edit`) pass
- [x] 3.2 Remove the `refresh-reply` calls on loaded targets: applied edit (`neoment-events--handle-message`, edit branch), message added (end of the non-edit branch, with its `hash-table-count` guard), redaction of a stored non-edit message, and revert after a redacted applied edit in `neoment-events--handle-redaction`; keep the edit-with-missing-target, tracked missing-target redaction and untracked redaction calls. Verify the suite still re-renders (handlers return non-nil on each removed path) by asserting `changed` in the quote-follows-edit/redaction tests
- [x] 3.3 Delete `neoment-events--copy-reply-edits` and its two call sites; verify the spec scenarios "Quote of a loaded message remembers a late older edit" and "Quote of a loaded message forgets a redacted older edit" still pass (now through the snapshot in 2.2), including that the late older edit does not mark the room as changed
- [x] 3.4 Update tests that assert on the cached quote object while its target is loaded (`neoment-events-reply-quote-follows-edit`, `-follows-redaction`, `-filled-keeps-edit-state`, `-follows-edit-mentions`, `-invalid-edit-ignored`, `-reopen-redacted`, `-bundled-edit`, `-untracked-redacts-kept-message`, `-untracked-redacted-edit`, and similar) to assert on `neoment-room-replied-message`, or on the quote after the target leaves the room; verify they pass with unchanged expectations

## 4. No fetch for loaded targets; late fetch answers

- [x] 4.1 In `neoment-events--reply-to`, when the room stores the target, reuse the entry (clear `:failed`, no retry, not added to `:waiting`) or create one filled from the message with no fetch (design D4); verify the "Reply to a loaded message" scenario (no `/event/$orig` request, quote shows `question` from `@bob:s`) and update request counts in existing tests that replied to a loaded message
- [x] 4.2 In the `neoment-events--fetch-reply` callback, when the room now stores the target, fill the quote from it, clear `:waiting`/`:failed`, and keep the entry instead of the failure/unavailable branches; verify the scenarios "A late fetch does not override the loaded message", "A late final failure keeps the quote of a loaded message" and "A quote whose fetch failed is filled when the message loads" (no new request on a later reply), and that `neoment-events-reply-quote-late-fetch-after-load` and the late-fetch-cache-entry tests still pass; the fill applies only while the cache entry still holds this fetch's placeholder

## 5. Verification

- [x] 5.1 Grep that `neoment-events--refresh-reply` has exactly the three kept call sites and `copy-reply-edits` is gone; run `make compile`, `make lint` and `make test` and verify all three pass with no new warnings

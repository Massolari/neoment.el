# Tasks

## 1. Regression tests for the room-fill path (`test/neoment-events-test.el`)

- [x] 1.1 Add `neoment-events-reply-quote-filled-keeps-edit-state`: `$reply` quotes `$orig` from `@bob:s` (via `neoment-events-test-reply-fetch`), then the room loads `$orig` and `@bob:s` edits it with `$e` at ts 20. Assert the quote shows the edit's content, keeps the id `$orig`, and its `edit-data` is `(:id "$orig" :timestamp 20 :edit-id "$e")`, the same as a live edit applied to an unloaded quote would set.
- [x] 1.2 Strengthen 1.1's "no edit" check: redact `$e` while the room holds `$orig`, so `$orig` reverts; assert the quote shows the original content and its `edit-data` becomes nil. If it does not, fix the fill/revert path. (Passes on the current code: no fix needed.)
- [x] 1.3 Add `neoment-events-reply-quote-filled-ignores-older-edit`: as in 1.1, then make the room drop `$orig` (untrack it and deliver a newer message). Send an edit of `$orig` from `@bob:s` with ts 15: the quote still shows `$e`'s content. Send one with ts 30: the quote shows it.
- [x] 1.4 Check the tests really cover the bug: temporarily make `neoment-events--fill-message` set the target's `edit-data` to nil, confirm 1.1 and 1.3 fail, then restore it.

## 2. Fetched event with a bundled edit

- [x] 2.1 Add tests where the fetched `$orig` (ts 5, `question`) bundles a valid edit `$e` (ts 20, `new`): (a) a live edit with ts 15 leaves `new`, one with ts 30 applies; (b) the quote keeps id `$orig`, timestamp 5, and `edit-data` `(:id "$orig" :timestamp 20 :edit-id "$e")`; (c) redacting `$e` shows `question` again. Confirm they fail before 2.2. (All three failed before the fix.)
- [x] 2.2 Change `neoment-events--event-message-fields` (`neoment-events.el`) to build the message from the outer event, take the shown fields from a usable bundled edit, and record that edit (edit data, edit id, `original`), keeping the replacement-attachment fallback.

## 3. Verify

- [x] 3.1 Run `make test` (only the 3 plz HTTP tests may fail, as plz is not installed locally) and `make compile` (clean). (Done: 606/609 pass; the 3 failures are neoment-http-backend-selection, neoment-http-matrix-error, neoment-http-network-failure. `make compile` is clean.)

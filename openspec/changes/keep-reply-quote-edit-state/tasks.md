# Tasks

## 1. Regression tests (`test/neoment-events-test.el`)

- [x] 1.1 Add `neoment-events-reply-quote-filled-keeps-edit-state`: `$reply` quotes `$orig` from `@bob:s` (via `neoment-events-test-reply-fetch`), then the room loads `$orig` and `@bob:s` edits it with `$e` at ts 20. Assert the quote shows the edit's content, keeps the id `$orig`, and its `edit-data` is `(:id "$orig" :timestamp 20 :edit-id "$e")`, the same as a live edit applied to an unloaded quote would set. Also assert that a quote filled from an unedited message has no `edit-data`.
- [x] 1.2 Add `neoment-events-reply-quote-filled-ignores-older-edit`: as in 1.1, then make the room drop `$orig` (untrack it and deliver a newer message, as `neoment-events-reply-quote-untracked-redacted-edit` does). Send an edit of `$orig` from `@bob:s` with ts 15: the quote still shows `$e`'s content. Send one with ts 30: the quote shows it.
- [x] 1.3 Check the tests really cover the bug: temporarily make `neoment-events--fill-message` set the target's `edit-data` to nil, confirm 1.1 and 1.2 fail, then restore it.

## 2. Code (only if needed)

- [x] 2.1 If 1.1 or 1.2 fails on the current code, fix `neoment-events--fill-message` (`neoment-events.el`) so the quote takes the source's edit state; otherwise leave production code unchanged.

## 3. Verify

- [x] 3.1 Run `make test` and `make lint` (if present). The only acceptable failure is `neoment-http-network-failure`, which already fails in this sandbox before the change. (Done: 603/606 pass; the 3 failures — plz HTTP tests — predate the change and come from plz not being installed locally. `make lint` needs package-lint, also not installed; it only checks `neoment*.el`, which this change does not touch. `make compile` is clean.)

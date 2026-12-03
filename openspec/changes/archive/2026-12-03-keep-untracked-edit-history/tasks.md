# Tasks

## 1. Remember edits on messages

- [x] 1.1 In `neoment-client.el`, add the slot `edits` to `neoment-message`, with a comment saying it is a list of `(:edit-id :timestamp :new-content)`, newest first, and is not persisted. Verify that `make compile` passes and that `neoment-storage` still writes the same fields (the existing storage tests pass).
- [x] 1.2 In `neoment-events.el`, add `(defconst neoment-events--max-remembered-edits 8)` and `neoment-events--remember-edit (message edit-id ts new-content)`. The helper replaces any entry with the same id, keeps the list sorted newest first, and cuts it to the maximum. Also add `neoment-events--forget-edit (message edit-id)`, which returns non-nil when it removed an entry. Verify with new ERT tests: `neoment-events-remember-edit-orders-and-bounds` (9 inserts in mixed order keep the 8 newest, newest first) and `neoment-events-remember-edit-replaces-same-id`.
- [x] 1.3 In the edit branch of `neoment-events--handle-message`, call `remember-edit` on the target after the checks for sender, state and redaction, and before the "not newer than the applied edit" check (design D2). Verify with ERT tests: `neoment-events-edit-remembered-when-older` (an edit older than the applied one is still recorded) and `neoment-events-foreign-edit-not-remembered` (an edit from another sender, or of a state message, is not recorded).
- [x] 1.4 In `neoment-events--apply-redaction`, set `edits` to nil. Verify with the ERT test `neoment-events-untracked-redaction-forgets-edits` (spec scenario "Redaction forgets edits").

## 2. Revert the kept message from the list

- [x] 2.1 Make `neoment-events--remaining-edit` return a normalized plist `(:edit-id :timestamp :new-content)`. In a tracked room it comes from scanning `neoment-room-events`. In an untracked room it is the newest entry of the message's `edits` other than the redacted id. Update `neoment-events--revert-edit` to remove the redacted id from the list first and then use that plist (design D3). Verify that the existing tests for redacting edits still pass (`neoment-events-redact-*`, `neoment-events-redact-edit-untracked-room`, `neoment-events-redact-edit-without-original`).
- [x] 2.2 Add ERT tests for the requirement "Untracked rooms revert to the newest remaining edit": `neoment-events-untracked-redact-newest-of-two-edits` (the issue #90 scenario: `$h` `hello`, edits `v1` and `v2`, redact `$e2`, so `$h` shows `v1` with `edit_data` timestamp 10 and the room is marked as changed), `neoment-events-untracked-redact-both-edits`, `neoment-events-untracked-late-older-edit`, `neoment-events-untracked-edits-from-tracked-time` (edits seen while tracked, then `neoment-room-set-tracked` nil, then redact the newest), and `neoment-events-untracked-invalid-edit-not-reverted-to`. Verify with `make test`.
- [x] 2.3 Add the ERT test `neoment-events-untracked-new-kept-message-starts-empty`: after newer `$n` replaces `$h` as the kept message, `$n` has an empty `edits` list and a redaction of `$h`'s old edit leaves `$n` unchanged. Also add `neoment-events-untracked-edits-bounded` (9 edits, then redact `$e9` down to `$e2`, so the message ends at the original). Verify with `make test`.

## 3. Forget redacted edits that were not applied

- [x] 3.1 In the untracked branch of `neoment-events--handle-redaction`, when `redacts` matches no kept message and is not a reaction, call `forget-edit` on each kept message, next to the existing `revert-reply-edit` call. The return value stays nil (design D4). Verify with the ERT test `neoment-events-untracked-redact-older-then-newest-edit` (shows `v2`, then `hello`, and the first redaction does not mark the room as changed).
- [x] 3.2 In the tracked edit branch of `handle-redaction`, call `forget-edit` on `edited` (when it is stored) for every redacted edit of it, not only for the applied one. Verify with the ERT test `neoment-events-tracked-redacted-older-edit-forgotten-after-untrack` (redact `$e1` while tracked, untrack, redact `$e2`, so `$h` shows `hello`).

## 4. Quotes use their own edit list

- [x] 4.1 In the edit branch of `neoment-events--refresh-reply`, call `remember-edit` on the quote after the checks for sender and redaction, and before the timestamp check. Make `neoment-events--fill-message` copy the source's list with `copy-sequence` (design D2, D5). Verify with the ERT test `neoment-events-fill-message-copies-edits` (removing an entry from the quote's list does not change the message's list).
- [x] 4.2 Rewrite `neoment-events--revert-reply-edit`. For each quote of a message the room does not store: when the quote shows the redacted edit, drop that entry and apply the newest remaining entry (content, and `edit-data` with that entry's `:timestamp` and `:edit-id`, keeping the quote's id), or call `restore-original` when none is left. Otherwise, just drop the entry from the list, which does not count as a change. Update the docstring. Verify that the existing `neoment-events-reply-quote-*` tests pass.
- [x] 4.3 Add ERT tests: `neoment-events-reply-quote-unloaded-redact-newest-of-two` (tracked and untracked rooms, the quote shows `v1`), `neoment-events-reply-quote-unloaded-redact-older-then-newest` (`v2`, then `question`), and `neoment-events-reply-quote-untracked-kept-message-reverts-to-previous-edit` (the quote of the kept `$h` shows `v1` after `$e2` is redacted). Verify with `make test`.
- [x] 4.4 Change the expected result of `neoment-events-reply-quote-loaded-then-unloaded-redacted-edit` to `new`, and add `neoment-events-reply-quote-filled-only-edit-reverts-to-original` (the room's message had only `$e2`, so the quote shows `question`). These match the MODIFIED spec scenarios. Verify with `make test`.

## 5. Integration checks

- [x] 5.1 Run `make all` (compile, lint, test) and verify it finishes with no warnings and no failures.
- [x] 5.2 Run `openspec validate keep-untracked-edit-history --strict` and verify that it passes.

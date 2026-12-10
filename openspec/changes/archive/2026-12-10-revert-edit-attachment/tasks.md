# Tasks

## 1. Revert attachment for stored messages

- [x] 1.1 Add regression tests in `test/neoment-events-test.el` for the tracked-room scenarios of "Reverting to an edit shows that edit's attachment" (text message, text edit, image edit redacted: no attachment; image message: original url `mxc://s/a`; two image edits: `mxc://s/b`) using `neoment-events-test-edit`, `neoment-events-test-attachment-edit` and `neoment-events-test-redact`; verify the first two fail before the fix
- [x] 1.2 Add the untracked-room scenario test (`neoment-room-set-tracked room nil`, kept `$h`, redact `$e2`: shows `v1`, no attachment); verify it fails before the fix
- [x] 1.3 In `neoment-events.el`, add a helper that resets the attachment to the `original`'s (when there is one) and use it before applying the remaining edit in `neoment-events--revert-edit`; verify tests 1.1 and 1.2 pass

## 2. Revert attachment for reply quotes

- [x] 2.1 Add a test for the quote of an unloaded `$orig` (via `neoment-events-test-reply-fetch` and `neoment-events-test-fetched-orig`) receiving `$e1` (text) and `$e2` (image), then `$e2` redacted: quote shows `v1`, no attachment, id `$orig`; verify it fails before the fix
- [x] 2.2 Use the same helper in the remaining-edit branch of `neoment-events--revert-reply-edit`; verify test 2.1 passes

## 3. Verification

- [x] 3.1 Run the full test suite and the linter (`test/lint.el`) as the project does, and verify both pass with no new warnings

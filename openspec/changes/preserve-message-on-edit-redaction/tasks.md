# Tasks

## 1. Keep the original version

- [ ] 1.1 Add an `original` slot to `neoment-message` in `neoment-client.el` and set it once, before the first applied edit overwrites the message in `neoment-events--handle-message`; verify with a test that the slot holds the pre-edit content and stays unchanged after a second edit
- [ ] 1.2 Confirm `neoment-storage` ignores the new slot (no format change); verify the existing storage tests still pass

## 2. Revert on redaction

- [ ] 2.1 Add a revert function in `neoment-events.el` that applies the newest remaining valid edit from `room-events`, else restores `original` and clears `edit-data` and the edit id; leaves the message unchanged when neither exists; verify with unit tests for "Redact the only edit", "Redact the newest of two edits" and "Redact both edits"
- [ ] 2.2 Use it in the tracked branch of `neoment-events--handle-redaction`, only when the redacted edit is the one currently applied, and return non-nil only when the shown version changed; verify with the "Redact an older edit" test
- [ ] 2.3 Use it in the untracked-room branch in place of `remhash`; verify with the "Redact an edit in a room that is not open" test
- [ ] 2.4 Verify the attachment is restored with the "Redact an edit that changed an attachment" test, and that the existing guard tests (foreign edit, state-message edit, redacting an ignored edit, redaction after an edit) still pass

## 3. Wrap up

- [ ] 3.1 Run `make` (compile, lint, test) and verify it passes with no new warnings
- [ ] 3.2 Run `openspec validate preserve-message-on-edit-redaction --strict` and verify it passes

## 1. Shared redaction text

- [x] 1.1 Add `neoment-events--redaction-text` in `neoment-events.el` taking author, redactor and reason, following the "Redaction text" requirement. Verify with new ERT cases for: author without reason, author with reason, moderator without reason, moderator with reason, empty reason, nil redactor.
- [x] 1.2 Use it in `neoment-events-event-to-message`, passing `redacted_because.sender` and `redacted_because.content.reason`. Verify that an already-redacted event with a moderator and a reason yields `[Redacted by Mod: spam]` (new ERT case).
- [x] 1.3 Use it in `neoment-events--apply-redaction`, passing the message sender, the redaction event sender and its reason. Verify that a live moderator redaction yields `[Redacted by Mod]` and with a reason `[Redacted by Mod: spam]` (new ERT cases).

## 2. Existing tests and checks

- [x] 2.1 Review existing redaction tests in `test/neoment-events-test.el` (live, pending, sticker, history) and adjust any where the redactor is not the author so they expect the new text. Verify with `make test`.
- [x] 2.2 Run the project's byte-compile and lint targets from the `Makefile`. Verify they report no new warnings.

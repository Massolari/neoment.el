# Tasks

## 1. Shared reaction removal

- [x] 1.1 Add `neoment-events--remove-reaction (message reaction-id &optional key)` in `neoment-events.el` (see design.md, Decision 1): remove the entry with REACTION-ID (under KEY when given, else any key), drop keys whose list becomes empty, return non-nil only when something was removed. Add an ERT test in `test/neoment-events-test.el` covering: removing the only entry drops the key, removing one of two keeps the other, an unknown id returns nil and leaves reactions unchanged, and KEY restricts the search. Verify with `make test`.
- [x] 1.2 Replace the inline removal in the tracked `m.reaction` branch of `neoment-events--handle-redaction` with a call to the helper using the reaction's key. Verify the existing `neoment-events-redactions` test still passes (`make test`).

## 2. Untracked redaction of a reaction on the kept message

- [x] 2.1 In the untracked `(null target)` branch of `neoment-events--handle-redaction`, when `neoment-room-find-message` finds nothing, remove REDACTS from the reactions of the room's kept message with the helper; return t when removed and skip `neoment-events--revert-reply-edit` then, otherwise keep today's behaviour (design.md, Decision 2).
- [x] 2.2 Add ERT tests using `neoment-events-test-untracked`, `neoment-events-test-reaction` and `neoment-events-test-changed`, one per new spec scenario: redacting the only 👍 on `$last` removes the key, keeps `pending_events` empty and marks `!r:s` changed; redacting one of two 👍 leaves the other; redacting an unknown id leaves the reaction, returns nil and does not mark the room changed. Verify with `make test`.
- [x] 2.3 Add an ERT test that after redacting the reaction, `neoment-storage--message-to-json` of `$last` has no `👍` entry under `reactions` (the cache no longer holds it). Verify with `make test`.

## 3. Integration checks

- [x] 3.1 Run `make compile` (byte-compile with warnings as errors) and `make lint`, and verify both succeed with no new warnings.
- [x] 3.2 Run `make test` and verify the whole suite passes.

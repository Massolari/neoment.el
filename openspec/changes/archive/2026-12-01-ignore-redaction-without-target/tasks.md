# Tasks

Closes #39.

## 1. Ignore redactions without a target id

- [x] 1.1 Add a predicate in `neoment-events.el` for a valid target id (non-empty string) and use it in `neoment-events--handle-redaction` to pick the first valid id among top-level `redacts` and `content.redacts`, returning nil before any other work when there is none; verify with `make compile` (no warnings)
- [x] 1.2 Add tests in `test/neoment-events-test.el`: a tracked room receiving a redaction with no `redacts`, and one with a numeric `content.redacts`, returns nil, leaves `pending_events` empty and signals no error; a redaction with only top-level `redacts` `$m` still redacts `$m`; verify with `make test`

## 2. Never pend under an invalid key

- [x] 2.1 Make `neoment-events--add-pending` ignore an invalid target id, and skip the edit branch's `neoment-events--refresh-reply` call when the edit's `event_id` is invalid; verify with `make compile`
- [x] 2.2 Add tests: an `m.replace` edit and an `m.annotation` reaction with no `m.relates_to.event_id` in a tracked room leave `pending_events` empty and do not mark the room as changed; verify with `make test`

## 3. Replies and remaining relation lookups

- [x] 3.1 Make `neoment-events--reply-to` return nil and `neoment-events--refresh-reply` do nothing for an invalid id, drop the edit branch's now-redundant check, and check the `m.in_reply_to` id at its call site; verify with `make compile`
- [x] 3.2 Use the predicate for the target of a redacted stored edit (an invalid one returns nil and reverts nothing) and in the reaction branch before looking the message up; verify with `make compile`
- [x] 3.3 Seed a reply quote and a notification candidate in the ignored-relation tests and assert they are untouched; add tests for a reply with a numeric or empty `in_reply_to` id (no error, no fetch, `replying_to` nil), a redaction of a stored edit with an invalid target (returns nil) and a reaction with a numeric target; verify with `make test`

## 4. Integration

- [x] 4.1 Run `make all` (compile, lint, test) and verify it passes

## Workflow follow-up

- Reference "Closes #39" in the pull request.
- Archive the change after review.

# Tasks

Closes #39.

## 1. Ignore redactions without a target id

- [ ] 1.1 Add a predicate in `neoment-events.el` for a valid target id (non-empty string) and use it in `neoment-events--handle-redaction` to pick the first valid id among top-level `redacts` and `content.redacts`, returning nil before any other work when there is none; verify with `make compile` (no warnings)
- [ ] 1.2 Add tests in `test/neoment-events-test.el`: a tracked room receiving a redaction with no `redacts`, and one with a numeric `content.redacts`, returns nil, leaves `pending_events` empty and signals no error; a redaction with only top-level `redacts` `$m` still redacts `$m`; verify with `make test`

## 2. Never pend under an invalid key

- [ ] 2.1 Make `neoment-events--add-pending` ignore an invalid target id, and skip the edit branch's `neoment-events--refresh-reply` call when the edit's `event_id` is invalid; verify with `make compile`
- [ ] 2.2 Add tests: an `m.replace` edit and an `m.annotation` reaction with no `m.relates_to.event_id` in a tracked room leave `pending_events` empty and do not mark the room as changed; verify with `make test`

## 3. Integration

- [ ] 3.1 Run `make all` (compile, lint, test) and verify it passes

## Workflow follow-up

- Reference "Closes #39" in the pull request.
- Archive the change after review.

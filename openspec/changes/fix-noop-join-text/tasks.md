# Tasks

Closes #36.

## 1. Hide the no-op join

- [ ] 1.1 In `neoment-events-member-message` (`neoment-events.el`), make a `join` with prev `join` and equal `displayname` and `avatar_url` yield no action instead of "joined the room", and store the event's display name when the action is non-nil or the event is such a no-op join. Verify with the tests in 1.2.
- [ ] 1.2 In `test/neoment-events-test.el`, extend `neoment-events-membership-table` with: unchanged `join`/`join` (same displayname, same avatar, and both absent) returns nil; `join` without prev still says "joined the room". Add a handler-level test: `neoment-events-handle` on a no-op join adds no message, keeps the target a member, and sets an unknown display name. Verify the new assertions fail before 1.1 and pass after.
- [ ] 1.3 Run `make test` and `make lint` (if present). Verify both pass.

## Workflow follow-up

- PR description: "Closes #36".
- Archive the change and sync the `matrix-events` spec after merge review.

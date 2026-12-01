# Tasks

Closes #36.

## 1. Hide the no-op join

- [x] 1.1 In `neoment-events-member-message` (`neoment-events.el`), make a `join` with prev `join` and equal `displayname` and `avatar_url` yield no action instead of "joined the room", and store the event's display name when the action is non-nil or the event is such a no-op join. Verify with the tests in 1.2.
- [x] 1.2 In `test/neoment-events-test.el`, extend `neoment-events-membership-table` with: unchanged `join`/`join` (same displayname, same avatar, and both absent) returns nil; `join` without prev still says "joined the room". Add a handler-level test: `neoment-events-handle` on a no-op join adds no message, keeps the target a member, and sets an unknown display name. Verify the new assertions fail before 1.1 and pass after.
- [x] 1.4 Review follow-up: in the `m.room.member` branch of `neoment-events-handle`, return non-nil when the stored display name of the target changed, even without a message. In `neoment-events-member-message`, replace the `noop-join` flag with an explicit avatar comparison in the join `cond` and store the name when the action is non-nil or the membership is `join`. Add tests: unknown name → handler returns non-nil; known identical name → nil; history fills an unknown name; history does not replace a timestamp-0 name.
- [x] 1.3 Run `make test` and `make lint` (if present). Verify both pass.

## Workflow follow-up

- PR description: "Closes #36".
- Archive the change and sync the `matrix-events` spec after merge review.

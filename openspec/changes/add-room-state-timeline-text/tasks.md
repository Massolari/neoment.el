# Tasks

Closes #32.

## 1. State blocks add no timeline messages

- [x] 1.1 In `neoment-events.el`, add `neoment-events--state-block` (defvar, nil, documented like `neoment-events--timeline-limited`). In `neoment-events-handle`, when it is non-nil, neither skip a seen id nor record the id in `neoment-room-events`; do not add the alias message in `neoment-events--handle-canonical-alias` (still set aliases); in the `m.room.member` branch still call `neoment-events-member-message` and update members, but do not add the message. Verify with new ERT tests in `test/neoment-events-test.el`: a bound state-block alias and member event on a tracked room update aliases/members and add no message, and the same alias event handled afterwards from a history `chunk` adds `<sender> set the room aliases to …`.
- [x] 1.2 Bind `neoment-events--state-block` to t around the `state.events` call in `neoment-sync--process-joined` (`neoment-sync.el`). Verify with an ERT test in `test/neoment-sync-test.el` (using `neoment-sync-test-state-sync`): a tracked room with an old `join` in `state.events` and a message in `timeline.events` has the member but no `Membership:` message; existing `neoment-sync-timeline-*` tests still pass.
- [x] 1.3 In `neoment-room-load-history` (`neoment-room.el`), handle `chunk` and `state` in separate `neoment-events-handle-multiple` calls (chunk first, both with is-history t), binding `neoment-events--state-block` for `state`. Verify with an ERT test in `test/neoment-room-test.el`: a page whose `state` holds a `join` not in `chunk` adds no `Membership:` message, while a `chunk` member event still does.
- [x] 1.4 Bind `neoment-events--state-block` around the `neoment-events-handle-multiple` call in `neoment-rooms-refresh-room-state` (`neoment-rooms.el`). Verify with an ERT test in `test/neoment-rooms-test.el`: refreshing a tracked room with a changed topic and a canonical alias updates the topic, shows `State updated for <n>`, and adds no state message.

## 2. Room state timeline text

- [x] 2.1 Add text helpers in `neoment-events.el` for name, topic (newlines/`\r` runs to one space), avatar and tombstone per design D3, and add the message via `neoment-room-add-message` + `neoment-events--state-message` in the `m.room.name`, `m.room.topic`, `m.room.avatar` and `m.room.tombstone` branches of `neoment-events-handle`, for live and history events, unless `neoment-events--state-block` is set. Keep the state updates and the `unless is-history` guards unchanged. Verify with ERT tests in `test/neoment-events-test.el` covering every scenario of "Room state timeline text" (set/removed name, multi-line and removed topic, changed/removed avatar, tombstone text with banner intact, history text with current name kept, untracked room adds no message) and the "Room name in the state block" scenario.
- [x] 2.2 Extend the existing `neoment-events-history-keeps-*` tests for name, topic/avatar and tombstone to also assert the history text is in the timeline. Verify with `make test`.

## 3. Integration

- [x] 3.1 Run `make compile lint test`; verify all pass with no new warnings.
- [x] 3.2 Manually (or with a scripted sync fixture) open a tracked room, deliver a sync timeline with `m.room.name` and `m.room.topic`, and verify the buffer shows the two grey state lines and the room list shows the new name.

## Workflow follow-up

- Reference `Closes #32` in the PR description.
- Archive the change after review and sync the delta specs into `openspec/specs/`.

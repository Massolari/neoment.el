# Proposal

## Why

Issue #32: `m.room.canonical_alias` and `m.room.member` add a state message to the timeline, but `m.room.name`, `m.room.topic`, `m.room.avatar` and `m.room.tombstone` change the room silently (`neoment-events-handle`, `neoment-events.el:829-853`). Users see "X set the room aliases" but never "X renamed the room". The rule is inconsistent and hides changes users care about.

While checking that the fix does not flood the timeline with old state, a second gap showed up: nothing currently keeps state-block events out of the timeline. Alias and membership messages are only kept out by accident (untracked rooms drop state messages in `neoment-room-add-message`). In a tracked room, a limited sync's `state.events` (which with `lazy_load_members` holds the old `join` of every timeline sender) and `u` (`neoment-rooms-refresh-room-state`, which fetches the full room state) add old alias and membership messages at their original timestamps. Adding four more message types would make this worse, so the change sets one rule for all of them.

## What Changes

- `m.room.name`, `m.room.topic`, `m.room.avatar` and `m.room.tombstone` timeline events add a state message, in the same style as the alias text:
  - `<sender> set the room name to <name>` / `<sender> removed the room name`
  - `<sender> set the room topic to <topic>` / `<sender> removed the room topic` (newlines in the topic shown as spaces)
  - `<sender> changed the room avatar` / `<sender> removed the room avatar`
  - `<sender> upgraded the room` (the tombstone banner still shows the body and replacement room)
- As with alias and membership text, these messages come from live sync timelines and from paginated history pages (`chunk`). History still never changes the current state.
- New rule for every state message type (alias, membership and the four above): events from a state block — `state.events` of `/sync`, `state` of `GET /rooms/<r>/messages`, and `GET /rooms/<r>/state` (the `u` refresh) — update the room state as before but add **no** timeline message. They are also not recorded as seen, so the same event can still add its message if it later arrives in a history `chunk`.
- Closes #32.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `matrix-events`: room state events (name, topic, avatar, tombstone) gain timeline text; a new requirement says state-block events never add timeline messages; the membership and paginated-history requirements are narrowed to timeline events only.
- `matrix-sync`: the "Timeline state wins over the state block" requirement states that `state.events` adds no timeline messages.
- `rooms-list`: "Refresh room state" states that the refreshed state adds no timeline messages.

## Impact

- `neoment-events.el`: new text helpers and state messages in `neoment-events-handle`; a dynamic variable that marks state-block processing, checked before adding any state message and before recording the event id.
- `neoment-sync.el` (`neoment-sync--process-joined`), `neoment-room.el` (`neoment-room-load-history`, which must split `chunk` from `state`), `neoment-rooms.el` (`neoment-rooms-refresh-room-state`): bind that variable around state-block events.
- Tests in `test/neoment-events-test.el`, `test/neoment-sync-test.el`, `test/neoment-room-test.el`, `test/neoment-rooms-test.el`.
- No API, dependency or cache format changes. State messages are already excluded from notifications, unread counts and the room-list preview.

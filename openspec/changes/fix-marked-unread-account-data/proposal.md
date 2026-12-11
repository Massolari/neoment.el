# Proposal

## Why

Neoment stores the "marked unread" flag (MSC2867, Matrix v1.12) by sending an `m.marked_unread` timeline event with `PUT /rooms/<r>/send/m.marked_unread/<txn>` (issue #131). The flag is per-user room account data, so today every mark as unread or mark as read posts a visible event that every member receives, the flag never reaches other clients or a fresh sync, and in rooms where the user cannot send events the request fails with `403` while mark-read ignores the failure.

## What Changes

- Add an HTTP helper that sets per-user room account data with `PUT /_matrix/client/v3/user/<userId>/rooms/<roomId>/account_data/<type>`, URL-encoding the ids and the type like the existing tags path.
- Mark as unread from the room list (`r` on a read room) sets `m.marked_unread {unread: true}` as room account data instead of sending a timeline event.
- Automatic read marking in a room buffer clears the flag by setting `m.marked_unread {unread: false}` as room account data instead of sending a timeline event. A failure is reported with an error message instead of being ignored.
- Marking a room as read from the room list (`r` on an unread room) also clears the flag on the server when it was set. Today the read-markers call clears it only locally, so it comes back after a fresh sync.
- When reading room account data, also accept the unstable `com.famedly.marked_unread` type that older clients and servers still use. The stable `m.marked_unread` wins when both arrive in the same batch.
- `m.marked_unread` and `com.famedly.marked_unread` events that arrive in a room's timeline or state (as Neoment sent them before this fix, and as other members' older Neoment versions still send them) no longer change the user's flag.

## Capabilities

### New Capabilities
None.

### Modified Capabilities
- `rooms-list`: `Toggle read state` sets the flag as room account data and clears it on mark as read.
- `room-timeline`: `Automatic read marking` clears the flag as room account data and reports a failure.
- `matrix-events`: `Room account data and state events` applies the marked-unread flag only from room account data and accepts `com.famedly.marked_unread`.

## Impact

- `neoment-http.el`: new `neoment-api-set-room-account-data`.
- `neoment-room.el`: `neoment-room-mark-read` uses the helper and reports failures.
- `neoment-rooms.el`: `neoment-rooms-toggle-read` uses the helper for mark as unread and clears the flag on mark as read.
- `neoment-events.el`, `neoment-sync.el`: the marked-unread types are applied only while processing a room's `account_data`, with stable-over-unstable precedence.
- Tests in `test/neoment-room-test.el`, `test/neoment-rooms-test.el`, `test/neoment-events-test.el`, `test/neoment-sync-test.el` (and `test/neoment-http-url-test.el` for the helper's URL).
- No new dependencies. No cache format change.

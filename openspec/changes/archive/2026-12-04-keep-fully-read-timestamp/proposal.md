# Proposal

## Why

Where the `m.fully_read` marker sits is only known while its event is in the room's in-memory raw events table or messages. An event that is held as pending (a reaction or edit whose target has not arrived) is removed from that table. The table is also cleared when the room buffer closes and is never saved, so after a restart only the last message is left. When `fully_read` points at a reaction, edit, redaction, hidden thread reply or state event, its timestamp is then unknown even though the client has seen it. The "New messages" marker is left out (#87 / PR #116) and `neoment-room-unread-p` ignores the marker. Issue #118.

## What Changes

- Look up an event's timestamp in the room's pending events as well as in the raw events and messages.
- Keep the fully-read event's `origin_server_ts` in the room, tied to its event id. Record it when `fully_read` changes and the event is known, and when the event arrives later (in a sync timeline, history page, state block or pending release). Any id change drops the old timestamp.
- Use the kept timestamp for the "New messages" marker fallback and for the unread rule when the fully-read event is not loaded.
- Save the kept timestamp in `cache.json` as `fully_read_ts` next to `fully_read`, and load it back. A cache without the field (older versions) loads as "unknown", which is the current behaviour.
- Fetching the event with `GET /rooms/{id}/event/{eventId}` when it is still unknown is **not** part of this change (see design.md).

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `matrix-events`: the unread rule uses the kept fully-read timestamp when the event is not loaded, pending events count as loaded, and a new requirement says how the fully-read timestamp is kept.
- `room-timeline`: the unread marker fallback takes the fully-read timestamp from pending events and from the kept timestamp too.
- `session-management`: the compact room cache holds `fully_read` and `fully_read_ts`, and loads caches without `fully_read_ts`.

## Impact

- `neoment-client.el`: new room slot for the kept timestamp, `neoment-room-event-timestamp` searches pending events, a fully-read setter and a timestamp getter, `neoment-room-unread-p`, `neoment-room-set-read-receipt`.
- `neoment-events.el`: the `m.fully_read` handler uses the setter, and `neoment-events-handle` records the timestamp when the fully-read event arrives.
- `neoment-http.el` (`neoment-api-set-read-markers`) and `neoment-compose.el` (after a send) use the setter.
- `neoment-room.el`: `neoment-room--unread-anchor` uses the timestamp getter.
- `neoment-storage.el`: save and load `fully_read_ts`.
- Tests in `test/neoment-events-test.el`, `test/neoment-room-test.el`, `test/neoment-rooms-test.el` (or a storage test file).
- No new dependencies, network requests or key bindings.

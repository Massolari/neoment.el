# Proposal

## Why

Some event content fields are stored without a check that they are strings. A room member, or anyone with the needed power level, can send a number, object or array in one of them. String functions then signal when the value is rendered (`concat`, `split-string`, `string-trim`, and so on), and because the value is cached, every later render fails too (issue #166, which replaces #95, #115, #119 and #139).

## What Changes

- A message's `body` that is not a string counts as absent, so the message content is nil. The live timeline already drops such events. The gap is a reply quote filled from a fetched event (`/rooms/{id}/event/{id}`), which goes through `neoment-events-event-to-message` without that check.
- An attachment's `filename` that is not a string counts as absent, so the attachment has no file name.
- A joined or invited room's `m.room.topic` `topic` that is not a string counts as absent, so the topic is `""`.
- A joined or invited room's `m.room.avatar` `url` that is not a string counts as absent, so the room has no avatar URL.
- A joined room's `m.room.tombstone` `body` that is not a string counts as absent, so the default body `This room has been upgraded` is stored. Today a non-string body reaches `split-string` when the room is rendered without a replacement room.
- An invited room's `m.room.name` `name` and `m.room.canonical_alias` `alias` are already checked: `neoment-events--non-empty-string` for the name, and `neoment-events--aliases` (through `neoment-events--single-line`) for the alias. Their code stays as it is, and tests are added to keep them checked.
- All checks use the existing helper `neoment-events--string`, which returns its argument when it is a string and nil otherwise. No new helper is needed.
- Values loaded from the cache are not cleaned. After this change only checked values get cached.

Out of scope: other alias fields, and values that come from the space hierarchy API rather than from events.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `matrix-events`: new requirement that non-string message `body`, attachment `filename`, room `topic`, room avatar `url` and tombstone `body` count as absent.
- `matrix-sync`: new requirement that an invited room's non-string `name`, `alias`, `topic` and avatar `url` count as absent.

## Impact

- `neoment-events.el`: `neoment-events-event-to-message` (body), `neoment-events--attachment` (filename), the `m.room.topic`, `m.room.avatar` and `m.room.tombstone` branches of `neoment-events-handle`, and the same branches of `neoment-events-handle-invited`.
- `test/neoment-events-test.el`: one test per field, each with a non-string value.
- No API, cache format or dependency changes.

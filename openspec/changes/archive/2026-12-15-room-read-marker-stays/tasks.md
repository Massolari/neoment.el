# Tasks

## 1. Hold storage and helper

- [x] 1.1 In `neoment-client.el`, add a `read-holds` slot to `neoment-room` (hash table, thread key `"main"` or root id -> `(timestamp . event-id)`) with a comment that it is in memory only; confirm `neoment-storage.el` does not serialize it. Verify with `make compile`.
- [x] 1.2 In `neoment-room.el`, add the helper (`neoment-room--read-held-p ROOM KEY NEWEST-TS NEWEST-ID`): non-nil when a hold exists for KEY and NEWEST-TS is a number lower than the hold's, or equal with NEWEST-ID being the hold's event id; removes the hold and returns nil for any other number; nil (hold kept) when NEWEST-TS is not a number. Verify through the tests in 3.

## 2. Record, check and clear the hold

- [x] 2.1 In `neoment-room-set-read-marker`, record the hold just before sending: room buffer -> `"main"` = `unread-activity`'s `:timestamp` and `:event-id`; thread buffer -> root id = the newest reply's timestamp and id (found as in `neoment-room-mark-thread-read`); remove the key when the timestamp is not a number. Nothing is recorded for `m` on the thread root. On a failed request, remove the hold and show `Failed to set the read marker: <e>` (the room branch gets a callback for this).
- [x] 2.2 In `neoment-room-mark-read`, skip the `read_markers` request and its room list refresh when the helper holds for `"main"` and `unread-activity`'s `:timestamp`, leaving the marked unread flag branch untouched; describe the hold in the docstring.
- [x] 2.3 In `neoment-room-mark-thread-read`, replace the `(or (not (numberp own-ts)) (not (numberp newest-ts)) (> newest-ts own-ts))` condition with the helper for the root id and the newest reply's timestamp, keeping the "already on the newest reply" check; update the docstring.
- [x] 2.4 Clear the `"main"` hold in `neoment-rooms-toggle-read` when it marks a room as read (not when it marks it unread), and in `neoment-compose-send` on success next to `neoment-room-set-fully-read`, only for a plain main-timeline send (no `thread-root-id`, no `replace`).

## 3. Tests

- [x] 3.1 In `test/neoment-room-test.el` (near `neoment-room-read-marker-in-thread-survives-rerender`), add room tests: in a selected room buffer with `$1`, `$2` from `@bob:s`, `m` on `$1` followed by a re-render from the own receipt echo and from another member's receipt sends no further `read_markers` and keeps the "New messages" marker after `$1`; `neoment-room--on-window-change` with no newer message sends nothing; a later `$3` from `@bob:s` newer than `$2` sends `read_markers` for `$3` and clears the hold; without `m` an unread room still sends; the marked unread flag is cleared while held; `r` in the room list and a successful plain `neoment-compose-send` clear the hold, while a thread reply or an edit keeps it; a newer message with the same timestamp as the held one ends the hold; a newer thread reply from `@bob:s` (non-limited) keeps the room hold and sends nothing; a failed `m` removes the hold and shows the error, in room and thread buffers.
- [x] 3.2 Add the race tests: in a room buffer, an automatic `read_markers` for `$2` followed by a message `$3` from `@bob:s` with a timestamp earlier than the stored receipt `:ts` (but after `$2`) still sends `read_markers` for `$3`; in a thread buffer, an automatic receipt for `$r2` followed by a reply `$r3` with a timestamp earlier than the own thread receipt `:ts` still sends a receipt for `$r3`.
- [x] 3.3 Run `make compile`, `make lint` and `make test`; verify all are clean, in particular `neoment-room-read-marker-in-thread-survives-rerender`, `neoment-room-read-a-thread`, `neoment-room-read-thread-root-not-loaded`, and the existing `neoment-room-mark-read*` and `neoment-room-mark-read-receipt-type` tests.

## Workflow follow-up

- Archive the change after review, syncing the `room-timeline` and `message-actions` deltas into the main specs.

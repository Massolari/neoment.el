# Proposal

## Why

`neoment-sync--handle` wraps the whole of `neoment-sync-process` in one `condition-case` (issue #96). If any single event signals while it is applied (a parsing bug, malformed content, a non-object in an `events` array), the rest of the batch is dropped: later rooms, account data and presence are never applied, `next_batch` is not stored, and the loop retries the same `since` token, which yields the same response and fails again forever.

## What Changes

- An event that signals while it is applied is skipped, and the other events in the batch still apply. This holds for every event list a sync response carries (room account data, state, timeline, ephemeral, invite state, global account data, presence) and for paginated history and state refreshes, which share `neoment-events-handle-multiple`.
- Entries in an `events` array that are not JSON objects are skipped instead of breaking the timestamp sort of the whole list.
- Per-room work outside the event lists (summary, unread counts, the leave dialog) is isolated per room: a failure there skips the rest of that room only, and other rooms still apply.
- Skipped events are reported once per sync as a single `warn` message (count and first failure), not one message per event and not as a sync error. The sync counts as successful.
- If processing still fails outside the isolated parts, it is reported as a sync error as today, but the sync token still advances to `next_batch`, so one bad response cannot stall the loop.
- Isolation uses `condition-case-unless-debug`, so with `debug-on-error` set the error reaches the debugger instead of being hidden.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `matrix-sync`: the "Single continuous loop" requirement changes how processing errors are handled (skip and continue, token advances); a new requirement covers per-event and per-room isolation and how skips are reported.
- `matrix-events`: new requirement that applying a list of events skips an event that fails, and non-object entries, without stopping the rest of the list.

## Impact

- `neoment-sync.el`: `neoment-sync-process`, `neoment-sync--process-invited`, `--process-joined`, `--process-left`, `--process-account-data`, `--process-presence`, `neoment-sync--handle`.
- `neoment-events.el`: `neoment-events-handle-multiple` (sort comparator and per-event guard), plus a new reporting hook variable for skipped events.
- Callers of `neoment-events-handle-multiple` in `neoment-room.el` (history) and `neoment-rooms.el` (state refresh) gain per-event isolation with no code change.
- `test/neoment-sync-test.el`: `neoment-sync-processing-error-continues` currently expects a sync error and a 1 s retry for a timeline event `42`; it must be updated to the new behavior. New ERT tests in `test/neoment-sync-test.el` and `test/neoment-events-test.el`.
- No API, dependency or storage format changes.

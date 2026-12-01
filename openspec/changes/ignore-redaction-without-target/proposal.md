## Why

Issue #39: an `m.room.redaction` with neither a top-level `redacts` nor `content.redacts` is stored in `pending_events` under the key `nil` in a tracked room. No event has a nil id, so that entry is never resolved and stays until the buffer is closed. Edits (`m.replace`) and reactions (`m.annotation`) whose `m.relates_to` has no `event_id` follow the same path and leak the same way.

## What Changes

- A redaction whose target id is missing, or is not a non-empty string, is ignored: it is not kept pending, changes no message, quote or notification candidate, and does not mark the room as changed.
- The same rule applies to an edit or a reaction whose `m.relates_to.event_id` is missing or invalid.
- Valid relations behave exactly as today (pending when the target is unknown in a tracked room, dropped in an untracked room).

## Capabilities

### New Capabilities

### Modified Capabilities
- `matrix-events`: adds a requirement that relations (redactions, edits, reactions) without a valid target id are ignored and never become pending.

## Impact

- `neoment-events.el`: `neoment-events--handle-redaction` returns early when the target id is invalid; `neoment-events--add-pending` refuses an invalid target id as a safety net for edits and reactions.
- `test/neoment-events-test.el`: new tests for the three relation types.
- No API, dependency or persistence change.
- Closes #39.

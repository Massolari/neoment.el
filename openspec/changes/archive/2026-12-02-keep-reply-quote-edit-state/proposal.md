## Why

Issue #74 reports that a reply quote filled from the room's own (edited) message loses its edit data, while a quote updated by a live edit of an unloaded message gets it, so the two paths disagree. Since the issue was filed, the #46 work (commit 7d95c31) made `neoment-events--fill-message` copy the source's edit data into the quote (with `:edit-id`) and its `original` version, so the room-fill path now follows the issue's preferred option. The existing tests `neoment-events-reply-quote-bundled-edit` and `neoment-events-reply-quote-loaded-then-unloaded-redacted-edit` partly cover it (through redaction of the shown edit), but none checks the recorded edit data or the ordering of later live edits.

One fill path still disagrees: a fetched replied event whose server-bundled edit (`unsigned.m.relations.m.replace`) is usable. `neoment-events--event-message-fields` then builds the message from the replacement event itself, so the quote gets no edit data, no `original`, and the replacement's timestamp. A later live edit older than the bundled one then overwrites the quote, and redacting the bundled edit cannot revert it.

The edit data on a quote matters: it is the "newer than the applied edit" check for later live edits once the room no longer holds the message, and its `:edit-id` with `original` lets redacting that edit revert the quote.

## What Changes

- `neoment-events--event-message-fields`: build the message from the outer fetched event, take the shown fields from a usable bundled edit as before, and record that edit as a live edit does (edit data, the edit's id, `original`), keeping the outer timestamp. `neoment-events--fill-message` then gives the quote `(:id ORIG :timestamp EDIT-TS :edit-id EDIT-ID)`.
- Record in the `matrix-events` spec (modifying "Reply quotes follow edits and redactions") that a quote records its shown edit the same way on every fill path, with scenarios for the room-fill path, its ordering after the room drops the message, a redacted room edit, and a fetched event with a bundled edit.
- Add regression ERT tests for each of those scenarios.
- No change to rendering: quotes do not show "(edited)" (only a message's own last line does, in `neoment-room.el`).

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `matrix-events`: modifies "Reply quotes follow edits and redactions" to require the same recorded edit state on every fill path, with new scenarios.

## Impact

- `neoment-events.el`: `neoment-events--event-message-fields`.
- `test/neoment-events-test.el`: new tests.
- `openspec/specs/matrix-events/spec.md` (through the delta).

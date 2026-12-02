# Proposal

## Why

Issue #72: in an untracked room (no open buffer), redacting a reaction to the room's kept last message does nothing. The redaction handler only looks for the kept message or its applied edit, so the reaction stays on the message and in the saved room cache (`cache.json`) until the room is opened and its history reloaded.

## What Changes

- When an untracked room receives a redaction whose target is neither the kept message nor its applied edit, it also checks the reactions of the kept message. A reaction with the redacted event id is removed, its key is deleted when its list becomes empty, and the room is marked as changed, exactly as in a tracked room.
- The reaction-removal logic of the tracked branch is shared with the untracked branch instead of being duplicated.
- Redactions of anything else unknown to an untracked room are still dropped, never pending.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `matrix-events`: the requirement "Untracked rooms keep no pending events" no longer drops a redaction of a reaction on the kept message, and a new requirement "Untracked rooms redact reactions on the kept message" defines its removal.

## Impact

- `neoment-events.el`: `neoment-events--handle-redaction` (the untracked `(null target)` branch and the tracked `m.reaction` branch), plus a small new helper that removes a reaction by event id.
- `test/neoment-events-test.el`: new ERT tests for redacting reactions in an untracked room.
- No API, dependency or cache format change. The saved cache is corrected on the next save, since it serialises the kept message's reactions.

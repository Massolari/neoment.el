# Proposal

## Why

When an author redacts one of their `m.replace` edits, `neoment-events--handle-redaction` removes the whole edited message from `room-messages`, so the message vanishes from the timeline although the author only retracted one edit (GitHub issue #31). Matrix semantics are that a redacted edit stops counting: the message shows the previous version.

## What Changes

- Redacting an applied edit reverts the message to its previous version instead of removing it: the newest remaining valid edit if there is one, otherwise the original content.
- The message keeps the original version's content, formatted content and attachment so the revert works without the original event (rooms that are not open keep no raw events).
- Redacting an edit that was never applied (foreign sender, state message, already-redacted message) still leaves the message unchanged, as today.
- **BREAKING (spec only)**: the `Redactions` requirement no longer says "remove the edited message entry".

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `matrix-events`: the `Redactions` requirement changes what redacting an applied edit does (revert, not remove).

## Impact

- `neoment-events.el`: `neoment-events--handle-redaction`, and the edit branch of `neoment-events--handle-message` (records the original version when an edit is first applied).
- `neoment-client.el`: new `original` slot on `neoment-message`.
- `test/neoment-events-test.el`: new and updated redaction tests.
- `openspec/specs/matrix-events/spec.md` after archive.
- No change to persisted storage format, HTTP calls or UI.

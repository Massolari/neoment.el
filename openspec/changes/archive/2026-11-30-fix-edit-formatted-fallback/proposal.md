# Proposal

## Why

Issue #29: when a message is replaced by a plain-text edit, `neoment-events-event-to-message` can still show the edit's fallback `"* <b>old</b>"` (with the leading asterisk). It only runs for fetched replies, where the edit comes in through `unsigned`. The live edit handler already clears the formatted content in this case, so the two paths disagree.

## What Changes

- When `m.new_content` is present, `event-to-message` takes `body` and `formatted_body` only from `m.new_content`. It no longer falls back to the outer content's `formatted_body`.
- The `org.matrix.custom.html` format check applies to `m.new_content.format`, not to the outer content's format.
- A plain-text edit therefore has no formatted content, which matches what the live edit handler does.

## Capabilities

### New Capabilities

### Modified Capabilities
- `matrix-events`: the "Message content" requirement now says `m.new_content` replaces body and formatted content entirely, using its own `format`.

## Impact

- `neoment-events.el`: `neoment-events-event-to-message`.
- `test/neoment-events-test.el`: new tests for fetched replies.
- No API, dependency or UI change.

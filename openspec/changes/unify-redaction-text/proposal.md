## Why

Issue #28: the same redacted message reads differently depending on how the client learned about the redaction. A live `m.room.redaction` shows `[Redacted]` or `[Redacted: <reason>]` and never names a moderator. A message that arrives already redacted (`unsigned.redacted_because`) shows `[Redacted]` or `[Redacted by <name>]` and never shows the reason. Both paths have the same information available, so they should produce the same text.

## What Changes

- Define one rule for the redaction text, used by both paths:
  - `[Redacted]` as the base text.
  - ` by <name>` is added when the redactor is known and is not the message author.
  - `: <reason>` is added when the redaction carries a non-empty string reason.
  - Both together read `[Redacted by <name>: <reason>]`.
- A live redaction by a moderator now reads `[Redacted by <name>]` (it used to omit the name).
- A message that arrives already redacted now shows the reason from `redacted_because.content.reason` (it used to omit it).
- Messages with an author-only redaction and no reason are unchanged: `[Redacted]`.

## Capabilities

### New Capabilities

### Modified Capabilities
- `matrix-events`: the text shown for a redacted message is one rule shared by live redactions and messages that arrive already redacted.

## Impact

- `neoment-events.el`: `neoment-events-event-to-message` and `neoment-events--apply-redaction` build the text separately today; both call one shared helper.
- `test/neoment-events-test.el`: add cases for the combined text and for each path; check existing live-redaction tests whose redactor is not the author.
- No API, dependency or persistence change.

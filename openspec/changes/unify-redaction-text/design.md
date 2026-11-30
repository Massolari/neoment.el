## Context

Two places build the redaction text today:

- `neoment-events-event-to-message` (`neoment-events.el`) for events carrying `unsigned.redacted_because`. It adds "by <name>" when the redactor differs from the author and ignores the reason.
- `neoment-events--apply-redaction` for live `m.room.redaction` events. It adds the reason and ignores the redactor.

Both have the redaction event's `sender` and `content.reason` available (`redacted_because` is the full redaction event). The pending-redaction path (redaction first, message later) goes through `neoment-events--apply-redaction` too, so it follows the same rule once the helper is shared.

## Goals / Non-Goals

**Goals:**
- One function builds the text; both paths call it.
- The combined form `[Redacted by <name>: <reason>]` is defined and tested.

**Non-Goals:**
- No change to when redactions are applied, to pending handling or to reply previews.
- No change to the faces or rendering of the redaction text.

## Decisions

- **Shared helper `neoment-events--redaction-text (author redactor reason)`.** Returns the string by the rule in the spec. Both callers pass the message author (`sender`), the redaction event `sender` and `content.reason`. Alternative: have the live path build a fake `redacted_because` and reuse the server path; rejected, since it couples the live path to message construction for little gain.
- **Order "by <name>" then ": reason".** Reads naturally and keeps the existing `[Redacted by <name>]` and `[Redacted: <reason>]` forms as prefixes of the combined one.
- **Unknown redactor means author.** Keeps the existing behavior for a `redacted_because` without `sender`, covered by `neoment-events-server-redacted-unknown-redactor`.
- **Reason must be a non-empty string.** The live path today accepts any string, including the empty one, giving `[Redacted: ]`. The empty string is now ignored on both paths.
- **Name through `neoment-display-name`**, as the server path does now. Both resolve at the time the redaction is applied; names are not refreshed later.

## Risks / Trade-offs

- [Existing live-redaction tests where the redactor differs from the author now expect "by <name>"] → Update those tests; the spec scenarios above are set so the author redacts.
- [Display name unknown for the redactor at apply time] → `neoment-display-name` already falls back to the user id, same as the server path.

# Design

## Context

Edits reach a message through three paths in `neoment-events.el`, all ending in a copy of the same field updates:

- `neoment-events--apply-edit`: live, pending and embedded edits, and the edit re-applied by `neoment-events--revert-edit`. It sets the attachment (only when `m.new_content` has a usable one), body and formatted body itself.
- `neoment-events--apply-new-content`: the same three fields, used by `neoment-events--refresh-reply` for an unloaded quote. A loaded quote is refreshed by `neoment-events--fill-message`, which already copies `mentions` from the room's message.
- `neoment-events-event-to-message` on a replacement event, used by `neoment-events--event-message-fields` for a fetched replied event with a valid bundled `m.replace`. It overrides body and formatted body from `m.new_content`, but reads `m.mentions` and the attachment from the top-level (fallback) content.

None of them touch `mentions`, and the `original` plist kept by the first edit has no `:mentions`. See proposal.md for the user-facing gap.

## Goals / Non-Goals

**Goals:**
- One function decides which displayed fields an `m.new_content` changes, so the edit paths cannot drift again.
- A redacted edit restores mentions exactly like it restores content and attachment.

**Non-Goals:**
- Changing the `formatted_body` rule for edits (edits do not check `format`, `event-to-message` does). That is a separate inconsistency and is left as is.
- Re-running notifications when an edit adds a mention of the current user.
- Changing the cache format.

## Decisions

**`neoment-events--apply-new-content` becomes the single writer of edited fields.** It sets the attachment when usable, body, formatted body, and now `mentions` from `m.new_content.m.mentions.user_ids` (a `copy-sequence`, nil when absent). `neoment-events--apply-edit` calls it instead of repeating the attachment/body code, then sets `edit_data` and the id. The live path and the unloaded-quote path then get mentions through the same code. Alternative: add a `mentions` line to both functions. Rejected because the duplication is how this bug happened.

**Absent `m.mentions` in `m.new_content` clears mentions.** `m.new_content` replaces the whole content, and the compose code already sends the full set there (`neoment-compose.el`, REPLACE branch). Keeping the old mentions would leave a removed mention in place. The edit's top-level `m.mentions` only lists newly mentioned users for push rules, so it is never read for the edited message.

**The `original` plist gains `:mentions`.** It is recorded on the first edit next to `:content`, `:formatted-content` and `:attachment`, and `neoment-events--revert-edit` restores it in the "no remaining edit" branch. The "remaining edit" branch goes through `apply-edit`, so it gets that edit's mentions for free. A message restored from the cache with `edit_data` but no `original` still cannot be reverted, as today.

**A replacement event takes mentions and attachment from `m.new_content` in `event-to-message`.** When `new-content` is present, mentions come from `m.new_content.m.mentions.user_ids`, and the attachment from `neoment-events--content-attachment` on `m.new_content` with its own msgtype, falling back to the top-level attachment when that gives nil (the original event is not available on this path, so the fallback content is the best remaining source). The redacted case is unchanged: no attachment. Alternative: build the quote from the original event and apply the replacement with `apply-new-content`. That is a larger restructuring of `event-message-fields` for the same result.

## Risks / Trade-offs

- [A client that sends an edit without `m.new_content.m.mentions` but meant to keep mentions] → It loses them. This follows the Matrix spec (`m.new_content` is the full new content) and matches what Element does.
- [`mentions` currently feeds only the cache, not rendering] → The fix has no visible effect until something reads mentions; tests assert the model directly, as the existing `neoment-events-message-content` test does.

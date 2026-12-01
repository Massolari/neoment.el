# Design

## Context

Edits reach a message through three paths in `neoment-events.el`:

- `neoment-events--apply-edit`: live, pending and embedded edits, and the edit re-applied by `neoment-events--revert-edit`. It records the `original` plist on the first edit, then calls `neoment-events--apply-new-content` and sets `edit_data` and the id.
- `neoment-events--apply-new-content`: the single writer of the edited fields. It sets the attachment (only when `m.new_content` has a usable one), body, and formatted body (`neoment-events--formatted-body`). `neoment-events--refresh-reply` also calls it for an unloaded quote. A loaded quote is refreshed by `neoment-events--fill-message`, which already copies `mentions` from the room's message.
- `neoment-events-event-to-message` on a replacement event, used by `neoment-events--event-message-fields` for a fetched replied event with a valid bundled `m.replace`. It takes body and formatted body from `m.new_content`, but reads `m.mentions` from the top-level (fallback) content, and the attachment from the top-level content with the top-level `msgtype`.

None of the edit paths touch `mentions`, and the `original` plist has no `:mentions`. See proposal.md for the user-facing gap.

Since this change was first proposed, main made `apply-edit` delegate to `apply-new-content` and moved the formatted-body rule into `neoment-events--formatted-body` (#29, "Share edit content checks between live and fetched paths"). The refactor this design used to plan is therefore done.

## Goals / Non-Goals

**Goals:**
- Mentions follow `m.new_content` on every edit path, through the existing single writer.
- A redacted edit restores mentions exactly like it restores content and attachment.
- A fetched replacement shows the attachment of `m.new_content`.

**Non-Goals:**
- Re-running notifications when an edit adds a mention of the current user.
- Changing the cache format.

## Decisions

**`neoment-events--apply-new-content` also sets `mentions`.** It sets them to a `copy-sequence` of `m.new_content.m.mentions.user_ids`, nil when absent. Because `apply-edit` and the unloaded-quote path already call it, both get mentions from one line.

**Absent `m.mentions` in `m.new_content` clears mentions.** `m.new_content` replaces the whole content, and the compose code already sends the full set there (`neoment-compose.el`, REPLACE branch). Keeping the old mentions would leave a removed mention in place. The edit's top-level `m.mentions` only lists newly mentioned users for push rules, so it is never read for the edited message.

**The `original` plist gains `:mentions`.** `neoment-events--apply-edit` records it on the first edit next to `:content`, `:formatted-content` and `:attachment`, and `neoment-events--revert-edit` restores it in the "no remaining edit" branch. The "remaining edit" branch goes through `apply-edit`, so it gets that edit's mentions for free. A message restored from the cache with `edit_data` but no `original` still cannot be reverted, as today.

**A replacement event takes mentions and attachment from `m.new_content` in `event-to-message`.** When `neoment-events--new-content` returns content, mentions come from its `m.mentions.user_ids`, and the attachment from `neoment-events--content-attachment` on it with its own `msgtype` (mapped through `neoment-events-attachment-types`), falling back to the current top-level attachment when that gives nil. The original event is not available on this path, so the fallback content is the best remaining source; this mirrors the live rule that an unusable new attachment keeps the old one. The redacted case is unchanged: no attachment. Alternative: build the quote from the original event and apply the replacement with `apply-new-content`. That is a larger restructuring of `event-message-fields` for the same result.

**Caption and `url` edit scenarios stay in the spec, without new tests.** Main already handles them, and `neoment-events-edit-attachment-keep-and-location` (caption edit keeps the image) and `neoment-events-edit-replaces-attachment` (url change) cover them. The scenarios stay so the spec fully describes issue #30; the earlier regression-test task is dropped. Decided without asking the user.

**Mentions are read through one validating helper.** `neoment-events--mentions` returns a fresh list of the string elements of `m.mentions.user_ids`, and nil when it is not a list. Both `apply-new-content` and `event-to-message` use it. Without it, a malformed value (a number, `t`, `:false`) signals in `copy-sequence` and the sync batch is retried forever, and a string is stored as a string (and saved as a char vector by storage). Found in review.

**`m.new_content` counts only on an `m.replace`.** `neoment-events--replacement-content` returns it only when `m.relates_to.rel_type` is `m.replace`. `event-to-message` uses it, so a stray `m.new_content` on a plain or thread message no longer overrides its body, mentions and attachment. `event-message-fields` uses it too, so a bundled replacement without the relation falls back to the fetched event instead of showing its `"* "` fallback. Found in review.

**A live redaction clears mentions.** `neoment-events--apply-redaction` sets `mentions` to nil with the content, formatted content and attachment, so a message redacted live matches one that arrives redacted. Found in review.

## Risks / Trade-offs

- [A client that sends an edit without `m.new_content.m.mentions` but meant to keep mentions] → It loses them. This follows the Matrix spec (`m.new_content` is the full new content) and matches what Element does.
- [`mentions` currently feeds only the cache, not rendering] → The fix has no visible effect until something reads mentions; tests assert the model directly, as the existing `neoment-events-message-content` test does.

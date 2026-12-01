# Proposal

## Why

An edit's `m.new_content` is the full replacement of a message, but neoment only takes its body, formatted body and attachment from it. Mentions added or removed by an edit are never applied: a message keeps the mentions it was first sent with (issue #30). A fetched reply quote that uses its bundled replacement has the same problem, and it also takes the attachment from the replacement's `* ` fallback content instead of `m.new_content`.

The rest of issue #30 is already fixed on main. Live, pending, embedded and unloaded-quote edits all go through `neoment-events--apply-new-content`, which replaces the attachment from `m.new_content` when it has a usable one, and a media caption is the `body`. Caption and `url` edits are covered by the tests `neoment-events-edit-attachment-keep-and-location` and `neoment-events-edit-replaces-attachment`. The formatted body of edits is read only from `m.new_content` (`neoment-events--formatted-body`, #29). The remaining gaps are mentions and the attachment of the fetched-replacement path.

## What Changes

- An applied edit sets the message's mentions to `m.new_content.m.mentions.user_ids`. A missing `m.mentions` in `m.new_content` gives empty mentions. The top-level `m.mentions` of an edit event lists only newly mentioned users, so it is never used for the edited message.
- The first edit keeps the replaced mentions in the `original` slot. Redacting edits restores the mentions of the newest remaining edit, or the original mentions.
- A cached reply quote updated by an edit (loaded or unloaded target) gets the new mentions too.
- A message built from a replacement event (a fetched replied event with a valid bundled `m.replace`) takes its mentions and attachment from `m.new_content`. It falls back to the top-level attachment when `m.new_content` has no usable one.
- The spec records the caption and `url` edit behavior that already works, so issue #30 is fully described.

Out of scope: notifying for mentions added by an edit, and the rule that keeps the old attachment when an edit has no usable one (unchanged).

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `matrix-events`: the Message content and Edits requirements state that mentions come from `m.new_content`, and the Redactions requirement covers restoring mentions when an edit is redacted.

## Impact

`neoment-events.el` (`neoment-events--apply-new-content`, `neoment-events--apply-edit`, `neoment-events--revert-edit`, `neoment-events-event-to-message`) and `test/neoment-events-test.el`. No API or storage format change: the cache already stores `mentions`, and the `original` plist gains one key in memory only.

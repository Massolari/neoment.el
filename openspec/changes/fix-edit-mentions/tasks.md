# Tasks

## 1. Edits apply mentions from `m.new_content`

- [x] 1.1 In `neoment-events.el`, make `neoment-events--apply-new-content` also set `mentions` to a `copy-sequence` of `m.new_content.m.mentions.user_ids` (nil when absent). `neoment-events--apply-edit` and `neoment-events--refresh-reply` already call it, so no other caller changes. Verify the existing edit and reply-quote tests in `test/neoment-events-test.el` still pass with `make test`.
- [x] 1.2 Add tests in `test/neoment-events-test.el` for the Edits mention scenarios: an edit adds a mention, an edit without `m.mentions` clears them, the top-level `m.mentions` is ignored in favor of `m.new_content`'s, pending and embedded edits apply mentions, an older edit leaves mentions unchanged, and a reply quote (loaded and unloaded target) follows the edit's mentions. The caption and url edit scenarios are already covered by `neoment-events-edit-attachment-keep-and-location` and `neoment-events-edit-replaces-attachment`. Verify with `make test`.

## 2. Redacting an edit restores mentions

- [x] 2.1 Record `:mentions` in the `original` plist on the first edit (`neoment-events--apply-edit`) and restore it in the `original` branch of `neoment-events--revert-edit`. Add tests for "Redact an edit that changed mentions" and "Redact the newest edit restores the previous edit's mentions". Verify with `make test`.

## 3. Replacement events take mentions and attachment from `m.new_content`

- [x] 3.1 In `neoment-events-event-to-message`, when `neoment-events--new-content` returns content, take mentions from its `m.mentions.user_ids` and the attachment from `neoment-events--content-attachment` on it with its own `msgtype` mapped through `neoment-events-attachment-types`, falling back to the top-level attachment when that is nil (redacted events still get none). Add tests via `neoment-events-test-reply-fetch` for the two "Fetched replacement" scenarios. Verify with `make test`.

## 4. Review fixes

- [x] 4.1 Add `neoment-events--mentions`, returning a fresh list of the string elements of `m.mentions.user_ids` when it is a list (nil otherwise), and use it in `neoment-events--apply-new-content` and `neoment-events-event-to-message`. Test malformed `user_ids` (number, `t`, `:false`, string, list with non-strings) on a plain message, a live edit and a fetched replacement.
- [x] 4.2 Add `neoment-events--replacement-content`, which returns `m.new_content` only when `m.relates_to.rel_type` is `m.replace`, and use it in `neoment-events-event-to-message` and `neoment-events--event-message-fields`. Test a stray `m.new_content` on a plain and a thread message, and a bundled replacement without the relation.
- [x] 4.3 Clear `mentions` in `neoment-events--apply-redaction`. Test that a live redaction clears mentions.

## 5. Integration checks

- [x] 5.1 Run `make test`, `make compile` and `make lint`; all pass with no warnings.

## Workflow follow-up

- Reference issue #30 in the PR (`Closes #30`).
- Sync specs and archive the change after review.

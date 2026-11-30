# Tasks

## 1. Edits apply mentions from `m.new_content`

- [ ] 1.1 In `neoment-events.el`, make `neoment-events--apply-new-content` also set `mentions` to a copy of `m.new_content.m.mentions.user_ids` (nil when absent), and have `neoment-events--apply-edit` call it instead of repeating the attachment/body/formatted-body updates. Verify the existing edit and reply-quote tests in `test/neoment-events-test.el` still pass with `make test`.
- [ ] 1.2 Add tests in `test/neoment-events-test.el` for the Edits scenarios: an edit adds a mention, an edit without `m.mentions` clears them, the top-level `m.mentions` is ignored in favor of `m.new_content`'s, pending and embedded edits apply mentions, an older edit leaves mentions unchanged, and a reply quote (loaded and unloaded target) follows the edit's mentions. Verify they pass with `make test`.
- [ ] 1.3 Add regression tests for a caption edit (new body, same url) and a url edit of an image message, asserting content and `:mxc-url`. Verify they pass with `make test`.

## 2. Redacting an edit restores mentions

- [ ] 2.1 Record `:mentions` in the `original` plist on the first edit (`neoment-events--apply-edit`) and restore it in the original-version branch of `neoment-events--revert-edit`. Add tests for "Redact an edit that changed mentions" and "Redact the newest edit restores the previous edit's mentions". Verify with `make test`.

## 3. Replacement events take mentions and attachment from `m.new_content`

- [ ] 3.1 In `neoment-events-event-to-message`, when the event has `m.new_content`, take mentions from `m.new_content.m.mentions.user_ids` and the attachment from `neoment-events--content-attachment` on `m.new_content` with its msgtype, falling back to the top-level attachment when that is nil (redacted events still get none). Add tests via `neoment-events-test-reply-fetch` for the two "Fetched replacement" scenarios. Verify with `make test`.

## 4. Integration checks

- [ ] 4.1 Run `make test`, `make compile` and `make lint`; all pass with no warnings.

## Workflow follow-up

- Reference issue #30 in the PR (`Closes #30`).
- Sync specs and archive the change after review.

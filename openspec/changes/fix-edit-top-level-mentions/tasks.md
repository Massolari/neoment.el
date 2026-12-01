# Tasks

Closes #59.

## 1. Message mentions follow the shown version

- [ ] 1.1 In `neoment-events-event-to-message` (`neoment-events.el`), read `m.mentions.user_ids` from `source` (`m.new_content` when valid) instead of the outer content; verify with a new test for the "Bundled edit mentions come from m.new_content" scenario
- [ ] 1.2 Make `neoment-events--apply-new-content` set the message's mentions from `m.new_content.m.mentions.user_ids` (nil when absent); verify with new tests for "Live edit mentions come from m.new_content" and "Edit without mentions clears them"
- [ ] 1.3 Save `:mentions` in the `original` plist in `neoment-events--apply-edit` and restore it in `neoment-events--revert-edit`; verify with a new test for "Reverted edit restores mentions"
- [ ] 1.4 Verify the existing reply-mention tests (`neoment-events-test.el`, "Replied message's mentions are not inherited" and related) and storage tests still pass with `make test`

## 2. Edit event content

- [ ] 2.1 Add a `:replaced-mentions` keyword to `neoment-compose-message-content` and `neoment-compose-send`. With REPLACE, add a top-level `m.mentions` whose `user_ids` vector holds the new mentions not in it, in order and possibly `[]`. Update the docstring. Verify with tests for "Edit adds a mention", "Edit keeps existing mentions" and "Edit without mentions"
- [ ] 2.2 Skip building `m.relates_to` for the inner content when REPLACE is set, so `m.new_content` holds no thread relation; verify with a test for "Edit from a thread" (edit sent with `:thread-root-id`)
- [ ] 2.3 Pass `(neoment-message-mentions message)` as `:replaced-mentions` from `neoment-compose-send-and-close` for `replace` relations. Update `neoment-compose-edit-reply-keeps-sender-mention` (top level is now `[]` when the reply mentioned `@bob:s`) and `neoment-compose-edit-no-reply-no-mentions` (top level `[]`). Add the "Edit of a reply that did not mention its sender" test. Verify with `make test`

## 3. Wrap up

- [ ] 3.1 Run `make` (compile, lint, test) and verify it passes with no new warnings
- [ ] 3.2 Run `openspec validate fix-edit-top-level-mentions` and verify it passes (`--strict` only warns about the length of the pre-existing "Reply and thread relations" requirement)

## Workflow follow-up

- Reference "Closes #59" in the PR description.
- Archive the change after review and merge.

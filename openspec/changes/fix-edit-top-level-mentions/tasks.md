# Tasks

Closes #59.

Depends on `fix-edit-mentions` (#30): implement on top of the `worktree-fix-edit-mentions` branch, which makes `neoment-message-mentions` follow the shown version. That change's receive-side tasks are not repeated here.

## 1. Base on #30

- [x] 1.1 Rebase or merge this branch onto `worktree-fix-edit-mentions` (or onto main once #30 is merged), and verify `neoment-events--apply-new-content` sets mentions and `make test` passes before starting

## 2. Edit event content

- [x] 2.1 Add a `:replaced-mentions` keyword to `neoment-compose-message-content` and `neoment-compose-send`. With REPLACE, add a top-level `m.mentions` whose `user_ids` vector holds the new mentions not in it, in order and possibly `[]`. Update the docstring. Verify with tests for "Edit adds a mention", "Edit keeps existing mentions" and "Edit without mentions"
- [x] 2.2 Skip building `m.relates_to` for the inner content when REPLACE is set, so `m.new_content` holds no thread relation; verify with a test for "Edit from a thread" (edit sent with `:thread-root-id`)
- [x] 2.3 Pass `(neoment-message-mentions message)` as `:replaced-mentions` from `neoment-compose-send-and-close` for `replace` relations. Update `neoment-compose-edit-reply-keeps-sender-mention` (top level is now `[]` when the reply mentioned `@bob:s`) and `neoment-compose-edit-no-reply-no-mentions` (top level `[]`). Add the "Edit of a reply that did not mention its sender" test. Verify with `make test`

## 3. Wrap up

- [x] 3.1 Run `make` (compile, lint, test) and verify it passes with no new warnings
- [x] 3.2 Run `openspec validate fix-edit-top-level-mentions` and verify it passes (`--strict` only warns about the length of the pre-existing "Reply and thread relations" requirement)

## Workflow follow-up

- Reference "Closes #59" in the PR description, and note it depends on the #30 PR (merge that first).
- Archive the change after review and merge, after `fix-edit-mentions` is archived.

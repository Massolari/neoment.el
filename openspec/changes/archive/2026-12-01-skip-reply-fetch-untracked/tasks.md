# Tasks

## 1. Skip reply resolution in untracked rooms

- [x] 1.1 In `neoment-events--handle-message` (`neoment-events.el`), set `replying_to` only when `(neoment-room-is-tracked room)` is non-nil, and add a short comment that the buffer's history reload resolves it. Verify with `make test` that the existing reply tests (all of which track the room) still pass.
- [x] 1.2 Add a test in `test/neoment-events-test.el` ("Reply in an untracked room"): untrack `!r:s`, handle a reply `$reply` to `$orig` with request capture, and assert no `/event/%24orig` request, no `"!r:s $orig"` reply-cache entry, and no `replying_to` on the stored message. Check that it fails before 1.1 and passes after. Verify with `make test`.
- [x] 1.3 Add a test ("Untracked reply still updates the preview and notifies"): in an untracked room, a reply from `@bob:s` with body `answer` becomes `neoment-room-last-message` with content `answer` and is in the room's notification candidates. Verify with `make test`.
- [x] 1.4 Add a test ("Reply quote after opening the room"): handle the reply while untracked, then `neoment-room-set-tracked` with t and handle the same event as history, and assert the message has a placeholder reply to `$orig` and one `/event/%24orig` request was sent. Verify with `make test`.
- [x] 1.5 Add a test ("Earlier failed fetch is not retried while untracked"): in a tracked room, make the `$orig` fetch fail with a timeout, untrack the room, handle a new reply to `$orig`, and assert no second `/event/%24orig` request. Verify with `make test`.

## 2. Integration checks

- [x] 2.1 Run `make compile` and `make lint` and confirm both are clean.
- [x] 2.2 Run `openspec validate skip-reply-fetch-untracked --strict` and confirm it passes.

## Workflow follow-up

- Put "Closes #38" in the PR description so merging it closes the issue.
- Archive the change after merge and sync the `matrix-events` spec.

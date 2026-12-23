# Tasks

## 1. Helper

- [x] 1.1 Add `neoment-preview--minibuffer-busy-p (name)` to `neoment-preview.el` (in the Loading section, before `neoment-preview--show`), per design.md: when `(active-minibuffer-window)` is non-nil, show `Preview of <name> not opened: minibuffer is busy; preview it again` with `neoment-notify--message` and return non-nil. Verify with `make compile`.

## 2. Showing the preview

- [x] 2.1 In `neoment-preview--show`, decide before `generate-new-buffer` whether the buffer must be displayed (new, or not in any window). When it must and the helper (name: `(neoment-room-name room)`) reports busy: for a new buffer create nothing, call `neoment-preview--drop-room room` and return nil; for an existing hidden buffer install and render the page but skip `select-window`/`switch-to-buffer`. Verify with `make compile`.
- [x] 2.2 In the `neoment-api-resolve-alias` callback of `neoment-preview-room`, call `neoment-preview--reload-existing` only when the helper (name: `(or alias target)`) is not busy. Leave the synchronous `existing` branch before the request unchanged. Verify with `make compile`.

## 3. Deferred cannot-preview question

- [x] 3.1 Add `neoment-preview--offer-join-when-free (room-id &optional via join-rule alias question)`: return early when the helper (name: `(or alias room-id)`) is busy, else call `neoment-preview-offer-join` with the same arguments. Defer it instead of `neoment-preview-offer-join` in `neoment-preview--load-room` (`world_readable` false) and `neoment-preview--fetch-messages` (refused `/messages`). Add a docstring sentence to `neoment-preview-offer-join` pointing server-reply callers to the wrapper. Verify with `make compile`.

## 4. Tests (`test/neoment-preview-test.el`)

- [x] 4.1 First page with the minibuffer active (beside `neoment-preview-command-space-minibuffer-busy`): stub `active-minibuffer-window` non-nil, preview `!r:s` named `Emacs`; assert no preview buffer, selected window unchanged, `(neoment-preview-room-get "!r:s")` nil, and the `Preview of Emacs not opened: ...` message. With it nil, the existing open tests cover the free path.
- [x] 4.2 Hidden reload with the minibuffer active: open a preview, show another buffer in its window, `g` with the minibuffer active; assert the buffer is live with the new page, not in any window, the selected window unchanged, and the message shown.
- [x] 4.3 Alias resolving to an existing preview with the minibuffer active: assert no reload (`/messages` not requested again after the lookup), the buffer not shown, and `Preview of #emacs:s not opened: ...` shown.
- [x] 4.4 Deferred question with the minibuffer active, for both the `world_readable` false summary and a 403 `/messages`: run the recorded deferred function with `active-minibuffer-window` stubbed non-nil and `read-multiple-choice` stubbed to fail the test; assert the message (alias, else room id) and no request sent. Confirm the existing cannot-preview tests still pass unchanged.
- [x] 4.5 Direct question unchanged: `neoment-preview-offer-join` called directly still asks (an existing room-directory or space preview test covers it; add an assertion only if none does).

## 5. Integration

- [x] 5.1 Run `make compile lint test` and confirm all pass; `grep -n "select-window\|switch-to-buffer\|neoment-preview-offer-join" neoment-preview.el` shows every reply-reachable call guarded by the helper.

# Design

## Context

See proposal.md for the problem. Relevant current state in `neoment-preview.el`:

- `neoment-preview--show` runs only from the history reply in `neoment-preview--fetch-messages`. It creates the preview buffer when none exists (`new`), registers the room struct (`neoment-client-add-preview-room`), then `select-window (neoment-rooms-target-window)` + `switch-to-buffer` when the buffer is new or not shown in any window. With the minibuffer active, `neoment-rooms-target-window` returns the minibuffer window.
- `neoment-preview--reload-existing` always selects the target window and switches to the buffer, then reloads. It is called synchronously from `neoment-preview-room` (an id with an existing buffer) and asynchronously from the `neoment-api-resolve-alias` callback (comment on #271).
- `neoment-preview-offer-join` calls `read-multiple-choice`. It is deferred with `neoment--defer` (a `run-at-time 0` timer) from two reply callbacks: the summary callback of `neoment-preview--load-room` (`world_readable` false) and the history callback of `neoment-preview--fetch-messages` (refused `/messages`). It is also called directly from commands (`neoment-room-directory-preview`, `neoment-space-preview`).
- #265 added `neoment-rooms-open-room-when-free` (`neoment-rooms.el`), which checks `(active-minibuffer-window)` and shows `<name> not opened: minibuffer is busy; open it from the room list`. It is specific to opening joined rooms; the preview summary's space and already-joined branches already use it.
- `neoment-room--knock-prompt` handles a busy minibuffer by catching the `error` that `y-or-n-p` signals and showing a fallback message.

## Goals / Non-Goals

**Goals:**
- One helper in `neoment-preview.el` decides "busy: message and skip"; every asynchronous preview display and deferred question uses it.
- Synchronous callers and the free-minibuffer path are unchanged.

**Non-Goals:**
- Showing the preview or asking later, when the minibuffer closes (the user previews again).
- Changing `neoment-rooms-open-room-when-free` or its message.
- Catching `quit` in the deferred question (C-g there already just cancels).

## Decisions

**Helper `neoment-preview--minibuffer-busy-p (name)`.** When `(active-minibuffer-window)` is non-nil, call `neoment-notify--message` with `(format "Preview of %s not opened: minibuffer is busy; preview it again" name)` and return non-nil; otherwise return nil. It mirrors `neoment-rooms-open-room-when-free`'s check and uses the same notify helper.
- Alternative: reuse `neoment-rooms-open-room-when-free`. Rejected: it opens a joined room, and its hint ("open it from the room list") is wrong for a room not in the list.
- Alternative: extract a generic `neoment--minibuffer-busy-p (format-string name)` shared with `neoment-rooms.el`. Rejected as churn: two call-site files and a one-line check; the preview helper stays next to its only users.
- Alternative: follow `neoment-room--knock-prompt` and catch the error. Rejected: `select-window` on the minibuffer does not signal (it moves focus), so a check before acting is required anyway; one mechanism for both cases.
- Wording: the issue's `Preview of <room> not opened: minibuffer is busy`, plus a hint like #265's (`; preview it again`), since the user must re-run the preview to see it or to get the question.

**`neoment-preview--show`.** Compute whether the buffer must be displayed (`new`, or not shown in any window) before touching windows. If it must and the helper says busy (name: `(neoment-room-name room)`, the summary name, alias or id):
- new buffer: create nothing, call `neoment-preview--drop-room room` (forgets the reply quotes the fetched page cached, unless a tracked joined room of that id owns them; the struct was never registered), return nil;
- existing buffer not shown: install the new page and render as today (no focus change), but skip `select-window`/`switch-to-buffer`.
The check happens before `generate-new-buffer`, so no empty or orphan buffer is left, keeping the "no empty buffer" requirement.

**Alias-resolution callback.** In `neoment-preview-room`'s `neoment-api-resolve-alias` callback, the `existing` branch calls `neoment-preview--reload-existing` only when the helper (name: `(or alias target)`) is not busy; when busy, nothing else happens (no reload, so no later `show` either). The synchronous `existing` branch before the request keeps calling `neoment-preview--reload-existing` directly, matching #265's "synchronous callers unchanged" rule. The `neoment-preview--load-room` branch of that callback needs nothing new: its own replies are covered by `show` and the deferred question, and its already-member branch already uses `neoment-rooms-open-room-when-free`.

**Deferred question: `neoment-preview--offer-join-when-free (room-id via join-rule alias question)`.** The two `neoment--defer` sites defer this wrapper instead of `neoment-preview-offer-join`, with the same arguments. It runs the helper (name: `(or alias room-id)`) when the timer fires, which is the moment `read-multiple-choice` would start; when not busy it calls `neoment-preview-offer-join`. Checking at reply time instead would miss a minibuffer opened between the reply and the timer. `neoment-preview-offer-join` itself stays check-free for its direct command callers.

**Tests** stub `active-minibuffer-window` with `cl-letf`, as `neoment-preview-command-space-minibuffer-busy` does. The test macro records deferred calls as `(function . args)` and `neoment-preview-test-answer-question` applies them generically, so the existing cannot-preview tests keep passing with the wrapper.

## Risks / Trade-offs

- [The fetched page is discarded when busy] → One `/messages` request is repeated when the user previews again; acceptable for a rare race.
- [A reload (`g`) of a hidden preview refreshes contents but stays hidden] → The message says it was not opened; the buffer is still in the buffer list with fresh contents.
- [A future asynchronous preview path forgets the helper] → The helper's docstring and `neoment-preview-offer-join`'s docstring say which entry point server-reply callers use.

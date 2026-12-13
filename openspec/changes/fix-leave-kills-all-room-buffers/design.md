# Design

## Context

`neoment-room-leave` (neoment-room.el ~1833) captures `(current-buffer)` before the async leave request and, in the callback, kills only that buffer in the success and "Not a known room" branches. Room and thread buffers both run `neoment-room-mode` with a buffer-local `neoment--room-id` (set in `neoment-room--setup-buffer`), and `neoment-room-buffers` (neoment-room.el ~876) returns every live `neoment-room-mode` buffer whose `neoment--room-id` equals the given id, so it already includes thread buffers.

## Goals / Non-Goals

**Goals:** kill every room/thread buffer of the left room on success and on the "Not a known room" fallback.

**Non-Goals:** closing compose buffers that target the room; changing leaves triggered elsewhere (invite rejection, sync-driven removal); changing messages or prompts.

## Decisions

- **Use `neoment-room-buffers room-id` in the callback.** Compute the list at callback time (not before the request) so buffers opened while the request is in flight are also killed and already-dead buffers are excluded. Replace each `(when (buffer-live-p buffer) (kill-buffer buffer))` with a `dolist` over `(neoment-room-buffers room-id)` that kills each buffer still live (the guard covers a kill hook killing a sibling). Drop the now-unused `buffer` binding.
- **Ordering.** On success `neoment-api-leave` has already called `neoment-remove-room`; in the fallback branch `neoment-remove-room` runs before the kill. Either way `neoment-room--on-kill` sees `(neoment-has-room room-id)` as nil and does nothing per buffer, so killing several buffers causes no repeated untracking or refresh; the single `neoment-rooms-refresh` afterwards stays.
- **No new helper.** Two call sites in one function do not justify one; the inline loop keeps the change minimal.

## Risks / Trade-offs

- Thread buffers are killed without an extra prompt, same as the invoking buffer today; `kill-buffer-query-functions` still apply.

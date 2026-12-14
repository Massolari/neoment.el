# Design

## Context

- `neoment-sync--process-left` (`neoment-sync.el`) calls `neoment-remove-room` for each known room under `rooms.leave` and returns the removed ids. `neoment-sync.el` cannot require `neoment-room.el`, because `neoment-room` requires `neoment-rooms`, which requires `neoment-sync`. Sync already talks to the UI through hooks and function variables (`neoment-sync-after-functions`, `neoment-sync-acknowledge-function`), and `neoment.el` connects them.
- `neoment-room-leave` (`neoment-room.el`) kills the buffers with an inline `(dolist (buffer (neoment-room-buffers room-id)) (when (buffer-live-p buffer) (kill-buffer buffer)))`. The same loop appears twice, once in the success branch and once in the "Not a known room" branch. There is no shared helper yet.
- `neoment-remove-room` (`neoment-client.el`) has three callers: sync's left-room processing, `neoment-api-leave` (on success or `M_FORBIDDEN`, before calling `neoment-room-leave`'s callback), and the "Not a known room" branch of `neoment-room-leave`. All three should close the room's buffers.
- `neoment-room--on-kill` does nothing when `neoment-has-room` is nil. Its only jobs are untracking the room and refreshing the room list.
- `neoment-client-room-changed-functions` is a precedent: a client-level hook that `neoment.el` connects to room-buffer refreshes.

## Goals / Non-Goals

**Goals:**
- Every path that removes a room locally closes all of that room's room and thread buffers, using one helper.
- Remove the duplicated kill loop from `neoment-room-leave` without changing what the user sees.

**Non-Goals:**
- Closing other buffers tied to the room, such as compose buffers (`neoment-compose-mode`) or room-info buffers (`neoment-room-info-mode`). They are noted as follow-ups.
- New messages for a self-leave from another client.
- Choosing which buffer replaces a killed room buffer in its window. Emacs's default is kept, as it is in `neoment-room-leave`.

## Decisions

1. **Add the hook `neoment-client-room-removed-functions`, run with the room id at the end of `neoment-remove-room`.** `neoment-room.el` adds `neoment-room-kill-buffers` to it at load time with a top-level `add-hook`, as `neoment-rooms.el` already does for `window-buffer-change-functions`. The hook is not wired in `neoment.el`, because the test suite does not load `neoment.el` (`test/neoment-actions-test.el` requires only `neoment-room`). Wiring it there would let the leave tests and the new sync tests pass or fail depending on which files happen to be loaded. Any session that can show a room buffer has `neoment-room` loaded, so the hook is always installed when it matters.
   - Alternative: a sync-only hook (`neoment-sync-room-removed-functions`) run from `neoment-sync--process-left`. Rejected: `neoment-room-leave` would still need its own kill calls, so the logic would stay in two places.
   - Alternative: let `neoment--after-sync` kill the buffers of the returned ids whose rooms are gone. Rejected: those ids are mixed with changed rooms, the buffers would close only after the whole sync is processed, and the leave path would still be separate.
   - Alternative: keep the buffers open and mark them as left. Rejected: the issue prefers closing them, `neoment-room-leave` already closes them, and a stale buffer would need every command to guard against a missing room.

2. **Add the helper `neoment-room-kill-buffers (room-id)` in `neoment-room.el`.** It kills every live buffer from `neoment-room-buffers`, taking a snapshot of the list before killing anything. `neoment-room-leave` drops both inline loops, because `neoment-remove-room`, called by `neoment-api-leave` or by the "Not a known room" branch, now kills the buffers through the hook. The order the user sees changes from "message, then kill" to "kill, then message". The messages, `Left room <name>` and `Removed room <name> from list`, are unchanged, and the existing tests check only the end state.

3. **Kill the buffers after the room is removed, not before.** The hook runs after the `remhash` calls, so `neoment-room--on-kill` finds no room and does nothing. It does not reset the tracked flag of a removed room or schedule a list refresh for each buffer. The room list is refreshed anyway, by `neoment-sync-after-functions` for sync and by `neoment-rooms-refresh` for leave. This order is the one `neoment-room-leave` already uses on its success path, where `neoment-api-leave` removes the room before the callback kills the buffers. Killing first would run `neoment-room--on-kill` on a room that is about to disappear: a wasted untrack and refresh timers for each buffer.

4. **Keep the notifications as they are.** A kick or ban by another user still opens the acknowledgement dialog, which the user dismisses with a key (`o`, RET or SPC in a terminal) and which works for a keyboard-only user. The dialog is deferred with `neoment--defer` and the kill is synchronous, so the buffers are already gone when the dialog explains why. A self-leave from another client needs no message, because the user chose to leave. The initial sync shows no dialog (current behavior) but still closes the buffers.

5. **Kill synchronously, inside `neoment-events--guard`.** An error while killing one room's buffers is caught by the guard for that room, like any other failure while processing a room, and the other rooms are still processed. The UI scheduler already drops dead buffers (`neoment-ui-flush`), and `neoment-room-refresh` on a removed id finds no buffers, so the later `neoment--after-sync` call is harmless.

## Risks / Trade-offs

- [The selected window shows a buffer that is killed during a sync, so the window switches to another buffer without a command from the user] → This matches the issue's expected behavior and what `neoment-room-leave` does. The kick or ban dialog explains the switch. A self-leave was the user's own action.
- [A compose buffer for the removed room stays open, and sending from it fails] → Out of scope. Listed as a follow-up in the final report.
- [`neoment-remove-room` now has a UI side effect through a hook] → The hook stays empty until `neoment-room` is loaded, so `neoment-client` itself stays UI-free. The hook name matches the existing `neoment-client-room-changed-functions`.
- [`kill-buffer-query-functions` could prompt during a sync] → Room buffers never have unsaved content and register no query function, so no prompt is expected. The helper does not override the query functions, matching the current leave behavior.

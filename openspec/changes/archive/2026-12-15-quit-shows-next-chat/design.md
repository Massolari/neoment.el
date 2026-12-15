# Design

## Context

`q` in `neoment-room-mode-map` runs `neoment-room-quit` (`neoment-room.el`), which is just `(kill-buffer (current-buffer))`. Emacs then calls `replace-buffer-in-windows`, which shows `other-buffer` in each window that showed the killed buffer. Room and thread buffers share the mode and keymap; thread buffers have a non-nil `neoment--thread-root-id` and are opened by `display-buffer-in-direction` in a right split. `neoment-room-open` shows an existing room buffer with `switch-to-buffer` and re-renders it; `F` goes through `neoment-rooms-open-room`, which ends in `neoment-room-open`. `neoment-room--on-kill` (on `kill-buffer-hook`) handles untracking and the room list refresh.

## Goals / Non-Goals

**Goals:**
- After `q` in a room buffer, the selected window shows another open room buffer when one is available (see the spec delta for the exact rule).

**Non-Goals:**
- Changing what `kill-buffer`, `C-x k` or `neoment-quit` do; the behavior lives in the command, not in a kill hook.
- Changing other windows that also showed the killed buffer; Emacs replaces those as before.
- Thread buffers, as targets or as the buffer being quit.
- Space buffers.

## Decisions

**Do it in `neoment-room-quit`, not in `kill-buffer-hook`.** The hook runs for every kill, including `neoment-quit` teardown and `C-x k`, where swapping in a room buffer would be surprising or would fight teardown. The command is the only place the user asked for "close and keep navigating". Alternative considered: a buffer-local `quit-restore` / `switch-to-prev-buffer-skip` setup; rejected because it changes behavior for every kill path and depends on window history the user may not have.

**Pick the candidate before killing.** Collect candidates from `buffer-list` (most recently used first, per frame order) while the current buffer is still live: live buffers in `neoment-room-mode` with a nil `neoment--thread-root-id` and not the current buffer. Take the first one with no window on the selected frame (`get-buffer-window` with the frame); if every candidate has one, take the first candidate. Picking first avoids depending on how `kill-buffer` reorders the list, and keeps the selection pure enough to unit test as a helper (e.g. `neoment-room--next-buffer`).

**Show it in the window captured before the kill.** Remember `(selected-window)`, kill the buffer, then only if the buffer is actually dead (a `kill-buffer-query-functions` entry may refuse) and the window is still live, select that window and call `neoment-room-open` with the candidate's room id. Using `neoment-room-open` reuses the same render path as `F`, so the room is re-rendered and read marking behaves as when the user opens it. If no candidate exists, do nothing after the kill, so Emacs's own choice stands; that choice may be a thread buffer, since thread buffers are never candidates.

**Prefer rooms not visible elsewhere, but never leave Neoment while a room is open.** Showing a room already on screen in a second window gives no new information, so a hidden room wins when there is one. When every other room is visible, the most recently used one is shown anyway: a duplicated room still keeps the window in Neoment, where `f`/`F` work, which is the point of the change. Falling back to Emacs's choice there was considered and rejected because it brings back the random buffer.

**Leave thread `q` alone.** A thread window is a transient split. Putting a room in it would leave two room windows side by side; the current behavior is kept until a dedicated "close thread split" behavior is designed.

## Risks / Trade-offs

- [`neoment-room-open` re-renders, which costs time for large rooms] → It is the same cost as pressing `F`, which the user would do anyway.
- [Window is dedicated or the frame was deleted by the kill] → Check `window-live-p` before acting; `switch-to-buffer` in a dedicated window already falls back per `switch-to-buffer-in-dedicated-window`.
- [Room of the candidate was left between picking and showing] → `neoment-room-open` works with any live room buffer; picking and showing happen in the same command with no async step in between.

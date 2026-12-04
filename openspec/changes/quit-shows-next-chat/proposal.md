# Proposal

## Why

Pressing `q` in a room buffer kills it and Emacs fills the window with whatever buffer `other-buffer` picks, often an unrelated file or `*Messages*`. The user then has to find their way back to a Neoment buffer before `f`, `F` and the other room keys work again, which breaks keyboard-driven navigation between chats.

## What Changes

- `q` in a room buffer kills the buffer as today and then shows another open room buffer in the same window, so the Neoment room keys keep working.
- The room shown is the most recently used open room buffer that is not already shown in another window of the frame.
- When no such room buffer exists, `q` behaves as today: Emacs picks the buffer shown in the window.
- Killing a room buffer by other means (`C-x k`, `kill-buffer` from code, `neoment-quit`) is unchanged.
- `q` in a thread buffer is unchanged: thread buffers live in a side split, and filling that split with another room would duplicate the main window's role.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `message-actions`: the "Room info and quit" requirement gains the rule that `q` in a room buffer shows another open room buffer in the window, with scenarios for the fallback and for rooms already visible elsewhere.

## Impact

- `neoment-room.el`: `neoment-room-quit` picks a replacement room buffer before killing and shows it in the selected window afterwards.
- `test/neoment-room-test.el`: new ERT tests for the replacement, the visible-elsewhere exclusion, the thread case and the no-other-room fallback.
- No change to room tracking: the killed room is untracked under the existing rules, and the room shown is opened the same way `F` opens it.
- Out of scope: `q` in space buffers (`neoment-space-quit`), which also leaves a random buffer behind; it could take the same treatment in a follow-up.

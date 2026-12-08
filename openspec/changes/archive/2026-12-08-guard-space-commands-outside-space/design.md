# Design

## Context

See proposal.md for why. In `neoment-space.el` the space id lives in the buffer-local `neoment-space--id`, set by `neoment-space-open` right after `neoment-space-mode` and before the first `neoment-space-reload`. `g` in `neoment-space-mode-map` is `revert-buffer`; the mode sets `revert-buffer-function` to call `neoment-space-reload`. `neoment-space--reload-buffer` calls `neoment-space-reload` inside the space buffer after add, remove and toggle-suggested.

## Goals / Non-Goals

**Goals:**
- One shared guard, so the five guarded commands give the same message.
- No change to how the commands behave inside a space buffer.

**Non-Goals:**
- Changing the commands that already fail safely (enter, open-avatar, toggle-avatar-zoom). Their current messages stay.
- Adding the guard to internal, non-interactive helpers.

## Decisions

- **Keep `neoment-space-reload` interactive and add a guard**, rather than dropping `interactive`. `g` goes through `revert-buffer`, so either fix would keep `g` working. But the user is keyboard-only and `M-x neoment-space-reload` is a valid path, and dropping `interactive` would remove it. The guard fixes the bug and keeps the command.
- **Guard condition: `neoment-space--id` is nil.** This is the value that produces the bad URL, and it is set in every buffer `neoment-space-open` creates. Checking `derived-mode-p 'neoment-space-mode` as well was considered. A buffer put into the mode by hand (`M-x neoment-space-mode`) has no id, and the id check catches that case anyway, so the id check alone is enough.
- **Signal `user-error`, not `neoment-notify--error`.** The issue asks for it, the code already uses `user-error` for "nothing to act on" in `neoment-player.el`, and `user-error` stops the command without sending anything and without triggering the debugger. Message: `Not in a space buffer`.
- **Guard remove-room and toggle-suggested too.** They read their target from the `neoment-space-item` text property, which survives killing and yanking. In a buffer holding a yanked space line the item check passes, the permission check passes, and the command sends a real `m.space.child` state event, then calls `neoment-space--reload-buffer` on a buffer that is not a space buffer. The property alone is no proof of a space buffer, so they get the same id guard, called before the item is read.
- **Helper `neoment-space--ensure-buffer`** (name can change) is called first in the body of each guarded command, before any `let` that reads buffer state or bumps `neoment-space--load`. For reload this also keeps `neoment-space--load` from being created and bumped in a non-space buffer.

## Risks / Trade-offs

- [A future caller runs `neoment-space-reload` from a non-space buffer on purpose] → It now gets a `user-error` where it used to send a broken request. That is the intended behavior. Current internal callers all run inside the space buffer.

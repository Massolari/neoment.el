# Proposal

## Why

Issue #105: after `neoment-room-leave` succeeds, only the buffer the command was run from is killed. Other buffers of the same room stay open: the thread buffers when leaving from the main room buffer, or the main room buffer (and sibling threads) when leaving from a thread buffer. These leftovers show a room the user no longer belongs to.

## What Changes

- After a successful leave (including `M_FORBIDDEN`, which `neoment-api-leave` already maps to success) and after the "Not a known room" fallback, `neoment-room-leave` kills every live room and thread buffer of the room (`neoment-room-buffers room-id`) instead of only the buffer it was invoked from.
- No change to prompts, messages, the leave request or the room-list refresh.

## Capabilities

### New Capabilities

None.

### Modified Capabilities
- `room-membership`: the "Leave room" requirement now says every room and thread buffer of the left room is killed, not just "the room buffer".

## Impact

- `neoment-room.el`: `neoment-room-leave` (the two `kill-buffer` calls in its callback).
- `test/neoment-actions-test.el`: `neoment-actions-leave` gains coverage for thread/main buffers being killed.
- No API, dependency or configuration changes.

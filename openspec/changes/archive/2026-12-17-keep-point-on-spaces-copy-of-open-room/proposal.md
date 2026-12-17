# Proposal

## Why

An open room is listed both in Buffers and, when its space is unfolded, under that space in Spaces. If point is on the Spaces copy, every room list refresh (sync, window resize, `g`) moves point to the Buffers copy, because the refresh looks up the room by id only and takes the first line that matches. Buffers is above Spaces, so the Buffers copy always wins. For a keyboard-only user this makes the Spaces copy impossible to stay on (GitHub issue #240). The same lookup also moved point from the Rooms, Favorites or People line of a space child up to its line under Spaces, which is above those sections.

## What Changes

- When the room list re-renders, point returns to the line of the same room in the same section it was in before, when the room is still shown there.
- If the room is no longer shown in that section, point goes to the room's first line anywhere in the list, as today (for example a room in Rooms that was just opened follows to Buffers).
- The rule from "Point stays when a room leaves Buffers" is unchanged and still takes precedence.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `rooms-list`: "Point after re-render" now prefers the room's line in the same section point was in.

## Impact

- `neoment-rooms.el`: `neoment-rooms-refresh` and the line lookup it uses (`neoment-rooms--goto-key`).
- `test/neoment-rooms-test.el`: regression tests for rooms listed both under a space and in another section.
- No API, dependency or data format changes.

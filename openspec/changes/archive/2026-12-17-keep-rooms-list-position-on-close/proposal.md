# Proposal

## Why

When a chat is closed with `q` (`neoment-room-quit`), the room list re-renders and point follows the closed room from the Buffers section down to its normal section, often far down the list, so the window scrolls away from the top (issue #238). The user works keyboard-only, so point position matters as much as scroll: after every close they have to move back up by hand.

## What Changes

- When the room list re-renders and the room under point was in the Buffers section but is no longer there (its last room buffer was closed), point SHALL stay on the same line number and column as before, and the window start SHALL stay on the same line, instead of following the room.
- Every other re-render keeps today's behavior: point follows the room (or section header) it was on, for example after a sync re-sorts a section, after a room is favourited or marked low priority, or after a room is opened and moves into Buffers.
- No change to how the refresh is triggered on buffer kill (`neoment-room--on-kill`).

## Capabilities

### New Capabilities

### Modified Capabilities
- `rooms-list`: adds a requirement on where point goes when the room list re-renders, including the new exception for a room that left the Buffers section.

## Impact

- `neoment-rooms.el`: `neoment-rooms-refresh` (and a small helper to find the section of a line). `neoment-rooms--line-key` and `neoment-rooms--goto-key` keep their contract.
- `test/neoment-rooms-test.el`: new ERT tests.
- No API, storage or dependency changes.

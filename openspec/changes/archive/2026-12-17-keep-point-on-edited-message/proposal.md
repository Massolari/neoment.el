# Proposal

## Why

In a room buffer, when the message under the cursor gets edited (by the user or by someone else), the next re-render moves the cursor to the end of the buffer, every time (GitHub issue #231). For a keyboard-only user this loses their place in the conversation. The re-render finds the message again by its id, but compares the id with `eq`. Handling an edit stores a different string object for the id, so the message is not found and point falls back to `point-max`. Window point and window start are restored the same way, so each window showing the buffer also jumps.

## What Changes

- Re-rendering a room buffer finds the message point was on by comparing ids by value (`equal`), not by identity. Point stays on the edited message, at the same offset (clamped to the message's new length when the edit made it shorter).
- The same applies to each window's point and window start, which are restored through the same lookup.
- A regression test reproduces the bug through the event handling path (an `m.replace` edit event handled by `neoment-events-handle`, then a re-render).

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `room-timeline`: "Stable re-render" gains scenarios saying the cursor and window start stay on a message when it is edited.

## Impact

- `neoment-room.el`: `neoment-room--anchor-position` (the lookup used by `neoment-room-render-buffer` for point, window point and window start).
- `test/neoment-room-test.el`: new regression tests.
- No API, dependency or data format changes.

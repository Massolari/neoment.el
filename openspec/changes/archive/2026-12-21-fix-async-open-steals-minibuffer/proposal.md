# Proposal

## Why

Several commands open a room or space buffer from the callback of a server request (issue #265). If the user has started another command by the time the reply arrives, the minibuffer is active: opening the buffer selects another window, moves focus out of the minibuffer while the user is typing, and can signal an error (the selected window is the minibuffer window, which cannot show another buffer). Keyboard-only users chain commands quickly, so they hit this most.

## What Changes

- When a room or space would be opened from a server reply and the minibuffer is active, the client SHALL NOT open it: no window or focus change, no error. It shows `<name> not opened: minibuffer is busy; open it from the room list` instead, `<name>` naming the created or joined room.
- When the minibuffer is not active, the room opens as today.
- One shared helper is used by every asynchronous call site, instead of a check repeated at each one. Call sites covered:
  - space creation: `neoment-create-space`, `neoment-space-create-subspace` (both its success and its "could not add" paths);
  - room creation: `neoment-create-room` and `neoment-space-create-room` (both paths);
  - `neoment-join`: DM creation (`createRoom` reply) and joining a room or alias (`join` reply);
  - joins from the room list, space buffer, room directory and previews: the join reply of the shared join path, and the join reply after accepting an invite;
  - previews: a target the room summary reveals as a space, or as already joined, opened from the summary reply.
- Synchronous openers (RET on a room, the room pickers, opening an already-joined room or existing DM before any request) are unchanged.

## Capabilities

### New Capabilities

_None._

### Modified Capabilities

- `rooms-list`: adds a requirement on opening rooms from server replies while the minibuffer is active; it applies to every opener that opens the room next to the list after a request returns (space creation, room creation, DM creation, joins, previews).

## Impact

- `neoment-rooms.el`: new helper next to `neoment-rooms-open-room`; the join and invite-accept callbacks use it.
- `neoment-space.el`, `neoment-create.el`, `neoment-room.el`, `neoment-preview.el`: asynchronous call sites switch to the helper.
- Tests in `test/neoment-rooms-test.el`, `test/neoment-space-info-test.el`, `test/neoment-create-test.el`, `test/neoment-actions-test.el`, `test/neoment-preview-test.el`.
- No API, dependency or configuration change.

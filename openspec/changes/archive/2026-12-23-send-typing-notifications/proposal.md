# Proposal

## Why

Neoment shows who else is typing, but never tells the room that its own user is typing (issue #307), so other members do not see "X is typing" as they do for users of other clients. A typing notice reveals activity, so the user must be able to turn it off.

## What Changes

- While the user edits a compose buffer, Neoment sends Matrix typing notifications for its room: `typing: true` with a 30-second timeout on the first edit, again at most every 20 seconds while editing goes on, and `typing: false` after 10 seconds without an edit, when the text becomes blank, or when the buffer is closed (sent, cancelled or killed).
- Only one notice is active at a time, that of the compose buffer edited last, so closing another compose buffer never withdraws it.
- No notice starts in a room the user has not joined or cannot post in, nor from the text an edit is prefilled with. A failed typing request shows no error. Quitting sends nothing: the server drops the notice after its timeout.
- New option `neoment-send-typing-notifications` (default `t`) turns the notices off.
- The `Typing:` line of room and thread buffers leaves out the current user, and is not shown when nobody else is typing.

No command or key is added: the notices follow the existing keyboard-driven compose workflow.

## Capabilities

### New Capabilities
None.

### Modified Capabilities
- `message-compose`: new requirements for when typing notifications start, end and are not sent, and the option that turns them off.
- `room-timeline`: "Tombstone and typing" leaves the current user out of the typing line.

## Impact

- `neoment-http.el`: new `neoment-api-set-typing` for `PUT /_matrix/client/v3/rooms/{roomId}/typing/{userId}`.
- `neoment-config.el`: one new option.
- `neoment-compose.el`: typing state, one timer and two buffer-local hooks.
- `neoment-room.el`: the typing line.
- README and tests (`test/test-helper.el`, `test/neoment-compose-test.el`, `test/neoment-quit-test.el`, `test/neoment-room-test.el`).
- Out of scope: typing from other buffers or the minibuffer, showing typing users elsewhere (such as the rooms list), and any change to read receipts.

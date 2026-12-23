# Proposal

## Why

Neoment leaves rooms but never tells the server to forget them (issue #309). A room the user left, or was kicked or banned from, stays in the account's history: other clients can still list it, and the server cannot purge it. Forgetting is the normal last step for a user who wants a room gone for good.

## What Changes

- `L` (`neoment-room-leave`) asks `Leave the room <name>?` with Leave, Leave and forget, and Cancel. `C-u L` leaves and forgets after the usual yes/no confirmation.
- Rejecting an invite offers Reject and forget in the same question.
- The notice shown when another user kicks or bans the user offers Forget room, confirmed by typing `yes`. The notice is now asked in the minibuffer in GUI frames too, instead of a dialog box, so it can be answered from the keyboard.
- New option `neoment-forget-on-leave`: `ask` (default) offers the choices above, `t` always forgets, `nil` never forgets and offers nothing (`C-u L` still forgets).
- A room is forgotten only after the server accepted the leave. When only the forget fails, the message says that the room was left but not forgotten.

No key is added. Out of scope: listing rooms left in the past in order to forget them, and forgetting rooms left from another client.

## Capabilities

### New Capabilities
None.

### Modified Capabilities
- `room-membership`: "Leave room" and "Invite response" gain the leave-and-forget choices; new requirements for the leave confirmation, the forget request, its result and the option.
- `matrix-sync`: "Left rooms" shows a removal notice that can forget the room; new requirements describe the notice and automatic forgetting.

## Impact

- `neoment-http.el`: new `neoment-api-forget` for `POST /_matrix/client/v3/rooms/{roomId}/forget`.
- `neoment-config.el`: one new option.
- `neoment-room.el`, `neoment-rooms.el`: the leave command and the invite question.
- `neoment-sync.el`: the removal notice. `neoment-sync-acknowledge-function` is called with the text, the room id and the room name, so a user function set there has to accept all three.
- README and tests (`test/neoment-actions-test.el`, `test/neoment-rooms-test.el`, `test/neoment-sync-test.el`).

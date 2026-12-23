# Spec Delta

## ADDED Requirements

### Requirement: Removal notice
The dialog shown when another user removes the user from a room SHALL be asked in the minibuffer, in GUI and terminal frames alike, also when the minibuffer is already in use. Its prompt SHALL list the keys: `o` OK and, when `neoment-forget-on-leave` is `ask`, `f` Forget room. `o`, `RET` and `C-g` SHALL close the notice and send nothing, on every supported Emacs version.

#### Scenario: Acknowledged
- **WHEN** the user presses `o` or `RET` in the notice, or quits it with `C-g`
- **THEN** the notice closes and no request is sent

#### Scenario: Forget turned off
- **WHEN** `neoment-forget-on-leave` is `nil` and another user kicks the user
- **THEN** the notice offers OK only

#### Scenario: Several rooms at once
- **WHEN** one sync reports that the user was kicked from two rooms
- **THEN** both notices are shown one after the other, each naming its room

#### Scenario: Minibuffer in use
- **WHEN** the notice opens while the user is typing a command name after `M-x`, and the user closes it
- **THEN** the `M-x` prompt is back with the text typed so far

### Requirement: Forget from the notice
`f` in the notice SHALL ask `Forget the room <name> for good? ` and send the forget request (see room-membership) only once the user typed `yes` in full, whatever `use-short-answers` says. The client SHALL then show `Forgot room <name>` or the error `Could not forget room <name>: <e>`.

#### Scenario: Forget confirmed
- **WHEN** the user was kicked from `!r:s` named `dev`, presses `f` in the notice and types `yes`
- **THEN** `POST /_matrix/client/v3/rooms/%21r%3As/forget` is sent and `Forgot room dev` is shown

#### Scenario: Forget declined
- **WHEN** the user presses `f` in the notice and answers no, or quits the question with `C-g`
- **THEN** no request is sent

#### Scenario: Notice opens while typing
- **WHEN** the notice opens while the user is typing `for you`, so that `f` picks Forget room
- **THEN** the rest of the text does not confirm the question and no request is sent

#### Scenario: Forget fails
- **WHEN** the user forgets the room `dev` from the notice and the server refuses, for example because the user joined it again from another client
- **THEN** the error `Could not forget room dev: <e>` is shown

#### Scenario: Session ended while the notice is open
- **WHEN** the user logs out while the notice is open and then chooses to forget the room
- **THEN** no request is sent

### Requirement: Automatic forget after a removal
When `neoment-forget-on-leave` is `t` and a removal calls for that dialog (see Left rooms), the client SHALL send the forget request without asking, then show the dialog, offering OK only, with a line `Forgot room <name>` or `Could not forget room <name>: <e>` before `Press OK to acknowledge.` The user's own leaves arriving in `rooms.leave`, rooms left in the initial sync, unknown rooms and declined knocks SHALL NOT be forgotten.

#### Scenario: Banned with automatic forget
- **WHEN** the option is `t` and `@mod` bans the user from the known room `dev`
- **THEN** the forget request is sent and the dialog shows `Room: dev\n\n<membership text>\n\nForgot room dev\n\nPress OK to acknowledge.`

#### Scenario: Automatic forget fails
- **WHEN** the option is `t`, the user is kicked from `dev` and the forget fails with `Too Many Requests`
- **THEN** the dialog is still shown, with the line `Could not forget room dev: Too Many Requests`

#### Scenario: Left from another client
- **WHEN** the option is `t` and the user's own leave, sent from another client, arrives in `rooms.leave`
- **THEN** no forget request is sent and no dialog is shown

#### Scenario: Declined knock
- **WHEN** the option is `t` and a member declines the user's knock
- **THEN** no forget request is sent

## MODIFIED Requirements

### Requirement: Left rooms
`rooms.leave` SHALL apply only to known (joined or invited) rooms and remove them from the list. Unknown rooms MUST NOT be created. When a known room is removed, every live room and thread buffer of that room SHALL be killed, in the initial sync too; buffers of other rooms SHALL stay live. Outside the initial sync, if another user sent the user's last `leave`/`ban` event, the client SHALL show the dialog `Room: <name>\n\n<membership text>\n\nPress OK to acknowledge.` (see Removal notice).

#### Scenario: Kicked by another user
- **WHEN** a non-initial sync reports the user left because `@mod` sent a `leave`
- **THEN** the room is removed and the dialog shows `Membership: <user> was removed from the room by <mod>`

#### Scenario: Self-leave
- **WHEN** the user's own leave arrives in `rooms.leave`
- **THEN** the room is removed and no dialog is shown

#### Scenario: Unknown room
- **WHEN** `rooms.leave` contains a room the client never knew
- **THEN** no room is created

#### Scenario: Removed room closes its buffers
- **WHEN** a sync reports a known room in `rooms.leave` while its room buffer and one of its thread buffers are open
- **THEN** both buffers are killed

#### Scenario: Kicked or banned room closes its buffers before the dialog
- **WHEN** a non-initial sync reports the user was kicked or banned by another user while the room buffer is open
- **THEN** the room buffer is killed and the acknowledgement dialog is still shown

#### Scenario: Self-leave from another client closes its buffers
- **WHEN** the user's own leave, sent from another client, arrives in `rooms.leave` while the room buffer is open
- **THEN** the room buffer is killed and no dialog is shown

#### Scenario: Initial sync closes the buffers of a left room
- **WHEN** the initial sync reports a known room in `rooms.leave` while its room buffer is open
- **THEN** the room buffer is killed and no dialog is shown

#### Scenario: Other rooms keep their buffers
- **WHEN** a sync removes one room while a buffer of a different room is open
- **THEN** the other room's buffer stays live

#### Scenario: A failing removal hook does not stop the removal
- **WHEN** a function on `neoment-client-room-removed-functions` signals an error while sync removes a room the user was kicked from
- **THEN** the room is still removed, its buffers are still killed, the acknowledgement dialog is still shown and the error is reported with a message

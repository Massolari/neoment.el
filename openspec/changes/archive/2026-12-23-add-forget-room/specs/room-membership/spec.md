# Spec Delta

## ADDED Requirements

### Requirement: Forget option
`neoment-forget-on-leave` SHALL decide whether rooms the user leaves or is removed from are forgotten: `ask` (the default) offers it in the question or notice shown anyway, `t` always forgets, and `nil` neither forgets nor offers it. It SHALL apply to leaving a room, rejecting an invite, and being kicked or banned.

#### Scenario: Default
- **WHEN** the option is not customised
- **THEN** its value is `ask`

#### Scenario: Never forget
- **WHEN** the option is `nil` and the user leaves a room with `L` and answers yes
- **THEN** only the leave request is sent and `Left room <name>` is shown

### Requirement: Leave confirmation
When `neoment-forget-on-leave` is `ask`, `neoment-room-leave` SHALL ask `Leave the room <name>?` with `l` Leave, `f` Leave and forget, and `c` Cancel. When it is `t` or `nil`, or with a prefix argument, it SHALL ask `Are you sure you want to leave the room <name>?` (default No) instead. With a prefix argument it SHALL forget the room whatever the option says. Any answer that does not choose to leave SHALL send nothing.

#### Scenario: Leave only
- **WHEN** the option is `ask` and the user presses `L` and then `l`
- **THEN** the leave request is sent, no forget request is sent and `Left room <name>` is shown

#### Scenario: Leave and forget
- **WHEN** the option is `ask` and the user presses `L` and then `f`
- **THEN** the leave request is sent and, once it succeeds, the forget request

#### Scenario: Cancelled
- **WHEN** the option is `ask` and the user presses `L` and then `c`, or answers without choosing
- **THEN** no request is sent and the room stays

#### Scenario: Always forget
- **WHEN** the option is `t` and the user presses `L` and answers yes
- **THEN** the room is left and forgotten

#### Scenario: Prefix argument
- **WHEN** the option is `nil` or `ask` and the user presses `C-u L` and answers yes
- **THEN** the yes/no question is the only one asked, and the room is left and forgotten

### Requirement: Forget request
To forget a room the client SHALL `POST /_matrix/client/v3/rooms/<url-encoded room id>/forget` with `{}` as body. When leaving a room or rejecting an invite it SHALL send it only after the leave succeeded, `M_FORBIDDEN` included, and never after a leave that failed, "Not a known room" included. A failed forget SHALL NOT be retried.

#### Scenario: Request sent after the leave
- **WHEN** the user leaves and forgets `!r:s`
- **THEN** `POST /_matrix/client/v3/rooms/%21r%3As/forget` with body `{}` is sent only after the leave response arrived

#### Scenario: Leave refused as forbidden
- **WHEN** the user leaves and forgets a room and the leave fails with `M_FORBIDDEN`
- **THEN** the forget request is sent

#### Scenario: Leave failed
- **WHEN** the user leaves and forgets a room and the leave fails with another error, such as `M_LIMIT_EXCEEDED` or "Not a known room"
- **THEN** no forget request is sent and the message is the same as without forgetting

### Requirement: Leave and forget result
When a room was left, or its invite rejected, in order to forget it, the client SHALL show `Left and forgot room <name>` once the forget succeeds, or the error `Left room <name>, but could not forget it: <e>` when it fails, in place of the message of a plain leave. The room SHALL be removed from the list and its buffers killed as soon as the leave succeeds, without waiting for the forget.

#### Scenario: Both succeed
- **WHEN** the leave and the forget of `dev` succeed
- **THEN** `Left and forgot room dev` is shown and `Left room dev` is not

#### Scenario: Only the forget fails
- **WHEN** the leave of `dev` succeeds and the forget fails with `Too Many Requests`
- **THEN** the error `Left room dev, but could not forget it: Too Many Requests` is shown and the room stays removed

#### Scenario: Forget still pending
- **WHEN** the leave succeeded and the forget has not been answered yet
- **THEN** the room is already gone from the list and its buffers are killed

## MODIFIED Requirements

### Requirement: Invite response
Activating an invited room in the room list SHALL ask `You have been invited to join the room: <name>` with Join/Reject/Cancel, and also `f` Reject and forget when `neoment-forget-on-leave` is `ask`. Join SHALL join and open the room. Reject SHALL leave the room and show `Left room: <name>`. Reject and forget, or Reject when the option is `t`, SHALL leave the room and then forget it.

#### Scenario: Reject invite
- **WHEN** the user picks Reject
- **THEN** `POST /rooms/<r>/leave` is sent and, unless `neoment-forget-on-leave` is `t`, `Left room: <name>` is shown and no forget request is sent

#### Scenario: Reject and forget
- **WHEN** `neoment-forget-on-leave` is `ask` and the user picks Reject and forget
- **THEN** the leave request and then the forget request are sent, and `Left and forgot room <name>` is shown

#### Scenario: Reject with automatic forget
- **WHEN** `neoment-forget-on-leave` is `t` and the user picks Reject
- **THEN** Reject and forget is not offered, and the leave request and then the forget request are sent

#### Scenario: Forget turned off
- **WHEN** `neoment-forget-on-leave` is `nil` and the user activates an invited room
- **THEN** only Join, Reject and Cancel are offered

### Requirement: Leave room
`neoment-room-leave` SHALL ask before leaving (see Leave confirmation). On success it SHALL show `Left room <name>`, unless it forgets the room too, kill every live room and thread buffer of the room (not only the buffer the command was run from) and refresh the room list. A "Not a known room" error SHALL remove the room locally, show `Removed room <name> from list` and kill every live room and thread buffer of the room. `M_FORBIDDEN` SHALL count as success.

#### Scenario: Server already removed user
- **WHEN** the leave request fails with `M_FORBIDDEN`
- **THEN** it is treated as a successful leave

#### Scenario: Leaving from the main buffer closes its threads
- **WHEN** the room buffer and one of its thread buffers are open and the user leaves the room from the room buffer
- **THEN** both the room buffer and the thread buffer are killed

#### Scenario: Leaving from a thread buffer closes the main buffer
- **WHEN** the room buffer and one of its thread buffers are open and the user leaves the room from the thread buffer
- **THEN** both the thread buffer and the room buffer are killed

#### Scenario: Unknown room closes all its buffers
- **WHEN** the leave request fails with "Not a known room" while the room buffer and a thread buffer are open
- **THEN** the room is removed locally and both buffers are killed

#### Scenario: Other rooms are untouched
- **WHEN** the user leaves a room while a buffer of a different room is open
- **THEN** the other room's buffer stays live

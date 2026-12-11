## MODIFIED Requirements

### Requirement: Automatic read marking
When the buffer is entered, and after each update while it is visible, the client SHALL do two things. If `unread` is set, it clears it (see Clearing the marked unread flag) and refreshes the list. If the room is unread with last activity, it `POST /rooms/<r>/read_markers` with `m.read` and `m.fully_read` = last activity id, updating local state (a local receipt) before the response arrives and re-rendering.

#### Scenario: Enter unread room
- **WHEN** the user switches to the buffer of an unread room
- **THEN** read markers are sent and the room list badge disappears immediately

## ADDED Requirements

### Requirement: Clearing the marked unread flag
Automatic read marking SHALL clear the `unread` flag locally and set the `m.marked_unread` room account data to `{unread:false}` with `PUT /user/<u>/rooms/<r>/account_data/m.marked_unread`, ids URL-encoded, never as a timeline event. On failure it SHALL show `Failed to mark room '<n>' as read: <e>` and SHALL NOT retry until the flag is set again.

#### Scenario: Enter a room marked unread
- **WHEN** the user `@me:s` switches to the buffer of the room `!r:s`, which is marked unread
- **THEN** a `PUT` to `/_matrix/client/v3/user/%40me%3As/rooms/%21r%3As/account_data/m.marked_unread` with `{"unread": false}` is sent and no `/send/m.marked_unread/` request is sent

#### Scenario: Clearing the flag fails
- **WHEN** the user switches to the buffer of the room `dev`, which is marked unread, and the account data request fails with `M_FORBIDDEN`
- **THEN** `Failed to mark room 'dev' as read: M_FORBIDDEN` is shown once, and later updates of the visible buffer send no further account data request

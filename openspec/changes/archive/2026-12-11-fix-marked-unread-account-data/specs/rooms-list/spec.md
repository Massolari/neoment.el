## MODIFIED Requirements

### Requirement: Toggle read state
`r` SHALL mark an unread room (highlights, notifications, or the unread rule) as read with a private `m.read.private` receipt on the last activity event, and show `Room '<n>' marked as read`. When the receipt succeeds, the room's highlight and notification counts SHALL be set to 0 locally, so the room leaves the notifications group before the next sync. Otherwise it SHALL set the marked unread flag (see Marked unread flag writes) and show `Room '<n>' marked as unread`.

#### Scenario: Mark read room as unread
- **WHEN** the user `@me:s` presses `r` on the read room `!r:s`
- **THEN** a `PUT` to `/_matrix/client/v3/user/%40me%3As/rooms/%21r%3As/account_data/m.marked_unread` with `{"unread": true}` is sent, no `/send/` request is sent, and `Room 'dev' marked as unread` is shown

#### Scenario: Mark as read clears counts
- **WHEN** the user presses `r` on a room with 1 unread notification and the receipt succeeds
- **THEN** the room has no highlights or notifications and is no longer listed in the notifications group

## ADDED Requirements

### Requirement: Marked unread flag writes
The room list SHALL set the marked unread flag as room account data with `PUT /user/<u>/rooms/<r>/account_data/m.marked_unread`, user and room ids URL-encoded, never as a timeline event: `{unread:true}` on mark as unread, and `{unread:false}` on mark as read when the room was marked unread. A failure SHALL show `Failed to mark room '<n>' as unread: <e>` or `Failed to mark room '<n>' as read: <e>`, and a failed mark as unread SHALL leave the room read.

#### Scenario: Mark as unread fails
- **WHEN** the user presses `r` on the read room `dev` and the account data request fails with `M_FORBIDDEN`
- **THEN** `Failed to mark room 'dev' as unread: M_FORBIDDEN` is shown and the room stays read

#### Scenario: Mark as read clears the marked unread flag
- **WHEN** the user presses `r` on a room that was marked unread
- **THEN** a `PUT` to `/user/<u>/rooms/<r>/account_data/m.marked_unread` with `{"unread": false}` is sent along with the private receipt

# Spec Delta

## MODIFIED Requirements

### Requirement: Invite prompt
The command SHALL ask `Invite (comma-separated user ids, empty to skip): ` with multiple completion over the user ids of the joined members of the joined rooms that are direct chats or have at most 50 joined members, without the user. Entries SHALL be trimmed, and duplicates and the user's own id dropped. A non-empty list SHALL be sent as `invite`; an empty one SHALL leave `invite` out.

#### Scenario: Invite users
- **WHEN** the user answers `@bob:s, @carol:t`
- **THEN** the request has `invite` `["@bob:s", "@carol:t"]`

#### Scenario: Nobody invited
- **WHEN** the user answers with an empty string
- **THEN** the request has no `invite` key

#### Scenario: Completion candidates
- **WHEN** the user `@me:s` is in a room with `@bob:s` and `@me:s`
- **THEN** `@bob:s` is a completion candidate and `@me:s` is not

#### Scenario: Members of a large room are not candidates
- **WHEN** `@x:s` is only a member of a joined room with 51 or more joined members that is not a direct chat
- **THEN** `@x:s` is not a completion candidate, and typing `@x:s` still invites them

### Requirement: Invalid invitees asked again
An invite entry that is not a user id (`@localpart:server`) SHALL be searched in the user directory (see room-moderation, "Find a user in the user directory"), the first such entry first, with results labelled `Invite` and excluding the other entries. The pick SHALL replace the entry, and the invite prompt SHALL be asked again with the entries filled in as its initial input. No request SHALL be sent until every entry is a user id or the list is empty.

#### Scenario: Invalid entry
- **WHEN** the user answers `bob`, the directory search for `bob` answers `@bob:s`, the user picks `@bob:s`, and then confirms the invite prompt filled in with `@bob:s, `
- **THEN** `Not a user id: bob` is not shown and the request has `invite` `["@bob:s"]`

#### Scenario: Name resolved among ids
- **WHEN** the user answers `bob, @carol:t`, picks `@bob:s` from the results for `bob`, and confirms the invite prompt filled in with `@bob:s, @carol:t, `
- **THEN** the request has `invite` `["@bob:s", "@carol:t"]`

#### Scenario: Lone @ asked again
- **WHEN** the user answers `@`
- **THEN** no request is sent and the invite prompt is asked again with the prefix `Not a user id: @. `

#### Scenario: Nothing sent before every entry is an id
- **WHEN** the user answers `bob` and the directory search is still pending
- **THEN** no `createRoom` request has been sent

## ADDED Requirements

### Requirement: Unresolved invitees
When the directory search of an invite entry finds nobody or fails, the invite prompt SHALL be asked again with the entries unchanged as its initial input, and the message (`No users found for "<term>"` or `Failed to search users: <error>`) followed by `. ` at the start of the prompt.

#### Scenario: No user found
- **WHEN** the user answers `zzz, @carol:t` and the directory finds nobody for `zzz`
- **THEN** the invite prompt is asked again as `No users found for "zzz". Invite (comma-separated user ids, empty to skip): ` with `zzz, @carol:t, ` as its initial input

#### Scenario: Search fails
- **WHEN** the user answers `bob` and the directory search answers `500`
- **THEN** the invite prompt is asked again starting with `Failed to search users: HTTP 500. ` and no `createRoom` request is sent

### Requirement: Leaving the invitee results prompt
A blank answer at the results prompt of an invite entry SHALL ask the invite prompt again with the entries unchanged as its initial input (the unresolved entry still in place), so the entry can be fixed or removed, and send nothing. Only `C-g` at the results prompt SHALL cancel the room creation, silently, sending nothing.

#### Scenario: Blank answer at the results prompt
- **WHEN** the user answers `bob, @carol:t`, the directory search for `bob` answers `@bob:s`, and the user answers the results prompt with an empty string
- **THEN** the invite prompt is asked again as `Invite (comma-separated user ids, empty to skip): ` with `bob, @carol:t, ` as its initial input, and no `createRoom` request is sent

#### Scenario: Quit the results prompt
- **WHEN** the user presses `C-g` at the results prompt of an invite entry
- **THEN** no `createRoom` request is sent and no error is shown

# Spec Delta

## MODIFIED Requirements

### Requirement: Invite a user
Invite SHALL read a user id with `completing-read` (`Invite user: `), offering the joined members of direct chats and of joined rooms with at most 50 joined members, except members already joined to the room, and accepting any typed id. A blank answer SHALL do nothing; other text that is not a user id SHALL be searched (see "Invite by name"). A user already joined SHALL show `<member> is already in <room>`. On success it SHALL show `Invited <member> to <room>`.

#### Scenario: Invite a known user
- **WHEN** the user runs invite in `Dev` and picks `@c:s`
- **THEN** `POST /rooms/<r>/invite` is sent for `@c:s` and `Invited @c:s to Dev` is shown

#### Scenario: Invalid id
- **WHEN** the user types `carol` at the invite prompt, the directory search answers `@carol:s`, and the user then types `dave` at the results prompt
- **THEN** `Not a user id: dave` is shown and no invite is sent

#### Scenario: Blank answer
- **WHEN** the user answers the invite prompt with only spaces
- **THEN** nothing is sent and nothing is shown

#### Scenario: Already a member
- **WHEN** the user types the id of a joined member of the room
- **THEN** `<member> is already in <room>` is shown and no request is sent

#### Scenario: Members of a large room are not offered
- **WHEN** the user runs invite in `Dev` and `@x:s` is only a member of a room with 51 or more joined members
- **THEN** `@x:s` is not offered, and typing `@x:s` still sends the invite

#### Scenario: Members of a direct chat are offered
- **WHEN** the user runs invite in `Dev` and `@d:s` is a member of a direct chat of the user
- **THEN** `@d:s` is offered, whatever the size of the other rooms

#### Scenario: Users known only by profile name are not offered
- **WHEN** `@p:s` has a known profile name but is a member of no direct chat and no small joined room
- **THEN** `@p:s` is not offered at the invite prompt

## ADDED Requirements

### Requirement: Invite by name
An invite answer that is not a user id (`@localpart:server`) SHALL be searched in the user directory (see "Find a user in the user directory") with results labelled `Invite user`, excluding the room's joined members. The user picked from the results SHALL then be invited as if typed at the invite prompt, with the same checks. `Not a user id: <text>` SHALL no longer be shown for the first answer, unless the answer leaves no search term.

#### Scenario: Name searched in the directory
- **WHEN** the user types `carol` at the invite prompt, the directory answers `@carol:s`, and the user picks `@carol:s`
- **THEN** a user directory search for `carol` is sent, then `POST /rooms/<r>/invite` for `@carol:s`, and `Not a user id` is not shown

#### Scenario: Partial id searched without the @
- **WHEN** the user types `@carol` at the invite prompt
- **THEN** a user directory search for `carol` is sent

#### Scenario: Full id is not searched
- **WHEN** the user types `@x:s` at the invite prompt
- **THEN** no user directory search is sent and `POST /rooms/<r>/invite` is sent for `@x:s`

#### Scenario: Lone @ is not searched
- **WHEN** the user types `@` at the invite prompt
- **THEN** `Not a user id: @` is shown and no request is sent

#### Scenario: Joined members are not offered from the directory
- **WHEN** the user searches `bob` while inviting to `Dev`, and the directory answers `@bob:s`, a joined member of `Dev`, and `@bobby:s`
- **THEN** only `@bobby:s` is offered

### Requirement: Find a user in the user directory
Searching the user directory for a text SHALL show `Searching users for "<term>"...` and send `POST /_matrix/client/v3/user_directory/search` with `{"search_term": <term>, "limit": 20}`. The term SHALL be the trimmed text without a leading `@`. The request SHALL only be sent after the user confirms the first prompt; nothing is searched while typing.

#### Scenario: Search request
- **WHEN** the user types `carol` at a prompt that searches the directory
- **THEN** `Searching users for "carol"...` is shown and `POST /_matrix/client/v3/user_directory/search` is sent with `{"search_term": "carol", "limit": 20}`

### Requirement: User directory results
The results SHALL be offered in the order the server returned them. A result whose `user_id` is not a string user id SHALL be dropped, as SHALL the user's own id and any user the calling prompt excludes. A `display_name` that is not a non-empty string SHALL count as no name. Each non-empty name SHALL be recorded as the user's profile name when no profile name of that user is known yet, and never replace a known one.

#### Scenario: Order and filtering
- **WHEN** the directory answers `@z:s` (`Zed`), `@me:s` (the user), `42`, and `@a:s` with `display_name` `""`
- **THEN** `@z:s` then `@a:s` are offered, `@z:s` annotated `Zed` and `@a:s` not annotated

#### Scenario: Names remembered
- **WHEN** the directory answers `@z:s` named `Zed`, and no profile name of `@z:s` is known
- **THEN** later prompts and the timeline name `@z:s` `Zed` without fetching the profile

#### Scenario: Known name kept
- **WHEN** the directory answers `@z:s` named `Zed`, and the profile name `Zack` of `@z:s` is already known
- **THEN** the known profile name stays `Zack`

### Requirement: User directory result prompt
The results SHALL be read with `completing-read` from the command loop, annotated with their names, without sending any profile request. The prompt SHALL be the calling prompt's label followed by `: `, or by ` (more matches, refine the search): ` when the answer has `limited` true. Any typed id SHALL be accepted.

#### Scenario: Pick from the results
- **WHEN** the invite search for `carol` answers `@carol:s` named `Carol`
- **THEN** `Invite user: ` is asked from the command loop with `@carol:s` annotated `Carol`, and no profile request is sent

#### Scenario: Limited results
- **WHEN** the invite search answers with `limited` true
- **THEN** the prompt is `Invite user (more matches, refine the search): `

#### Scenario: Typed id at the results prompt
- **WHEN** the user types `@other:t` at the results prompt of an invite
- **THEN** `POST /rooms/<r>/invite` is sent for `@other:t`

### Requirement: Leaving the user directory result prompt
A blank answer or `C-g` at the results prompt SHALL send nothing and show no error. After `C-g` the flow SHALL stop. After a blank answer invite and direct message SHALL stop, while room creation asks its invite prompt again (see room-creation, "Leaving the invitee results prompt").

#### Scenario: Blank answer at the results prompt of an invite
- **WHEN** the user answers the results prompt of an invite with an empty string
- **THEN** nothing is sent and no error is shown

#### Scenario: Quit the results prompt
- **WHEN** the user presses `C-g` at the results prompt
- **THEN** nothing is sent and no error is shown

### Requirement: User directory search failures
When no result is left after filtering, the search SHALL show `No users found for "<term>"` and offer no results prompt. When the request fails, including `M_LIMIT_EXCEEDED`, it SHALL show `Failed to search users: <error>` and offer no results prompt. Invite and direct message then stop. A prompt that cannot be shown, for example because another minibuffer is active, SHALL show its error and send nothing.

#### Scenario: No results
- **WHEN** the directory answers `{"limited": false, "results": []}` to a search for `zzz`
- **THEN** `No users found for "zzz"` is shown and nothing else is sent

#### Scenario: Only excluded results
- **WHEN** every result of a search for `bob` is the user or excluded by the calling prompt
- **THEN** `No users found for "bob"` is shown

#### Scenario: Rate limited
- **WHEN** the directory answers `429` with `{"errcode": "M_LIMIT_EXCEEDED", "error": "Too many requests"}`
- **THEN** `Failed to search users: Too many requests` is shown and nothing else is sent

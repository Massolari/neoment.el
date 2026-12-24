# room-moderation Specification

## Purpose

Lets the user moderate and administer a joined room from Emacs: invite, kick, ban and unban members, change a member's power level, and change the room's name and topic, with checks that explain up front what the user's power level does not allow.

## Requirements

### Requirement: Membership requests
Inviting, kicking, banning and unbanning a user SHALL send `POST /rooms/<r>/invite`, `/kick`, `/ban` or `/unban` with the body `{user_id}`, plus `reason` when the user entered a non-empty reason. Invites SHALL be sent without a reason.

#### Scenario: Kick with a reason
- **WHEN** the user kicks `@b:s` from `!r:s` with the reason `spam`
- **THEN** `POST /rooms/!r:s/kick` is sent with `{"user_id": "@b:s", "reason": "spam"}`

#### Scenario: Ban without a reason
- **WHEN** the user bans `@b:s` from `!r:s` and leaves the reason empty
- **THEN** `POST /rooms/!r:s/ban` is sent with `{"user_id": "@b:s"}` and no `reason` key

### Requirement: Member display in prompts and messages
Prompts and messages that name a member SHALL show `<Name> (<id>)` when the member has a display name in the room different from the id, and `<id>` otherwise. They SHALL name the room by its display name.

#### Scenario: Member with a display name
- **WHEN** the user kicks `@b:s`, whose display name in `Dev` is `Bob`
- **THEN** the confirmation asks `Kick Bob (@b:s) from Dev? `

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

### Requirement: Kick a member
Kick SHALL ask `Kick <member> from <room>? ` with `y-or-n-p`, then `Reason (optional): `, then send the kick. For a target whose membership is `invite` the question SHALL be `Revoke the invitation of <member> to <room>? `. Answering no SHALL send nothing. On success it SHALL show `Kicked <member> from <room>`, or `Revoked the invitation of <member>`.

#### Scenario: Confirm a kick
- **WHEN** the user kicks `@b:s` from `Dev`, answers `y` and enters no reason
- **THEN** the kick is sent and `Kicked @b:s from Dev` is shown

#### Scenario: Decline the confirmation
- **WHEN** the user kicks `@b:s` and answers `n`
- **THEN** no reason is asked and no request is sent

#### Scenario: Revoke an invitation
- **WHEN** the user kicks `@c:s`, whose membership in `Dev` is `invite`, and answers `y`
- **THEN** the question was `Revoke the invitation of @c:s to Dev? ` and the kick is sent

### Requirement: Ban a member
Ban SHALL ask `Ban <member> from <room>? ` with `y-or-n-p`, then `Reason (optional): `, then send the ban. Answering no SHALL send nothing. On success it SHALL show `Banned <member> from <room>`.

#### Scenario: Confirm a ban
- **WHEN** the user bans `@b:s` from `Dev`, answers `y` and enters `spam`
- **THEN** the ban is sent with the reason `spam` and `Banned @b:s from Dev` is shown

### Requirement: Unban a user
Unban SHALL read the user with `completing-read` (`Unban user: `) over the room's banned users, requiring a match. When the room has no banned users it SHALL show `No banned users in <room>` and prompt nothing. On success it SHALL show `Unbanned <member> in <room>`. Unban asks no confirmation and no reason.

#### Scenario: Pick a banned user
- **WHEN** `@b:s` is banned from `Dev` and the user runs unban and picks `@b:s`
- **THEN** `POST /rooms/<r>/unban` is sent for `@b:s` and `Unbanned @b:s in Dev` is shown

#### Scenario: Nobody banned
- **WHEN** the user runs unban in `Dev`, which has no banned users after the members fetch
- **THEN** `No banned users in Dev` is shown and nothing is sent

### Requirement: Own account is not a moderation target
Kick and ban SHALL refuse the user's own id with `You cannot kick yourself; leave the room instead` or `You cannot ban yourself`, and send nothing. The wording names no key, as the room buffer and the room info buffer bind leaving differently.

#### Scenario: Kick own message's sender
- **WHEN** the user runs kick on their own message
- **THEN** `You cannot kick yourself; leave the room instead` is shown and nothing is asked

### Requirement: Banned user is not a kick or ban target
Kick and ban SHALL refuse a target whose known membership in the room is `ban` with `<member> is already banned from <room>; use unban`, before any prompt, and send nothing: a kick of a banned user would lift the ban, and banning again changes nothing.

#### Scenario: Kick a banned sender
- **WHEN** `@b:s` is banned from `Dev` and the user runs kick on a message of `@b:s`
- **THEN** `@b:s is already banned from Dev; use unban` is shown, nothing is asked and nothing is sent

#### Scenario: Ban a banned user
- **WHEN** `@b:s` is banned from `Dev` and the user runs ban on `@b:s`
- **THEN** `@b:s is already banned from Dev; use unban` is shown and nothing is sent

### Requirement: Permission refused before prompting
Before any prompt or request, each command SHALL check the room-permissions rules. When the user's level is below the action's level it SHALL show `You need power level <n> to <action> in <room>`. When the target's level is not below the user's it SHALL show `You cannot <action> <member>: their power level is not lower than yours`. A creator target SHALL give `You cannot <action> <member>: room creators have unlimited power`.

#### Scenario: Level too low to kick
- **WHEN** the user's level in `Dev` is 0, the kick level is 50, and the user runs kick
- **THEN** `You need power level 50 to kick in Dev` is shown and nothing is asked

#### Scenario: Target with the same level
- **WHEN** the user and `@b:s` both have level 50 and the user runs ban on `@b:s`
- **THEN** `You cannot ban @b:s: their power level is not lower than yours` is shown

#### Scenario: Creator target
- **WHEN** `@a:s` is a creator of a version 12 room and the user runs kick on `@a:s`
- **THEN** `You cannot kick @a:s: room creators have unlimited power` is shown

### Requirement: Forbidden responses
When a moderation request fails with `M_FORBIDDEN`, the client SHALL show `Not allowed to <action> <member> in <room>: <server message>`. Other errors SHALL show `Failed to <action> <member>: <error>`. For room settings the `<member>` part is left out.

#### Scenario: Server refuses a kick
- **WHEN** the kick of `@b:s` in `Dev` fails with `M_FORBIDDEN` and `You don't have permission to kick`
- **THEN** `Not allowed to kick @b:s in Dev: You don't have permission to kick` is shown as an error

#### Scenario: Network error
- **WHEN** the ban of `@b:s` fails without a status
- **THEN** `Failed to ban @b:s: <error>` is shown as an error

### Requirement: Prompts after a request wait for the command loop
The unban prompt that follows the members fetch, and the power level prompts (choice, custom level and warnings) that follow the power levels fetch, SHALL run from the command loop, not from the HTTP callback. Quitting any of them with `C-g` SHALL cancel the action silently and send nothing. When a prompt cannot be shown, for example because another minibuffer is active, its error SHALL be shown and nothing sent.

#### Scenario: Unban prompt after the fetch
- **WHEN** the user runs unban without a user and the members answer arrives
- **THEN** `Unban user: ` is asked from the command loop, not from the answer's callback

#### Scenario: Quit the power level prompt
- **WHEN** the power levels content has arrived and the user presses `C-g` at the power level choice
- **THEN** nothing is sent and no error is shown

### Requirement: Power level choice
Set power level SHALL read the new level with `completing-read` (`Power level for <member> (now <n>): `) offering `Admin (100)`, `Moderator (50)`, `Default (<d>)` and `Custom...`, `<d>` being `users_default` or 0. The default SHALL be the choice whose level is the member's current one, else `Custom...`. `Custom...` SHALL read an integer with `Power level: `, the current level as default. A level equal to the current one SHALL show `<member> already has power level <n>` and send nothing.

#### Scenario: Promote to moderator
- **WHEN** the user picks `Moderator (50)` for `@b:s`, whose level is 0
- **THEN** the power levels are sent with `users["@b:s"]` 50

#### Scenario: Custom level
- **WHEN** the user picks `Custom...` and enters 25
- **THEN** the level sent for the member is 25

#### Scenario: Current level as default
- **WHEN** `@b:s` has level 50 and the user presses `RET` at the prompt at once
- **THEN** `Moderator (50)` is chosen and `@b:s already has power level 50` is shown

### Requirement: Power level request keeps the other content
Set power level SHALL first `GET /rooms/<r>/state/m.room.power_levels/`, check permissions against that content, set `users[<id>]` to the new level (removing the entry when the level equals `users_default`, or 0 when absent), and `PUT` the content back with every other key unchanged. A `404` SHALL show `<room> has no power levels to change` and send nothing. On success it SHALL show `Set the power level of <member> to <n> in <room>`.

#### Scenario: Other keys are kept
- **WHEN** the fetched content is `{"ban": 75, "users": {"@me:s": 100}, "notifications": {"room": 50}}` and the user sets `@b:s` to 50
- **THEN** the content sent is `{"ban": 75, "users": {"@me:s": 100, "@b:s": 50}, "notifications": {"room": 50}}`

#### Scenario: Back to the default
- **WHEN** `users_default` is 0, `@b:s` has level 50, and the user picks `Default (0)`
- **THEN** the content sent has no `users["@b:s"]` entry

### Requirement: Power level limits
Set power level SHALL refuse when the user may not send `m.room.power_levels`, when the target is a creator (`room creators have unlimited power`), when another target's level is not lower than the user's, and when the new level is above the user's (`You cannot give a power level above your own (<m>)`). A creator user has no upper limit.

#### Scenario: Level above own
- **WHEN** the user has level 50 and picks `Admin (100)` for `@b:s` at level 0
- **THEN** `You cannot give a power level above your own (50)` is shown and nothing is sent

### Requirement: Irreversible power level warnings
Before sending, set power level SHALL ask with `yes-or-no-p` when the user lowers their own level (`Lower your own power level from <m> to <n>? You will not be able to undo this. `) or gives another member a level equal to their own (`Give <member> your own power level (<n>)? You will not be able to undo this. `). Answering no SHALL send nothing. A creator user is not asked.

#### Scenario: Lowering own level
- **WHEN** the user at level 100 sets their own level to 50 and answers `no`
- **THEN** nothing is sent

#### Scenario: Equal level
- **WHEN** the user at level 100 sets `@b:s` to `Admin (100)` and answers `yes`
- **THEN** the power levels are sent

### Requirement: Room name and topic
Set room name SHALL read `Room name: ` with the current explicit name (empty when none) as initial input and `PUT /rooms/<r>/state/m.room.name/` with `{name}`. Set room topic SHALL read `Room topic: ` with the current topic and `PUT .../m.room.topic/` with `{topic}`. An unchanged value SHALL send nothing. Success SHALL show `Room name changed` or `Room topic changed`. Each SHALL first check the user may send that state event.

#### Scenario: Rename a room
- **WHEN** the user sets the name of `!r:s` to `Ops`
- **THEN** `PUT /rooms/!r:s/state/m.room.name/` is sent with `{"name": "Ops"}` and `Room name changed` is shown

#### Scenario: Not allowed to change the topic
- **WHEN** `m.room.topic` requires level 50 and the user has level 0
- **THEN** `You need power level 50 to change the topic in <room>` is shown and nothing is asked

### Requirement: Invited and banned members
For each joined room the client SHALL keep, in memory only, the users whose membership is `invite` and those whose membership is `ban`. A live `m.room.member` event SHALL move its target into the set of its membership (`join` into the joined members) and out of the others; `leave` and `knock` remove it from all three. Events from paginated history SHALL change none of them.

#### Scenario: Live ban
- **WHEN** a sync timeline delivers `m.room.member` for `@b:s` with membership `ban`
- **THEN** `@b:s` is banned and no longer a joined member

#### Scenario: Invite accepted
- **WHEN** `@c:s` is invited and a live `join` for `@c:s` arrives
- **THEN** `@c:s` is a joined member and no longer invited

### Requirement: Members fetch
Opening the room info of a joined room, and running unban without a user at point, SHALL fetch only the invited and banned users, with `GET /rooms/<r>/members?membership=invite` and `?membership=ban`, and continue once both have answered. The answers SHALL replace the room's invited and banned users and leave the joined members unchanged. Unban SHALL then prompt; when a request failed it SHALL offer the users already known as banned.

#### Scenario: Banned list after a restart
- **WHEN** the session was restored and the user runs unban in a room where `@b:s` is banned
- **THEN** the members are fetched and `@b:s` is offered at the unban prompt

#### Scenario: Joined members untouched
- **WHEN** the members fetch answers
- **THEN** no user is added to or removed from the room's joined members

### Requirement: Live membership changes win over the members fetch
A user whose membership a live member event changed after the members fetch started SHALL keep the membership of that event: the older answer SHALL neither add nor remove them from the invited and banned users.

#### Scenario: Live ban during the fetch
- **WHEN** the fetch started, a sync then delivers the ban of `@c:s`, and the answer, taken earlier, lists `@c:s` as invited
- **THEN** `@c:s` stays banned

### Requirement: Moderation needs a joined room
The moderation and room settings commands, set history visibility, set guest access, change a permission and toggle read-only included, SHALL refuse with `Only available in joined rooms` when the room is not a joined room (an invite, a preview).

#### Scenario: Room info of an invite
- **WHEN** the user presses `k` in the room info buffer of a room they are invited to
- **THEN** `Only available in joined rooms` is shown

#### Scenario: History visibility of an invite
- **WHEN** the user presses `H` in the room info buffer of a room they are invited to
- **THEN** `Only available in joined rooms` is shown and no request is sent

#### Scenario: Guest access of an invite
- **WHEN** the user presses `G` in the room info buffer of a room they are invited to
- **THEN** `Only available in joined rooms` is shown and no request is sent

#### Scenario: Read-only of an invite
- **WHEN** the user presses `!` in the room info buffer of a room they are invited to
- **THEN** `Only available in joined rooms` is shown and no request is sent

### Requirement: User prompts do not fetch profiles
The invite, kick, ban, power level and unban prompts SHALL build, sort and annotate their candidates without sending any request. Each candidate SHALL be named by its display name in the room it was found in, else its already known profile name, else its id.

#### Scenario: Invite prompt sends nothing
- **WHEN** the user runs invite and no candidate has a known display name
- **THEN** the prompt opens with the candidates sorted by id and no profile request is sent

#### Scenario: Candidate named from its own room
- **WHEN** the user runs invite in `Dev` and `@c:s`, a member of `Team`, is named `Carol` in `Team`
- **THEN** `@c:s` is annotated `Carol` and sorted as `Carol`

#### Scenario: Member prompt in a large room
- **WHEN** the user kicks from a room whose members have no known display names
- **THEN** the members are offered sorted by id and no profile request is sent

### Requirement: Set the room avatar from a file
Set room avatar SHALL read a file with `Avatar image: ` (file name completion, existing file required), upload it with `POST /_matrix/media/v3/upload` and then `PUT /rooms/<r>/state/m.room.avatar/` with `{url, info}`. `info` SHALL hold the `mimetype` detected from the file content and the `size` in bytes, plus `w` and `h` in pixels when Emacs can measure the image. Success SHALL show `Room avatar changed`.

#### Scenario: Set a PNG avatar
- **WHEN** the user sets the avatar of `!r:s` to `cat.png`, a 2048-byte 64×48 PNG, and the upload answers `mxc://s/new`
- **THEN** `PUT /rooms/!r:s/state/m.room.avatar/` is sent with `{"url": "mxc://s/new", "info": {"mimetype": "image/png", "size": 2048, "w": 64, "h": 48}}` and `Room avatar changed` is shown

#### Scenario: Size unknown to Emacs
- **WHEN** the image dimensions cannot be measured, for example in a terminal frame
- **THEN** `info` holds only `mimetype` and `size`

### Requirement: Reject an avatar path that is not a regular file
Before uploading, set room avatar SHALL check the chosen path. A path that does not exist SHALL show `File does not exist: <path>`, and one that exists but is not a regular file, such as a directory, SHALL show `Not a file: <path>`. In both cases nothing is sent.

#### Scenario: Missing file
- **WHEN** the user gives the path `/tmp/gone.png`, which does not exist
- **THEN** `File does not exist: /tmp/gone.png` is shown and nothing is uploaded

#### Scenario: Directory picked
- **WHEN** the user picks the directory `/tmp/pics/`
- **THEN** `Not a file: /tmp/pics/` is shown and nothing is uploaded

### Requirement: Set the room avatar from the clipboard
Set room avatar from the clipboard SHALL save the clipboard image to a temporary PNG as the clipboard image upload does, then upload it and send it as set room avatar does. Its errors (such as `No image found in clipboard`) SHALL be shown and nothing sent. The temporary file SHALL be deleted exactly once, after the upload has answered or failed, or when the file is not an image.

#### Scenario: Clipboard image
- **WHEN** the clipboard holds a PNG image and the user sets the avatar from the clipboard
- **THEN** the image is uploaded, `m.room.avatar` is sent with its `mxc://` URL and the temporary file is deleted

#### Scenario: No image in the clipboard
- **WHEN** the clipboard holds only text
- **THEN** `No image found in clipboard` is shown and no request is sent

#### Scenario: Clipboard upload fails
- **WHEN** the upload of the clipboard image answers 413
- **THEN** the temporary file is deleted and no `m.room.avatar` is sent

### Requirement: Avatar file must be an image
Before uploading, set room avatar SHALL check the file content is a PNG, JPEG, GIF or WebP image, or that the `file` tool reports an `image/` type. Otherwise it SHALL show `Not an image: <file>` and send nothing.

#### Scenario: Text file
- **WHEN** the user picks `notes.txt` as the avatar
- **THEN** `Not an image: notes.txt` is shown and nothing is uploaded

### Requirement: Avatar upload errors
When the upload fails, set room avatar SHALL show `Failed to upload the avatar: <error>`, with the server's message (for example `M_TOO_LARGE`), and send no state event. An upload answer without an `mxc://` `content_uri` SHALL show `Failed to upload the avatar: no content URI` and send no state event. When the state event fails, the error SHALL follow the forbidden responses rule with the action `change the avatar`.

#### Scenario: File too large
- **WHEN** the upload answers 413 with `M_TOO_LARGE` and `File too large`
- **THEN** `Failed to upload the avatar: File too large` is shown as an error and no `m.room.avatar` is sent

#### Scenario: No content URI
- **WHEN** the upload succeeds but its answer has no `mxc://` `content_uri`
- **THEN** `Failed to upload the avatar: no content URI` is shown as an error and no `m.room.avatar` is sent

### Requirement: Remove the room avatar
Remove room avatar SHALL ask `Remove the avatar of <room>? ` with `y-or-n-p` and, on yes, `PUT /rooms/<r>/state/m.room.avatar/` with the empty content `{}`. Success SHALL show `Room avatar removed`. Any avatar URL, even one that is not `mxc://`, SHALL be removable. A room without an avatar SHALL show `<room> has no avatar` and ask nothing.

#### Scenario: Remove after confirming
- **WHEN** `Dev` has an avatar and the user removes it and answers `y`
- **THEN** `PUT /rooms/<r>/state/m.room.avatar/` is sent with `{}` and `Room avatar removed` is shown

#### Scenario: Remove an avatar that is not mxc
- **WHEN** the avatar of `Dev` is `https://example.org/a.png` and the user removes it and answers `y`
- **THEN** `PUT /rooms/<r>/state/m.room.avatar/` is sent with `{}`

#### Scenario: Decline
- **WHEN** the user answers `n`
- **THEN** nothing is sent

#### Scenario: No avatar to remove
- **WHEN** `Dev` has no avatar and the user removes it
- **THEN** `Dev has no avatar` is shown and nothing is asked

### Requirement: Avatar permission refused before prompting
Set and remove room avatar SHALL first check that the user may send `m.room.avatar` (its `events` level, else `state_default`). When not, they SHALL show `You need power level <n> to change the avatar in <room>` before any prompt, upload or request.

#### Scenario: Level too low
- **WHEN** `m.room.avatar` requires level 50 and the user has level 0 in `Dev`
- **THEN** `You need power level 50 to change the avatar in Dev` is shown and no file is asked

### Requirement: New avatar shown at once
After the server accepts a new or removed avatar, the client SHALL set the room's avatar URL to the sent URL, or to none, and re-render the room's buffers and its open room info buffer, without waiting for the sync.

#### Scenario: Room info shows the new avatar
- **WHEN** the room info buffer of `Dev` is open and setting the avatar to `mxc://s/new` succeeds
- **THEN** the buffer re-renders and downloads `mxc://s/new` for the avatar line

#### Scenario: Room info after removal
- **WHEN** removing the avatar of `Dev` succeeds with its room info buffer open
- **THEN** the buffer shows `No image`

### Requirement: Change the join rule
Changing who can join a joined room SHALL first check that the user may send `m.room.join_rules`, then fetch `GET /rooms/<r>/state/m.room.join_rules/`, and, from the command loop, read the rule with `completing-read` and the prompt `Who can join <room>: `, requiring a match. The candidates are `Public (anyone can join)`, `Invite only`, `Ask to join (knock)`, `Space members` and `Space members or ask to join`; the current rule's candidate SHALL be the default.

#### Scenario: Prompt with the current rule as default
- **WHEN** the user may change the join rule of `Dev`, a version 10 room whose fetched join rule is `invite`, and runs the command
- **THEN** `Who can join Dev: ` is read with the five candidates and `Invite only` as the default

#### Scenario: No join rules event
- **WHEN** the fetch of the join rules of `Dev` answers `404`
- **THEN** the prompt is read with `Invite only` as the default

### Requirement: Join rules fetch failure
When the fetch of the join rules fails with an error other than `404`, changing the join rule SHALL go on with the join rules known from sync; when they are unknown it SHALL show `Failed to fetch who can join <room>: <error>` and ask nothing.

#### Scenario: Join rules fetch fails
- **WHEN** the join rules of `Dev` are unknown and their fetch fails with a network error
- **THEN** `Failed to fetch who can join Dev: <error>` is shown and nothing is asked

#### Scenario: Join rules fetch fails with known join rules
- **WHEN** sync gave `Dev` the join rule `public` and the fetch of its join rules fails with `500`
- **THEN** no error is shown and the prompt is read with `Public (anyone can join)` as the default

### Requirement: Current join rule not offered
When the current join rule has no candidate, an empty answer to the join rule prompt SHALL send nothing and show `Who can join <room> is unchanged`.

#### Scenario: Empty answer for an unoffered rule
- **WHEN** the join rule of `Dev` is `private` and the user gives an empty answer
- **THEN** `Who can join Dev is unchanged` is shown and nothing is sent

### Requirement: Join rules offered by room version
The candidates SHALL be only the rules the room version supports: `public` and `invite` always, `knock` from version 7, `restricted` from version 8 and `knock_restricted` from version 10. A room version that is not an integer SHALL offer every rule. When the room version is unknown, the client SHALL fetch `m.room.create` before prompting; if that fails, every rule is offered.

#### Scenario: Version 7 room
- **WHEN** the user changes the join rule of a version 7 room
- **THEN** the candidates are `Public (anyone can join)`, `Invite only` and `Ask to join (knock)`

#### Scenario: Version 6 room
- **WHEN** the user changes the join rule of a version 6 room
- **THEN** the candidates are `Public (anyone can join)` and `Invite only`

#### Scenario: Unknown room version
- **WHEN** the room version of `Dev` is unknown and the user changes its join rule
- **THEN** `m.room.create` is fetched, its `room_version` `8` is recorded, and the candidates stop at `Space members`

### Requirement: Spaces for restricted join rules
Choosing `Space members` or `Space members or ask to join` SHALL read the spaces with `completing-read-multiple` and the prompt `Spaces whose members can join: `. The candidates are the joined spaces other than the room, plus the spaces already allowed, each shown as `<name> (<room id>)`, the name trimmed and its commas replaced by spaces. The default is the spaces already allowed, else the room's parent space. An empty answer, or having no candidate, SHALL send nothing.

#### Scenario: Restrict to a space
- **WHEN** the user has joined the space `Team` (`!t:s`), which is the parent of `Dev`, and chooses `Space members`
- **THEN** `Spaces whose members can join: ` offers `Team (!t:s)` with it as the default

#### Scenario: No space to offer
- **WHEN** the user has joined no space, `Dev` allows none, and the user chooses `Space members`
- **THEN** `You are not in any space` is shown and nothing is sent

#### Scenario: No space chosen
- **WHEN** the user clears the default and answers the space prompt with nothing
- **THEN** `Choose at least one space` is shown and nothing is sent

### Requirement: Join rule request
The chosen rule SHALL be sent with `PUT /rooms/<r>/state/m.room.join_rules/` and the content `{"join_rule": <rule>}`, plus, for `restricted` and `knock_restricted`, `"allow"` with one `{"type": "m.room_membership", "room_id": <space>}` per chosen space. A choice equal to the current rule and spaces SHALL send nothing and show `Who can join <room> is unchanged`.

#### Scenario: Make a room invite only
- **WHEN** `Dev` (`!r:s`) is public and the user chooses `Invite only`
- **THEN** `PUT /rooms/!r:s/state/m.room.join_rules/` is sent with `{"join_rule":"invite"}`

#### Scenario: Restrict to two spaces
- **WHEN** the user chooses `Space members` and the spaces `!a:s` and `!b:s`
- **THEN** the content sent is `{"join_rule":"restricted","allow":[{"type":"m.room_membership","room_id":"!a:s"},{"type":"m.room_membership","room_id":"!b:s"}]}`

#### Scenario: Unchanged rule
- **WHEN** the join rule of `Dev` is `invite` and the user chooses `Invite only`
- **THEN** `Who can join Dev is unchanged` is shown and nothing is sent

### Requirement: Join rule request result
On success the room's join rules SHALL be updated at once, its room info buffer re-rendered, and `Changed who can join <room>: <access>` shown, `<access>` as in the room info buffer's `Access:` line. Errors SHALL follow Forbidden responses with the action `change who can join`, and leave the join rules unchanged.

#### Scenario: Success shown at once
- **WHEN** `Dev` is public, its room info buffer is open, and the change to `Invite only` succeeds
- **THEN** `Changed who can join Dev: Invite only` is shown and the buffer shows `Access: Invite only [J] change` before any sync

#### Scenario: Server refuses
- **WHEN** the request fails with `M_FORBIDDEN` and `Not allowed`
- **THEN** `Not allowed to change who can join in Dev: Not allowed` is shown as an error and the room's join rule is unchanged

### Requirement: Join rule permission refused before prompting
When the user may not send `m.room.join_rules` (its `events` level, else `state_default`), the command SHALL show `You need power level <n> to change who can join in <room>` and SHALL neither fetch nor prompt. With unknown power levels the command goes on. Outside a joined room it SHALL show `Only available in joined rooms`.

#### Scenario: Level too low
- **WHEN** `m.room.join_rules` requires level 50, the user has level 0 in `Dev` and runs the command
- **THEN** `You need power level 50 to change who can join in Dev` is shown and no request is sent

### Requirement: Offer to publish a room made public
When a request that made a room `public` succeeds and its previous rule was not `public`, the client SHALL ask, from the command loop, `Publish <room> in the room directory of <server>? `. Yes SHALL send `PUT /directory/list/room/<r>` with `{"visibility":"public"}` and show `Published <room> in the room directory`, recording that the room is in the directory; no SHALL send nothing. Errors SHALL follow Forbidden responses with the action `publish the room in the room directory`.

#### Scenario: Publish after making public
- **WHEN** `Dev` (`!r:s`) on server `s` becomes public and the user answers yes
- **THEN** `PUT /directory/list/room/!r:s` is sent with `{"visibility":"public"}` and `Published Dev in the room directory` is shown

#### Scenario: Decline publishing
- **WHEN** `Dev` becomes public and the user answers no
- **THEN** no directory request is sent

#### Scenario: Rule other than public
- **WHEN** `Dev` is invite only and the user changes its join rule to `Ask to join (knock)`
- **THEN** no publishing question is asked

#### Scenario: Published state recorded
- **WHEN** the user publishes `Dev` after making it public and the request succeeds
- **THEN** the room info buffer of `Dev` shows `Room directory: Published [V] toggle`

### Requirement: Join rules fetch
The client SHALL be able to fetch a joined room's join rules with `GET /rooms/<r>/state/m.room.join_rules/` and apply them like the sync event. A `404` SHALL record the rule `invite`; other errors leave the join rules as they were, silently. Join rules a live event set while the request was in flight SHALL NOT be replaced.

#### Scenario: Fetched join rules
- **WHEN** the join rules of `Dev` are unknown and the fetch answers `{"join_rule":"knock"}`
- **THEN** the room's join rule is `knock`

#### Scenario: Room without join rules event
- **WHEN** the fetch of the join rules of `Dev` answers `404`
- **THEN** the room's join rule is `invite`

### Requirement: History visibility choices
Each history visibility SHALL have a label, used in the room info buffer and the prompt: `world_readable` is `Anyone, even without joining`, `shared` is `Members, all history`, `invited` is `Members, since they were invited`, `joined` is `Members, since they joined`. Any other value SHALL be shown as the value itself.

#### Scenario: Label of joined
- **WHEN** the history visibility of a room is `joined`
- **THEN** its label is `Members, since they joined`

#### Scenario: Label of another value
- **WHEN** the history visibility of a room is `org.example.custom`
- **THEN** its label is `org.example.custom`

### Requirement: Change the history visibility
Set history visibility SHALL read one of the four labels with `completing-read`, a match required, the current value's label as the default, and the prompt `Earlier messages keep their visibility. Who can read messages sent from now on? (default <label>): `. Picking a label SHALL `PUT /rooms/<r>/state/m.room.history_visibility/` with `{history_visibility}`, and success SHALL show `History visibility changed: <label>`. Picking the current value SHALL send nothing.

#### Scenario: Restrict to members since joining
- **WHEN** the history visibility of `!r:s` is `shared` and the user picks `Members, since they joined`
- **THEN** `PUT /rooms/!r:s/state/m.room.history_visibility/` is sent with `{"history_visibility": "joined"}` and `History visibility changed: Members, since they joined` is shown

#### Scenario: Prompt explains future messages
- **WHEN** the history visibility is `shared` and the user runs set history visibility
- **THEN** the prompt is `Earlier messages keep their visibility. Who can read messages sent from now on? (default Members, all history): `

#### Scenario: Current value outside the four choices
- **WHEN** the history visibility is `org.example.custom` and the user runs set history visibility
- **THEN** the prompt has no default and the four labels are offered

### Requirement: History visibility choices keep their order
The completion table of set history visibility SHALL keep the labels in the order of the History visibility choices (`display-sort-function` and `cycle-sort-function` `identity`), so completion UIs do not sort them.

#### Scenario: Choices keep their order
- **WHEN** the user runs set history visibility
- **THEN** the completion UI offers `Anyone, even without joining`, `Members, all history`, `Members, since they were invited`, `Members, since they joined` in this order

### Requirement: Unchanged history visibility reported
When the answer is the current value, or empty with no default, set history visibility SHALL send nothing and show `History visibility unchanged: <label of the current value>`.

#### Scenario: Default is the current value
- **WHEN** the history visibility is `invited` and the user accepts the default with RET
- **THEN** nothing is sent and `History visibility unchanged: Members, since they were invited` is shown

#### Scenario: Picking the current value
- **WHEN** the history visibility is `joined` and the user picks `Members, since they joined`
- **THEN** nothing is sent and `History visibility unchanged: Members, since they joined` is shown

#### Scenario: Empty answer without a default
- **WHEN** the history visibility is `org.example.custom` and the user answers with an empty string
- **THEN** nothing is sent and `History visibility unchanged: org.example.custom` is shown

### Requirement: History visibility permission refused before prompting
Set history visibility SHALL first check that the user may send `m.room.history_visibility` (its `events` level, else `state_default`). When not, it SHALL show `You need power level <n> to change the history visibility in <room>` before any fetch, prompt or request. A failed `PUT` SHALL follow the forbidden responses rule with the action `change the history visibility`.

#### Scenario: Level too low
- **WHEN** `m.room.history_visibility` requires level 100 and the user has level 50 in `Dev`
- **THEN** `You need power level 100 to change the history visibility in Dev` is shown and nothing is asked

#### Scenario: Server refuses the change
- **WHEN** the `PUT` fails with `M_FORBIDDEN` and `Insufficient power level`
- **THEN** `Not allowed to change the history visibility in Dev: Insufficient power level` is shown as an error

### Requirement: Unknown history visibility fetched before prompting
When the room's history visibility is unknown, set history visibility SHALL fetch `GET /rooms/<r>/state/m.room.history_visibility/` before the prompt, record the result as the room's value and prompt from the command loop once it arrives. A `404` SHALL count as `shared`. Any other error SHALL show `Failed to read the history visibility: <error>` (or the forbidden wording) and prompt nothing.

#### Scenario: Fetched before the prompt
- **WHEN** the history visibility of `!r:s` is unknown, the user runs set history visibility and the fetch returns `{"history_visibility": "invited"}`
- **THEN** the room's history visibility is `invited` and the prompt's default is `Members, since they were invited`

#### Scenario: No event on the server
- **WHEN** the fetch answers `404`
- **THEN** the room's history visibility is `shared` and the prompt's default is `Members, all history`

#### Scenario: Fetch fails
- **WHEN** the fetch fails with a network error
- **THEN** `Failed to read the history visibility: <error>` is shown and nothing is asked

### Requirement: New history visibility shown at once
After the server accepts a new history visibility, the client SHALL set the room's history visibility to it and re-render the room's open room info buffer, without waiting for the sync.

#### Scenario: Room info after the change
- **WHEN** the room info buffer of `Dev` is open and changing its history visibility to `joined` succeeds
- **THEN** the buffer shows `History: Members, since they joined [H] change`

### Requirement: Local addresses fetch
The client SHALL be able to fetch the local addresses of a joined room with `GET /rooms/<r>/aliases` and record them, sorted. Errors SHALL leave them as they were, silently.

#### Scenario: Fetched local addresses
- **WHEN** the fetch of the local addresses of `Dev` answers `{"aliases":["#dev:s","#a:s"]}`
- **THEN** the room's local addresses are `#a:s` and `#dev:s`

### Requirement: Published addresses fetch
The client SHALL be able to fetch a joined room's `m.room.canonical_alias` with `GET /rooms/<r>/state/m.room.canonical_alias/` and apply it like the sync event, without a timeline message. A `404` SHALL record no main address and no alternatives. Other errors SHALL leave the published addresses as they were.

#### Scenario: Room without canonical alias event
- **WHEN** the fetch of the published addresses of `Dev` answers `404`
- **THEN** `Dev` has no main address and no alternative addresses

### Requirement: Directory visibility fetch
The client SHALL be able to fetch whether a joined room is in the room directory of the user's server with `GET /directory/list/room/<r>` and record its `visibility`. Errors SHALL leave it as it was, silently.

#### Scenario: Room in the directory
- **WHEN** the directory visibility fetch of `Dev` answers `{"visibility":"public"}`
- **THEN** `Dev` is recorded as published in the room directory

### Requirement: Add a local address
Adding an address SHALL read a localpart with the prompt `New address: #` (a leading `#` dropped; blank, `:` or whitespace asked again), then send `PUT /directory/room/#<localpart>:<server>` with `{"room_id":"<r>"}`, `<server>` being the user's server. It needs no power level.

#### Scenario: Add an address
- **WHEN** the user adds the address `dev` to `!r:s`, their server being `s`
- **THEN** `PUT /directory/room/#dev:s` is sent with `{"room_id":"!r:s"}`

#### Scenario: Leading hash
- **WHEN** the user answers `#dev` to `New address: #`
- **THEN** the address `#dev:<server>` is created

#### Scenario: Invalid localpart
- **WHEN** the user answers `dev team`
- **THEN** the localpart is asked again and nothing is sent

### Requirement: Add address result
On success the address SHALL be added to the room's local addresses when they are known, and the local addresses SHALL be fetched when they are unknown; the room info buffer SHALL be re-rendered and `Added <alias>` shown. A `409` answer SHALL show `<alias> is already taken`; other errors SHALL follow Forbidden responses with the action `add the address <alias>`.

#### Scenario: Address taken
- **WHEN** creating `#dev:s` answers `409`
- **THEN** `#dev:s is already taken` is shown as an error

#### Scenario: Unknown local addresses after adding
- **WHEN** the user adds `#dev:s` to `Dev`, whose local addresses are unknown
- **THEN** the local addresses are fetched and the room info buffer shows them, `#dev:s` included

### Requirement: Offer to publish a new address
After an address is added, when the user may send `m.room.canonical_alias`, the client SHALL fetch the current published addresses as before setting them, then ask, from the command loop, `Make <alias> the main address of <room>? ` when they have no main address, and otherwise `Publish <alias> as an alternative address of <room>? `. Yes SHALL send them with the new main address, or with the new address appended to the alternatives.

#### Scenario: First address becomes main
- **WHEN** the user adds `#dev:s` to `Dev`, which has no main address, may send `m.room.canonical_alias`, and answers yes
- **THEN** `m.room.canonical_alias` is sent with `alias` `#dev:s`

#### Scenario: No permission to publish
- **WHEN** the user adds an address to a room where they may not send `m.room.canonical_alias`
- **THEN** no publishing question is asked

### Requirement: Publishing question from fetched addresses
The publishing question after adding an address SHALL be chosen from the freshly fetched published addresses, never from the recorded ones (unknown or stale), so that an existing main address is never replaced.

#### Scenario: Stale record without a main address
- **WHEN** the user adds `#dev:s` to `Dev`, recorded without a main address (or with unknown published addresses), but the fetch answers `{"alias":"#main:s"}`, and the user answers yes
- **THEN** `Publish #dev:s as an alternative address of Dev? ` is asked and `m.room.canonical_alias` is sent with `alias` `#main:s` and `alt_aliases` `["#dev:s"]`

### Requirement: Remove a local address
Removing an address SHALL take the address at point, else read one of the room's local addresses with `completing-read` (fetched first when unknown; `<room> has no local addresses` when there are none). It SHALL confirm with `Remove the address <alias>? ` and send `DELETE /directory/room/<alias>`.

#### Scenario: Remove the address at point
- **WHEN** the user removes `#old:s` from its line and confirms
- **THEN** `DELETE /directory/room/#old:s` is sent

#### Scenario: Declined
- **WHEN** the user answers no to `Remove the address #old:s? `
- **THEN** nothing is sent

### Requirement: Remove address result
On success the address SHALL leave the room's local addresses, the buffer re-render and `Removed <alias>` show. Errors SHALL follow Forbidden responses with the action `remove the address <alias>`; the server decides who may remove it.

#### Scenario: Someone else's address
- **WHEN** deleting `#x:s` fails with `M_FORBIDDEN` and `You don't have permission`
- **THEN** `Not allowed to remove the address #x:s in Dev: You don't have permission` is shown

### Requirement: Removed address unpublished
After an address is removed, the client SHALL fetch `m.room.canonical_alias` and, when it still publishes the address and the user may send that event, send it again without the address.

#### Scenario: Removed main address
- **WHEN** the user removes `#dev:s`, the room's main address, the server leaves it in `m.room.canonical_alias`, and the user may send that event
- **THEN** `m.room.canonical_alias` is sent without `alias`

### Requirement: Published addresses permission
Before prompting to set the main address or the alternatives, the client SHALL check that the user may send `m.room.canonical_alias` (see `room-permissions`), and otherwise show `You need power level <n> to change the published addresses in <room>` and send nothing.

#### Scenario: Regular member
- **WHEN** a user at level 0 in a room with default power levels sets the main address
- **THEN** `You need power level 50 to change the published addresses in <room>` is shown and nothing is fetched

### Requirement: Published addresses fetched before prompting
Before prompting to set the main address or the alternatives, the client SHALL fetch the current `m.room.canonical_alias` and the local addresses, and prompt from the command loop. When the canonical alias fetch fails other than with `404`, it SHALL show `Failed to fetch the addresses of <room>: <error>` and stop.

#### Scenario: Stale published addresses
- **WHEN** the room's recorded main address is `#old:s` but the fetch answers `{"alias":"#new:s"}`
- **THEN** the prompt's default is `#new:s`

### Requirement: Set the main address
The main address SHALL be read with `completing-read` (`Main address of <room>: `) over the local and published addresses, plus `No main address` when one is set, any typed address accepted, the current main address being the default. The address at point SHALL be used without a prompt when the command is run for it.

#### Scenario: Choose the main address
- **WHEN** `Dev` has local addresses `#a:s` and `#dev:s` and main address `#dev:s`
- **THEN** the prompt offers `#a:s`, `#dev:s` and `No main address`, `#dev:s` being the default

#### Scenario: Typed address
- **WHEN** the user types `#dev:other` at the prompt
- **THEN** it is accepted as the main address

#### Scenario: Not an address
- **WHEN** the user types `dev`
- **THEN** `Not a room address: dev` is shown and nothing is sent

### Requirement: Main address request
Setting the main address SHALL send `m.room.canonical_alias` with the chosen `alias` (left out for `No main address`) and the current alternatives, minus the chosen address. An unchanged answer SHALL show `Main address of <room> is unchanged` and send nothing.

#### Scenario: Alternative made main
- **WHEN** `Dev` has main `#a:s` and alternative `#b:s` and the user picks `#b:s`
- **THEN** `{"alias":"#b:s","alt_aliases":[]}` is sent

#### Scenario: Clear the main address
- **WHEN** the user picks `No main address` in a room whose alternatives are `#b:s`
- **THEN** `{"alt_aliases":["#b:s"]}` is sent

### Requirement: Set the alternative addresses
The alternatives SHALL be read with `completing-read-multiple` (`Alternative addresses of <room>: `) over the local and published addresses other than the main address, any typed address accepted, starting with the current alternatives. An empty answer SHALL remove all alternatives.

#### Scenario: Add an alternative
- **WHEN** `Dev` has main `#dev:s`, alternative `#d:s` and local `#x:s`, and the user answers `#d:s,#x:s`
- **THEN** `{"alias":"#dev:s","alt_aliases":["#d:s","#x:s"]}` is sent

#### Scenario: Unchanged alternatives
- **WHEN** the user answers with the current alternatives in another order
- **THEN** `Alternative addresses of <room> are unchanged` is shown and nothing is sent

### Requirement: Publish or unpublish one address
The client SHALL be able to publish one address as an alternative, or unpublish it (dropping it as main or alternative), sending `m.room.canonical_alias` with the rest unchanged, after the permission check and fetch of the published addresses.

#### Scenario: Unpublish the main address
- **WHEN** the user unpublishes `#dev:s`, the main address of a room with alternative `#d:s`
- **THEN** `{"alt_aliases":["#d:s"]}` is sent

### Requirement: Published addresses result
On success the room's published addresses SHALL be updated at once, the room info buffer re-rendered, and `Changed the published addresses of <room>` shown. Errors SHALL follow Forbidden responses with the action `change the published addresses`.

#### Scenario: Address of another room
- **WHEN** the request fails with `M_BAD_ALIAS` and `Room alias #x:s does not point to the room`
- **THEN** `Failed to change the published addresses: Room alias #x:s does not point to the room` is shown

### Requirement: Toggle the room directory
Toggling the room directory SHALL fetch the room's directory visibility, then ask, from the command loop, `Publish <room> in the room directory of <server>? ` when it is not published, or `Remove <room> from the room directory of <server>? ` when it is, and on yes send `PUT /directory/list/room/<r>` with `{"visibility":"public"}` or `{"visibility":"private"}`. A failed fetch SHALL show `Failed to fetch the directory visibility of <room>: <error>`.

#### Scenario: Publish a room
- **WHEN** `Dev` is not in the directory of `s` and the user toggles it and answers yes
- **THEN** `PUT /directory/list/room/!r:s` is sent with `{"visibility":"public"}`

#### Scenario: Remove a room
- **WHEN** `Dev` is in the directory and the user toggles it and answers yes
- **THEN** `{"visibility":"private"}` is sent

### Requirement: Publishing a room that is not public
When the room's join rule is known and is not `public`, the publish question SHALL read `<room> is not public. Publish it in the room directory of <server> anyway? `.

#### Scenario: Invite-only room
- **WHEN** `Dev` is invite only and the user toggles it into the directory
- **THEN** `Dev is not public. Publish it in the room directory of s anyway? ` is asked

### Requirement: Room directory toggle result
On success the room's directory visibility SHALL be updated, the room info buffer re-rendered, and `Published <room> in the room directory` or `Removed <room> from the room directory` shown. Errors SHALL follow Forbidden responses with the action `publish the room in the room directory` or `remove the room from the room directory`; the server decides who may.

#### Scenario: Server refuses
- **WHEN** publishing fails with `M_FORBIDDEN`
- **THEN** `Not allowed to publish the room in the room directory in Dev: <message>` is shown

### Requirement: Address commands need a joined room
The address and directory commands SHALL show `Only available in joined rooms` for a room that is not joined, and send nothing.

#### Scenario: Invite
- **WHEN** the user adds an address to a room they are invited to
- **THEN** `Only available in joined rooms` is shown

### Requirement: Guest access choices
Each guest access SHALL have a label, used in the room info buffer, the prompt and the messages: `can_join` is `Allowed` and `forbidden` is `Forbidden`. Any other value SHALL be shown as the value itself, and an unknown guest access as `Unknown`.

#### Scenario: Label of can_join
- **WHEN** the guest access of a room is `can_join`
- **THEN** its label is `Allowed`

#### Scenario: Label of another guest access value
- **WHEN** the guest access of a room is `org.example.custom`
- **THEN** its label is `org.example.custom`

### Requirement: Change the guest access
Set guest access SHALL read `Allowed` or `Forbidden`, in this order, with `completing-read`, a match required and the current value's label as the default. Picking the other label SHALL `PUT /rooms/<r>/state/m.room.guest_access/` with `{guest_access}`, and success SHALL show `Guest access changed: <label>`.

#### Scenario: Allow guests
- **WHEN** the guest access of `!r:s` is `forbidden` and the user picks `Allowed`
- **THEN** `PUT /rooms/!r:s/state/m.room.guest_access/` is sent with `{"guest_access": "can_join"}` and `Guest access changed: Allowed` is shown

#### Scenario: Forbid guests
- **WHEN** the guest access of `!r:s` is `can_join` and the user picks `Forbidden`
- **THEN** `{"guest_access": "forbidden"}` is sent and `Guest access changed: Forbidden` is shown

#### Scenario: Guest access choices keep their order
- **WHEN** the user runs set guest access
- **THEN** the completion UI offers `Allowed`, `Forbidden` in this order

### Requirement: Guest access prompt explains the join rule
The prompt of set guest access SHALL be `Guests can join without an invite only while the room is public (now: <access>). Guest access (default <label>): ` when the room's join rules are known, `<access>` being the short join rule label, and `Guests can join without an invite only while the room is public. Guest access (default <label>): ` while they are unknown. With no default the `(default <label>)` part SHALL be left out.

#### Scenario: Prompt of an invite-only room
- **WHEN** the room's join rule is `invite`, its guest access is `forbidden` and the user runs set guest access
- **THEN** the prompt is `Guests can join without an invite only while the room is public (now: Invite only). Guest access (default Forbidden): `

#### Scenario: Prompt with unknown join rules
- **WHEN** the room's join rules are unknown, its guest access is `can_join` and the user runs set guest access
- **THEN** the prompt is `Guests can join without an invite only while the room is public. Guest access (default Allowed): `

#### Scenario: Current guest access outside the two choices
- **WHEN** the guest access is `org.example.custom`, the join rule is `public` and the user runs set guest access
- **THEN** the prompt is `Guests can join without an invite only while the room is public (now: Public). Guest access: ` and both labels are offered

### Requirement: Short join rule label in the guest access prompt
The join rule named in the guest access prompt SHALL be a short label with no parentheses and no list of spaces: `Public` for `public`, `Invite only` for `invite`, `Ask to join` for `knock`, `Space members` for `restricted`, `Space members or ask to join` for `knock_restricted`, and any other rule as it is.

#### Scenario: Prompt of a space-restricted room
- **WHEN** the room's join rule is `restricted` with allowed spaces, its guest access is `forbidden` and the user runs set guest access
- **THEN** the prompt is `Guests can join without an invite only while the room is public (now: Space members). Guest access (default Forbidden): `

### Requirement: Unchanged guest access reported
When the answer is the current value, or empty with no default, set guest access SHALL send nothing and show `Guest access unchanged: <label of the current value>`.

#### Scenario: Guest access default accepted
- **WHEN** the guest access is `forbidden` and the user accepts the default with RET
- **THEN** nothing is sent and `Guest access unchanged: Forbidden` is shown

#### Scenario: Empty guest access answer without a default
- **WHEN** the guest access is `org.example.custom` and the user answers with an empty string
- **THEN** nothing is sent and `Guest access unchanged: org.example.custom` is shown

### Requirement: Guest access permission refused before prompting
Set guest access SHALL first check that the user may send `m.room.guest_access` (its `events` level, else `state_default`). When not, it SHALL show `You need power level <n> to change guest access in <room>` before any fetch, prompt or request. A failed `PUT` SHALL follow the forbidden responses rule with the action `change guest access`.

#### Scenario: Guest access level too low
- **WHEN** `m.room.guest_access` has no `events` entry, `state_default` is 50 and the user has level 0 in `Dev`
- **THEN** `You need power level 50 to change guest access in Dev` is shown and nothing is asked or sent

#### Scenario: Server refuses the guest access change
- **WHEN** the `PUT` fails with `M_FORBIDDEN` and `Insufficient power level`
- **THEN** `Not allowed to change guest access in Dev: Insufficient power level` is shown as an error

### Requirement: Unknown guest access fetched before prompting
When the room's guest access is unknown, set guest access SHALL fetch `GET /rooms/<r>/state/m.room.guest_access/` before the prompt, record the result as the room's value and prompt from the command loop once it arrives. A `404` SHALL count as `forbidden`. Any other error SHALL show `Failed to read guest access: <error>` (or the forbidden wording) and prompt nothing.

#### Scenario: Guest access fetched before the prompt
- **WHEN** the guest access of `!r:s` is unknown, the user runs set guest access and the fetch returns `{"guest_access": "can_join"}`
- **THEN** the room's guest access is `can_join` and the prompt's default is `Allowed`

#### Scenario: No guest access event before the prompt
- **WHEN** the fetch answers `404`
- **THEN** the room's guest access is `forbidden` and the prompt's default is `Forbidden`

#### Scenario: Guest access fetch fails
- **WHEN** the fetch fails with a network error
- **THEN** `Failed to read guest access: <error>` is shown and nothing is asked

### Requirement: New guest access shown at once
After the server accepts a new guest access, the client SHALL set the room's guest access to it, save the room in the cache and re-render the room's open room info buffer, without waiting for the sync.

#### Scenario: Room info after the guest access change
- **WHEN** the room info buffer of `Dev` is open and changing its guest access to `can_join` succeeds
- **THEN** the buffer shows `Guests: Allowed [G] change`

### Requirement: Room permissions list
The client SHALL offer these permissions, in this order, each editing one power-levels key: `Default level for members`, `Send messages`, `Invite users`, `Kick users`, `Ban users`, `Remove others' messages`, `Notify everyone (@room)`, `Change the name`, `Change the topic`, `Change the avatar`, `Change who can join`, `Change history visibility`, `Change guest access`, `Change addresses`, `Change other settings` and `Change permissions`.

#### Scenario: Keys of the moderation permissions
- **WHEN** the permissions are listed
- **THEN** `Default level for members` edits `users_default`, `Invite users` `invite`, `Kick users` `kick`, `Ban users` `ban`, `Remove others' messages` `redact`, `Notify everyone (@room)` `notifications.room` and `Change other settings` `state_default`

#### Scenario: Keys of the state permissions
- **WHEN** the permissions are listed
- **THEN** `Change the name`, `Change the topic`, `Change the avatar`, `Change who can join`, `Change history visibility`, `Change guest access`, `Change addresses` and `Change permissions` edit the `events` entry of `m.room.name`, `m.room.topic`, `m.room.avatar`, `m.room.join_rules`, `m.room.history_visibility`, `m.room.guest_access`, `m.room.canonical_alias` and `m.room.power_levels`

### Requirement: Send messages permission key
`Send messages` SHALL edit the `events` entry of `m.room.message` when the power-levels content has one, and `events_default` otherwise. Its current level SHALL be the level needed to send `m.room.message` (see Send permission rule).

#### Scenario: Without a message entry
- **WHEN** the content is `{"events_default": 0}` and the user sets `Send messages` to 50
- **THEN** the content sent has `events_default` 50 and no `events` entry for `m.room.message`

#### Scenario: With a message entry
- **WHEN** the content is `{"events_default": 0, "events": {"m.room.message": 10}}` and the user sets `Send messages` to 50
- **THEN** the content sent has `events["m.room.message"]` 50 and `events_default` 0

### Requirement: Current level of a permission
The current level of a permission SHALL be its key's value, else the Matrix default: `users_default` 0, `events_default` 0, `invite` 0, `kick`, `ban`, `redact`, `notifications.room` and `state_default` 50. A permission on an `events` entry the content lacks SHALL have the `state_default` level.

#### Scenario: State permission without an entry
- **WHEN** the content is `{"state_default": 75}`
- **THEN** the current level of `Change the topic` is 75

#### Scenario: Empty content
- **WHEN** the content is `{}`
- **THEN** the current level of `Kick users` is 50 and of `Invite users` 0

### Requirement: Required level labels
A required level SHALL be shown as `Admin (100)` for 100, `Moderator (50)` for 50, `Default (<n>)` when it equals `users_default` (or 0 when absent), and `Custom (<n>)` otherwise.

#### Scenario: Default level
- **WHEN** `users_default` is 0 and `Send messages` requires 0
- **THEN** its level is shown as `Default (0)`

#### Scenario: Custom level
- **WHEN** `Kick users` requires 75
- **THEN** its level is shown as `Custom (75)`

### Requirement: Change a required level
Changing a permission SHALL read the new level with `completing-read` (`Required level for <permission> (default <current label>): `) offering `Admin (100)`, `Moderator (50)`, `Default (<d>)` and `Custom...`, `<d>` being `users_default` or 0. The default SHALL be the choice whose level is the current one, else `Custom...`. `Custom...` SHALL read an integer with `Level: `, the current level as default.

#### Scenario: Make kicking an admin action
- **WHEN** the user changes `Kick users` and picks `Admin (100)`
- **THEN** the power levels are sent with `kick` 100

#### Scenario: Current value as default
- **WHEN** the user changes `Ban users`, which requires 50, and presses `RET` at once
- **THEN** `Moderator (50)` is chosen and nothing is sent

#### Scenario: Custom level
- **WHEN** the user picks `Custom...` and enters 25 for `Remove others' messages`
- **THEN** the power levels are sent with `redact` 25

### Requirement: Choose the permission to change
Changing a permission without a permission given SHALL read it with `completing-read` (`Change permission: `), the candidates being the permissions in list order, each annotated with its current level label.

#### Scenario: Pick a permission
- **WHEN** the user runs the permission command from the room menu and picks `Invite users`
- **THEN** the level prompt for `Invite users` opens

### Requirement: Required level refused before prompting
Before any prompt or request, changing a permission or toggling read-only SHALL check that the user may send `m.room.power_levels`, and otherwise show `You need power level <n> to change permissions in <room>` and send nothing.

#### Scenario: Regular member
- **WHEN** the user at level 0 in `Dev`, where `m.room.power_levels` requires 100, presses `!`
- **THEN** `You need power level 100 to change permissions in Dev` is shown and no request is sent

### Requirement: Required level request keeps the other content
Changing a permission SHALL first `GET /rooms/<r>/state/m.room.power_levels/`, check the Required level change rule against that content, set only the permission's key and `PUT` the content back with every other key unchanged. A `404` SHALL show `<room> has no power levels to change` and send nothing.

#### Scenario: Other keys are kept
- **WHEN** the fetched content is `{"ban": 75, "users": {"@me:s": 100}, "events": {"m.room.name": 50}}` and the user sets `Notify everyone (@room)` to 100
- **THEN** the content sent is `{"ban": 75, "users": {"@me:s": 100}, "events": {"m.room.name": 50}, "notifications": {"room": 100}}`

#### Scenario: New events entry
- **WHEN** the fetched content has no `events` entry for `m.room.avatar` and the user sets `Change the avatar` to 100
- **THEN** the content sent has `events["m.room.avatar"]` 100 and its other `events` entries unchanged

### Requirement: Required level result
On success the room's power levels SHALL be updated at once, its room info buffer re-rendered, and `<permission> now needs <label> in <room>` shown. Errors SHALL be shown as Forbidden responses with the action `change permissions`.

#### Scenario: Success
- **WHEN** setting `Invite users` to 50 in `Dev` succeeds
- **THEN** `Invite users now needs Moderator (50) in Dev` is shown and the room info buffer shows `Invite users: Moderator (50)`

#### Scenario: Server refuses
- **WHEN** the request fails with `M_FORBIDDEN` and `Not allowed`
- **THEN** `Not allowed to change permissions in Dev: Not allowed` is shown as an error

### Requirement: Unchanged required level
A level equal to the current one SHALL show `<permission> already needs <label>` and send nothing.

#### Scenario: Same level
- **WHEN** `Kick users` requires 50 and the user picks `Moderator (50)`
- **THEN** `Kick users already needs Moderator (50)` is shown and nothing is sent

### Requirement: Required level limits
A level the Required level change rule refuses SHALL show its refusal message and send nothing. A permission whose current level is above the user's own SHALL be refused before the level prompt.

#### Scenario: Choice above own level
- **WHEN** the user at level 50 picks `Admin (100)` for `Invite users`
- **THEN** `You cannot set a level above your own (50)` is shown and nothing is sent

#### Scenario: Current level above own
- **WHEN** the user at level 50 changes `Change permissions`, which requires 100
- **THEN** `You cannot change a level above your own (50)` is shown and no level is asked

### Requirement: Lowering the permissions level warning
Before a change that lowers the effective level of `Change permissions` (its `events` entry, else `state_default`), the client SHALL ask with `yes-or-no-p` `Let members at level <n> change every permission in <room>? `; before one that makes `users_default` (or 0) newly reach that level, it SHALL ask `Let every member change every permission in <room>? ` instead. Answering no SHALL send nothing. Other changes SHALL not ask.

#### Scenario: Answer no
- **WHEN** the user lowers `Change permissions` from 100 to 50 in `Dev` and answers `no`
- **THEN** nothing is sent

#### Scenario: Raising
- **WHEN** the user at level 100 raises `Change permissions` from 50 to 100
- **THEN** no question is asked and the power levels are sent

#### Scenario: Lowering state_default without a permissions entry
- **WHEN** the content has `state_default` 100 and no `events` entry for `m.room.power_levels`, and the user lowers `Change other settings` to 50 in `Dev`
- **THEN** `Let members at level 50 change every permission in Dev? ` is asked

#### Scenario: Lowering state_default with a permissions entry
- **WHEN** the content has `state_default` 100 and `events["m.room.power_levels"]` 100, and the user lowers `Change other settings` to 50
- **THEN** no question is asked and the power levels are sent

#### Scenario: Default level reaches the permissions level
- **WHEN** `Change permissions` requires 50, `users_default` is 0, and the user sets `Default level for members` to 50 in `Dev`
- **THEN** `Let every member change every permission in Dev? ` is asked

### Requirement: Toggle read-only
Toggling read-only SHALL set `Send messages` to 50 when its level is at most `users_default` (or 0), and back to `users_default` (or 0) otherwise. The toggle uses the request, limits and result of changing a required level, and no level prompt. On success it SHALL show `<room> is now read-only: only moderators can send messages` or `Everyone can send messages in <room> again`.

#### Scenario: Make a room read-only
- **WHEN** `Send messages` requires 0, `users_default` is 0, and the user at level 100 toggles read-only in `News`
- **THEN** the content sent has `events_default` 50 and `News is now read-only: only moderators can send messages` is shown

#### Scenario: Leave read-only
- **WHEN** `Send messages` requires 50 and `users_default` is 0
- **THEN** toggling read-only sends `Send messages` 0 and shows `Everyone can send messages in News again`

#### Scenario: Moderator below the read-only level
- **WHEN** `Send messages` requires 100 and the user has level 50
- **THEN** toggling read-only shows `You cannot change a level above your own (50)` and sends nothing

### Requirement: Read-only with moderator members
When `Send messages` requires at most `users_default` and `users_default` is 50 or more, toggling read-only SHALL show `Members already have moderator level in <room>` and send nothing, since setting 50 would restrict nobody.

#### Scenario: Members already moderators
- **WHEN** `Send messages` requires 0 and `users_default` is 50 in `News`
- **THEN** toggling read-only shows `Members already have moderator level in News` and sends nothing

### Requirement: New power level shown at once
After the server accepts a member's new power level, the client SHALL update the room's power levels and re-render its open room info buffer, without waiting for the sync.

#### Scenario: Room info shows the new role
- **WHEN** the room info buffer of `Dev` is open, its members expanded, and setting `@b:s` (`Bob`) from 0 to 50 succeeds
- **THEN** the room info buffer shows `  - Bob (@b:s) [Mod]`

### Requirement: Report requests
Reporting SHALL send `POST /rooms/<r>/report/<event>` for a message, `POST /rooms/<r>/report` for a room and `POST /users/<user>/report` for a user, each path segment percent-encoded. The body SHALL be `{"reason": <reason>}`, the reason sent as typed, without markdown conversion. An event report with an empty reason SHALL be sent as `{}`. The deprecated `score` field SHALL never be sent.

#### Scenario: Event report with a reason
- **WHEN** the user reports the event `$e:s` in `!r:s` with the reason `spam`
- **THEN** `POST /rooms/%21r%3As/report/%24e%3As` is sent with `{"reason": "spam"}`

#### Scenario: Event report without a reason
- **WHEN** the user reports the event `$e:s` in `!r:s` and leaves the reason empty
- **THEN** the body is `{}`, with no `reason` key

#### Scenario: User report path
- **WHEN** the user reports `@b:s` with the reason `harassment`
- **THEN** `POST /users/%40b%3As/report` is sent with `{"reason": "harassment"}`

#### Scenario: Reason with markup
- **WHEN** the user reports a room with the reason `**spam** links`
- **THEN** the reason sent is `**spam** links`

### Requirement: Report a room
Reporting a room SHALL ask `Report <room> to your homeserver admins? ` with `y-or-n-p`, then read `Reason for reporting <room>: `, then send the room report. Answering no or quitting a prompt SHALL send nothing. It is reached from the room command menu's report menu.

#### Scenario: Report a room
- **WHEN** the user reports `Dev`, answers `y` and enters `spam room`
- **THEN** `POST /rooms/<r>/report` is sent with `{"reason": "spam room"}`

#### Scenario: Decline
- **WHEN** the user reports `Dev` and answers `n`
- **THEN** no reason is asked and no request is sent

### Requirement: Report a user
Reporting a user SHALL ask `Report <member> to your homeserver admins? ` with `y-or-n-p`, then read `Reason for reporting <member>: `, then send the user report. From the room buffer the target SHALL be the sender of the message under the cursor; with a prefix argument, or without a message there, a member of the room is read with `completing-read` (`Report member: `), other than the user.

#### Scenario: Report the sender at point
- **WHEN** the user runs the user report on a message from `@b:s`, whose name in `Dev` is `Bob`, and answers `y` and enters `abuse`
- **THEN** the question was `Report Bob (@b:s) to your homeserver admins? ` and a user report for `@b:s` is sent with `{"reason": "abuse"}`

#### Scenario: Prefix argument
- **WHEN** the user runs the user report with `C-u` on a message from `@b:s`
- **THEN** a member is read with `completing-read` instead of using `@b:s`

#### Scenario: No message under the cursor
- **WHEN** the user runs the user report on a date separator line
- **THEN** a member is read with `completing-read` and the report targets the chosen member

### Requirement: Own account is not reported
Reporting a user SHALL refuse the user's own id with `You cannot report yourself`, before any question, and send nothing.

#### Scenario: Report own message's sender
- **WHEN** the user runs the user report on their own message
- **THEN** `You cannot report yourself` is shown and nothing is asked

### Requirement: Room and user reports need a reason
Reporting a room or a user SHALL keep reading the reason until it is not blank, prompting `A reason is required. Reason for reporting <target>: ` after a blank answer. `C-g` SHALL cancel and send nothing.

#### Scenario: Blank reason
- **WHEN** the user reports `Dev`, answers `y`, enters spaces only, then `spam`
- **THEN** the reason was asked twice, the second time with `A reason is required. `, and the report is sent with `spam`

#### Scenario: Quit after a blank reason
- **WHEN** the user reports `@b:s`, answers `y`, enters an empty reason, then presses `C-g`
- **THEN** no request is sent

### Requirement: Report result
On success a report SHALL show `Reported <what> to your homeserver admins`, where `<what>` is `the message`, the room name or the member, and claim nothing more, since a server may accept a report it ignores. Other errors SHALL show `Failed to report <what>: <error>`.

#### Scenario: Message report sent
- **WHEN** an event report succeeds
- **THEN** `Reported the message to your homeserver admins` is shown

#### Scenario: User report sent
- **WHEN** the report of `Bob (@b:s)` succeeds
- **THEN** `Reported Bob (@b:s) to your homeserver admins` is shown

#### Scenario: Rate limited
- **WHEN** the report of `Dev` fails with `M_LIMIT_EXCEEDED` and `Too many requests`
- **THEN** `Failed to report Dev: Too many requests` is shown as an error

### Requirement: Unsupported report endpoints
When a room or user report fails with `M_UNRECOGNIZED`, or with a 404 or 405 status without an error code, it SHALL show `Your homeserver does not support reporting rooms` or `Your homeserver does not support reporting users`. The supported endpoints are not checked ahead of time.

#### Scenario: Old homeserver
- **WHEN** the report of `Dev` fails with status 404 and `M_UNRECOGNIZED`
- **THEN** `Your homeserver does not support reporting rooms` is shown as an error

#### Scenario: Bare 405
- **WHEN** the report of `@b:s` fails with status 405 and no error code
- **THEN** `Your homeserver does not support reporting users` is shown as an error

#### Scenario: Unknown user
- **WHEN** the report of `@b:s` fails with status 404 and `M_NOT_FOUND`
- **THEN** `Failed to report @b:s: <server message>` is shown, not the unsupported message

### Requirement: Message not found on report
When an event report fails with `M_NOT_FOUND`, it SHALL show `The server could not find this message`.

#### Scenario: Event the server cannot see
- **WHEN** an event report fails with status 404 and `M_NOT_FOUND`
- **THEN** `The server could not find this message` is shown as an error

### Requirement: Reporting needs no power level
Reporting a message, a room or a user SHALL not check any power level, but reporting a room or a user SHALL refuse with `Only available in joined rooms` when the room is not a joined room.

#### Scenario: Regular member reports
- **WHEN** the user at level 0 in a room where kick and ban need 50 reports `@b:s`
- **THEN** the report question is asked

#### Scenario: Room info of an invite
- **WHEN** the user picks `Report` for a member in the room info buffer of a room they are invited to
- **THEN** `Only available in joined rooms` is shown and no request is sent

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

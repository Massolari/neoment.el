# ignored-users Specification

## Purpose

Lets the user ignore and unignore other Matrix users through the `m.ignored_user_list` global account data, hiding what an ignored user sends in every room without needing any power level.

## Requirements

### Requirement: Ignored users list
The client SHALL keep the set of ignored user ids of the session, taken from the keys of `content.ignored_users` of the latest `m.ignored_user_list` known. Keys that are not user ids (`@localpart:server`) SHALL be skipped. Content whose `ignored_users` is missing or not an object SHALL count as an empty list.

#### Scenario: List from account data
- **WHEN** `m.ignored_user_list` arrives with `{"ignored_users": {"@b:s": {}, "@c:s": {}}}`
- **THEN** `@b:s` and `@c:s` are ignored

#### Scenario: Later event replaces the list
- **WHEN** `@b:s` and `@c:s` are ignored and `m.ignored_user_list` arrives with `{"ignored_users": {"@c:s": {}}}`
- **THEN** only `@c:s` is ignored

#### Scenario: Malformed content
- **WHEN** `m.ignored_user_list` arrives with `{"ignored_users": []}` or without `ignored_users`
- **THEN** nobody is ignored

#### Scenario: Key that is not a user id
- **WHEN** `ignored_users` has the keys `@b:s` and `bob`
- **THEN** only `@b:s` is ignored

### Requirement: Open buffers follow a list change
When the ignored set changes, from sync or from a command, every open room buffer, thread buffer, room info buffer and the room list SHALL re-render, so newly ignored users' content disappears and unignored users' content held locally comes back.

#### Scenario: Unignore shows held messages again
- **WHEN** a room buffer holds a message from `@b:s`, `@b:s` is ignored, then unignored
- **THEN** the message is hidden after the ignore and shown again after the unignore, without a new fetch

### Requirement: Ignored list survives a restart
The ignored set SHALL be saved with the session cache and restored with it. When a restored cache has a sync token but no saved ignored list (written by an older version), the client SHALL fetch `m.ignored_user_list` once with `GET /_matrix/client/v3/user/{userId}/account_data/m.ignored_user_list`, treating `M_NOT_FOUND` as an empty list, unless sync delivered the list first.

#### Scenario: Restart keeps the list
- **WHEN** `@b:s` is ignored, the session is saved and then restored
- **THEN** `@b:s` is ignored before the first sync answers

#### Scenario: Cache from an older version
- **WHEN** a cache with a sync token and no ignored list is restored
- **THEN** one `GET .../account_data/m.ignored_user_list` is sent, and its `ignored_users` become the ignored set

#### Scenario: Nothing ignored on the server
- **WHEN** that fetch answers 404 `M_NOT_FOUND`
- **THEN** the ignored set is empty and no error is shown

### Requirement: Ignored messages are hidden
Room and thread buffers SHALL leave out every timeline line whose sender is ignored, state lines included, also for messages held from before the ignore. The room list's last message preview SHALL use the newest message not sent by an ignored user. Their state events SHALL still apply to room state.

#### Scenario: Message hidden
- **WHEN** `@b:s` is ignored and the room holds messages from `@a:s` and `@b:s`
- **THEN** the room buffer shows only the message from `@a:s`

#### Scenario: Thread reply hidden
- **WHEN** `@b:s` is ignored and replied in a thread
- **THEN** the thread buffer leaves out that reply

#### Scenario: State still applies
- **WHEN** ignored `@b:s` renames the room to `New`
- **THEN** the room's name is `New` and no timeline line for the rename is shown

#### Scenario: Room list preview
- **WHEN** the newest message of a room is from ignored `@b:s` and the one before it is from `@a:s`
- **THEN** the room list previews the message from `@a:s`

### Requirement: Ignored reactions and receipts are hidden
Reaction bubbles SHALL count and list only reactions from users who are not ignored, and a bubble left with none SHALL not be shown. Read receipts of ignored users SHALL be left out of the `Read by` lines and the who-read list.

#### Scenario: Reaction from an ignored user
- **WHEN** `@a:s` and ignored `@b:s` both reacted 👍 to a message
- **THEN** the message shows a 👍 bubble without a count

#### Scenario: Receipt from an ignored user
- **WHEN** ignored `@b:s` has read the message at point and the user shows who read it
- **THEN** `@b:s` is not listed

### Requirement: Reply quotes of ignored messages
A reply whose quoted message was sent by an ignored user SHALL stay shown, but its quote SHALL read `Message from an ignored user` in place of the quoted sender and text.

#### Scenario: Reply to an ignored user
- **WHEN** `@a:s` replied to a message of ignored `@b:s`
- **THEN** the reply is shown and its quote reads `Message from an ignored user`

### Requirement: Going to an ignored user's message
Going to the replied message (`R`) SHALL, when the replied message's sender is ignored, show `The replied message is from an ignored user` and neither search nor load history. Going to a pinned message whose sender is ignored, from the pinned messages list or a pin notice, SHALL show `The pinned message is from an ignored user` and load nothing. In the pinned messages list such an entry SHALL read `TIME  Message from an ignored user`, without its sender or text.

#### Scenario: Replied message from an ignored user
- **WHEN** point is on a reply to a message of ignored `@b:s` and the user presses `R`
- **THEN** `The replied message is from an ignored user` is shown, no question is asked and no history is loaded

#### Scenario: Pinned message from an ignored user
- **WHEN** a pinned message was sent by ignored `@b:s` and the user chooses it
- **THEN** `The pinned message is from an ignored user` is shown and no history is loaded

#### Scenario: Pinned list entry hides the content
- **WHEN** a pinned message `secret` was sent by ignored `@b:s` and the user lists the pinned messages
- **THEN** its entry reads `TIME  Message from an ignored user` and shows neither `@b:s`'s name nor `secret`

### Requirement: Thread counts and typing leave out ignored users
A live thread reply from an ignored user SHALL NOT increase the thread's local reply count. The typing line SHALL leave out ignored users, and is not shown when only ignored users are typing.

#### Scenario: Ignored thread reply not counted
- **WHEN** a thread root shows 1 reply and ignored `@b:s` replies in the thread
- **THEN** the root still shows 1 reply

#### Scenario: Ignored user typing
- **WHEN** `@a:s` and ignored `@b:s` are typing
- **THEN** the typing line reads `Typing: ` followed by `@a:s`'s name only

### Requirement: No notifications from ignored users
A message from an ignored user SHALL NOT produce a desktop notification and SHALL NOT mark its room as having unread activity.

#### Scenario: New message from an ignored user
- **WHEN** ignored `@b:s` sends a message that would match a notifying push rule
- **THEN** no notification is shown and the room does not become unread because of it

### Requirement: Invites from ignored users are dropped
An invite whose inviter (the sender of the user's own `invite` membership) is ignored SHALL NOT be kept or shown. Invites already held, including invites loaded from the cache, SHALL be dropped when their inviter becomes ignored.

#### Scenario: Held invite dropped
- **WHEN** the user is invited to `!r:s` by `@b:s` and then ignores `@b:s`
- **THEN** `!r:s` is no longer an invited room and leaves the room list

#### Scenario: New invite from an ignored user
- **WHEN** `@b:s` is ignored and a sync carries an invite to `!r:s` sent by `@b:s`
- **THEN** `!r:s` is not an invited room

### Requirement: Ignore the sender at point
In a room or thread buffer, `h` SHALL ignore the sender of the message under the cursor; it is in the room menu. With a prefix argument, or without a message under the cursor, it SHALL read the user (see Read a user to ignore). No power level is needed.

#### Scenario: Ignore from point
- **WHEN** point is on a message from `@b:s` and the user presses `h` and confirms
- **THEN** `@b:s` is ignored

#### Scenario: Prefix argument reads the user
- **WHEN** point is on a message from `@b:s` and the user presses `C-u h`
- **THEN** a user is read with `completing-read`

### Requirement: Read a user to ignore
Reading a user to ignore SHALL use `completing-read` (`Ignore user: `), offering the room's joined members except the user and users already ignored, and accepting any typed id. A typed text that does not start with `@` or has no `:` SHALL show `Not a user id: <text>` and send nothing.

#### Scenario: Typed user id
- **WHEN** the user types `@z:other` at the prompt and confirms
- **THEN** `@z:other` is ignored though not a room member

#### Scenario: Invalid id
- **WHEN** the user types `bob` at the prompt
- **THEN** `Not a user id: bob` is shown and nothing is sent

### Requirement: Ignore confirmation
Before ignoring, the client SHALL ask with `yes-or-no-p` `Ignore <member>? Their messages and invites will be hidden in every room. `, naming the member as moderation prompts do. Declining SHALL send nothing.

#### Scenario: Declined
- **WHEN** the user answers `no` to the confirmation for `@b:s`
- **THEN** nothing is sent and `@b:s` is not ignored

### Requirement: Ignoring oneself or an ignored user is refused
Ignoring the user's own id SHALL show `You cannot ignore yourself` and send nothing. Ignoring a user already ignored SHALL show `<member> is already ignored` and send nothing.

#### Scenario: Own message at point
- **WHEN** point is on the user's own message and the user presses `h`
- **THEN** `You cannot ignore yourself` is shown and nothing is sent

### Requirement: Ignore a user from any buffer
`neoment-ignore-user` SHALL work from any buffer, with no room needed: it reads a typed user id with `completing-read` (`Ignore user: `, no candidates) and then behaves as the room command: the same id validation, the same refusals of the user's own id and of users already ignored, the same `yes-or-no-p` confirmation and the same write. Without a session it SHALL show `Not logged in`. It is in `neoment-menu` (`I`) and is the `ignore` subcommand of `neoment-command`.

#### Scenario: Ignore a typed user from anywhere
- **WHEN** the user runs `neoment-ignore-user` outside any room buffer, types `@z:other` and confirms
- **THEN** `@z:other` is ignored

#### Scenario: Self refused from anywhere
- **WHEN** the user runs `neoment-ignore-user` and types their own id
- **THEN** `You cannot ignore yourself` is shown and nothing is sent

### Requirement: Unignore a user
`neoment-unignore-user` SHALL work from any buffer: it reads one of the ignored users with `completing-read` (`Unignore user: `, requiring a match) and unignores them without confirmation. With nobody ignored it SHALL show `You are not ignoring anyone`. It is in the room menu, in `neoment-menu` and is the `unignore` subcommand of `neoment-command`.

#### Scenario: Unignore from the menu
- **WHEN** `@b:s` and `@c:s` are ignored and the user runs `neoment-unignore-user` and picks `@b:s`
- **THEN** only `@c:s` remains ignored

#### Scenario: Nobody ignored
- **WHEN** nobody is ignored and the user runs `neoment-unignore-user`
- **THEN** `You are not ignoring anyone` is shown

### Requirement: Unignore fetches an unknown list first
When the ignored users list is not known yet, `neoment-unignore-user` SHALL fetch it first and ask only once it is known. A failed fetch SHALL show `Failed to load the ignored users: <error>` and ask nothing.

#### Scenario: Unknown list fetched before asking
- **WHEN** the ignored users list is not known, the server's list holds `@b:s` and `@c:s`, and the user runs `neoment-unignore-user`
- **THEN** the list is fetched first and the prompt offers `@b:s` and `@c:s`

#### Scenario: Fetch error
- **WHEN** the ignored users list is not known and fetching it fails with `Boom`
- **THEN** `Failed to load the ignored users: Boom` is shown and nothing is asked

### Requirement: Ignore list writes
Each ignore or unignore SHALL send `PUT /_matrix/client/v3/user/{userId}/account_data/m.ignored_user_list` with the whole `ignored_users` object built from the ignored set as it stands when the command runs, with the user added or removed, each value `{}`. While such a request is in flight, another change SHALL show `An ignore change is still being sent` and send nothing.

#### Scenario: Ignore adds to the full list
- **WHEN** `@c:s` is ignored and the user ignores `@b:s`
- **THEN** the body is `{"ignored_users": {"@c:s": {}, "@b:s": {}}}`

#### Scenario: Unignore removes from the full list
- **WHEN** `@b:s` and `@c:s` are ignored and the user unignores `@b:s`
- **THEN** the body is `{"ignored_users": {"@c:s": {}}}`

### Requirement: Ignore list write results
The ignored set SHALL change only when the server accepts the write; then the client SHALL show `Ignored <member>` or `Unignored <member>`. On an error the set SHALL stay unchanged and `Failed to ignore <member>: <error>` or `Failed to unignore <member>: <error>` SHALL be shown.

#### Scenario: Server error
- **WHEN** the PUT to ignore `@b:s` fails with 500
- **THEN** `@b:s` is not ignored and `Failed to ignore @b:s: ...` is shown

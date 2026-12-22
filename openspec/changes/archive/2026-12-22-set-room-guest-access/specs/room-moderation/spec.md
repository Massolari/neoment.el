# Spec Delta

## ADDED Requirements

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

## MODIFIED Requirements

### Requirement: Moderation needs a joined room
The moderation and room settings commands, set history visibility and set guest access included, SHALL refuse with `Only available in joined rooms` when the room is not a joined room (an invite, a preview).

#### Scenario: Room info of an invite
- **WHEN** the user presses `k` in the room info buffer of a room they are invited to
- **THEN** `Only available in joined rooms` is shown

#### Scenario: History visibility of an invite
- **WHEN** the user presses `H` in the room info buffer of a room they are invited to
- **THEN** `Only available in joined rooms` is shown and no request is sent

#### Scenario: Guest access of an invite
- **WHEN** the user presses `G` in the room info buffer of a room they are invited to
- **THEN** `Only available in joined rooms` is shown and no request is sent

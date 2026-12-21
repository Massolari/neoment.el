# Spec Delta

## ADDED Requirements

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

## MODIFIED Requirements

### Requirement: Moderation needs a joined room
The moderation and room settings commands, set history visibility included, SHALL refuse with `Only available in joined rooms` when the room is not a joined room (an invite, a preview).

#### Scenario: Room info of an invite
- **WHEN** the user presses `k` in the room info buffer of a room they are invited to
- **THEN** `Only available in joined rooms` is shown

#### Scenario: History visibility of an invite
- **WHEN** the user presses `H` in the room info buffer of a room they are invited to
- **THEN** `Only available in joined rooms` is shown and no request is sent

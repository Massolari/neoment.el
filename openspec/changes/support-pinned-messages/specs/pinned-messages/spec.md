# Spec Delta

## Purpose

Lets the user see, list, jump to, pin and unpin the pinned messages of a joined room from the keyboard, working from point.

## ADDED Requirements

### Requirement: Pinned message indicator
A message whose event id (or the id of the edit it shows) is in the room's pin list SHALL end its last body line with ` (pinned)`, after ` (edited)` when present, in room and thread buffers. The indicator SHALL be a decoration: left out of copied text and part of its message, so message keys work on it. The buffer SHALL re-render when the pin list changes.

#### Scenario: Pinned message
- **WHEN** the room's pin list holds `$a` and the buffer shows message `$a`
- **THEN** the last body line of `$a` ends with ` (pinned)`

#### Scenario: Edited and pinned
- **WHEN** a pinned message has been edited
- **THEN** its last body line ends with ` (edited) (pinned)`

#### Scenario: Unpinned by someone else
- **WHEN** a sync removes `$a` from the pin list while the room buffer is open
- **THEN** `$a` no longer shows ` (pinned)`

### Requirement: List pinned messages
`neoment-room-list-pinned` SHALL fetch the room's current pin list from the server (a 404 means none), record it on the room, and ask with completion for one pinned message, newest pin (last in the list) first. Candidates SHALL show the time, sender and first line of each message; pinned events not loaded SHALL be fetched first. In a room without pins it SHALL show `No pinned messages in this room`.

#### Scenario: Newest pin first
- **WHEN** the pin list is `$a`, `$b` and the user runs the command
- **THEN** the first candidate is `$b`'s and the second `$a`'s

#### Scenario: No pins
- **WHEN** the server answers 404 for the pin state
- **THEN** `No pinned messages in this room` is shown and nothing is asked

#### Scenario: Unloaded pinned event
- **WHEN** `$old` is pinned but not loaded in the room
- **THEN** `$old` is fetched and its candidate shows its sender and text

#### Scenario: Unavailable pinned event
- **WHEN** fetching a pinned event fails with 403 or 404
- **THEN** its candidate reads `[Unavailable message]` with its id, and choosing it shows `The pinned message is not available`

#### Scenario: Fetch error
- **WHEN** fetching the pin state fails with a network error
- **THEN** `Failed to load the pinned messages: ERROR` is shown and nothing is asked

#### Scenario: Not a joined room
- **WHEN** the command runs in a buffer of a room the user has not joined
- **THEN** `Only available in joined rooms` is shown

### Requirement: Jump to a pinned message
Choosing a pinned message SHALL move point to it in the room buffer (selected or opened when the command ran in a thread buffer), after pushing the mark, and show `Found pinned message`. A thread reply SHALL instead open its thread buffer and move to the reply there when it is shown.

#### Scenario: Loaded message
- **WHEN** the user chooses a pinned message shown in the room buffer
- **THEN** point moves to it and `C-u C-SPC` returns to where it was

#### Scenario: From a thread buffer
- **WHEN** the user runs the command in a thread buffer and chooses a main-timeline message
- **THEN** the room buffer is selected and point moves to the message

#### Scenario: Thread reply
- **WHEN** the chosen pinned message is a reply in thread `$root`
- **THEN** the thread buffer of `$root` opens

### Requirement: Load history to reach a pinned message
When the chosen message is older than the loaded timeline, the command SHALL ask once `The pinned message (DATE) is older than the loaded messages. Load messages until it is reached?`. On yes it SHALL load history pages without asking again until the message is shown, history ends, the oldest loaded message is older than the pinned one, a request fails, or the buffer is killed.

#### Scenario: Reached after loading
- **WHEN** the user confirms and the message arrives in the third page
- **THEN** three pages are loaded, with no further question, and point moves to the message

#### Scenario: Declined
- **WHEN** the user answers no
- **THEN** no history is loaded and point does not move

#### Scenario: Passed without finding it
- **WHEN** a loaded page holds messages older than the pinned message but not the message itself
- **THEN** loading stops and `The pinned message was not found in the room timeline` is shown

#### Scenario: History exhausted
- **WHEN** history ends without the message
- **THEN** `The pinned message was not found in the room history` is shown

### Requirement: Toggle the pin of the message at point
`neoment-room-toggle-pin` SHALL act on the message at point in a joined room. It SHALL read the current pin state from the server, add the message's event id at the end when absent or remove it when present, and send the new list as `m.room.pinned_events` with state key `""`. On success it SHALL show `Message pinned` or `Message unpinned`.

#### Scenario: Pin
- **WHEN** the server pin list is `$a` and the user presses `x` on message `$b`
- **THEN** `{"pinned": ["$a", "$b"]}` is sent and `Message pinned` is shown

#### Scenario: Unpin
- **WHEN** the server pin list is `$a`, `$b` and the user presses `x` on `$a`
- **THEN** `{"pinned": ["$b"]}` is sent and `Message unpinned` is shown

#### Scenario: Unpin the last pin
- **WHEN** the server pin list is `$a` and the user presses `x` on `$a`
- **THEN** `{"pinned": []}` is sent

#### Scenario: No pin state yet
- **WHEN** the server answers 404 for the pin state and the user presses `x` on `$a`
- **THEN** `{"pinned": ["$a"]}` is sent

#### Scenario: Edited message
- **WHEN** the user pins an edited message
- **THEN** the id of the original event is sent, not the edit's

#### Scenario: State message
- **WHEN** the user presses `x` on a state message
- **THEN** `Only messages can be pinned` is shown and nothing is sent

#### Scenario: Reading the state fails
- **WHEN** reading the pin state fails with an error other than 404
- **THEN** `Failed to load the pinned messages: ERROR` is shown and nothing is sent

### Requirement: Pin permission check
Before reading or sending anything, `neoment-room-toggle-pin` SHALL check that the user may send `m.room.pinned_events` state, by the room's power levels. Otherwise it SHALL show `You need power level N to pin messages in ROOM`. A server refusal (`M_FORBIDDEN`) SHALL be shown as `Not allowed to pin messages in ROOM: MESSAGE`, other send errors as `Failed to pin messages: ERROR`.

#### Scenario: Not allowed
- **WHEN** the user's level is 0 and `m.room.pinned_events` needs 50
- **THEN** `You need power level 50 to pin messages in ROOM` is shown and no request is made

#### Scenario: Unknown power levels
- **WHEN** the room's power levels are unknown
- **THEN** the pin is sent and the server decides

### Requirement: Act on a pin notice
`RET` on a pin-change notice that names exactly one added or removed message SHALL jump to that message as choosing it from the pinned list does. On any other notice, or in a read-only render such as a preview, `RET` SHALL keep its usual meaning.

#### Scenario: RET on a pin notice
- **WHEN** the user presses `RET` on `Bob pinned a message` for `$a`
- **THEN** point moves to `$a`

#### Scenario: RET on a notice for several messages
- **WHEN** the user presses `RET` on `Bob changed the pinned messages`
- **THEN** a compose buffer opens, as `RET` does elsewhere

### Requirement: Pin entries in the room command menu
`neoment-room-menu` SHALL list `x` "Pin or unpin" in its Message group, greyed out when the user may not send `m.room.pinned_events`, and `v` "Pinned messages" in its Navigate group.

#### Scenario: Greyed out without permission
- **WHEN** the user may not send `m.room.pinned_events` and opens the menu
- **THEN** the `x` entry is greyed out and `v` is not

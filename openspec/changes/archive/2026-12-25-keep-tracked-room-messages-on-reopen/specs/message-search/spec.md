# Spec Delta

## MODIFIED Requirements

### Requirement: Jump to a result
`RET` on a result SHALL open its room, or select the window showing it, and once the room shows its messages move point to the message, pushing the mark and showing `Found message`. A thread reply SHALL open in its thread buffer, with point on it. An edited message is found by its original event. A room buffer that had to be opened SHALL be searched only after its first history page arrives, or at once when the room was already tracked with a history token.

#### Scenario: Loaded message
- **WHEN** the user presses `RET` on a result whose message the open room buffer shows
- **THEN** the room buffer is selected and point is on the message

#### Scenario: Room not open yet
- **WHEN** the room of the result has no room or thread buffer
- **THEN** the room buffer opens, one history page is requested, and point moves to the message after it arrives if it holds it

#### Scenario: Thread reply in a room not open yet
- **WHEN** the result is a reply in thread `$root` and its room has no room or thread buffer
- **THEN** the room buffer opens and loads its first page, and then the thread of `$root` opens with point on the reply once `$root` is loaded

#### Scenario: Main timeline reply
- **WHEN** the result replies to another message outside any thread
- **THEN** point moves to the result itself in the room buffer, not to the message it quotes

#### Scenario: First page fails
- **WHEN** the room buffer has to be opened and its first history page fails
- **THEN** the load error is shown and nothing is asked, and `RET` on the result again can load the history

#### Scenario: Room buffer killed while loading
- **WHEN** the room buffer is killed before its first page arrives
- **THEN** `The room buffer was closed before the message was reached` is shown and no buffer opens

#### Scenario: Room buffer killed and reopened while loading
- **WHEN** the room buffer opened by a jump is killed, the room is opened again, and the first page requested for the killed buffer arrives before the page of the new buffer
- **THEN** `The room buffer was closed before the message was reached` is shown, nothing is searched or asked in the new buffer, and the new buffer shows the room's newest messages once its own page arrives

#### Scenario: Room buffer killed and opened by another jump
- **WHEN** the room buffer opened by a jump to a result is killed, `RET` on another result of the room opens it again, and the page of the new buffer arrives before the first page requested for the killed buffer
- **THEN** point moves to the second result once its page arrives, and when the late page arrives `The room buffer was closed before the message was reached` is shown, point is not moved, nothing is asked and no request is sent

#### Scenario: Room still tracked by its thread buffer
- **WHEN** the room buffer was killed after loading history while a thread buffer of it stayed open, and the user presses `RET` on a result of that room
- **THEN** the room buffer opens showing its kept messages, no history page is requested, and point moves to the message at once if they hold it

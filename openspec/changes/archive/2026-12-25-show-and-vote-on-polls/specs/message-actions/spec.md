# Spec Delta

## ADDED Requirements

### Requirement: Poll vote key
`neoment-room-mode` SHALL bind `Q` to a named interactive vote command, and the *Message* group of the room command menu SHALL have `Q` "Vote in poll" running the same command. On a line of a message without poll data the command SHALL show `No poll under the cursor`.

#### Scenario: Menu entry
- **WHEN** the user presses `M Q` on a poll's question line
- **THEN** the same command as `Q` runs

#### Scenario: Not a poll
- **WHEN** the user presses `Q` on a plain message
- **THEN** `No poll under the cursor` is shown and nothing is sent

### Requirement: Voting on an answer from point
On an answer line, the vote command SHALL change the user's current selection by that answer and send it. In a single-choice poll, an unselected answer becomes the only selection, and the selected answer is removed. In a multiple-choice poll the answer is toggled. Adding past `max_selections` SHALL show `You can choose at most <n> answers` and send nothing.

#### Scenario: Pick an answer
- **WHEN** the user has no vote on a single-choice poll and presses `RET` on `Sushi` (`b`)
- **THEN** a response with selections `["b"]` is sent

#### Scenario: Change a single choice
- **WHEN** the user's vote is `a` and they press `RET` on `b`
- **THEN** a response with selections `["b"]` is sent

#### Scenario: Remove a single choice
- **WHEN** the user's vote is `b` and they press `RET` on `b`
- **THEN** a response with selections `[]` is sent

#### Scenario: Toggle in a multiple-choice poll
- **WHEN** a poll allows 2 selections, the user's vote is `["a"]` and they press `Q` on `b`, then later on `a`
- **THEN** responses with `["a", "b"]` and then `["b"]` are sent

#### Scenario: Too many selections
- **WHEN** a poll allows 2 selections, the user's vote is `["a", "b"]` and they press `RET` on `c`
- **THEN** `You can choose at most 2 answers` is shown and nothing is sent

### Requirement: Voting with completion
Elsewhere on a poll, the vote command SHALL read the choice with completion over `<n>. <answer>` labels, numbered in poll order: one answer for a single-choice poll, up to `max_selections` comma-separated answers otherwise, starting from the current selection. Empty input with a vote SHALL ask `Remove your vote? ` and remove it on yes; with no vote it sends nothing.

#### Scenario: Single choice from the question line
- **WHEN** the user presses `Q` on a single-choice poll's question line and picks `2. Sushi`
- **THEN** a response with selections `["b"]` is sent

#### Scenario: Multiple choice
- **WHEN** a poll allows 2 selections and the user enters `1. Pizza,3. Tacos`
- **THEN** a response with selections `["a", "c"]` is sent

#### Scenario: Too many entered
- **WHEN** a poll allows 2 selections and the user enters three answers
- **THEN** `You can choose at most 2 answers` is shown and nothing is sent

#### Scenario: Empty input removes a vote
- **WHEN** the user has a vote, enters nothing and answers yes to `Remove your vote? `
- **THEN** a response with selections `[]` is sent

### Requirement: Poll response content
A vote SHALL be sent as `m.poll.response` with `m.relates_to` `{rel_type: m.reference, event_id: <poll id>}` and the full new selection list as `m.selections`. The response SHALL be shown at once and the synced copy SHALL not count twice (see Local vote record). On failure `Error sending vote: <error>` SHALL be shown.

#### Scenario: Own vote shown at once
- **WHEN** a vote for `b` is sent and the server answers with event id `$v`
- **THEN** the poll shows `(•)` on `b` before the next sync, and when `$v` arrives by sync the user still counts as one voter

#### Scenario: Send failure
- **WHEN** sending the response fails with `M_FORBIDDEN`
- **THEN** an error starting with `Error sending vote: ` is shown and the poll shows the user's previous vote again

### Requirement: Voting refusals
The vote command SHALL refuse with `This poll has ended` on a closed poll and with `You do not have permission to vote in this room` when the user may not send `m.poll.response` (see `room-permissions`). Nothing is sent in either case.

#### Scenario: Ended poll
- **WHEN** the user presses `RET` on an answer of a closed poll
- **THEN** `This poll has ended` is shown and nothing is sent

#### Scenario: Not allowed
- **WHEN** `events["m.poll.response"]` is 50 and the user has level 0
- **THEN** `Q` shows `You do not have permission to vote in this room`

### Requirement: Ending a poll
The *Message* group of the room command menu SHALL have `M-q` "End poll", running a named interactive command. On an open poll at point that the user may end, it asks `End this poll? ` and on yes sends `m.poll.end` with an `m.reference` relation to the poll and an `m.text` fallback. On success the end is recorded at once as a local record; it never replaces the timestamp of a synced copy recorded already, and the synced copy replaces it.

#### Scenario: End a poll
- **WHEN** the user presses `M M-q` on their own open poll whose top answer is `Pizza` and answers yes
- **THEN** `m.poll.end` is sent with `m.text` `[{body: "The poll has ended. Top answer: Pizza"}]` and the poll shows `Ended` before the next sync

#### Scenario: Fallback text variants
- **WHEN** the poll ends with a tie between `Pizza` and `Sushi`, or with no votes
- **THEN** the fallback reads `The poll has ended. Top answers: Pizza, Sushi`, or `The poll has ended. No votes were cast.`

#### Scenario: Declined
- **WHEN** the user answers no to `End this poll? `
- **THEN** nothing is sent

### Requirement: Ending a poll refusals
Ending SHALL need the user to be the poll's sender or allowed to redact the sender's messages, and allowed to send `m.poll.end`. Otherwise it shows `Only the poll's creator or a moderator can end this poll` or `You do not have permission to end polls in this room`. A closed poll shows `This poll has already ended`, a non-poll `No poll under the cursor`.

#### Scenario: Someone else's poll
- **WHEN** a level 0 user runs the end command on `@bob:s`'s poll in a room where `redact` is 50
- **THEN** `Only the poll's creator or a moderator can end this poll` is shown and nothing is sent

#### Scenario: Already ended
- **WHEN** the end command runs on a closed poll
- **THEN** `This poll has already ended` is shown

### Requirement: End poll entry is inapt off an endable poll
The `M-q` entry of the room command menu SHALL be inapt unless point, when the menu opened, was on an open poll that the user may end.

#### Scenario: Menu on a plain message
- **WHEN** the user presses `M` on a plain message
- **THEN** the `M-q` "End poll" entry is inapt

#### Scenario: Menu on own open poll
- **WHEN** the user presses `M` on their own open poll
- **THEN** the `M-q` "End poll" entry is available

### Requirement: Polls cannot be edited or forwarded
`neoment-room-edit` on a poll SHALL show `Polls cannot be edited`, and `neoment-room-forward` on a poll SHALL show `Polls cannot be forwarded`. Neither opens a compose buffer or sends anything.

#### Scenario: Edit own poll
- **WHEN** the user presses `e` on their own poll
- **THEN** `Polls cannot be edited` is shown

#### Scenario: Forward a poll
- **WHEN** the user presses `w` on a poll
- **THEN** `Polls cannot be forwarded` is shown and no room is asked for

### Requirement: Completion entries must match an answer
In the vote completion, an entry is matched by its whole label, else by its number `<n>.`; a part of the label matched just before it (an answer text holding the separator) is skipped. Any other entry SHALL be refused with `No answer matches "<entry>"`, and nothing is sent.

#### Scenario: Unmatched entry
- **WHEN** a poll allows 2 selections and the user enters `1. Pizza,Burger`
- **THEN** `No answer matches "Burger"` is shown and nothing is sent

### Requirement: Local vote record
When a vote is sent, the response SHALL be recorded on the poll at once as a local record under its transaction id, later than the user's other responses, and the buffers refreshed, so the next vote builds on it. On success the record SHALL take the event id, or be dropped when the synced copy is recorded already. On failure the record SHALL be removed and the buffers refreshed.

#### Scenario: Quick toggles
- **WHEN** a poll allows 3 selections, the user has no vote and presses `RET` on `b` and then on `c` before the server answers
- **THEN** responses with `["b"]` and then `["b", "c"]` are sent

#### Scenario: Synced copy first
- **WHEN** the copy of the user's vote arrives by sync before the server answers its send
- **THEN** the vote is recorded once, with the server's timestamp

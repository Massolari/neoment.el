# Spec Delta

## ADDED Requirements

### Requirement: Poll question line
A message with poll data SHALL render its header line with the `poll` icon and a space before the question. The `poll` icon SHALL have a Nerd Font default and a plain fallback like the other icons. The question is rendered as message body text.

#### Scenario: Question line
- **WHEN** a room has the poll `Lunch?` from Bob
- **THEN** its first line shows Bob's header followed by the poll icon and `Lunch?`

#### Scenario: Plain icons
- **WHEN** `neoment-icons` is `neoment-plain-icons`
- **THEN** the poll icon is the plain poll icon

### Requirement: Poll answer lines
After the question, the poll SHALL show one line per answer, in poll order, indented two spaces: a marker, a space and the answer text. The marker is `( )`/`(•)` for a single-choice poll and `[ ]`/`[x]` for a multiple-choice poll, filled for the answers of the user's own counted selection, which also get the selected face.

#### Scenario: Single choice, own vote
- **WHEN** the user's counted vote on a single-choice poll is `b` "Sushi"
- **THEN** the answer lines read `  ( ) Pizza` and `  (•) Sushi`, and `Sushi` has the selected face

#### Scenario: Multiple choice
- **WHEN** a poll allows 2 selections and the user voted for `a`
- **THEN** the answer lines start with `  [x] ` for `a` and `  [ ] ` for the others

### Requirement: Poll results on answer lines
While results are visible (disclosed poll, or any closed poll), each answer line SHALL end with a bar of 10 cells (`█` for the share of voters rounded half up, `░` for the rest), its count and its percentage of voters, with answer texts padded to the same width. These parts are decorations. Winning answers of a closed poll SHALL get the winner face.

#### Scenario: Disclosed results
- **WHEN** a disclosed open poll has 4 voters, 3 for `a` "Pizza" and 1 for `b` "Sushi"
- **THEN** the `Pizza` line ends with `████████░░ 3 (75%)` and the `Sushi` line with `███░░░░░░░ 1 (25%)`

#### Scenario: Undisclosed open poll
- **WHEN** an undisclosed poll is open
- **THEN** its answer lines show no bar, count or percentage

#### Scenario: Winner highlighted
- **WHEN** a closed poll's winner is `a`
- **THEN** the `a` answer text has the winner face and the other answers do not

### Requirement: Poll status line
After the answers, a status line in the status face SHALL show `<n> vote(s)` (`1 vote`, `2 votes`). An open undisclosed poll adds ` · Results when the poll ends`. A closed poll starts with `Ended · ` and adds ` · Final results`. The line is a decoration. Reactions and the thread indicator follow it.

#### Scenario: Open disclosed poll
- **WHEN** a disclosed open poll has 2 voters and its relations are loaded
- **THEN** the status line reads `2 votes`

#### Scenario: Open undisclosed poll
- **WHEN** an undisclosed open poll has 1 voter and its relations are loaded
- **THEN** the status line reads `1 vote · Results when the poll ends`

#### Scenario: Closed poll
- **WHEN** a closed poll has 5 voters and its relations are loaded
- **THEN** the status line reads `Ended · 5 votes · Final results`

### Requirement: Incomplete poll results notice
While a poll's relations are not loaded yet, or the load stopped at the page cap, its status line SHALL add ` · Results may be incomplete`. After a failed load it SHALL add ` · Could not load all votes`. A poll in a buffer that loads no relations (preview, search) shows neither notice.

#### Scenario: Loading
- **WHEN** a poll is rendered while its relations are loading
- **THEN** its status line ends with ` · Results may be incomplete`

#### Scenario: Failed load
- **WHEN** the relations load of a poll failed
- **THEN** its status line ends with ` · Could not load all votes` and shows the votes recorded so far

### Requirement: Poll answer keymap
Each answer line's text SHALL carry `neoment-poll-answer`, the answer id, and the keymap `neoment-room-poll-answer-map` (front-sticky, rear-nonsticky, as on reaction bubbles), whose `RET` runs the vote command on that answer. Read-only renders SHALL add no keymap. `RET` elsewhere keeps its usual binding.

#### Scenario: RET on an answer
- **WHEN** point is at the start of the `Sushi` answer line of an open poll and the user presses `RET`
- **THEN** the vote command runs for `b` and no compose buffer opens

#### Scenario: RET on the question
- **WHEN** point is on the poll's question line and the user presses `RET`
- **THEN** the compose buffer opens as for any message

#### Scenario: Read-only render
- **WHEN** a poll is rendered in a room preview buffer
- **THEN** its answer lines have no keymap

### Requirement: Poll lines belong to the poll message
Every poll line SHALL carry the poll message's id, so message actions and message navigation on any poll line act on the poll. Link previews SHALL be looked up only from the question, not from answer texts.

#### Scenario: React from an answer line
- **WHEN** point is on an answer line and the user presses `a` and picks 👍
- **THEN** the reaction is sent for the poll message

### Requirement: Point stays on a poll answer line
When the buffer re-renders, point on a poll answer line SHALL stay on the line of the same answer, at the same column (limited to the line's end), even when answer lines change length.

#### Scenario: Count gains a digit
- **WHEN** point is on the `Sushi` line of a disclosed poll and `Pizza` goes from 9 to 10 votes
- **THEN** point stays at the same column of the `Sushi` line

#### Scenario: Undisclosed poll ends
- **WHEN** point is on the `Tacos` line of an undisclosed poll and the poll ends, so the answer lines gain padding and bars
- **THEN** point stays at the same column of the `Tacos` line

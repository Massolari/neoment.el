# Spec Delta

## ADDED Requirements

### Requirement: Poll start messages
An `m.poll.start` or `org.matrix.msc3381.poll.start` event that parses as a poll (see Poll start parsing) SHALL add a timeline message whose content is the question text, with no formatted content, plus its poll data. It is otherwise a normal message: activity, unread counts, notification candidates, threads and replies follow the message rules.

#### Scenario: Stable poll start
- **WHEN** a tracked room receives `m.poll.start` `$p` whose `m.poll` has question `Lunch?` and answers `a` "Pizza" and `b` "Sushi"
- **THEN** `$p` is a message with content `Lunch?`, its poll has those two answers in that order, and the room's last activity is `$p`

#### Scenario: Poll question in the room preview and notification
- **WHEN** a live `m.poll.start` from another user with question `Lunch?` arrives in a room that notifies for every message
- **THEN** the room's last message reads `Lunch?` and the desktop notification body is `Lunch?`

#### Scenario: Poll inside a thread
- **WHEN** `m.poll.start` `$p` has `m.relates_to` `{rel_type: m.thread, event_id: $root}` and `$root` is loaded
- **THEN** `$p` has thread root `$root` and `$root`'s replies count goes up by one

### Requirement: Poll start parsing
The poll SHALL be read from `content["m.poll"]` or `content["org.matrix.msc3381.poll.start"]`. Texts SHALL be read from an `m.text` list (first entry with no `mimetype` or `text/plain` and a string `body`) or from an `org.matrix.msc1767.text` string. Answer ids are `m.id` or `id`. The question SHALL be a non-blank string, and at least one answer SHALL remain (see Poll answers and options).

#### Scenario: Unstable poll start
- **WHEN** `org.matrix.msc3381.poll.start` has `org.matrix.msc3381.poll.start` `{question: {org.matrix.msc1767.text: "Lunch?"}, kind: "org.matrix.msc3381.poll.undisclosed", max_selections: 2, answers: [{id: "a", org.matrix.msc1767.text: "Pizza"}, {id: "b", org.matrix.msc1767.text: "Sushi"}]}`
- **THEN** the message content is `Lunch?`, the poll is undisclosed, allows 2 selections and has answers `a` "Pizza" and `b` "Sushi"

#### Scenario: HTML-only text entry skipped
- **WHEN** the question's `m.text` is `[{mimetype: "text/html", body: "<b>Q</b>"}, {body: "Q"}]`
- **THEN** the question is `Q`

### Requirement: Poll answers and options
Answers without a string id or a non-blank text SHALL be dropped, a repeated id SHALL keep its first answer, and only the first 20 answers SHALL be kept. `max_selections` SHALL default to 1 when missing or not an integer and SHALL be limited to 1..number of answers. The kind is disclosed for `m.disclosed` or `org.matrix.msc3381.poll.disclosed`, and undisclosed otherwise.

#### Scenario: Defaults
- **WHEN** a poll start has no `kind` and no `max_selections`
- **THEN** the poll is undisclosed and allows 1 selection

#### Scenario: Selections limited to the answer count
- **WHEN** a poll with 3 valid answers has `max_selections` 10
- **THEN** the poll allows 3 selections

#### Scenario: Invalid answers dropped
- **WHEN** a poll's answers are `[{m.id: "a", m.text: [{body: "A"}]}, {m.text: [{body: "No id"}]}, {m.id: "a", m.text: [{body: "Again"}]}, {m.id: "c", m.text: [{body: " "}]}]`
- **THEN** the poll has only the answer `a` "A"

### Requirement: Malformed poll start falls back to text
A poll start that does not parse as a poll SHALL add a plain message with the text fallback: the top-level `m.text` (as in Poll start parsing), else `org.matrix.msc1767.text`, else a string `body`. A start with neither poll nor fallback SHALL add nothing. A poll start that arrives redacted SHALL show the redaction text as any redacted message does.

#### Scenario: No answers
- **WHEN** a poll start's poll has a question but no valid answers, and `m.text` `[{body: "Lunch? 1. Pizza"}]`
- **THEN** a plain message `Lunch? 1. Pizza` with no poll data is added

#### Scenario: Nothing usable
- **WHEN** a poll start has no parsable poll and no text fallback
- **THEN** no message is added and the room is not marked as changed

#### Scenario: Arrived redacted
- **WHEN** a poll start arrives with `unsigned.redacted_because` from its author and empty content
- **THEN** it shows `[Redacted]` and has no poll data

### Requirement: Poll edits are ignored
Polls SHALL NOT be edited. A poll start with an `m.replace` relation SHALL add nothing, an edit (of any event type) that targets a message with poll data SHALL change nothing, and an `m.replace` bundled in a poll start's `unsigned.m.relations` SHALL be ignored.

#### Scenario: Edit targeting a poll
- **WHEN** the poll `$p` is loaded and its sender sends an `m.room.message` edit of `$p` with new body `Dinner?`
- **THEN** `$p` still reads its question and keeps its poll data, and the room is not marked as changed

#### Scenario: Poll start that replaces another
- **WHEN** an `m.poll.start` with `m.relates_to` `{rel_type: m.replace, event_id: $p}` arrives
- **THEN** no message is added and `$p` is unchanged

### Requirement: Poll responses are recorded
An `m.poll.response` or `org.matrix.msc3381.poll.response` with an `m.reference` relation to a loaded poll SHALL be recorded on it with its event id, sender, timestamp and selections (`m.selections`, else `org.matrix.msc3381.poll.response.answers`; not a list means invalid). It adds no message. An event id already recorded SHALL NOT be recorded again and the room SHALL NOT be marked as changed.

#### Scenario: Response recorded
- **WHEN** `@bob:s` sends `m.poll.response` `$r` with `m.selections` `["a"]` referencing the loaded poll `$p`
- **THEN** `$p`'s poll records `$r` from `@bob:s`, no message is added, and the room's last activity is unchanged

#### Scenario: Unstable response
- **WHEN** `org.matrix.msc3381.poll.response` has `org.matrix.msc3381.poll.response` `{answers: ["b"]}` referencing `$p`
- **THEN** it is recorded with selections `["b"]`

#### Scenario: Re-delivered response
- **WHEN** `$r` was recorded on `$p` and is delivered again by a later sync or a relations page
- **THEN** `$p` lists `$r` once and the room is not marked as changed

#### Scenario: Response to a message that is not a poll
- **WHEN** a response references the loaded plain message `$m`
- **THEN** nothing is recorded and the room is not marked as changed

### Requirement: Poll ends are recorded
An `m.poll.end` or `org.matrix.msc3381.poll.end` with an `m.reference` relation to a loaded poll SHALL be recorded on it with its event id, sender and timestamp, whoever sent it. It adds no message. Whether it counts is decided by the tally (see Poll end validity). A recorded event id SHALL NOT be recorded again.

#### Scenario: End recorded
- **WHEN** the poll's sender sends `m.poll.end` `$e` referencing `$p`
- **THEN** `$p`'s poll records `$e` and no message is added

### Requirement: Poll relations with unknown targets
A poll response or end whose poll is not loaded SHALL become pending in a tracked room and be dropped in an untracked room, as reactions are (see Untracked rooms keep no pending events). A relation without a valid target id SHALL be ignored.

#### Scenario: Response before its poll
- **WHEN** a tracked room receives response `$r` to `$p` and `$p` arrives later in a history page
- **THEN** `$r` is recorded on `$p` once `$p` is handled

#### Scenario: Untracked room
- **WHEN** an untracked room whose kept message is not `$p` receives a response to `$p`
- **THEN** nothing is kept pending

#### Scenario: Response to the kept message of an untracked room
- **WHEN** an untracked room's kept message is the poll `$p` and a response to `$p` arrives
- **THEN** the response is recorded on `$p`

### Requirement: Poll vote tally
The tally SHALL count, per user, only the counted response with the latest timestamp, a tie going to the greater event id. A response counts when the poll is open or its timestamp is not after the first valid end. Selections SHALL be cut to `max_selections`, then unknown ids and repeats dropped. A vote left empty or invalid is spoiled: that user has no vote.

#### Scenario: Latest response wins
- **WHEN** `@bob:s` responds `["a"]` at ts 10 and `["b"]` at ts 20
- **THEN** `b` has 1 vote, `a` has 0, and there is 1 voter

#### Scenario: Out-of-order delivery
- **WHEN** `@bob:s`'s response `["b"]` at ts 20 is handled before his response `["a"]` at ts 10 from a history page
- **THEN** `b` has 1 vote and `a` has 0

#### Scenario: Selections cut to max_selections
- **WHEN** a poll allowing 1 selection gets `["b", "a"]` from `@bob:s`
- **THEN** only `b` gets his vote

#### Scenario: Unknown ids ignored
- **WHEN** a poll allowing 2 selections gets `["zzz", "a"]`
- **THEN** `a` gets the vote and no other answer does

#### Scenario: Spoiled vote removes the earlier choice
- **WHEN** `@bob:s` responds `["a"]` at ts 10 and `[]` at ts 20
- **THEN** `a` has 0 votes and there are 0 voters

### Requirement: Poll end validity
An end SHALL count only when its sender is the poll's sender or a user whose power level allows redacting the poll's sender's events (as Redact permission rules, applied to that user). Unknown power levels allow it. Of the counting ends, the one with the earliest timestamp closes the poll.

#### Scenario: End from an unauthorised user
- **WHEN** `@eve:s`, level 0 in a room where `redact` is 50, ends `@bob:s`'s poll
- **THEN** the poll stays open

#### Scenario: End from a moderator
- **WHEN** `@mod:s`, level 50 in that room, ends `@bob:s`'s poll
- **THEN** the poll is closed

#### Scenario: Second end
- **WHEN** the poll's sender ends the poll at ts 30 and again at ts 50, and `@bob:s` responds at ts 40
- **THEN** the poll closed at ts 30 and `@bob:s`'s response at ts 40 does not count

#### Scenario: Response at the end's timestamp
- **WHEN** a valid end has ts 30 and a response has ts 30
- **THEN** the response counts

### Requirement: Poll results visibility
The tally SHALL give per-answer counts, the number of voters, the user's own counted selection, whether the poll is closed and, for a closed poll with votes, its winning answers (those with the highest count). Counts of an undisclosed poll SHALL be hidden until it is closed; the user's own selection and the voter count are always known.

#### Scenario: Undisclosed poll before its end
- **WHEN** an undisclosed poll has 3 voters and is open
- **THEN** the tally has 3 voters and the user's own selection but no per-answer counts

#### Scenario: Winners
- **WHEN** a closed poll has `a` 2 votes, `b` 2 votes and `c` 1 vote
- **THEN** the winners are `a` and `b`

### Requirement: Redacting poll events
Redacting a poll start SHALL redact its message as for any message and drop its poll data. Redacting a recorded response or end SHALL remove it from its poll, so the user's previous kept response counts again if there is one. In an untracked room, a response or end on the kept message SHALL be removed as reactions are.

#### Scenario: Redact the poll
- **WHEN** the poll `$p` with responses is redacted by its author
- **THEN** `$p` shows `[Redacted]` and has no poll data

#### Scenario: Redact the latest response
- **WHEN** `@bob:s` responded `["a"]` at ts 10 and `["b"]` at ts 20, and the ts 20 response is redacted
- **THEN** `a` has 1 vote and `b` has 0

#### Scenario: Redact the end
- **WHEN** the only valid end of `$p` is redacted
- **THEN** `$p` is open again

### Requirement: Loading poll relations
A poll SHALL be completed with all its `m.reference` relations from the relations endpoint, following `next_batch` for at most 20 pages, when first shown in a tracked room buffer. Only poll responses and ends from the pages SHALL be handled, as history. The load state is not cached. A response that arrives after the room was untracked or its messages cleared SHALL change nothing.

#### Scenario: Paginated relations
- **WHEN** the poll `$p` is first rendered and the relations endpoint returns two pages of responses joined by `next_batch`
- **THEN** both pages are requested, every response is recorded on `$p` once, and the poll is marked loaded

#### Scenario: Other relations skipped
- **WHEN** a relations page holds an `m.room.message` with an `m.reference` relation to `$p`
- **THEN** no message is added for it

#### Scenario: Page cap
- **WHEN** the 20th page still has a `next_batch`
- **THEN** no more pages are requested and the poll is marked incomplete

#### Scenario: Load failure
- **WHEN** the relations request fails
- **THEN** the responses already recorded are kept and the poll is marked failed

#### Scenario: Room untracked meanwhile
- **WHEN** the room buffer is closed before the relations response arrives
- **THEN** the response changes nothing and requests no further page

### Requirement: Poll votes survive a dropped window
When a detached window holding a poll is dropped, the poll's responses and ends SHALL be handled as its reactions are: those of the window SHALL go with the poll, and those from outside the window SHALL be kept pending on the poll. When the poll is loaded again, its tally SHALL count them again.

#### Scenario: Window shown again
- **WHEN** a window holds the poll `$p`, a live vote `$r` for `$p` arrives, the user returns to the live timeline and then jumps to `$p` again
- **THEN** `$p` counts `$r` again once its relations are loaded

### Requirement: Poll answer text on one line
Each run of whitespace in an answer text, newlines included, SHALL become one space, and the text SHALL be trimmed, so an answer fits on its line.

#### Scenario: Answer text on one line
- **WHEN** an answer's text is `"Pizza\n\nwith   cheese"`
- **THEN** the answer text is `Pizza with cheese`

### Requirement: Local poll records
A response or end recorded locally (see `message-actions` Local vote record, and Ending a poll) SHALL NOT replace the timestamp of a recorded event. The server copy of a locally recorded vote or end SHALL replace the local record, matched by event id or by its `unsigned.transaction_id`, and its timestamp SHALL be the server's from then on.

#### Scenario: Server timestamp kept
- **WHEN** the user's response `$v` arrived by sync with timestamp 5000, and the answer to its send then records it locally
- **THEN** `$v` is listed once with timestamp 5000

#### Scenario: Server copy replaces the local record
- **WHEN** the user's vote is recorded locally and its copy arrives by sync with timestamp 6000
- **THEN** the vote is listed once, with timestamp 6000, as a server record

### Requirement: Relations of a poll of a detached window
When the poll belongs to the detached window of the room, the events its relations load handles for the first time SHALL belong to the window, not to the live timeline, so a window page holding them SHALL NOT make the window join the live timeline.

#### Scenario: Relations of a poll of the window
- **WHEN** the room shows a detached window holding the poll `$p`, the relations load records `$r1`, and a newer page of the window holds `$r1`
- **THEN** the window stays detached

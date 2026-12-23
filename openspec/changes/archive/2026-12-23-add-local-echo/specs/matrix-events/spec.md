# Spec Delta

## ADDED Requirements

### Requirement: Own event replaces its local echo
When a message event from the user, from sync, history or a single fetch, has the transaction id of a local echo of its room in `unsigned.transaction_id`, or the event id the server returned for it, the client SHALL remove that echo when it adds the message. When the server returns the id of an event that was already handled, the client SHALL remove the echo then.

#### Scenario: Sync before the answer
- **WHEN** the event arrives with the echo's `transaction_id` and the request is answered later
- **THEN** the message is shown exactly once after the event and after the answer

#### Scenario: Answer before sync
- **WHEN** the request is answered with `$1` and the event `$1` arrives later
- **THEN** the message is shown exactly once at every moment

#### Scenario: Server without transaction ids
- **WHEN** the event `$1` arrives without a `transaction_id` and the request is then answered with `$1`
- **THEN** the message is shown exactly once after the answer

#### Scenario: Room opened again
- **WHEN** a confirmed message has not come back through sync, and the user closes and opens the room, whose history holds its event
- **THEN** the message is shown exactly once

#### Scenario: Another user's transaction id
- **WHEN** an event from another user has the `transaction_id` of an echo
- **THEN** the echo stays

### Requirement: Sent message missing from a limited sync
A `limited` sync timeline may leave out the event of a message sent just before. When a limited timeline of a room was processed while a local echo was waiting and its event did not arrive, the client SHALL fetch that event from `GET /rooms/<r>/event/<id>` once its id is known, and handle it as a timeline event. When the fetch fails, the echo SHALL stay.

#### Scenario: Two quick messages in one sync
- **WHEN** `one` and `two` were confirmed as `$1` and `$2`, and a limited sync brings only `$2`
- **THEN** `$1` is fetched, and the timeline shows `one` and `two` once each, in the server's order

#### Scenario: Limited sync before the answer
- **WHEN** a limited sync without the event of `one` arrives while `one` is still being sent, and the request is then answered with `$1`
- **THEN** `$1` is fetched

#### Scenario: Limited sync after a failure
- **WHEN** the send of `one` fails although the server received it, a limited sync leaves out its event, and the user sends `one` again and gets `$1`
- **THEN** `$1` is fetched

#### Scenario: Event in the limited sync
- **WHEN** a limited sync holds the event of the only waiting echo
- **THEN** nothing is fetched

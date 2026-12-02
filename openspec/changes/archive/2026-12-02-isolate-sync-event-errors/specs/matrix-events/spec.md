# Spec Delta

## ADDED Requirements

### Requirement: A failing event does not stop its batch
When a batch of events is applied to a room (sync, paginated history, or a state refresh), an event that raises an error SHALL be skipped and the rest of the batch SHALL still apply, including events waiting on later events. Entries that are not JSON objects, or whose `origin_server_ts` is not a number, MUST NOT break the timestamp ordering of the batch; non-object entries SHALL be skipped. An entry that decodes to nil (an empty object `{}` or `null`) SHALL be dropped without a report; any other non-object entry SHALL be reported as skipped. Outside a sync, a skipped event SHALL be shown as a `warn` message naming the room.

#### Scenario: Bad event in paginated history
- **WHEN** a history page has a valid message `A`, an event that raises an error, and a valid message `B`
- **THEN** `A` and `B` are added to the room's timeline and one `warn` message is shown for the skipped event

#### Scenario: Non-numeric timestamp
- **WHEN** a batch has a valid message with `origin_server_ts` `"x"` and a valid message with `origin_server_ts` `100`
- **THEN** both messages are applied

#### Scenario: Non-object entry
- **WHEN** a batch has the string `"oops"` and a valid message
- **THEN** the valid message is applied and the string is skipped

#### Scenario: Empty object entry
- **WHEN** a batch has `{}` and a valid message
- **THEN** the valid message is applied and no skip is reported

#### Scenario: Non-object entry in a state refresh
- **WHEN** a state refresh returns the string `"oops"` and a valid `m.room.topic` event
- **THEN** the topic is updated and one `warn` message is shown for the skipped entry

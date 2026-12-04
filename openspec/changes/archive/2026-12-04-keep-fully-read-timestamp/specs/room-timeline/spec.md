## MODIFIED Requirements

### Requirement: Unread marker fallback
When no rendered message has the `fully_read` id as its effective id (the original id of an edited message), the "New messages" marker SHALL go after the newest rendered message whose timestamp is at or before that of the `fully_read` event, when that timestamp is known (event loaded, pending, or timestamp kept). When it is unknown, or no rendered message is at or before it, no marker SHALL be shown. The marker still requires a visible non-redacted, non-state message after it.

#### Scenario: Fully-read event has no message
- **GIVEN** messages A (09:00) and C (09:10) are rendered, and a loaded reaction event R sent at 09:05 has no message of its own
- **WHEN** `fully_read` is R's id
- **THEN** the "New messages" marker appears after A and before C

#### Scenario: Fallback anchor followed only by state
- **GIVEN** message A (09:00) and a membership message (09:10) are rendered, and a loaded reaction event R was sent at 09:05
- **WHEN** `fully_read` is R's id
- **THEN** no "New messages" marker is shown

#### Scenario: Fully-read event is the latest edit of a message
- **GIVEN** message A (09:00) was edited by event E sent at 09:07, and message C (09:10) follows
- **WHEN** `fully_read` is E's id
- **THEN** the "New messages" marker appears after A and before C

#### Scenario: Fully-read event is a hidden thread reply
- **GIVEN** the main timeline shows A (09:00) and C (09:10), and thread reply T (09:05) is not shown in it
- **WHEN** `fully_read` is T's id
- **THEN** the main buffer shows the "New messages" marker after A and before C

#### Scenario: Fully-read event is pending
- **GIVEN** messages A (09:00) and C (09:10) are rendered, and a reaction R sent at 09:05 is held as pending because its target has not arrived
- **WHEN** `fully_read` is R's id
- **THEN** the "New messages" marker appears after A and before C

#### Scenario: Fully-read event not loaded but its timestamp was kept
- **GIVEN** messages A (09:00) and C (09:10) are rendered, the reaction R is not loaded, and 09:05 was kept as R's timestamp
- **WHEN** `fully_read` is R's id
- **THEN** the "New messages" marker appears after A and before C

#### Scenario: Fully-read event is unknown
- **WHEN** `fully_read` is an id with no loaded or pending event, no message and no kept timestamp
- **THEN** no "New messages" marker is shown

#### Scenario: Fully-read event is older than every rendered message
- **WHEN** the `fully_read` event is loaded but older than the first rendered message
- **THEN** no "New messages" marker is shown

# Spec Delta

## ADDED Requirements

### Requirement: Thread counts with thread requests
A reply from a thread relations page SHALL never change its root's `thread_replies_count`: the root's server count already includes it. A reply from a `/messages` page SHALL NOT change the count of a thread-only root, whose server count is newer than any history reply. A live reply SHALL add one as described in Threads.

#### Scenario: Thread page after the root
- **WHEN** root `$r` with count 5 is loaded, and a thread relations page then returns its 5 replies
- **THEN** the count stays 5 and the room buffer shows `↳ 5 replies`

#### Scenario: Room history after a thread-only root
- **WHEN** root `$r` with count 5 is stored thread-only, and a `/messages` page returns two replies of `$r` that no thread page returned
- **THEN** the count stays 5

#### Scenario: Live reply to a thread-only root
- **WHEN** root `$r` with count 5 is stored thread-only and a new reply in thread `$r` arrives live
- **THEN** the count becomes 6

### Requirement: Events from thread requests
Replies from a thread relations page, and a root fetched or listed for a thread, SHALL be applied as paginated history: no notification, no change to room state, unread state, last activity or unread activity. Each message they add SHALL be thread-only. An event already handled SHALL be dropped, as for any other event.

#### Scenario: Thread page adds no notification
- **WHEN** a thread page holds a reply from Bob that mentions the user
- **THEN** no desktop notification candidate is added and the room's unread state is unchanged

#### Scenario: Thread page keeps the last activity
- **WHEN** the room's last activity is at ts 5000 and a thread page holds a reply at ts 6000
- **THEN** the room's last activity is still at ts 5000

#### Scenario: Reply already loaded
- **WHEN** a thread page holds a reply that sync already delivered
- **THEN** the reply is stored once and stays not thread-only

### Requirement: Thread-only flag cleared by the timeline
When sync or a `/messages` page delivers an event that is stored as a thread-only message, the message SHALL stop being thread-only and the room SHALL count as changed. The event SHALL NOT be applied a second time.

#### Scenario: History reaches a thread-only root
- **WHEN** `$root` is stored thread-only with count 5, and a `/messages` page returns `$root`
- **THEN** `$root` is no longer thread-only, its count is still 5, and the room is marked as changed

#### Scenario: Thread page does not clear the flag
- **WHEN** `$r1` is stored thread-only and a later thread page returns `$r1` again
- **THEN** `$r1` stays thread-only

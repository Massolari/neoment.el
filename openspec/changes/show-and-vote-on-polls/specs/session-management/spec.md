# Spec Delta

## ADDED Requirements

### Requirement: Cached poll
The cached message SHALL keep its poll data (kind, `max_selections`, answers, recorded responses and recorded ends) under a `poll` key, null for a message without a poll, and loading it SHALL restore the same tally. The relations load state SHALL NOT be saved, nor the responses and ends recorded locally that the server has not sent back yet. A cache without a `poll` key, or with one that is not an object, SHALL load the message with no poll and no error.

#### Scenario: Poll survives a restart
- **WHEN** a room whose last message is a disclosed poll with answers `a` and `b` and one response for `b` is saved and loaded again
- **THEN** the loaded message has the same question, answers and kind, and its tally gives `b` 1 vote

#### Scenario: Load state not cached
- **WHEN** a room whose last message is a poll with loaded relations is saved and loaded again
- **THEN** the loaded poll's relations are not marked as loaded

#### Scenario: Local records not cached
- **WHEN** a room whose last message is a poll with a vote still being sent is saved
- **THEN** the saved poll has no record of that vote

#### Scenario: Older cache without polls
- **WHEN** a `cache.json` written before this change is loaded
- **THEN** its messages load with no poll data and no error

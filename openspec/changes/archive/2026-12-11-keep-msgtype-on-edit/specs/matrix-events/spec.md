## ADDED Requirements

### Requirement: Message msgtype
A message SHALL record the msgtype of the version it shows: the string `msgtype` of `m.new_content` for a valid edit, else of the content, and none when it is not a string. An applied edit SHALL set it from its `m.new_content`, a reverted edit SHALL restore the version shown before, a redacted message SHALL record none, and the stored room cache SHALL keep it. A cached message without one SHALL load with none.

#### Scenario: Emote message
- **WHEN** an `m.room.message` of msgtype `m.emote` with body `waves` arrives
- **THEN** its message records msgtype `m.emote`

#### Scenario: Non-string msgtype
- **WHEN** an `m.room.message` with body `hi` and `msgtype` `5` arrives
- **THEN** its message is shown and records no msgtype

#### Scenario: Edit changes the msgtype
- **WHEN** notice `$n` is followed by a same-sender edit of `$n` whose `m.new_content` has msgtype `m.text`
- **THEN** `$n` records msgtype `m.text`

#### Scenario: Fetched event with a bundled replacement
- **WHEN** an `m.text` event is built with a valid bundled replacement whose `m.new_content` has msgtype `m.notice`
- **THEN** its message records msgtype `m.notice`

#### Scenario: Reverting an edit restores the msgtype
- **WHEN** emote `$e` is edited by `$x` with an `m.new_content` of msgtype `m.text`, and `$x` is then redacted
- **THEN** `$e` records msgtype `m.emote` again

#### Scenario: Reverting to a remaining edit restores its msgtype
- **WHEN** emote `$e` is edited by `$x1` with an `m.new_content` of msgtype `m.emote`, then by `$x2` with msgtype `m.text`, and `$x2` is then redacted, in a tracked or an untracked room
- **THEN** `$e` records msgtype `m.emote`

#### Scenario: Edit with a non-string msgtype
- **WHEN** emote `$e` is followed by a same-sender edit whose `m.new_content` has `msgtype` `5`
- **THEN** `$e` records no msgtype

#### Scenario: Redaction clears the msgtype
- **WHEN** emote `$e` is redacted
- **THEN** `$e` records no msgtype

#### Scenario: Cache round trip
- **WHEN** a room whose last message is a notice is saved to the cache and loaded again
- **THEN** the loaded message records msgtype `m.notice`

#### Scenario: Cache written before the msgtype was saved
- **WHEN** a cached message has no msgtype field
- **THEN** it loads with no msgtype

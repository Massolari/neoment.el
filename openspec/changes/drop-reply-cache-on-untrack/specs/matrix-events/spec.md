# Spec Delta

## ADDED Requirements

### Requirement: Untracked rooms keep only their kept message's reply quote
When a room stops being tracked, its cached reply quotes SHALL be dropped, except the quote its kept last message replies to, which SHALL still follow edits, redactions and its pending fetch. That quote's waiting replies SHALL be trimmed to the kept message, or emptied when it is not waiting. Cached quotes of other rooms MUST be kept.

#### Scenario: Closing a buffer drops the room's reply quotes
- **WHEN** tracked room `!r:s` has cached reply quotes for `$a` and `$b`, its newest message `$n` is not a reply, tracked room `!o:s` has one for `$c`, and the buffer of `!r:s` is closed
- **THEN** the reply cache has no entry for `!r:s`, and the entry for `$c` of `!o:s` is unchanged

#### Scenario: Closing a buffer keeps the kept message's quote
- **WHEN** tracked room `!r:s` has cached reply quotes for `$a` and `$b`, its newest message `$rb` replies to `$b`, and the buffer is closed
- **THEN** the reply cache has no entry for `$a` of `!r:s`, and the entry for `$b` is kept and is still the `replying_to` of `$rb`

#### Scenario: The kept quote waits only for the kept message
- **WHEN** the fetch of `$b` is in flight, `$r1`, `$r2` and the newest message `$rb` reply to `$b`, and the buffer is closed
- **THEN** the entry for `$b` lists only `$rb` as waiting, and when the fetch then fails with HTTP 404 `$rb` shows no reply and the entry is dropped

#### Scenario: The kept quote follows a redaction after closing
- **WHEN** the newest message `$reply` quotes the fetched `$orig`, an older reply quotes `$a`, the buffer is closed, and `$orig` is edited and then redacted
- **THEN** the entry for `$a` is dropped, and the quote of `$reply` shows the edit and then the redaction

#### Scenario: Reopening the room fetches the reply again
- **WHEN** a tracked room cached a quote of `$orig`, its newest message is not a reply, its buffer is closed and reopened, and history delivers a reply to `$orig`
- **THEN** the reply gets a new placeholder and `GET /rooms/<r>/event/$orig` is sent again

### Requirement: Late reply fetches leave newer cache entries alone
A reply fetch started before the room stopped being tracked MUST NOT change, drop or retry a cache entry created for the same event after the room was tracked again. When its own entry was dropped, it SHALL fill its own placeholder on success and touch no cache entry; it still marks the room as changed.

#### Scenario: Late fetch after the buffer was closed
- **WHEN** the fetch of `$orig` is still in flight, a newer message that is not a reply arrives, the buffer is closed, and the fetch then succeeds
- **THEN** no error is signaled and the reply cache still has no entry for `$orig`

#### Scenario: Late fetch fills the kept message's quote
- **WHEN** the fetch of `$orig` for the reply `$reply` is still in flight, the buffer is closed while `$reply` is the room's newest message, and the fetch then succeeds
- **THEN** the quote of `$reply` shows the fetched `$orig`

#### Scenario: Late fetch does not touch the entry of the reopened room
- **WHEN** the fetch of `$orig` is still in flight, a newer message that is not a reply arrives, the buffer is closed and reopened, a new reply to `$orig` creates a new placeholder and fetch, and the first fetch then fails with HTTP 404, fails transiently, or succeeds
- **THEN** the new cache entry for `$orig` is kept with its waiting replies, is not marked as failed, and its placeholder is unchanged

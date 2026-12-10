## ADDED Requirements

### Requirement: Sticker messages are marked
A message built from an `m.sticker` event SHALL be marked as a sticker; a message built from an `m.room.message` event SHALL NOT, whatever its msgtype. The mark SHALL stay when an edit changes the message's content or attachment, or when the edit is reverted, and it SHALL be kept in the stored room cache. A message read from a cache that has no mark SHALL count as not a sticker.

#### Scenario: Sticker event
- **WHEN** an `m.sticker` event with url `mxc://s/st` arrives
- **THEN** its message is marked as a sticker and has an image attachment

#### Scenario: Image message is not a sticker
- **WHEN** an `m.room.message` of msgtype `m.image` with url `mxc://s/i` arrives
- **THEN** its message is not marked as a sticker

#### Scenario: Edit keeps the sticker mark
- **WHEN** sticker `$st` is followed by an `m.room.message` edit of `$st` from the same sender
- **THEN** `$st` is still marked as a sticker

#### Scenario: Cache round trip
- **WHEN** a room whose last message is a sticker is saved to the cache and loaded again
- **THEN** the loaded message is marked as a sticker

#### Scenario: Cache written before the mark existed
- **WHEN** a cached message has no sticker field
- **THEN** it loads as not a sticker

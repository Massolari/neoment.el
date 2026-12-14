# Spec Delta

## ADDED Requirements

### Requirement: Space buffer rename
When a current hierarchy load (see "Stale hierarchy loads") finishes, the space buffer SHALL be renamed to `*neoment-space: <name>*`, where `<name>` is the space name (see "Space name") from that hierarchy. If another buffer already has that name, the space buffer SHALL get a unique name and the other buffer SHALL keep its name. A failed or superseded load SHALL not rename the buffer.

#### Scenario: Unjoined space renamed after the hierarchy
- **WHEN** the user opens space `!abc:s`, which is not known locally, and the hierarchy root entry for `!abc:s` has `name` `Plugins`
- **THEN** after the hierarchy is rendered the buffer is named `*neoment-space: Plugins*`

#### Scenario: Renamed buffer name already taken
- **WHEN** the hierarchy of an unjoined space gives the name `Plugins` and another buffer is already named `*neoment-space: Plugins*`
- **THEN** the other buffer keeps its name and the space buffer gets a unique name based on `*neoment-space: Plugins*`

#### Scenario: Failed load keeps the name
- **WHEN** the user opens space `!abc:s`, which is not known locally, and the hierarchy request fails
- **THEN** the buffer keeps the name `*neoment-space: !abc:s*`

#### Scenario: Joined space name unchanged
- **WHEN** the user opens the joined space `!sp:s`, named `Neovim Brasil`, and the hierarchy loads
- **THEN** the buffer is still named `*neoment-space: Neovim Brasil*`

### Requirement: Space name
The space name SHALL be the room's local display name when the space is joined or invited. Otherwise it SHALL be the non-empty `name` of the space's own hierarchy entry, else that entry's non-empty `canonical_alias`, else the room ID. The space buffer SHALL use this name for its title line, its buffer name and the name of the avatar opened with `o`.

#### Scenario: Unjoined space title
- **WHEN** the space `!abc:s` is not known locally and its hierarchy entry has `name` `Plugins`
- **THEN** the title line of the space buffer is `Plugins`, not `!abc:s`

#### Scenario: Unjoined space avatar file name
- **WHEN** the space `!abc:s` is not known locally, its hierarchy entry has `name` `Plugins` and a WebP `mxc://` avatar, and the user presses `o`
- **THEN** the attachment handler gets `:filename` `Plugins.webp`

#### Scenario: Canonical alias fallback
- **WHEN** the space `!abc:s` is not known locally and its hierarchy entry has an empty `name` and `canonical_alias` `#plugins:s`
- **THEN** the space name is `#plugins:s`

#### Scenario: No name in the hierarchy
- **WHEN** the space `!abc:s` is not known locally and its hierarchy entry has neither a non-empty `name` nor a non-empty `canonical_alias`
- **THEN** the space name is `!abc:s`

#### Scenario: Joined space keeps its local name
- **WHEN** the space `!sp:s` is joined with display name `Neovim Brasil` and its hierarchy entry has `name` `Other`
- **THEN** the title line and the buffer name use `Neovim Brasil`

#### Scenario: Another room's entry is not used
- **WHEN** the space `!abc:s` is not known locally and the hierarchy has no entry with `room_id` `!abc:s`
- **THEN** the space name is `!abc:s`, even if the first hierarchy entry has a name

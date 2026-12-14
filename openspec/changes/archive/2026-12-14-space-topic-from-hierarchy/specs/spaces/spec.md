# Spec Delta

## ADDED Requirements

### Requirement: Space topic
The topic shown under `Topic:` in the space buffer SHALL be the local topic when the space is a joined room. Otherwise it SHALL be the `topic` of the space's own hierarchy entry (the entry whose `room_id` is the space ID). No other hierarchy entry SHALL be used. When the resulting topic has no non-blank line, `No topic` is shown.

#### Scenario: Unjoined space topic from the hierarchy
- **WHEN** the space `!abc:s` is not known locally and its hierarchy entry has `topic` `Plugins for Neovim\n\nSecond line`
- **THEN** the space buffer shows `Plugins for Neovim` and `Second line` under `Topic:`, not `No topic`

#### Scenario: Unjoined space without a hierarchy topic
- **WHEN** the space `!abc:s` is not known locally and its hierarchy entry has no `topic` or an empty `topic`
- **THEN** the space buffer shows `No topic`

#### Scenario: Another room's entry is not used for the topic
- **WHEN** the space `!abc:s` is not known locally and the hierarchy has no entry with `room_id` `!abc:s`, even if the first entry has a `topic`
- **THEN** the space buffer shows `No topic`

#### Scenario: Joined space keeps its local topic
- **WHEN** the space `!sp:s` is joined with local topic `Line one` and its hierarchy entry has `topic` `Other`
- **THEN** the space buffer shows `Line one` under `Topic:`

#### Scenario: Joined space with an empty local topic
- **WHEN** the space `!sp:s` is joined with an empty local topic and its hierarchy entry has `topic` `Other`
- **THEN** the space buffer shows `No topic`

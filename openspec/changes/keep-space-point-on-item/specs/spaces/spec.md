## ADDED Requirements

### Requirement: Point across re-renders
When the space buffer is drawn again (a reload with `g`, or the reload after `a`, `d` or `s`), point SHALL move to the start of the tree line that shows the same room under the same parent as the line point was on. If point was not on a tree line, or no line shows that room under that parent, point SHALL go to the same line number as before. An avatar line shown above point is not counted.

#### Scenario: Room added above point
- **WHEN** point is on the line of `!x:s` (`sala-x`) under `!sub:s`, and a reload returns a tree with a new room listed above it
- **THEN** point is on the line of `!x:s` under `!sub:s`, and `d` targets `!x:s`

#### Scenario: Room removed above point
- **WHEN** point is on the line of `!x:s` and a reload returns a tree without `!off:s`, which was listed above it
- **THEN** point is on the line of `!x:s`

#### Scenario: Item at point removed
- **WHEN** the user removes `!geral:s` from `!sp:s` with `d`, and the reloaded tree lists `!geral:s` only under `!sub:s`
- **THEN** point stays on the same line number, which is now the line of `!off:s`, and does not move to `!geral:s` under `!sub:s`

#### Scenario: Last item removed
- **WHEN** the user removes the room on the last tree line and the buffer reloads
- **THEN** point is on the last line of the buffer

#### Scenario: Point on a non-item line
- **WHEN** point is on the title line or on the avatar line and the buffer reloads
- **THEN** point stays on that same line, as it did before this change

#### Scenario: Unchanged tree
- **WHEN** point is on a tree line and the buffer reloads with the same tree, with or without an avatar shown
- **THEN** point is on the same item

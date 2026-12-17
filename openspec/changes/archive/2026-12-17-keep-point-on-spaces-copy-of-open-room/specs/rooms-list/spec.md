# Spec Delta

## MODIFIED Requirements

### Requirement: Point after re-render
When the room list re-renders, point SHALL move to the line of the room or section header it was on, and the window start SHALL stay on the same line number unless that leaves point outside the window. When the room is shown in more than one section, point SHALL go to its line in the section point was in, if the room is still shown there, and otherwise to its first line. If that room or header is no longer shown, point SHALL go to the same line number and column as before.

#### Scenario: Sync re-sorts a section
- **GIVEN** point is on room `B` in Rooms
- **WHEN** a sync gives another room newer activity and the list re-renders with `B` one line lower
- **THEN** point is on the line of `B`

#### Scenario: Room opened in a buffer
- **GIVEN** point is on room `B` in Rooms
- **WHEN** `B` is opened in a room buffer and the list re-renders
- **THEN** point is on the line of `B` in Buffers

#### Scenario: Open room under an unfolded space
- **GIVEN** room `C` is open in a buffer, so it is listed in Buffers, and is also listed under an unfolded space in Spaces, and point is on the line of `C` under Spaces
- **WHEN** the list re-renders (a sync, a window resize or `g`)
- **THEN** point is on the line of `C` under Spaces, not on its line in Buffers

#### Scenario: Open room in Buffers stays in Buffers
- **GIVEN** room `C` is open in a buffer and also listed under an unfolded space, and point is on the line of `C` in Buffers
- **WHEN** the list re-renders
- **THEN** point is on the line of `C` in Buffers

#### Scenario: Space child opened from its Spaces line
- **GIVEN** room `C` is listed under an unfolded space and is not open, and point is on the line of `C` under Spaces
- **WHEN** `C` is opened in a room buffer and the list re-renders
- **THEN** point is on the line of `C` under Spaces, not on its line in Buffers

#### Scenario: Space child in Rooms stays in Rooms
- **GIVEN** room `C` is listed under an unfolded space and is not open, and point is on the line of `C` in Rooms
- **WHEN** the list re-renders
- **THEN** point is on the line of `C` in Rooms, not on its line under Spaces

#### Scenario: Room no longer shown
- **GIVEN** point is on room `B`
- **WHEN** the user leaves `B` and the list re-renders without it
- **THEN** point is on the same line number as before

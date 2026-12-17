# Spec Delta

## ADDED Requirements

### Requirement: Point after re-render
When the room list re-renders, point SHALL move to the line of the room or section header it was on, and the window start SHALL stay on the same line number unless that leaves point outside the window. If that room or header is no longer shown, point SHALL go to the same line number and column as before.

#### Scenario: Sync re-sorts a section
- **GIVEN** point is on room `B` in Rooms
- **WHEN** a sync gives another room newer activity and the list re-renders with `B` one line lower
- **THEN** point is on the line of `B`

#### Scenario: Room opened in a buffer
- **GIVEN** point is on room `B` in Rooms
- **WHEN** `B` is opened in a room buffer and the list re-renders
- **THEN** point is on the line of `B` in Buffers

#### Scenario: Room no longer shown
- **GIVEN** point is on room `B`
- **WHEN** the user leaves `B` and the list re-renders without it
- **THEN** point is on the same line number as before

### Requirement: Point stays when a room leaves Buffers
When the room list re-renders and the room under point was in Buffers before but is no longer in Buffers, point SHALL stay on the same line number and column as before, and the window start SHALL stay on the same line number. Point MUST NOT follow the room to its new section. This takes precedence over "Point after re-render".

#### Scenario: Close the chat of a room far down the list
- **GIVEN** room `Z` is open in a buffer, its normal section is Low priority far below the visible part of the list, and point is on `Z` in Buffers
- **WHEN** the user presses `q` in the chat buffer of `Z` and the list re-renders
- **THEN** point is on the same line number as before, near the Buffers section, and the window start has not moved

#### Scenario: Another chat stays open
- **GIVEN** rooms `A` and `Z` are open in buffers, `A` listed first, and point is on `Z`
- **WHEN** the chat of `Z` is closed and the list re-renders
- **THEN** point is on the same line number as before and does not jump to `Z` in its normal section

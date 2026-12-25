# Spec Delta

## ADDED Requirements

### Requirement: Call icon on room lines
While a room has an active call (see matrix-events "Call member state"), its room line SHALL show ` <call icon>` right after the name and before the relative time, using the `call` icon in the `neoment-room-call` face. Whether the call is active SHALL be judged at the render's time, and rendering SHALL not change the room's call members. This holds in every section, including the Spaces tree. Invited rooms SHALL show no call icon.

#### Scenario: Room with an active call
- **WHEN** the room "dev" has an active call and activity 5 minutes ago
- **THEN** its line shows `dev`, then the call icon in the `neoment-room-call` face, then ` 5m`

#### Scenario: Call ends
- **WHEN** the only call member of "dev" leaves
- **THEN** the line of "dev" no longer shows the call icon after the next render

#### Scenario: Plain call icon
- **WHEN** `neoment-icons` is set to `neoment-plain-icons` and a room has an active call
- **THEN** its line shows `☎` after the name

### Requirement: Open a room's call from the rooms list
In `neoment-rooms-mode`, `Z` SHALL open the call of the room on the current line, as the room buffer's `Z` does (see message-actions). It works on joined and invited room lines. Without a room on the line it SHALL show `No room found on this line. Position the cursor directly over the room name.`.

#### Scenario: Open a call from the list
- **WHEN** the user presses `Z` on the line of `!abc:s`
- **THEN** the browser is asked to open `https://app.element.io/#/room/%21abc%3As`

#### Scenario: No room on the line
- **WHEN** the user presses `Z` on a section header line
- **THEN** `No room found on this line. Position the cursor directly over the room name.` is shown and no browser is opened

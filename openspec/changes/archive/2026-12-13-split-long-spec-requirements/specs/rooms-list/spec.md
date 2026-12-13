## ADDED Requirements

### Requirement: Rooms list room actions
In `neoment-rooms-mode`, these keys SHALL act on the room on the current line:
- RET opens the room or space, or answers an invite
- `a`/`l` toggle the `m.favourite`/`m.lowpriority` tags
- `d` toggles `is_direct` locally only
- `i` opens room info
- `N` opens the room notification settings
- `r` toggles read
- `u` refreshes room state

Without a room on the line, actions SHALL show `No room found on this line. Position the cursor directly over the room name.`.

#### Scenario: Favourite an invite
- **WHEN** the user presses `a` on an invited room
- **THEN** `You cannot add an invited room to favorites.` is shown

#### Scenario: Toggle direct locally
- **WHEN** the user presses `d` on a non-DM room
- **THEN** `<name> marked as direct` is shown and no request is sent

#### Scenario: Room settings for invite
- **WHEN** the user presses `N` on an invited room
- **THEN** `Notification settings are available after joining the room.` is shown

### Requirement: Rooms list general keys
In `neoment-rooms-mode`, these keys SHALL be bound:
- `q` closes the window
- `f`/`F` open the pickers
- `n`/`p` move to the next/previous room, space or section line, skipping preview lines
- `M-n` opens the global notification settings
- `s` changes presence

#### Scenario: Close the rooms list
- **WHEN** the user presses `q` in the rooms list
- **THEN** the rooms list window is closed

## REMOVED Requirements

### Requirement: Rooms list actions
**Reason**: Its description exceeded the 500-character limit of strict validation; it is split into requirements that each state one behavior, with no change in behavior.
**Migration**: See the ADDED requirements "Rooms list room actions", "Rooms list general keys", which hold its text and all of its scenarios.

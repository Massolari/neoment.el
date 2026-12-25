# Spec Delta

## ADDED Requirements

### Requirement: Open the room's call
`neoment-room-mode` SHALL bind `Z` to a named command that opens the room's call in a browser with `browse-url`. The URL is `neoment-call-url-format` (default `https://app.element.io/#/room/%s`) with each `%s` replaced by the URL-encoded room id. Other text in the format, a literal `%` included, SHALL be kept as is. The command SHALL work from any point in a room or thread buffer, whether or not a call is active, and SHALL not move point.

#### Scenario: Open the call
- **WHEN** the user presses `Z` anywhere in the buffer of `!abc:s`
- **THEN** `browse-url` is called with `https://app.element.io/#/room/%21abc%3As` and point stays where it was

#### Scenario: No active call
- **WHEN** the user presses `Z` in a room with no active call
- **THEN** the call URL is still opened, so the user can start a call there

#### Scenario: Custom URL format
- **WHEN** `neoment-call-url-format` is `https://call.example.org/room/%s` and the user presses `Z` in `!abc:s`
- **THEN** `browse-url` is called with `https://call.example.org/room/%21abc%3As`

#### Scenario: Literal percent in the URL format
- **WHEN** `neoment-call-url-format` is `https://call.example.org/%23/room/%s` and the user presses `Z` in `!abc:s`
- **THEN** `browse-url` is called with `https://call.example.org/%23/room/%21abc%3As`

#### Scenario: From a thread buffer
- **WHEN** the user presses `Z` in a thread buffer of `!abc:s`
- **THEN** the call URL of `!abc:s` is opened

### Requirement: Open call entry in the room command menu
The *Room* group of the room command menu SHALL have `Z` "Open call in browser", which runs the same command as the room key `Z`.

#### Scenario: Open call from the menu
- **WHEN** the user presses `M Z` in a room buffer
- **THEN** the room's call URL is opened, as with `Z`

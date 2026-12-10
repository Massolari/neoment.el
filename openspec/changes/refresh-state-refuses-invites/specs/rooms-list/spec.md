# Spec Delta

## ADDED Requirements

### Requirement: Refresh room state refuses invites
On an invited room, `u` SHALL show `You cannot refresh the state of an invited room.`. It MUST NOT send a request and MUST NOT add the invited room to the joined rooms. For invited rooms, this requirement takes precedence over "Refresh room state".

#### Scenario: Refresh an invite
- **WHEN** the user presses `u` on an invited room
- **THEN** `You cannot refresh the state of an invited room.` is shown, no request is sent, and the invited room is not added to the joined rooms

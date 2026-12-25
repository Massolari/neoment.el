# Spec Delta

## ADDED Requirements

### Requirement: Go to an unloaded replied message
When the replied message is not shown, `R` SHALL go to it as in room-timeline "Go to an event", with no question: one context request, then point on the parent in the room buffer. On failure the message of room-timeline "Event not found" SHALL be shown and point SHALL not move.

#### Scenario: Parent from last month
- **WHEN** the user presses `R` on a reply whose parent is not loaded
- **THEN** no question is asked, one context request is sent, and point is on the parent in a detached view

#### Scenario: Parent not visible
- **WHEN** the context request fails with `M_NOT_FOUND`
- **THEN** `The message could not be found or you cannot see it` is shown and the buffer does not change

### Requirement: Replied message outside the thread
In a thread buffer, `R` on a reply whose parent is not in the thread SHALL go to the parent in the room buffer of the same room, selecting it and loading the parent's window when the room buffer does not show it.

#### Scenario: Parent in the main timeline
- **WHEN** the user presses `R` in a thread buffer on a reply that quotes a main-timeline message
- **THEN** the room buffer is selected with point on that message

### Requirement: Room mode timeline keys
`neoment-room-mode` SHALL bind `>` to load newer messages of a detached view and `.` to return to the live timeline. In the live view `>` SHALL move point to the end of the buffer, as `special-mode` does. Each SHALL call a named interactive command.

#### Scenario: Newer messages key
- **WHEN** the user presses `>` in a detached view
- **THEN** `neoment-room-load-newer` loads the next newer page

#### Scenario: Newer messages key in the live view
- **WHEN** the user presses `>` in the live view
- **THEN** point moves to the end of the buffer and no request is sent

#### Scenario: Live key
- **WHEN** the user presses `.` in a detached view
- **THEN** `neoment-room-goto-live` shows the live timeline

### Requirement: Timeline entries in the room command menu
`neoment-room-menu` SHALL list `>` "Load newer messages" and `.` "Go to latest messages" in its *Navigate* group, running the same commands as the room keys. The `>` entry SHALL be inapt in the live view.

#### Scenario: Live view menu
- **WHEN** the user presses `M` in the live view
- **THEN** the *Navigate* group shows `>` "Load newer messages" as inapt and `.` "Go to latest messages" as usable

#### Scenario: Go to latest from the menu
- **WHEN** the user presses `M .` in a detached view
- **THEN** the live timeline is shown, as with `.`

## REMOVED Requirements

### Requirement: Load history to find replied message
**Reason**: Paging back one page per question is replaced by one context request around the parent (issue #321).
**Migration**: `R` reaches an unloaded parent at once; see "Go to an unloaded replied message". `P` and `>` page from there.

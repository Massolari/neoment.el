# Spec Delta

## ADDED Requirements

### Requirement: Zoomed avatar size
The avatar zoomed with `z` SHALL be no wider than the window body and no taller than the window body height minus three lines of the frame's character height, and at least one line tall, so the title line and the line after the avatar stay visible with it. The size SHALL be taken when `z` is pressed; it does not follow later window resizes.

#### Scenario: Zoomed avatar leaves room for the title and the next line
- **WHEN** the avatar is shown in a graphical window and the user presses `z`
- **THEN** the avatar's max width is the window body width
- **AND** its max height is the window body height minus three lines

#### Scenario: Zoom in a very small window
- **WHEN** the window body is at most three lines tall and the user presses `z`
- **THEN** the avatar's max height is one line

## MODIFIED Requirements

### Requirement: Avatar actions
`o` SHALL open the avatar with the attachment handler (origin `avatar`), or show `No avatar image to open`. `z` SHALL toggle the avatar between 16×8 and the zoomed size, or show `No avatar image to zoom`. Only `mxc://` avatars are downloaded. `f`/`F` open the pickers.

#### Scenario: No avatar
- **WHEN** the room has no avatar and the user presses `o`
- **THEN** `No avatar image to open` is shown

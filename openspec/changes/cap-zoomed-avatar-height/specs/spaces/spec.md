# Spec Delta

## ADDED Requirements

### Requirement: Space avatar zoom
`z` in the space buffer SHALL toggle the avatar between 16×8 and the zoomed size, swapping the image in place so point does not move, or show `No avatar image to zoom`. The zoomed avatar SHALL be no wider than the window body and no taller than the window body height minus three lines (at least one line), so the space name and the line after the avatar stay visible with it. The size is taken when `z` is pressed; it does not follow later window resizes.

#### Scenario: Zoomed avatar leaves room for the name and the next line
- **WHEN** the space avatar is shown in a graphical window and the user presses `z`
- **THEN** the avatar's max width is the window body width
- **AND** its max height is the window body height minus three lines of the frame's character height

#### Scenario: Zoom out
- **WHEN** the avatar is zoomed and the user presses `z`
- **THEN** the avatar is shown at 16×8 again and point stays where it was

#### Scenario: No avatar to zoom
- **WHEN** no avatar image is shown and the user presses `z`
- **THEN** `No avatar image to zoom` is shown

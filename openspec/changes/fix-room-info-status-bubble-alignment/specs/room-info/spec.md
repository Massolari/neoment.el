# Spec Delta

## ADDED Requirements

### Requirement: Status bubble edges match the line
In GUI frames that can display SVG images, the left cap, content background and right cap of every active Status bubble (Favorite, Low Priority, Direct Message) SHALL cover the same rows, from the top to the bottom of the bubble's line, measured in the window that shows the room info buffer. Each cap SHALL stay one column wide and keep the edge shape and border face colours. The buffer text SHALL stay unchanged.

#### Scenario: Favourite room in a GUI frame
- **WHEN** a favourite room's info buffer is shown in a GUI frame with SVG support whose default font is taller than the icon font
- **THEN** both caps of the Favorite bubble have the same top and bottom as its content background, and the line text, the edge characters, the icon, `Favorite` and the `[a] toggle` hint, is the same as before

#### Scenario: Low priority and direct message
- **WHEN** the room is low priority, or a direct message, and its info buffer is shown in such a frame
- **THEN** the caps of the Low Priority, or Direct Message, bubble also span its line

#### Scenario: Status toggled on
- **WHEN** the user presses `a`, `l` or `d` and the status becomes active
- **THEN** the newly active bubble's caps span its line after the re-render

#### Scenario: Rendered before it was shown
- **WHEN** the room info buffer was rendered while no window showed it, and a window in a GUI frame with SVG support then shows it
- **THEN** the buffer is rendered again once, and the active bubbles' caps span their lines in that window

#### Scenario: Text scale change
- **WHEN** the user presses `C-x C-+` or `C-x C--` in a room info buffer shown in a GUI frame
- **THEN** the buffer is re-rendered once, the caps take the new line height, and point stays on the same line

#### Scenario: Terminal or no SVG
- **WHEN** the room info buffer is shown in a terminal frame, or Emacs cannot display SVG images
- **THEN** the active bubbles use the edge characters as glyphs, as before, with no `display` property on them

#### Scenario: Inactive status unchanged
- **WHEN** a status is not active
- **THEN** its line is drawn in the comment face without bubble edges, as before

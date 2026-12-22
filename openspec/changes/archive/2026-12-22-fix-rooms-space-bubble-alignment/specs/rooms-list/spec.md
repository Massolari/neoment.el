# Spec Delta

## ADDED Requirements

### Requirement: User line bubble edges match the line
In graphical frames that can display SVG images, the left cap, content background and right cap of the user line bubble SHALL cover the same rows, from the top to the bottom of the line, measured in the window that shows the rooms list, in any frame. Each cap SHALL stay one column wide and keep the edge shape and border face colours. The line text SHALL stay unchanged.

#### Scenario: Rooms list in a graphical frame
- **WHEN** the rooms list is shown in a graphical frame with SVG support whose default font is taller than the icon font
- **THEN** both caps of the user line bubble have the same top and bottom as its content background, and the line text, the edge characters, the name, the presence and the sync status, is the same as before

#### Scenario: Taller characters on the row
- **WHEN** the display name or the sync status icon is drawn with a font taller than the default font
- **THEN** the caps span the taller row

#### Scenario: Rendered before it was shown
- **WHEN** the rooms list was rendered while no window showed it, and a window in a graphical frame with SVG support then shows it
- **THEN** the list is rendered again, and the user line caps span the line in that window

#### Scenario: Text scale change
- **WHEN** the user presses `C-x C-+` or `C-x C--` in the rooms list shown in a graphical frame
- **THEN** the list is re-rendered once, the caps take the new line height, and point stays on the same line

#### Scenario: Terminal or no SVG
- **WHEN** the rooms list is shown in a terminal frame, or Emacs cannot display SVG images
- **THEN** the user line bubble uses the edge characters as glyphs, as before, with no `display` property on them

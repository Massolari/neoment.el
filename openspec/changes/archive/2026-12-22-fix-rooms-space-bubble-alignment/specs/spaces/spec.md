# Spec Delta

## ADDED Requirements

### Requirement: Space badge edges match the line
In graphical frames that can display SVG images, the left cap, content background and right cap of every `Joined`, `Suggested` and `Preview` bubble in the space tree SHALL cover the same rows, from the top to the bottom of its tree line, measured in the window that shows the space buffer, in any frame. Each cap SHALL stay one column wide and keep the edge shape and border face colours. The line text SHALL stay unchanged.

#### Scenario: Badges in a graphical frame
- **WHEN** a space buffer whose tree has a joined, a suggested and a world-readable room is shown in a graphical frame with SVG support whose default font is taller than the icon font
- **THEN** both caps of each `Joined`, `Suggested` and `Preview` bubble have the same top and bottom as its content background, and each tree line's text is the same as before

#### Scenario: Several badges on one line
- **WHEN** a tree line shows both the `Joined` and the `Suggested` bubble
- **THEN** both bubbles' caps span the same rows

#### Scenario: Taller characters on the line
- **WHEN** a room name or topic on a tree line is drawn with a font taller than the default font, such as an emoji
- **THEN** the caps of that line's bubbles span the taller line

#### Scenario: Terminal or no SVG
- **WHEN** the space buffer is shown in a terminal frame, or Emacs cannot display SVG images
- **THEN** the bubbles use the edge characters as glyphs, as before, with no `display` property on them

### Requirement: Space buffer re-rendered for its window
The space buffer SHALL be rendered again from the hierarchy it already has, without requesting it again, once a window first shows it after it was rendered while hidden, and after a `text-scale-mode` change while a graphical window shows it. Point SHALL stay on the same item, as in Point across re-renders, and an avatar that was shown SHALL be shown again, once. The window that shows the buffer SHALL keep its start on the same line, not counting the avatar line.

#### Scenario: Hierarchy loaded while hidden
- **WHEN** the hierarchy of a space finishes loading while its buffer is hidden, and a window in a graphical frame with SVG support then shows the buffer
- **THEN** the buffer is rendered again once with no new hierarchy request, and its bubbles' caps span their lines in that window

#### Scenario: Text scale change
- **WHEN** the user presses `C-x C-+` or `C-x C--` in a space buffer shown in a graphical frame
- **THEN** the buffer is re-rendered once with no new hierarchy request, the caps take the new line height, point stays on its item, and the buffer shows at most one avatar

#### Scenario: Scrolled window
- **WHEN** the space buffer is scrolled down in its window and is re-rendered from the cached hierarchy
- **THEN** the window start stays on the same line, not counting the avatar line, and point stays on its item

#### Scenario: Still loading
- **WHEN** the text scale changes in a space buffer that still shows `Loading space...`
- **THEN** the buffer text is unchanged

#### Scenario: Terminal frame
- **WHEN** the text scale changes in a space buffer shown only in a terminal frame
- **THEN** no re-render is scheduled

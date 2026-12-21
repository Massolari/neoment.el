## ADDED Requirements

### Requirement: Reaction bubble edges match the line
In GUI frames that can display SVG images, the left cap, content background and right cap of every reaction bubble SHALL cover the same rows, from the top to the bottom of the reaction line, whatever glyphs the line contains. Each cap SHALL stay one column wide, keep the shape of the edge in use (rounded, or the `▐`/`▌` half block) and the border face colours, and the buffer text SHALL stay unchanged.

#### Scenario: Emoji reaction in a GUI frame
- **WHEN** a message has a ❤️ reaction and the room is shown in a GUI frame with SVG support
- **THEN** both caps of the ❤️ bubble have the same top and bottom as its content background, and the bubble text still reads `❤️` between the two edge characters

#### Scenario: Mixed bubbles on one line
- **WHEN** a reaction line holds a ❤️ bubble and a `:party:` text bubble
- **THEN** the caps of both bubbles are as tall as the line, so neither bubble shows a step

#### Scenario: Fallback edges
- **WHEN** U+E0B6 cannot be displayed and the edges fall back to `▐` and `▌`
- **THEN** the caps keep the half-block shape and also cover the full line height

#### Scenario: Text-only line keeps its height
- **WHEN** a reaction line holds only text labels or custom reaction images
- **THEN** the line is no taller than a text line

#### Scenario: Terminal or no SVG
- **WHEN** the room is shown in a terminal frame, or Emacs cannot display SVG images
- **THEN** the bubbles use the edge characters as glyphs, as before, with no `display` property on them

#### Scenario: Theme switch keeps cap colours
- **WHEN** the user loads a different theme after the reaction line was rendered
- **THEN** the caps take the new bubble and default background colours without a re-render

# Spec Delta

## ADDED Requirements

### Requirement: Attachment and thread bubble edges match the line
In GUI frames that can display SVG images, the left cap, content background and right cap of every attachment bubble, in a message or in a reply quote, and of the thread indicator SHALL cover the same rows, from the top to the bottom of the bubble's line. Each cap SHALL stay one column wide and keep the edge shape and border face colours. The buffer text SHALL stay unchanged.

#### Scenario: Audio bubble in a GUI frame
- **WHEN** a message has an `m.audio` attachment and the room is shown in a GUI frame with SVG support whose default font is taller than the icon font
- **THEN** both caps of the audio bubble have the same top and bottom as its content background, and the bubble text still reads `  Audio[: f] │ <dur> │ <size>` between the two edge characters

#### Scenario: Other attachment types
- **WHEN** a message has an image, file, video or location attachment in such a frame
- **THEN** the caps of its bubble also span the bubble's line

#### Scenario: Quoted attachment bubble
- **WHEN** Bob replies to Alice's audio message and the room is shown in such a frame
- **THEN** the caps of the quoted audio bubble on the `┃ ` line also span that line

#### Scenario: Thread indicator
- **WHEN** a message has thread replies and the room is shown in such a frame
- **THEN** the caps of the `↳ <n> replies` bubble span its line

#### Scenario: Bubble line keeps its height
- **WHEN** an attachment bubble holds only default-font text and icon glyphs
- **THEN** its line is no taller than a text line

#### Scenario: Text scale change
- **WHEN** the user scales the text of a room buffer that shows an attachment bubble in a GUI frame
- **THEN** the buffer is re-rendered once, the caps take the new line height, and point stays on the same message text

#### Scenario: Terminal or no SVG
- **WHEN** the room is shown in a terminal frame, or Emacs cannot display SVG images
- **THEN** attachment and thread bubbles use the edge characters as glyphs, as before, with no `display` property on them

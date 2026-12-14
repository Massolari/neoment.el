## ADDED Requirements

### Requirement: Space avatar fetched when shown
The space avatar SHALL be downloaded only while the space buffer is shown in a window of a graphical frame, on any frame. When the hierarchy is rendered while the buffer is not shown in such a window, the avatar SHALL be fetched and shown as soon as the buffer is shown in one. This follows the rules of Space avatar, including that the buffer never shows more than one avatar.

#### Scenario: Buffer hidden while the hierarchy loads
- **WHEN** the space has avatar `mxc://s/av`, the user switches to another buffer before the hierarchy finishes loading, and later shows the space buffer again in a graphical frame
- **THEN** nothing is downloaded while the buffer is hidden, and once it is shown `mxc://s/av` is downloaded and exactly one avatar appears on the line after the space name

#### Scenario: Shown again with the avatar already present
- **WHEN** a space buffer that already shows its avatar is hidden and shown again
- **THEN** the buffer still shows exactly one avatar

#### Scenario: Shown again in a terminal frame
- **WHEN** the hierarchy was rendered while the space buffer was hidden and the buffer is then shown only in a terminal frame
- **THEN** no avatar is downloaded and no avatar line is shown

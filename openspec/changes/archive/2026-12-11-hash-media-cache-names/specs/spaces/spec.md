# Spec Delta

## MODIFIED Requirements

### Requirement: Space avatar actions
In the space buffer, `o` SHALL open the space avatar with the attachment handler (origin `avatar`, see `media-attachments` Open mxc image, named after the space name), or show `No avatar image to open` when the space has no `mxc://` avatar. `z` SHALL toggle the shown avatar between 16×8 and the window size in place, without moving point, or show `No avatar image to zoom` when no avatar is shown. The zoom state survives a reload; a failed resize changes nothing (see scenario).

#### Scenario: Open avatar
- **WHEN** the space avatar is `mxc://s/av` and the user presses `o`
- **THEN** `mxc://s/av` is downloaded and passed to the attachment handler with origin `avatar`

#### Scenario: Open a WebP avatar
- **WHEN** the space `Neovim Brasil` has an avatar that is a WebP image and the user presses `o`
- **THEN** the attachment handler gets a file ending in `.webp`, with `:filename` `Neovim_Brasil.webp` and `:mimetype` `image/webp`

#### Scenario: No avatar to open
- **WHEN** the space has no `mxc://` avatar and the user presses `o`
- **THEN** `No avatar image to open` is shown

#### Scenario: Zoom avatar
- **WHEN** an avatar is shown and the user presses `z`
- **THEN** the avatar is resized to fit the window, and pressing `z` again restores the 16×8 size, with exactly one avatar shown each time

#### Scenario: Zoom image cannot be made
- **WHEN** an avatar is shown, its cached file can no longer be made into an image, and the user presses `z`
- **THEN** the avatar stays as it was, the zoom state does not change, and `Cannot zoom the avatar image` is shown

#### Scenario: No avatar to zoom
- **WHEN** no avatar is shown (for example, in a terminal frame) and the user presses `z`
- **THEN** `No avatar image to zoom` is shown

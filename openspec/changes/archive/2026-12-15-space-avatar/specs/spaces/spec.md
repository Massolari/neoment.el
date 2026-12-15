# Spec Delta

## MODIFIED Requirements

### Requirement: Space layout
The buffer SHALL show, in order: the space name (title face), the space avatar line when one is shown (see Space avatar), an empty line, `Topic:` (bold), then the non-empty topic lines or `No topic`, an empty line, `Rooms:` (bold), then the tree. Each tree line is `<indent><icon>  <name> (<n> members)`, followed by ` - <first topic line...>` in the comment face when there is a topic. The root space comes first. Joined rooms carry an inline `Joined` bubble.

#### Scenario: Unnamed child
- **WHEN** a child has an empty name and is unknown locally
- **THEN** it is shown as `(No Name)`

#### Scenario: Empty space
- **WHEN** the hierarchy has no children
- **THEN** `  No rooms in this space` is shown

## ADDED Requirements

### Requirement: Space avatar
In a graphical frame, the space buffer SHALL show the space's avatar on its own line right after the space name, 16×8 by default. The avatar is the first `mxc://` URL among the hierarchy root entry's `avatar_url` and the space's locally known avatar, in that order; only that avatar is downloaded. With no such avatar, in a terminal frame, or when the download fails, no avatar line or placeholder is shown. The buffer SHALL never show more than one avatar.

#### Scenario: Avatar from the hierarchy
- **WHEN** the space buffer of `!sp:s` is shown in a graphical frame and the hierarchy root entry has `avatar_url` `mxc://s/av`
- **THEN** `mxc://s/av` is downloaded and its image appears on the line after the space name, before the empty line that precedes `Topic:`

#### Scenario: Fallback to the local avatar
- **WHEN** the hierarchy root entry has no `avatar_url` and the locally known space room has avatar `mxc://s/local`
- **THEN** the image of `mxc://s/local` is shown

#### Scenario: Non-mxc root avatar with a local avatar
- **WHEN** the hierarchy root entry has `avatar_url` `https://evil/x.png` and the locally known space room has avatar `mxc://s/local`
- **THEN** the image of `mxc://s/local` is shown and `https://evil/x.png` is not downloaded

#### Scenario: No avatar
- **WHEN** neither the hierarchy root entry nor the local space room has an avatar
- **THEN** the buffer shows the space name followed directly by the empty line and `Topic:`

#### Scenario: Non-homeserver avatar
- **WHEN** the root avatar URL is `https://evil/x.png` and the space has no local `mxc://` avatar
- **THEN** nothing is downloaded and no avatar line is shown

#### Scenario: Terminal frame
- **WHEN** the space buffer is shown in a terminal frame
- **THEN** no avatar is downloaded and no avatar line is shown

#### Scenario: Download fails
- **WHEN** downloading the avatar returns an error
- **THEN** no avatar line is shown and the rest of the buffer is unchanged

#### Scenario: Reload
- **WHEN** the user presses `g` in a space buffer that shows an avatar
- **THEN** after the reload the buffer shows exactly one avatar, and point stays on its item; point on the title line stays on the title, and point anywhere on the avatar line does not move to the title

### Requirement: Space avatar actions
In the space buffer, `o` SHALL open the space avatar with the attachment handler (origin `avatar`, file `<space name>.png`), or show `No avatar image to open` when the space has no `mxc://` avatar. `z` SHALL toggle the shown avatar between 16×8 and the window size in place, without moving point, or show `No avatar image to zoom` when no avatar is shown. The zoom state survives a reload; a failed resize changes nothing (see scenario).

#### Scenario: Open avatar
- **WHEN** the space avatar is `mxc://s/av` and the user presses `o`
- **THEN** `mxc://s/av` is downloaded and passed to the attachment handler with origin `avatar`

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

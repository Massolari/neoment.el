# Spec Delta

## MODIFIED Requirements

### Requirement: Avatar actions
`o` SHALL open the avatar with the attachment handler (origin `avatar`, see `media-attachments` Open mxc image, named after the room's display name), or show `No avatar image to open`. `z` SHALL toggle the avatar between 16×8 and window size, or show `No avatar image to zoom`. Only `mxc://` avatars are downloaded. `f`/`F` open the pickers.

#### Scenario: No avatar
- **WHEN** the room has no avatar and the user presses `o`
- **THEN** `No avatar image to open` is shown

#### Scenario: Open a JPEG avatar
- **WHEN** the room `Dev Room` has an `mxc://` avatar that is a JPEG and the user presses `o`
- **THEN** the attachment handler gets a file ending in `.jpg`, with `:filename` `Dev_Room.jpg`, `:mimetype` `image/jpeg` and origin `avatar`

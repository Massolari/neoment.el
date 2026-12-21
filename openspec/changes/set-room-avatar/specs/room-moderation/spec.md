# Spec Delta

## ADDED Requirements

### Requirement: Set the room avatar from a file
Set room avatar SHALL read a file with `Avatar image: ` (file name completion, existing file required), upload it with `POST /_matrix/media/v3/upload` and then `PUT /rooms/<r>/state/m.room.avatar/` with `{url, info}`. `info` SHALL hold the `mimetype` detected from the file content and the `size` in bytes, plus `w` and `h` in pixels when Emacs can measure the image. Success SHALL show `Room avatar changed`. A path that does not exist SHALL show `File does not exist: <path>` and one that exists but is not a regular file, such as a directory, `Not a file: <path>`; nothing is sent.

#### Scenario: Set a PNG avatar
- **WHEN** the user sets the avatar of `!r:s` to `cat.png`, a 2048-byte 64×48 PNG, and the upload answers `mxc://s/new`
- **THEN** `PUT /rooms/!r:s/state/m.room.avatar/` is sent with `{"url": "mxc://s/new", "info": {"mimetype": "image/png", "size": 2048, "w": 64, "h": 48}}` and `Room avatar changed` is shown

#### Scenario: Size unknown to Emacs
- **WHEN** the image dimensions cannot be measured, for example in a terminal frame
- **THEN** `info` holds only `mimetype` and `size`

#### Scenario: Directory picked
- **WHEN** the user picks the directory `/tmp/pics/`
- **THEN** `Not a file: /tmp/pics/` is shown and nothing is uploaded

### Requirement: Set the room avatar from the clipboard
Set room avatar from the clipboard SHALL save the clipboard image to a temporary PNG as the clipboard image upload does, then upload it and send it as set room avatar does. Its errors (such as `No image found in clipboard`) SHALL be shown and nothing sent. The temporary file SHALL be deleted exactly once, after the upload has answered or failed, or when the file is not an image.

#### Scenario: Clipboard image
- **WHEN** the clipboard holds a PNG image and the user sets the avatar from the clipboard
- **THEN** the image is uploaded, `m.room.avatar` is sent with its `mxc://` URL and the temporary file is deleted

#### Scenario: No image in the clipboard
- **WHEN** the clipboard holds only text
- **THEN** `No image found in clipboard` is shown and no request is sent

#### Scenario: Clipboard upload fails
- **WHEN** the upload of the clipboard image answers 413
- **THEN** the temporary file is deleted and no `m.room.avatar` is sent

### Requirement: Avatar file must be an image
Before uploading, set room avatar SHALL check the file content is a PNG, JPEG, GIF or WebP image, or that the `file` tool reports an `image/` type. Otherwise it SHALL show `Not an image: <file>` and send nothing.

#### Scenario: Text file
- **WHEN** the user picks `notes.txt` as the avatar
- **THEN** `Not an image: notes.txt` is shown and nothing is uploaded

### Requirement: Avatar upload errors
When the upload fails, set room avatar SHALL show `Failed to upload the avatar: <error>`, with the server's message (for example `M_TOO_LARGE`), and send no state event. An upload answer without an `mxc://` `content_uri` SHALL show `Failed to upload the avatar: no content URI` and send no state event. When the state event fails, the error SHALL follow the forbidden responses rule with the action `change the avatar`.

#### Scenario: File too large
- **WHEN** the upload answers 413 with `M_TOO_LARGE` and `File too large`
- **THEN** `Failed to upload the avatar: File too large` is shown as an error and no `m.room.avatar` is sent

#### Scenario: No content URI
- **WHEN** the upload succeeds but its answer has no `mxc://` `content_uri`
- **THEN** `Failed to upload the avatar: no content URI` is shown as an error and no `m.room.avatar` is sent

### Requirement: Remove the room avatar
Remove room avatar SHALL ask `Remove the avatar of <room>? ` with `y-or-n-p` and, on yes, `PUT /rooms/<r>/state/m.room.avatar/` with the empty content `{}`. Success SHALL show `Room avatar removed`. Any avatar URL, even one that is not `mxc://`, SHALL be removable. A room without an avatar SHALL show `<room> has no avatar` and ask nothing.

#### Scenario: Remove after confirming
- **WHEN** `Dev` has an avatar and the user removes it and answers `y`
- **THEN** `PUT /rooms/<r>/state/m.room.avatar/` is sent with `{}` and `Room avatar removed` is shown

#### Scenario: Remove an avatar that is not mxc
- **WHEN** the avatar of `Dev` is `https://example.org/a.png` and the user removes it and answers `y`
- **THEN** `PUT /rooms/<r>/state/m.room.avatar/` is sent with `{}`

#### Scenario: Decline
- **WHEN** the user answers `n`
- **THEN** nothing is sent

#### Scenario: No avatar to remove
- **WHEN** `Dev` has no avatar and the user removes it
- **THEN** `Dev has no avatar` is shown and nothing is asked

### Requirement: Avatar permission refused before prompting
Set and remove room avatar SHALL first check that the user may send `m.room.avatar` (its `events` level, else `state_default`). When not, they SHALL show `You need power level <n> to change the avatar in <room>` before any prompt, upload or request.

#### Scenario: Level too low
- **WHEN** `m.room.avatar` requires level 50 and the user has level 0 in `Dev`
- **THEN** `You need power level 50 to change the avatar in Dev` is shown and no file is asked

### Requirement: New avatar shown at once
After the server accepts a new or removed avatar, the client SHALL set the room's avatar URL to the sent URL, or to none, and re-render the room's buffers and its open room info buffer, without waiting for the sync.

#### Scenario: Room info shows the new avatar
- **WHEN** the room info buffer of `Dev` is open and setting the avatar to `mxc://s/new` succeeds
- **THEN** the buffer re-renders and downloads `mxc://s/new` for the avatar line

#### Scenario: Room info after removal
- **WHEN** removing the avatar of `Dev` succeeds with its room info buffer open
- **THEN** the buffer shows `No image`

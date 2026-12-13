# Spec Delta

## MODIFIED Requirements

### Requirement: Authenticated media download
Media SHALL be downloaded from `<hs>/_matrix/client/v1/media/download/<server>/<id>` with the `Authorization` header and stored under `<cache>/neoment/media/`. Images for display SHALL be cached by `mxc://` URL. Every stored file SHALL belong to exactly one `mxc://` URL (see Media file names): a file stored for one URL is never reused for another URL, even when the caller asks for the same name.

#### Scenario: Same image twice
- **WHEN** two messages reference the same `mxc://` image
- **THEN** it is downloaded once

#### Scenario: Same name, different media
- **WHEN** `mxc://s/a1` is downloaded under the name `General.png`, and then `mxc://s/a2` is downloaded under the same name
- **THEN** `mxc://s/a2` is fetched from the homeserver and stored in a different file, and the file of `mxc://s/a1` is not returned for it

#### Scenario: Same name, same media
- **WHEN** `mxc://s/a1` is downloaded twice under the name `General.png`
- **THEN** it is fetched once and both downloads return the same file

## ADDED Requirements

### Requirement: Media file names
A file stored in the media directory SHALL be named `<stem>-<hash><ext>`, where `<hash>` is derived only from the `mxc://` URL and `<stem><ext>` is the requested name, sanitised as before. `<ext>` SHALL be the name's last extension when it is a dot followed by 1 to 15 ASCII letters or digits; otherwise the whole name is the stem. The stem SHALL be cut, never inside a character, so the name plus `.part` stays under 255 bytes.

#### Scenario: Extension kept after the hash
- **WHEN** `mxc://s/doc` is stored under the name `report.pdf`
- **THEN** the file name starts with `report-`, ends in `.pdf`, and contains the hash between them

#### Scenario: Name without extension
- **WHEN** `mxc://s/x` is stored under the name `notes`
- **THEN** the file name is `notes-<hash>`

#### Scenario: Unusual extension
- **WHEN** a name ends in `.` followed by more than 15 characters, or by characters that are not ASCII letters or digits
- **THEN** that part is kept in the stem and the file name has no extension after the hash

#### Scenario: Very long name
- **WHEN** a name has a 300-character stem and the extension `.png`
- **THEN** the file name, with `.part` appended, is shorter than 255 bytes and still ends in `.png`

#### Scenario: Long multibyte name
- **WHEN** a name has 200 three-byte characters followed by `.jpg`
- **THEN** the file name, with `.part` appended, is shorter than 255 bytes, is valid UTF-8, and ends in `.jpg`

#### Scenario: Empty name
- **WHEN** the name is empty
- **THEN** the stem is `media`

## MODIFIED Requirements

### Requirement: Open attachment
`o` (or mouse-1) on a spoiler link SHALL show its content in the echo area, and on any other non-`mxc://` link SHALL open the URL with `browse-url`. Otherwise, `o` on an `mxc://` emoticon or reaction SHALL open it as described in Open mxc image, with origin `emoticon`/`reaction`. Otherwise it uses the message attachment, downloads it to the media directory under the attachment file name (see Media file names; showing `Fetching attachment <f>...` and `Opening attachment <f>...`), and calls `neoment-on-open-attachment-function` with the path and the attachment, origin `message`. Locations pass the map URL.

#### Scenario: No attachment
- **WHEN** the message has no attachment
- **THEN** `No attachment on this message` is shown

#### Scenario: Location without URL
- **WHEN** a location attachment has no URL
- **THEN** `No URL for this location attachment` is shown

#### Scenario: Open a link
- **WHEN** the cursor is on the visible text `docs` of `[docs](https://example.org)` and the user presses `o`
- **THEN** `https://example.org` is opened with `browse-url` and no attachment is fetched

#### Scenario: Reveal a spoiler
- **WHEN** the cursor is on `Spoiler` of `[Spoiler](<the end>)` and the user presses `o`
- **THEN** the echo area shows `the end`

#### Scenario: Video named only in body
- **WHEN** the user presses `o` on an `m.video` with no `filename`, `body: "clip.mov"` and `mimetype: "video/quicktime"`
- **THEN** the file passed to `neoment-on-open-attachment-function` ends in `.mov`

#### Scenario: Open a GIF emoticon
- **WHEN** the user presses `o` on an emoticon titled `party` whose `mxc://` media is a GIF
- **THEN** the handler gets a file ending in `.gif`, with `:filename` `party.gif`, `:mimetype` `image/gif` and origin `emoticon`

#### Scenario: Edit replaces the attachment
- **WHEN** the user opens the attachment `report.pdf` of a message, the message is then edited to a new `mxc://` file also named `report.pdf`, and the user presses `o` again
- **THEN** the new file is downloaded and passed to the handler, not the earlier one

### Requirement: Open mxc image
Opening an `mxc://` image that is not a message attachment (an avatar, emoticon or reaction) SHALL download it only from the homeserver. It SHALL then call `neoment-on-open-attachment-function` with a file in the media directory named from `<sanitised name><ext>` (see Media file names) and an attachment whose `:type` is `image`, whose `:filename` is `<sanitised name><ext>` with the same length cap and no hash, and whose `:mimetype` is the image type (see Detected image type).

#### Scenario: JPEG avatar
- **WHEN** a room named `Dev Room` has an `mxc://` avatar whose bytes are a JPEG, and the user opens it
- **THEN** the handler gets a path whose name starts with `Dev_Room-` and ends in `.jpg`, `:mimetype` `image/jpeg`, `:filename` `Dev_Room.jpg` and origin `avatar`

#### Scenario: WebP reaction
- **WHEN** the user opens a custom reaction with shortcode `:blob:` whose media is a WebP image
- **THEN** the handler gets a file ending in `.webp`, with `:filename` `blob.webp`, `:mimetype` `image/webp` and origin `reaction`

#### Scenario: Download fails
- **WHEN** downloading the image returns an error `boom`
- **THEN** `Error fetching attachment: boom` is shown and the handler is not called

#### Scenario: Detection or copy fails
- **WHEN** detecting the type or copying the file signals an error
- **THEN** `Error fetching attachment: <message>` is shown and the handler is not called

#### Scenario: Empty name
- **WHEN** the name is missing or sanitises to an empty string
- **THEN** `:filename` is `image<ext>` and the file name starts with `image-`

#### Scenario: Same name, different images
- **WHEN** two rooms are both named `Dev` with different avatars, and the user opens the avatar of the first and then of the second
- **THEN** the two opens pass two different files, and the first file still holds the first room's image

#### Scenario: Very long room name
- **WHEN** a room's display name is 300 characters long and the user opens its avatar
- **THEN** the handler is called with a file whose name is shorter than 255 bytes and ends in the image's extension, and no `File name too long` error is shown

# Spec Delta

## MODIFIED Requirements

### Requirement: Open attachment
`o` (or mouse-1) on a spoiler link SHALL show its content in the echo area, and on any other non-`mxc://` link SHALL open the URL with `browse-url`. Otherwise, `o` on an `mxc://` emoticon or reaction SHALL open it as described in Open mxc image, with origin `emoticon`/`reaction`. Otherwise it uses the message attachment, downloads it to `<event_id><attachment file name>` in the media directory (showing `Fetching attachment <f>...` and `Opening attachment <f>...`), and calls `neoment-on-open-attachment-function` with the path and the attachment, origin `message`. Locations pass the map URL.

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
- **THEN** the handler gets a file named `party.gif` with `:mimetype` `image/gif` and origin `emoticon`

## ADDED Requirements

### Requirement: Open mxc image
Opening an `mxc://` image that is not a message attachment (an avatar, emoticon or reaction) SHALL download it only from the homeserver. It SHALL then call `neoment-on-open-attachment-function` with a file named `<sanitised name><ext>` in the media directory and an attachment whose `:type` is `image`, whose `:filename` is that file name and whose `:mimetype` is the image type (see Detected image type).

#### Scenario: JPEG avatar
- **WHEN** a room named `Dev Room` has an `mxc://` avatar whose bytes are a JPEG, and the user opens it
- **THEN** the handler gets a path ending in `Dev_Room.jpg`, `:mimetype` `image/jpeg`, `:filename` `Dev_Room.jpg` and origin `avatar`

#### Scenario: WebP reaction
- **WHEN** the user opens a custom reaction with shortcode `:blob:` whose media is a WebP image
- **THEN** the handler gets a file named `blob.webp` with `:mimetype` `image/webp` and origin `reaction`

#### Scenario: Download fails
- **WHEN** downloading the image returns an error `boom`
- **THEN** `Error fetching attachment: boom` is shown and the handler is not called

#### Scenario: Detection or copy fails
- **WHEN** detecting the type or copying the file signals an error
- **THEN** `Error fetching attachment: <message>` is shown and the handler is not called

#### Scenario: Empty name
- **WHEN** the name is missing or sanitises to an empty string
- **THEN** the copy is named `image<ext>`

### Requirement: Detected image type
The type of an opened `mxc://` image SHALL come from the file's content, not from its name or URL. `<ext>` SHALL be the extension of that type. When the type cannot be detected, or the detected type has no known extension, the type SHALL be `image/png` and the extension `.png`, so the type and the extension always match.

#### Scenario: PNG image
- **WHEN** the opened image's bytes are a PNG
- **THEN** the handler gets a `.png` file with `:mimetype` `image/png`

#### Scenario: Unknown type
- **WHEN** the opened media's type cannot be detected from its content
- **THEN** the handler gets a `.png` file with `:mimetype` `image/png`

#### Scenario: Type found by the file tool
- **WHEN** the signatures do not match and `file --mime-type` reports `image/avif`
- **THEN** the handler gets a `.avif` file with `:mimetype` `image/avif`

#### Scenario: Image type without a known extension
- **WHEN** the detected type is an `image/` type with no known extension
- **THEN** the handler gets a `.png` file with `:mimetype` `image/png`

#### Scenario: Avatar changed
- **WHEN** the user opens a room's avatar, the room's avatar is then changed to a different `mxc://` URL, and the user opens it again
- **THEN** the second open passes the new image, not the earlier file

#### Scenario: Two rooms with the same name
- **WHEN** two rooms are both named `Dev` with different avatars, and the user opens the avatar of the first and then of the second
- **THEN** the second open passes the second room's image

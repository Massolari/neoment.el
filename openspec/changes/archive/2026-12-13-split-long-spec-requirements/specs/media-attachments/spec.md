## ADDED Requirements

### Requirement: Attachment file name from filename
The attachment file name of a message SHALL be the last path component of `content.filename` when that is non-empty and not `.` or `..`. The attachment file name SHALL NOT affect the text shown in bubbles, captions and messages.

#### Scenario: Filename present
- **WHEN** an attachment has `filename: "report.pdf"` and `body: "see this"`
- **THEN** its attachment file name is `report.pdf`

### Requirement: Attachment file name from body
When `content.filename` gives no name, the attachment file name SHALL be `body` when `body` is at most 100 characters, is a single line with no `/`, `\`, `:` or NUL, and ends in a `.ext` extension of 1–10 alphanumerics containing at least one letter, after a non-empty stem that does not end in `.`.

#### Scenario: Name only in body
- **WHEN** an `m.video` has no `filename`, `body: "video-output-2.mov"` and `mimetype: "video/quicktime"`
- **THEN** its attachment file name is `video-output-2.mov`

### Requirement: Attachment file name fallback
When neither `content.filename` nor `body` gives a name, the attachment file name SHALL be `attachment` followed by an extension derived from the attachment's `mimetype`, or plain `attachment` when no extension is known for that mimetype.

#### Scenario: Body is a caption
- **WHEN** an `m.video` has no `filename`, `body: "Look at this"` and `mimetype: "video/mp4"`
- **THEN** its attachment file name is `attachment.mp4`

#### Scenario: Unknown mimetype
- **WHEN** an attachment has no `filename`, `body: "hello"` and `mimetype: "application/x-unknown-thing"`
- **THEN** its attachment file name is `attachment`

### Requirement: Open link at point
`o` (or mouse-1) on a spoiler link SHALL show its content in the echo area, and on any other non-`mxc://` link SHALL open the URL with `browse-url`.

#### Scenario: Open a link
- **WHEN** the cursor is on the visible text `docs` of `[docs](https://example.org)` and the user presses `o`
- **THEN** `https://example.org` is opened with `browse-url` and no attachment is fetched

#### Scenario: Reveal a spoiler
- **WHEN** the cursor is on `Spoiler` of `[Spoiler](<the end>)` and the user presses `o`
- **THEN** the echo area shows `the end`

### Requirement: Open emoticon or reaction at point
When not on a link (see Open link at point), `o` on an `mxc://` emoticon or reaction SHALL open it as described in Open mxc image, with origin `emoticon`/`reaction`.

#### Scenario: Open a GIF emoticon
- **WHEN** the user presses `o` on an emoticon titled `party` whose `mxc://` media is a GIF
- **THEN** the handler gets a file ending in `.gif`, with `:filename` `party.gif`, `:mimetype` `image/gif` and origin `emoticon`

### Requirement: Open message attachment
When not on a link or an `mxc://` emoticon or reaction, `o` SHALL use the message attachment, download it to the media directory under the attachment file name (see Media file names; showing `Fetching attachment <f>...` and `Opening attachment <f>...`), and call `neoment-on-open-attachment-function` with the path and the attachment, origin `message`. Locations SHALL pass the map URL.

#### Scenario: No attachment
- **WHEN** the message has no attachment
- **THEN** `No attachment on this message` is shown

#### Scenario: Location without URL
- **WHEN** a location attachment has no URL
- **THEN** `No URL for this location attachment` is shown

#### Scenario: Video named only in body
- **WHEN** the user presses `o` on an `m.video` with no `filename`, `body: "clip.mov"` and `mimetype: "video/quicktime"`
- **THEN** the file passed to `neoment-on-open-attachment-function` ends in `.mov`

#### Scenario: Edit replaces the attachment
- **WHEN** the user opens the attachment `report.pdf` of a message, the message is then edited to a new `mxc://` file also named `report.pdf`, and the user presses `o` again
- **THEN** the new file is downloaded and passed to the handler, not the earlier one

## REMOVED Requirements

### Requirement: Attachment file name
**Reason**: Its description exceeded the 500-character limit of strict validation; it is split into requirements that each state one behavior, with no change in behavior.
**Migration**: See the ADDED requirements "Attachment file name from filename", "Attachment file name from body", "Attachment file name fallback", which hold its text and all of its scenarios.

### Requirement: Open attachment
**Reason**: Its description exceeded the 500-character limit of strict validation; it is split into requirements that each state one behavior, with no change in behavior.
**Migration**: See the ADDED requirements "Open link at point", "Open emoticon or reaction at point", "Open message attachment", which hold its text and all of its scenarios.

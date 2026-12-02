# Spec Delta

## ADDED Requirements

### Requirement: Attachment file name
The attachment file name of a message SHALL be the last path component of `content.filename` when that is non-empty and not `.` or `..`. Otherwise it SHALL be `body` when `body` is at most 100 characters, is a single line with no `/`, `\`, `:` or NUL, and ends in a `.ext` extension of 1–10 alphanumerics containing at least one letter, after a non-empty stem that does not end in `.`. Otherwise it SHALL be `attachment` followed by an extension derived from the attachment's `mimetype`, or plain `attachment` when no extension is known for that mimetype. The text shown in bubbles, captions and messages is not affected.

#### Scenario: Filename present
- **WHEN** an attachment has `filename: "report.pdf"` and `body: "see this"`
- **THEN** its attachment file name is `report.pdf`

#### Scenario: Name only in body
- **WHEN** an `m.video` has no `filename`, `body: "video-output-2.mov"` and `mimetype: "video/quicktime"`
- **THEN** its attachment file name is `video-output-2.mov`

#### Scenario: Body is a caption
- **WHEN** an `m.video` has no `filename`, `body: "Look at this"` and `mimetype: "video/mp4"`
- **THEN** its attachment file name is `attachment.mp4`

#### Scenario: Unknown mimetype
- **WHEN** an attachment has no `filename`, `body: "hello"` and `mimetype: "application/x-unknown-thing"`
- **THEN** its attachment file name is `attachment`

## MODIFIED Requirements

### Requirement: Open attachment
`o` (or mouse-1) on a spoiler link SHALL show its content in the echo area, and on any other non-`mxc://` link SHALL open the URL with `browse-url`. Otherwise, `o` on an `mxc://` emoticon or reaction SHALL download it as `<sanitised title>.png` and call the handler with origin `emoticon`/`reaction`. Otherwise it uses the message attachment, downloads it to `<event_id><attachment file name>` in the media directory (showing `Fetching attachment <f>...` and `Opening attachment <f>...`), and calls `neoment-on-open-attachment-function` with the path and the attachment, origin `message`. Locations pass the map URL.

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

### Requirement: Save attachment
`s` SHALL prompt `Save attachment to: ` with the attachment file name as the default. An empty answer shows `Save location not provided`. A directory gets the attachment file name appended. If the file exists, the client asks `File exists. Overwrite?`. Answering No picks the first free `name(1).ext`, `name(2).ext`, and so on. It then writes the file and shows `Attachment saved to <path>`.

#### Scenario: Avoid overwrite
- **WHEN** `a.png` and `a(1).png` exist and the user declines to overwrite
- **THEN** the file is saved as `a(2).png`

#### Scenario: Default name from body
- **WHEN** the user presses `s` on an attachment with no `filename` and `body: "clip.mov"`
- **THEN** the prompt offers `clip.mov` as the default

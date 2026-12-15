# Spec Delta

## MODIFIED Requirements

### Requirement: Open message attachment
When not on a link or an `mxc://` emoticon or reaction, `o` SHALL use the message attachment, download it to the media directory under the attachment file name (see Media file names; showing `Fetching attachment <f>...` and `Opening attachment <f>...`), and call `neoment-on-open-attachment-function` with the path and the attachment, origin `message`. Locations SHALL pass the map URL. A message without an attachment SHALL use its links instead (see Open a link of the message).

#### Scenario: No attachment
- **WHEN** the message has no attachment and no link
- **THEN** `No link or attachment on this message` is shown

#### Scenario: Attachment comes before the links
- **WHEN** the cursor is on the caption of a `report.pdf` attachment whose caption has the link `[docs](https://example.org)`, but not on the link text, and the user presses `o`
- **THEN** `report.pdf` is downloaded and opened and `browse-url` is not called

#### Scenario: Location without URL
- **WHEN** a location attachment has no URL
- **THEN** `No URL for this location attachment` is shown

#### Scenario: Video named only in body
- **WHEN** the user presses `o` on an `m.video` with no `filename`, `body: "clip.mov"` and `mimetype: "video/quicktime"`
- **THEN** the file passed to `neoment-on-open-attachment-function` ends in `.mov`

#### Scenario: Edit replaces the attachment
- **WHEN** the user opens the attachment `report.pdf` of a message, the message is then edited to a new `mxc://` file also named `report.pdf`, and the user presses `o` again
- **THEN** the new file is downloaded and passed to the handler, not the earlier one

### Requirement: Open with on targets without a file
`O` on a spoiler or on a location attachment SHALL show `No file to open here` and do nothing else. On a message without an attachment and without a link it SHALL show `No link or attachment on this message`.

#### Scenario: Spoiler
- **WHEN** the cursor is on `Spoiler` of `[Spoiler](<the end>)` and the user presses `O`
- **THEN** `No file to open here` is shown, `the end` is not shown and no prompt appears

#### Scenario: Location attachment
- **WHEN** the user presses `O` on a message with a location attachment
- **THEN** `No file to open here` is shown

#### Scenario: Message without attachment or link
- **WHEN** the user presses `O` on the text message `plain`
- **THEN** `No link or attachment on this message` is shown

## ADDED Requirements

### Requirement: Open a link of the message
When the cursor is on a message but not on a link, emoticon or reaction, and the message has no attachment, `o` SHALL take the links of that message. With one link it SHALL open it with `browse-url`. With several it SHALL ask which one (see Choose a link of the message) and open the chosen URL with `browse-url`. This SHALL work the same in room and thread buffers and on any line of the message.

#### Scenario: One link, cursor elsewhere
- **WHEN** the message is `see [docs](https://example.org) today`, the cursor is on `today` and the user presses `o`
- **THEN** `https://example.org` is opened with `browse-url` and nothing is asked

#### Scenario: Cursor on another line of the message
- **WHEN** a two-line message has the link `[docs](https://example.org)` on its second line, the cursor is on its first line and the user presses `o`
- **THEN** `https://example.org` is opened with `browse-url`

#### Scenario: Thread buffer
- **WHEN** the cursor is off the link of a reply `see [docs](https://example.org)` in a thread buffer and the user presses `o`
- **THEN** `https://example.org` is opened with `browse-url`

#### Scenario: Link at point still wins
- **WHEN** the message has the links `[a](https://a.example)` and `[b](https://b.example)`, the cursor is on `b` and the user presses `o`
- **THEN** `https://b.example` is opened and nothing is asked

### Requirement: Choose a link of the message
When a message has several links, the choice SHALL be made with `completing-read`, prompt `Open link: `, requiring a match. Each candidate SHALL be the URL, or `TEXT — URL` when the visible link text differs from the URL. Candidates SHALL keep the order of the links in the message, the completion UI SHALL NOT re-sort them, and a URL that appears more than once SHALL be offered once, with the text of its first link. Quitting the prompt SHALL open nothing.

#### Scenario: Two links
- **WHEN** the message is `[docs](https://example.org) and [https://b.example](https://b.example)` with the cursor off both links and the user presses `o`
- **THEN** the candidates are `docs — https://example.org` and `https://b.example`, in that order, and choosing the first opens `https://example.org`

#### Scenario: Duplicate URL
- **WHEN** the message is `[a](https://a.example) [b](https://b.example) [again](https://a.example)` and the user presses `o` off the links
- **THEN** the candidates are `a — https://a.example` and `b — https://b.example`

#### Scenario: Duplicates leave one link
- **WHEN** the message is `[a](https://a.example) and [same](https://a.example)` and the user presses `o` off the links
- **THEN** `https://a.example` is opened and nothing is asked

### Requirement: Links that are not candidates
The links of a message SHALL NOT include mention pills (`https://matrix.to/#/@…`), `mxc://` emoticons, spoilers or the links of the reply quote. The hidden content of a spoiler SHALL NOT appear in any candidate or message. When only such links remain, the message counts as having no link.

#### Scenario: Mention and emoticon left out
- **WHEN** the message is `[Alice](https://matrix.to/#/@alice:s) look [img:party](mxc://s/p) [docs](https://example.org)` and the user presses `o` off the links
- **THEN** `https://example.org` is opened and nothing is asked

#### Scenario: Spoiler left out
- **WHEN** the message is `[Spoiler](<https://secret.example>) and [docs](https://example.org)` and the user presses `o` off the links
- **THEN** `https://example.org` is opened, nothing is asked and `https://secret.example` is not shown

#### Scenario: Only a mention
- **WHEN** the message is `hi [Alice](https://matrix.to/#/@alice:s)` and the user presses `o` off the mention
- **THEN** `No link or attachment on this message` is shown

#### Scenario: Link in the reply quote
- **WHEN** a reply without links quotes a message with `[docs](https://example.org)` and the user presses `o` on the reply's own text
- **THEN** `No link or attachment on this message` is shown

### Requirement: Open with a link
`O` on a non-`mxc://` link, or on a message without an attachment that has links (chosen as `o` chooses them), SHALL ask for a program with the prompt `Open <URL> with: ` and the same suggestions, history and asynchronous run as for a file, and run it on the URL. Nothing SHALL be downloaded and `neoment-on-open-attachment-function` SHALL NOT be called.

#### Scenario: Link at point
- **WHEN** the cursor is on `docs` of `[docs](https://example.org)` and the user presses `O` and enters `firefox`
- **THEN** `firefox` runs with `https://example.org` and nothing is downloaded

#### Scenario: Link chosen from the message
- **WHEN** the message has the links `[a](https://a.example)` and `[b](https://b.example)`, the cursor is off both, the user presses `O`, chooses `b — https://b.example` and enters `mpv`
- **THEN** `mpv` runs with `https://b.example`

#### Scenario: Attachment comes before the links
- **WHEN** the user presses `O` off the links of a message with a `report.pdf` attachment and a caption link
- **THEN** the prompt is `Open report.pdf with: ` and the downloaded file is used

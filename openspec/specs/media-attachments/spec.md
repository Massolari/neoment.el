# media-attachments Specification

## Purpose

Handles media safely and conveniently: authenticated downloads that never leak the access token, inline images with zoom in GUI frames, opening and saving attachments, uploading files and clipboard images.

## Requirements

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

### Requirement: Only mxc URLs fetched for embedded media
Emoticons, custom reactions and avatars SHALL be fetched only when their URL is `mxc://`. Other URLs MUST NOT be requested.

#### Scenario: Emoticon with https src
- **WHEN** an emoticon has `src="https://evil.example/x.png"`
- **THEN** no request is made and it is not styled as an emoticon

### Requirement: Inline images
In GUI frames, image attachments (or thumbnails) SHALL render on their own line directly below the message header, starting at column 0 of the text area, with an empty margin. Maximum width is `text area width - 4` (the left margin is not part of the text area) and the default maximum height is 20% of window height, both capped by the real image size. If the buffer re-renders before the download finishes, the image SHALL be dropped. In terminal frames only the bubble shows.

#### Scenario: Terminal frame
- **WHEN** an image message is shown in `emacs -nw`
- **THEN** only the `󰋩  Image: <file>` bubble is displayed

#### Scenario: Image position and width
- **WHEN** a large image message is shown in a GUI window whose text area is 80 columns wide
- **THEN** the image line starts with the image at column 0 of the text area, and the image is at most 76 columns wide

### Requirement: Image zoom
`z` SHALL toggle an image between its default size (20% of window height) and zoomed (100% of window height). It SHALL work with the cursor on the image line or on its message header line. Elsewhere it shows `No image on this line`. If the image was resized with `+`/`-`, `z` SHALL return it to the default size.

#### Scenario: Zoom in
- **WHEN** the user presses `z` with the cursor on an inline image at its default size
- **THEN** the image is re-displayed with max height equal to the window height and the cursor stays on it

#### Scenario: Zoom from the header line
- **WHEN** the user presses `z` on the header line of a message with an inline image
- **THEN** that image toggles zoom

#### Scenario: Zoom out after resizing
- **WHEN** the user has pressed `+` on an image and then presses `z` on it
- **THEN** the image returns to the default 20% height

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

### Requirement: Default open handler
By default, audio files SHALL play in the controlled audio player (see `audio-player`) when `mpv` is available and supported on the platform, and the player window SHALL be shown. Everything else SHALL open with the system program.

#### Scenario: Audio with mpv installed
- **WHEN** the user opens an audio attachment and `mpv` is on PATH
- **THEN** the audio player starts and its state window is shown

#### Scenario: Non-audio file
- **WHEN** the user opens a PDF attachment
- **THEN** it opens with the system program

### Requirement: Save attachment
`s` SHALL prompt `Save attachment to: ` with the attachment file name as the default. An empty answer shows `Save location not provided`. A directory gets the attachment file name appended. If the file exists, the client asks `File exists. Overwrite?`. Answering No picks the first free `name(1).ext`, `name(2).ext`, and so on. It then writes the file and shows `Attachment saved to <path>`.

#### Scenario: Avoid overwrite
- **WHEN** `a.png` and `a(1).png` exist and the user declines to overwrite
- **THEN** the file is saved as `a(2).png`

#### Scenario: Default name from body
- **WHEN** the user presses `s` on an attachment with no `filename` and `body: "clip.mov"`
- **THEN** the prompt offers `clip.mov` as the default

### Requirement: Upload file
`u` SHALL prompt `Enter file path: `. A missing file shows `File does not exist: <p>`. Otherwise it SHALL `POST /_matrix/media/v3/upload?filename=<name>` with the file bytes and its detected mimetype, and open compose with attachment `{filename, url: content_uri, mimetype, size}`.

#### Scenario: Successful upload
- **WHEN** the user uploads an existing `report.pdf`
- **THEN** compose opens titled `... with the attachment report.pdf`

### Requirement: Clipboard image upload
`U` SHALL save the clipboard image to a temporary PNG, upload it and open compose with it. It tries the GUI selection first, then a platform tool: `osascript` or `pngpaste` on macOS, `xclip` or `wl-paste` on Linux, PowerShell on Windows. Errors: `No image found in clipboard`, `Clipboard image upload not supported on this platform`, `Failed to save clipboard image to temporary file`, and the xclip install hint.

#### Scenario: Clipboard has text only
- **WHEN** the clipboard contains no image
- **THEN** `No image found in clipboard` is shown

### Requirement: Focusable image line
The inline image line SHALL be buffer text the cursor can move onto. It SHALL belong to its message, so message actions work from it, and it SHALL be a decoration left out of copied text.

#### Scenario: Cursor moves onto the image
- **WHEN** the cursor is on the header line of a message with an inline image and the user presses `C-n`
- **THEN** the cursor rests on the image line

#### Scenario: Message actions from the image
- **WHEN** the cursor is on an image line and the user presses `r`
- **THEN** a reply to that image's message starts

#### Scenario: Copy leaves out the image
- **WHEN** the user copies a region that spans a message with an inline image
- **THEN** the copied text contains the message text but nothing from the image line

### Requirement: Image resize
With the cursor on an inline image, `+` SHALL multiply that image's maximum height by 1.25 and `-` SHALL divide it by 1.25. The result is clamped to 5%–100% of window height and stays capped by the window width and the real image size. At either limit it shows `Image is at its maximum size` or `Image is at its minimum size`.

#### Scenario: Enlarge
- **WHEN** the user presses `+` on an image at the default 20% height
- **THEN** the image is re-displayed with max height of 25% of window height

#### Scenario: Shrink at the limit
- **WHEN** the image's max height is already 5% of window height and the user presses `-`
- **THEN** the size is unchanged and `Image is at its minimum size` is shown

#### Scenario: Keys outside an image
- **WHEN** the cursor is on a message text line and the user presses `+`
- **THEN** no image changes size

### Requirement: Open image in image-mode
With the cursor on an inline image of an `image` attachment, `o` SHALL show the full-resolution attachment in its own buffer in `image-mode`, named `*neoment-image: <filename>*`. The buffer already showing that attachment SHALL be reused; a different attachment with the same filename SHALL get a buffer of its own (with a uniquified name). For video or location thumbnails, `o` SHALL behave as on any other line of the message.

#### Scenario: Open an image
- **WHEN** the user presses `o` on an inline image of `cat.png`
- **THEN** a buffer `*neoment-image: cat.png*` in `image-mode` shows the image

#### Scenario: Two images with the same filename
- **WHEN** the user presses `o` on an image `image.png`, then on another message's image also named `image.png`
- **THEN** each image is shown in its own buffer, and pressing `o` again on the first one reuses its buffer

#### Scenario: Open a video thumbnail
- **WHEN** the user presses `o` on the thumbnail of a video message
- **THEN** the video is opened with `neoment-on-open-attachment-function`

#### Scenario: Download failure
- **WHEN** fetching the attachment fails
- **THEN** `Error fetching attachment: <reason>` is shown and no buffer is created

### Requirement: Image focus and size survive re-render
When the room buffer re-renders, the cursor and window starts on an image line SHALL return to the same image once it is placed. Each image's size (default, zoomed or resized) SHALL be kept per message for as long as the buffer lives.

#### Scenario: Sync while focused on an image
- **WHEN** the cursor is on an already downloaded inline image and a new message arrives
- **THEN** after the re-render the cursor is still on that image

#### Scenario: Size kept across re-render
- **WHEN** the user enlarged an image with `+` and the buffer re-renders
- **THEN** the image keeps its enlarged size

### Requirement: Inline image size ignores unusable dimensions
When an inline image's maximum size is computed, a known width or height SHALL cap that limit only when it is a number of at least 1. Any other value SHALL be treated as unknown, so the window limit applies to that dimension. Computing the size SHALL never signal an error.

#### Scenario: Non-number dimensions
- **WHEN** an inline image's maximum size is computed for a window with a 960-pixel width limit and a 200-pixel height limit, and the image width is `"300"` and the height is `"100"`
- **THEN** the maximum size is 960 by 200 and no error is signaled

#### Scenario: Non-positive dimensions
- **WHEN** an inline image's maximum size is computed for the same window, with image width `0` and height `-5`
- **THEN** the maximum size is 960 by 200

#### Scenario: Fractional dimensions below 1
- **WHEN** an inline image's maximum size is computed for the same window, with image width `0.5` and height `0.5`
- **THEN** the maximum size is 960 by 200

#### Scenario: Valid dimensions still cap the size
- **WHEN** an inline image's maximum size is computed for the same window, with image width `300` and height `100`
- **THEN** the maximum size is 300 by 100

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

### Requirement: Custom reaction file name
When `o` opens an `mxc://` reaction, the title used for its `<sanitised title>.png` file SHALL be the reaction's shortcode without its leading and trailing `:`, or the key when there is no shortcode.

#### Scenario: Open a custom reaction with a shortcode
- **WHEN** the user presses `o` on a reaction with key `mxc://s/a` and shortcode `:party:`
- **THEN** the file passed to the handler is named `party.png` and the origin is `reaction`

#### Scenario: Open a custom reaction without a shortcode
- **WHEN** the user presses `o` on a reaction with key `mxc://s/a` and no shortcode
- **THEN** the file is named after the sanitised key, as before

### Requirement: Inline custom reaction images
When `neoment-reaction-images` is non-nil, a reaction bubble whose key counts as an mxc URI SHALL show the emoji image in place of its label in GUI frames that can display images. The image is one text line tall and at most 4 columns wide, keeps its aspect ratio, and sits centred on the line. The count after it stays text. In terminal frames, or with the option nil, the label SHALL show and no image SHALL be fetched.

#### Scenario: Image shown in a GUI frame
- **WHEN** a message has a reaction with key `mxc://s/a` and shortcode `party`, and the image is in the media cache
- **THEN** in a GUI frame the bubble shows the image in place of `:party:` once the buffer is rendered, and the line is no taller than a text line

#### Scenario: Terminal frame
- **WHEN** the same message is shown in `emacs -nw`
- **THEN** the bubble reads `:party:` and no request is made for `mxc://s/a`

#### Scenario: Option off
- **WHEN** `neoment-reaction-images` is nil and the same message is shown in a GUI frame
- **THEN** the bubble reads `:party:` and no request is made for `mxc://s/a`

### Requirement: Custom reaction images load in the background
A reaction image that is not in the media cache SHALL be downloaded once per URL, however many bubbles use it. When the download finishes, every bubble of that key in the buffer SHALL show the image without a full re-render, and point and window start SHALL not move. A finished download for a buffer that re-rendered in the meantime SHALL change nothing; the next render shows the cached image.

#### Scenario: Image arrives after the render
- **WHEN** a room shows two messages with a reaction keyed `mxc://s/a`, the image is not cached, and the download finishes while point is on the second message
- **THEN** one request is made, both bubbles show the image, and point stays on the second message

#### Scenario: Buffer re-rendered before the download finished
- **WHEN** the download of `mxc://s/a` started by a render finishes after the buffer was rendered again
- **THEN** that callback changes no text, and the bubble shows the image from the cache on that newer render or the next one

### Requirement: Custom reaction image fallback
When the download of a reaction image fails, or Emacs cannot display the downloaded file (for example WebP without WebP support), the bubble SHALL keep its text label and no error SHALL be shown to the user. An animated image SHALL show its first frame in the bubble and SHALL NOT animate there.

#### Scenario: Download fails
- **WHEN** the download of `mxc://s/a` fails with HTTP 404
- **THEN** the bubble keeps the label `:party:` and the echo area shows no error

#### Scenario: Unsupported format
- **WHEN** the image of `mxc://s/a` is a WebP and Emacs has no WebP support
- **THEN** the bubble keeps the label `:party:`

#### Scenario: Animated image is still inline
- **WHEN** the image of `mxc://s/a` is an animated GIF
- **THEN** the bubble shows the first frame and does not animate

### Requirement: Open with a chosen program
`O` SHALL fetch the file at point just as `o` does: a message attachment (see Open message attachment) or an `mxc://` emoticon or reaction (see Open mxc image). It SHALL then ask for a shell command and run it on that file instead of calling `neoment-on-open-attachment-function`. Download errors SHALL be shown as they are for `o`.

#### Scenario: Open a PDF with a chosen program
- **WHEN** the user presses `O` on a message whose attachment is `report.pdf` and enters `zathura`
- **THEN** the attachment is downloaded to the media directory, `zathura` runs with that file and `neoment-on-open-attachment-function` is not called

#### Scenario: Open a custom reaction with a chosen program
- **WHEN** the user presses `O` on a custom reaction `:blob:` whose media is a WebP image and enters `gimp`
- **THEN** `gimp` runs with the downloaded file ending in `.webp`

#### Scenario: Download fails
- **WHEN** the user presses `O` on an attachment and the download returns an error `boom`
- **THEN** `Error fetching attachment: boom` is shown and no command is asked for or run

### Requirement: Open with prompt and suggestions
The prompt SHALL read `Open <file name> with: ` and SHALL suggest commands for the downloaded file just as dired's `&` does, including the user's dired settings. The first suggestion SHALL be shown in the prompt and taken when the input is empty, and the others SHALL be available with `M-n`. The prompt SHALL share its history with dired's shell commands.

#### Scenario: Accept the suggested program
- **WHEN** dired would suggest `xdg-open` for `photo.png` and the user presses `O` on that attachment and then `RET` with empty input
- **THEN** `xdg-open` runs with the downloaded file

#### Scenario: Earlier dired command in history
- **WHEN** the user ran `mpv --loop` with `&` in dired, then presses `O` on an attachment and `M-p` at the prompt
- **THEN** the input becomes `mpv --loop`

#### Scenario: No suggestion and empty input
- **WHEN** nothing is suggested for the file and the user enters an empty command
- **THEN** no command runs

### Requirement: Open with runs asynchronously
The chosen command SHALL run asynchronously, without blocking Emacs, the same way dired's `&` runs it. Dired's substitution rules SHALL apply: a standalone `*` or `?` is replaced by the file name, and otherwise the file name is added at the end. The file name SHALL be quoted for the shell.

#### Scenario: File path with spaces
- **WHEN** the downloaded file's path contains a space (for example, in the media directory) and the user enters `open -a Preview`
- **THEN** the command receives the whole path as one argument

#### Scenario: Placeholder in the command
- **WHEN** the user enters `cp ? ~/Desktop/`
- **THEN** the file name replaces `?` and nothing is added at the end

### Requirement: Open with on targets without a file
`O` on a spoiler, on a non-`mxc://` link, or on a location attachment SHALL show `No file to open here` and do nothing else. On a message without an attachment it SHALL show `No attachment on this message`.

#### Scenario: Link
- **WHEN** the cursor is on the link text `docs` of `[docs](https://example.org)` and the user presses `O`
- **THEN** `No file to open here` is shown, nothing is fetched and no prompt appears

#### Scenario: Location attachment
- **WHEN** the user presses `O` on a message with a location attachment
- **THEN** `No file to open here` is shown

#### Scenario: Message without attachment
- **WHEN** the user presses `O` on a text message
- **THEN** `No attachment on this message` is shown

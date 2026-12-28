# media-attachments Specification

## Purpose

Handles media safely and conveniently: authenticated downloads that never leak the access token, decryption of encrypted attachments, inline images with zoom in GUI frames, opening and saving attachments, uploading files and clipboard images, encrypted first for encrypted rooms.

## Requirements

### Requirement: Authenticated media download
Media SHALL be downloaded from `<hs>/_matrix/client/v1/media/download/<server>/<id>` with the `Authorization` header and stored in the media directory `<user-emacs-directory>/neoment/cache/media/`. Images for display SHALL be cached by `mxc://` URL. Every stored file SHALL belong to one `mxc://` URL and, when it was encrypted, one key, vector and hash (see Media file names), and SHALL NOT be reused for another, even under the same name.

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
In GUI frames, image attachments (or thumbnails) SHALL render on their own line directly below their attachment bubble, starting at column 0 of the text area, with an empty margin. Maximum width is `text area width - 4` (the left margin is not part of the text area) and the default maximum height is 20% of the usable height, both capped by the real image size. If the buffer re-renders before the download finishes, the image SHALL be dropped. In terminal frames only the bubble shows.

#### Scenario: Terminal frame
- **WHEN** an image message is shown in `emacs -nw`
- **THEN** only the `󰋩  Image: <file>` bubble is displayed

#### Scenario: Image position and width
- **WHEN** a large image message is shown in a GUI window whose text area is 80 columns wide
- **THEN** the image line starts with the image at column 0 of the text area, and the image is at most 76 columns wide

#### Scenario: Default height
- **WHEN** a tall image without a known size is shown in a window whose usable height is 500 pixels
- **THEN** its maximum height is 100 pixels

#### Scenario: Image message without reply
- **WHEN** Alice's image `cat.png` with no caption is shown in a GUI frame
- **THEN** the image line comes right after the header line that holds the `󰋩  Image: cat.png` bubble

### Requirement: Inline image placement in replies
The inline image of a reply SHALL come after the whole reply quote, on the line right after the reply's own attachment bubble, and never between quote lines. A caption SHALL follow the image. For a message without a reply quote the bubble line is its header line.

#### Scenario: Reply that is an image
- **WHEN** Bob replies to Alice's text message `hi` with the image `shot.png`, shown in a GUI frame
- **THEN** the lines read `┃ Alice:`, `┃ hi`, the bubble `󰋩  Image: shot.png`, then the image line, and no image line appears between the quote lines

#### Scenario: Reply that is an image with a caption
- **WHEN** Bob replies to Alice's text message with the image `shot.png` and the caption `look`
- **THEN** the image line comes after the `󰋩  Image: shot.png` bubble and before the `look` line

#### Scenario: Reply that is an image to an image
- **WHEN** Bob replies with the image `b.png` to Alice's image `a.png`, both shown in the same buffer
- **THEN** Bob's quote shows `┃ 󰋩  Image: a.png` with no image, and Bob's image line comes right after his own `󰋩  Image: b.png` bubble

### Requirement: Image zoom
`z` SHALL toggle an image between its default size (20% of the usable height) and zoomed (100% of the usable height). It SHALL work with the cursor on the image line, on its message header line, or on the attachment bubble line the image is shown below. Elsewhere it shows `No image on this line`. If the image was resized with `+`/`-`, `z` SHALL return it to the default size. `+` SHALL NOT make an image taller than the zoomed size.

#### Scenario: Zoom in
- **WHEN** the user presses `z` with the cursor on an inline image at its default size
- **THEN** the image is re-displayed with max height equal to the usable height and the cursor stays on it

#### Scenario: Zoom from the header line
- **WHEN** the user presses `z` on the header line of a message with an inline image
- **THEN** that image toggles zoom

#### Scenario: Zoom from the bubble line of a reply
- **WHEN** the user presses `z` on the `󰋩  Image: <file>` bubble line of a reply that is an image
- **THEN** that reply's image toggles zoom

#### Scenario: Zoom out after resizing
- **WHEN** the user has pressed `+` on an image and then presses `z` on it
- **THEN** the image returns to the default 20% height

#### Scenario: Zoomed image fits in the window body
- **WHEN** an image taller than the window is zoomed in a window with a mode line and a header line
- **THEN** the image's max height is less than the window body height, leaving room for the line above it (its attachment bubble line) and the line after it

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

#### Scenario: Open a bare URL
- **WHEN** the cursor is on any character of `https://example.com` in the body `see https://example.com.`, in a room or a thread buffer, and the user presses `o`
- **THEN** `https://example.com` is opened with `browse-url` and no attachment is fetched

#### Scenario: Open with on a bare URL
- **WHEN** the cursor is on `https://example.com` in the body `see https://example.com` and the user presses `O`
- **THEN** the prompt is `Open https://example.com with: ` and the chosen program runs on the URL, as for a markdown link (see Open with a link); nothing is fetched

### Requirement: Open emoticon or reaction at point
When not on a link (see Open link at point), `o` on an `mxc://` emoticon or reaction SHALL open it as described in Open mxc image, with origin `emoticon`/`reaction`.

#### Scenario: Open a GIF emoticon
- **WHEN** the user presses `o` on an emoticon titled `party` whose `mxc://` media is a GIF
- **THEN** the handler gets a file ending in `.gif`, with `:filename` `party.gif`, `:mimetype` `image/gif` and origin `emoticon`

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
`u` SHALL prompt `Enter file path: `. A missing file shows `File does not exist: <p>`. Otherwise, for a room that is not encrypted, it SHALL `POST /_matrix/media/v3/upload?filename=<name>` with the file bytes and its detected mimetype, and open compose with attachment `{filename, url: content_uri, mimetype, size}`. For an encrypted room see "Attachment upload for encrypted rooms".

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
- **WHEN** the cursor is on the line above an inline image (its attachment bubble line, which for a message without a reply quote is its header line) and the user presses `C-n`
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
A file stored in the media directory SHALL be named `<stem>-<hash><ext>`, where `<stem><ext>` is the requested name, sanitised, and `<hash>` depends only on the `mxc://` URL and, for an encrypted file, its key, IV and hash. `<ext>` SHALL be the last extension if it is a dot and 1 to 15 ASCII letters or digits; otherwise the whole name is the stem. The stem SHALL be cut, never inside a character, so the name plus `.part` stays under 255 bytes.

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

#### Scenario: Same URL with and without encryption
- **WHEN** one message has `mxc://s/a` as its plain `url`, another has it in a `file` object, and both attachments are opened
- **THEN** they are stored in two files, the second one decrypted

#### Scenario: Same URL with another key
- **WHEN** two messages have `file` objects with the URL `mxc://s/a` and the same hash, but different keys
- **THEN** opening the first does not change what opening the second gives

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

### Requirement: Inline image usable height
The usable height of a window SHALL be its body height (without mode line, header line or tab line) minus three lines and minus twice the effective scroll margin in lines, and at least one line. A line is the window's default line height, including any `line-spacing`. The effective scroll margin is computed as redisplay does: `scroll-margin` limited by the body lines times `maximum-scroll-margin` (0.25 when it is not a float, clamped to 0.0–0.5) and by half the body lines less one.

#### Scenario: Usable height
- **WHEN** a window body is 600 pixels tall, a line is 20 pixels and `scroll-margin` is 0
- **THEN** the usable height is 540 pixels

#### Scenario: Scroll margin is reserved
- **WHEN** the same window has an effective scroll margin of 2 lines
- **THEN** the usable height is 460 pixels

#### Scenario: Very small window
- **WHEN** a window body is 50 pixels tall and a line is 20 pixels
- **THEN** the usable height is 20 pixels

### Requirement: Resized image is shown whole
After `z`, `+` or `-` changes an image's size, when that image is not fully visible in the selected window, the window SHALL scroll so the image's message header line is the first line below the effective scroll margin, which shows the whole image. If the header line through the image does not fit between the margins, the first line SHALL be the line above the image, or the cursor's line if above that. Point SHALL NOT move. A fully visible image SHALL NOT scroll the window.

#### Scenario: Zoom an image near the bottom of the window
- **WHEN** the cursor is on the header line of a message near the bottom of the window and the user presses `z`
- **THEN** the header line moves to the top of the window, the whole zoomed image is visible below it, and the cursor stays on the header line

#### Scenario: Zoom from the image line
- **WHEN** the cursor is on the image line and the user presses `z`
- **THEN** the header line is at the top of the window, the whole image is visible, and the cursor stays on the image line

#### Scenario: Zoom a reply from its header line
- **WHEN** the cursor is on the `┃ Alice:` header line of a reply that is an image near the bottom of the window, and the user presses `z`
- **THEN** the header line moves to the top of the window, the quote, the bubble and the whole zoomed image are visible below it, and the cursor stays on the header line

#### Scenario: Reply too tall for the window
- **WHEN** the lines from a reply's header line through its zoomed image do not fit between the scroll margins
- **THEN** with the cursor on the bubble or image line, the bubble line is the first line below the top scroll margin; with the cursor on the header or a quote line, the cursor's line is, and the cursor does not move

#### Scenario: Image already visible
- **WHEN** the user presses `-` on an image that is fully visible
- **THEN** the window start does not change

#### Scenario: Keyboard motion after zoom
- **WHEN** the user zooms an image and then moves the cursor between the line above it (its attachment bubble line) and its image line with `next-line`/`previous-line`, and either `scroll-margin` is 0 or the line right above the first line shown is not an image partly hidden by the zoom
- **THEN** the whole image stays visible

### Requirement: Scroll margin above a resized image
When the window scrolls to show a resized image whole, the scroll margin above its header line SHALL be measured in pixels of screen lines, so wrapped lines and images above the header count by their displayed height. When a line above is taller than the room left by the header, the image and the bottom margin, the window SHALL hide its top part (vertical scroll) so the header line is still just below the margin.

#### Scenario: Wrapped line above the header
- **WHEN** `scroll-margin` is 2, the message before is one long line wrapped over several screen lines, and the user presses `z` on a clipped image
- **THEN** the window starts two screen lines above the header line, inside the wrapped line, and the whole image is visible

#### Scenario: Image above the header
- **WHEN** `scroll-margin` is positive, the message before ends with an image taller than the room above the zoomed image, and the user presses `z` on a clipped image
- **THEN** the top of the earlier image is scrolled out of view, the header line is just below the scroll margin, and the whole zoomed image is visible

### Requirement: Private media files
Every file the client stores in the media directory, a download or the copy made to open an `mxc://` image, SHALL have mode 0600 once it is stored, including a file that existed there with another mode. When the file system rejects a mode change, the file SHALL still be stored and returned without an error.

#### Scenario: Downloaded attachment
- **WHEN** a download into the media directory completes and the HTTP layer wrote the file with mode 0644
- **THEN** the stored file has mode 0600

#### Scenario: Opened mxc image copy
- **WHEN** an `mxc://` avatar is opened and its copy in the media directory already exists with mode 0644
- **THEN** the copy has mode 0600 when it is passed to the open handler

#### Scenario: Cached file from an older version
- **WHEN** a file for the requested `mxc://` URL already exists in the media directory with mode 0644 and it is requested again
- **THEN** it is returned without a new download and has mode 0600

### Requirement: Saved attachment file mode
An attachment saved with `s` to a new file SHALL get the user's default file mode, not the mode of the copy in the media directory. Saving over an existing file SHALL keep that file's mode.

#### Scenario: Saved file uses the default mode
- **WHEN** the default file mode is 0644 and the user saves an attachment to a new file
- **THEN** the saved file has mode 0644 while the copy in the media directory has mode 0600

#### Scenario: Overwritten file keeps its mode
- **WHEN** the user saves an attachment over an existing file with mode 0640 and confirms the overwrite
- **THEN** the file has mode 0640

### Requirement: Plain upload only to a room known to be unencrypted
A file SHALL be uploaded unencrypted for a message only after the room is known to be unencrypted, following the same check as a send (see matrix-encryption). When the room turns out to be encrypted at that check, before the request is made or during the upload, the client SHALL go on with the encrypted upload. When its encryption cannot be determined, or the user left the room, the reason SHALL be shown as an error and no compose buffer SHALL open.

#### Scenario: Encrypted room
- **WHEN** the user presses `u` in an encrypted room and picks `report.pdf`
- **THEN** no request holds the content of `report.pdf`, whether encrypting it works or not

#### Scenario: Unknown encryption that turns out encrypted
- **WHEN** the user picks a file in a room of unknown encryption, the encryption fetch answers 200 and the helper is ready
- **THEN** only the ciphertext is uploaded

#### Scenario: Encrypted during a token refresh
- **WHEN** an upload waits for a token refresh and a sync makes the room encrypted
- **THEN** the file is not uploaded in plaintext, and its ciphertext is uploaded when the helper is ready

#### Scenario: Encrypted during the upload
- **WHEN** the room becomes encrypted while the file is being uploaded
- **THEN** no compose buffer opens for that upload, and the file is encrypted and uploaded again when the helper is ready

#### Scenario: Left during the upload
- **WHEN** the user leaves the room while the file is being encrypted or uploaded
- **THEN** `You are not in this room` is shown and no compose buffer opens

#### Scenario: Check fails
- **WHEN** the user presses `U` in a room of unknown encryption and the encryption fetch fails
- **THEN** no upload request is made and `Could not check whether the room is encrypted` is shown

### Requirement: Encrypted attachments are decrypted
A file described by a `file` or `thumbnail_file` object SHALL be downloaded from its `url` like any other media, decrypted by the encryption helper, stored in the media directory, and then used as a plain attachment: shown inline, opened, played or saved. It SHALL appear under its final name only when it is complete and its hash was checked. A stored file SHALL be reused, also without a helper. Its name SHALL NOT need to be ASCII, whatever coding system Emacs uses for file names.

#### Scenario: Open an encrypted PDF
- **WHEN** the user presses `o` on a message with the encrypted file `report.pdf`
- **THEN** `Fetching attachment report.pdf...` is shown, the ciphertext is downloaded, and the handler gets a decrypted file ending in `.pdf` with mode 0600, and no ciphertext is left

#### Scenario: Inline image
- **WHEN** a decrypted image message is shown in a GUI frame
- **THEN** the image is shown below its bubble, and `z`, `+`, `-` and `o` work on it as on a plain image

#### Scenario: Audio
- **WHEN** the user presses `o` on an encrypted audio message and `mpv` is available
- **THEN** the audio player plays the decrypted file

#### Scenario: Save
- **WHEN** the user presses `s` on an encrypted image and gives a new file name
- **THEN** the decrypted image is saved there with the default file mode

#### Scenario: Opened again without the helper
- **WHEN** an encrypted attachment was opened, encryption is turned off, and the user presses `o` on it again
- **THEN** it opens, without a download

#### Scenario: Asked for twice
- **WHEN** the user presses `o` twice on an attachment before it is decrypted
- **THEN** one download and one decryption are made, and the attachment is opened twice

#### Scenario: Encrypted file with a name that is not ASCII
- **WHEN** the encrypted file `résumé.pdf` is opened while Emacs encodes file names as Latin-1
- **THEN** the file is decrypted and opened, and its name starts with `résumé-`

### Requirement: The requests for one download are independent
When several requests wait for one download, encrypted or not, each SHALL be answered, also when the handler of another one fails or is quit. A file that cannot be given its final name SHALL be reported like a failed download. A failing handler SHALL show the same error for an encrypted file as for a plain one.

#### Scenario: First request quit
- **WHEN** the user presses `O` and then `o` on an attachment before it is downloaded, and quits the prompt for the program with `C-g`
- **THEN** the attachment is still opened for `o`

#### Scenario: Save into a missing directory
- **WHEN** the user saves an encrypted file into a directory that does not exist
- **THEN** the error is the one shown for a plain file

### Requirement: Failed decryption of an attachment
When an encrypted file cannot be decrypted, `Error fetching attachment: <reason>` SHALL be shown where a failed download shows it, nothing SHALL be opened or saved, and neither ciphertext nor decrypted data SHALL stay in the media directory. The user can try again with the same command.

#### Scenario: Wrong hash
- **WHEN** the downloaded file does not have the hash of the event and the user pressed `o` or `s`
- **THEN** `Error fetching attachment: The file is damaged or was changed on the server` is shown, no program is started, no file is saved, and the media directory has no file for it

#### Scenario: Helper crashes
- **WHEN** the helper dies while it decrypts the file
- **THEN** one error is shown, the partly decrypted file is deleted, and pressing `o` after the restart opens the file

### Requirement: Encrypted attachments without a helper
When an encrypted file is not stored yet and the helper is not ready, it SHALL NOT be downloaded, and the reason SHALL be the one an encrypted message would show then: that encryption support is not installed, with the hint to the install command where a message has it, `Unable to decrypt yet: encryption is starting` or `Unable to decrypt: encryption is off`.

#### Scenario: Encryption is off
- **WHEN** encryption was turned off after a message was decrypted, and the user presses `o` on its attachment
- **THEN** `Error fetching attachment: Unable to decrypt: encryption is off` is shown and no request is made

#### Scenario: Helper removed
- **WHEN** the helper was deleted after a message was decrypted, sync was started again, the option has its default value, and the user presses `o` on its attachment
- **THEN** `Error fetching attachment: Unable to decrypt: encryption support is not installed (M-x neoment-crypto-install)` is shown and no request is made

### Requirement: Inline images that cannot be decrypted
An inline image that fails to decrypt SHALL be left out without a message, and SHALL NOT be downloaded again for display in the session; `o`, `O` and `s` SHALL still try, and after they succeed it is shown again. An image that is already stored SHALL stay shown when one of these commands fails. An inline image left out because the helper was not ready, or went away while the image waited, SHALL be shown once the helper is ready.

#### Scenario: Damaged image
- **WHEN** an image with a wrong hash is in an open room that renders ten times
- **THEN** it is downloaded once, no error is shown, and its bubble stays

#### Scenario: Command fails on a shown image
- **WHEN** an encrypted image is shown inline, `o` on it fails to decrypt, and the room renders again
- **THEN** the image is still shown

#### Scenario: Image that crashes the helper
- **WHEN** the helper dies each time it is given one image, and its room is open
- **THEN** the helper is started again once, and the other images of the room are shown

#### Scenario: Helper starts later
- **WHEN** a room buffer with decrypted messages is rendered while the helper restarts
- **THEN** its encrypted images appear after the helper is ready, without a key press

### Requirement: Thumbnails of encrypted media
A video or location with an encrypted thumbnail SHALL show it inline, decrypted. The client SHALL NOT request a thumbnail from the server for any attachment. An encrypted video without a thumbnail SHALL show only its bubble.

#### Scenario: Encrypted video
- **WHEN** an encrypted video has a `thumbnail_file` and is shown in a GUI frame
- **THEN** only the thumbnail is downloaded, decrypted and shown, and no request goes to a `/thumbnail/` endpoint

### Requirement: Downloads end with the session
When the user logs out, the session changes or Neoment quits, media downloads and decryptions in progress SHALL have no further effect, and their partial files SHALL be deleted. The same file SHALL be downloaded again when it is asked for later.

#### Scenario: Logout during a download
- **WHEN** the user logs out while `mxc://s/a` is being downloaded, logs in again and opens the same attachment
- **THEN** a new download is made and the attachment opens

#### Scenario: Quit during a decryption
- **WHEN** Neoment quits while the helper decrypts a file
- **THEN** the media directory has no partial file of it

### Requirement: Attachment upload for encrypted rooms
For an encrypted room, `u` and `U` SHALL encrypt the file on this computer, upload only the ciphertext, as `application/octet-stream` and without the file name, and open compose with the encrypted attachment and the name, mimetype and size of the original file.

#### Scenario: File
- **WHEN** the user presses `u` in an encrypted room with a ready helper and picks `report.pdf`
- **THEN** one upload is made, with a ciphertext, and neither its URL nor its headers name `report.pdf` or `application/pdf`; compose opens titled `... with the attachment report.pdf`

#### Scenario: Clipboard image
- **WHEN** the clipboard holds an image and the user presses `U` in an encrypted room with a ready helper
- **THEN** the image is encrypted, its ciphertext is uploaded and compose opens with it

#### Scenario: Helper not ready
- **WHEN** the user presses `u` or `U` in an encrypted room and encryption is off
- **THEN** `This room is encrypted and encryption is off` is shown, no file is asked for, the clipboard is not read and nothing is uploaded

### Requirement: Failed encrypted upload
When a file for an encrypted room cannot be encrypted or its ciphertext cannot be uploaded, `Error uploading file: <reason>` SHALL be shown once, no compose buffer SHALL open, and the file SHALL NOT be uploaded in plaintext. The user can try again with the same key.

#### Scenario: Helper crashes
- **WHEN** the helper dies while it encrypts the file
- **THEN** no upload request is made and one error with the reason is shown

#### Scenario: Unreadable file
- **WHEN** the user picks a file they may not read
- **THEN** no upload request is made and `Error uploading file: Could not encrypt the file: ...` is shown

#### Scenario: Too large for the server
- **WHEN** the upload of the ciphertext answers 413
- **THEN** the error is shown and no other upload request is made

### Requirement: Temporary files of uploads
The files Neoment makes for an upload, the ciphertext and the clipboard image, SHALL be readable by the user only and SHALL be deleted once the upload succeeded, failed, was refused or was quit, and when the user logs out, the session changes, or Neoment or Emacs quits. This SHALL hold for unencrypted rooms too. A file the user picked SHALL NOT be changed or deleted.

#### Scenario: Successful upload
- **WHEN** a clipboard image was uploaded to a room, encrypted or not
- **THEN** neither the image nor its ciphertext is left in the temporary directory

#### Scenario: Failed upload
- **WHEN** encrypting or uploading a clipboard image fails
- **THEN** neither the image nor its ciphertext is left in the temporary directory

#### Scenario: Logout during an upload
- **WHEN** the user logs out while a ciphertext is being uploaded
- **THEN** the temporary files are deleted and no compose buffer opens

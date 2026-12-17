# Spec Delta

## ADDED Requirements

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

## MODIFIED Requirements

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

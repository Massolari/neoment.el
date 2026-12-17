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

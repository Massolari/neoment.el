# Spec Delta

## MODIFIED Requirements

### Requirement: Inline images
In GUI frames, image attachments (or thumbnails) SHALL render on their own line directly below the message header, starting at column 0 of the text area, with an empty margin. Maximum width is `text area width - 4` (the left margin is not part of the text area) and the default maximum height is 20% of the usable height, both capped by the real image size. If the buffer re-renders before the download finishes, the image SHALL be dropped. In terminal frames only the bubble shows.

#### Scenario: Terminal frame
- **WHEN** an image message is shown in `emacs -nw`
- **THEN** only the `󰋩  Image: <file>` bubble is displayed

#### Scenario: Image position and width
- **WHEN** a large image message is shown in a GUI window whose text area is 80 columns wide
- **THEN** the image line starts with the image at column 0 of the text area, and the image is at most 76 columns wide

#### Scenario: Default height
- **WHEN** a tall image without a known size is shown in a window whose usable height is 500 pixels
- **THEN** its maximum height is 100 pixels

### Requirement: Image zoom
`z` SHALL toggle an image between its default size (20% of the usable height) and zoomed (100% of the usable height). It SHALL work with the cursor on the image line or on its message header line. Elsewhere it shows `No image on this line`. If the image was resized with `+`/`-`, `z` SHALL return it to the default size. `+` SHALL NOT make an image taller than the zoomed size.

#### Scenario: Zoom in
- **WHEN** the user presses `z` with the cursor on an inline image at its default size
- **THEN** the image is re-displayed with max height equal to the usable height and the cursor stays on it

#### Scenario: Zoom from the header line
- **WHEN** the user presses `z` on the header line of a message with an inline image
- **THEN** that image toggles zoom

#### Scenario: Zoom out after resizing
- **WHEN** the user has pressed `+` on an image and then presses `z` on it
- **THEN** the image returns to the default 20% height

#### Scenario: Zoomed image fits in the window body
- **WHEN** an image taller than the window is zoomed in a window with a mode line and a header line
- **THEN** the image's max height is less than the window body height, leaving room for its message header line and the line after it

## ADDED Requirements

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
After `z`, `+` or `-` changes an image's size, when that image is not fully visible in the selected window, the window SHALL scroll so the image's message header line is the first line below the effective scroll margin, which shows the whole image. Point SHALL NOT move. A fully visible image SHALL NOT scroll the window.

#### Scenario: Zoom an image near the bottom of the window
- **WHEN** the cursor is on the header line of a message near the bottom of the window and the user presses `z`
- **THEN** the header line moves to the top of the window, the whole zoomed image is visible below it, and the cursor stays on the header line

#### Scenario: Zoom from the image line
- **WHEN** the cursor is on the image line and the user presses `z`
- **THEN** the header line is at the top of the window, the whole image is visible, and the cursor stays on the image line

#### Scenario: Image already visible
- **WHEN** the user presses `-` on an image that is fully visible
- **THEN** the window start does not change

#### Scenario: Keyboard motion after zoom
- **WHEN** the user zooms an image and then moves the cursor between its header line and its image line with `next-line`/`previous-line`, and either `scroll-margin` is 0 or the line right above the header is not an image partly hidden by the zoom
- **THEN** the whole image stays visible

### Requirement: Scroll margin above a resized image
When the window scrolls to show a resized image whole, the scroll margin above its header line SHALL be measured in pixels of screen lines, so wrapped lines and images above the header count by their displayed height. When a line above is taller than the room left by the header, the image and the bottom margin, the window SHALL hide its top part (vertical scroll) so the header line is still just below the margin.

#### Scenario: Wrapped line above the header
- **WHEN** `scroll-margin` is 2, the message before is one long line wrapped over several screen lines, and the user presses `z` on a clipped image
- **THEN** the window starts two screen lines above the header line, inside the wrapped line, and the whole image is visible

#### Scenario: Image above the header
- **WHEN** `scroll-margin` is positive, the message before ends with an image taller than the room above the zoomed image, and the user presses `z` on a clipped image
- **THEN** the top of the earlier image is scrolled out of view, the header line is just below the scroll margin, and the whole zoomed image is visible

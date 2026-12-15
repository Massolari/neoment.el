## ADDED Requirements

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

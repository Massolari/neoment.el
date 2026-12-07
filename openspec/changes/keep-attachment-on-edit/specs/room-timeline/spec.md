## MODIFIED Requirements

### Requirement: Attachment bubbles
An attachment SHALL render as a bordered bubble on the first body line, one of: `󰋩  Image[: f]`, `󰈙  File[: f] │ <size>`, `  Audio[: f] │ <dur> │ <size>`, `  Video[: f] │ <dur> │ <size>`, `󰍎  Location`. An empty `filename` counts as none. A caption (body) different from the filename goes on the next line. Size is `%.2f` + B/KB/MB/GB/TB (base 1024) or `?.? B`. Duration is `mm:ss`/`hh:mm:ss` or `--:--`.

#### Scenario: File size
- **WHEN** a file attachment is 1536 bytes named `a.pdf`
- **THEN** the bubble reads `󰈙  File: a.pdf │ 1.50 KB`

#### Scenario: Unknown duration
- **WHEN** an audio attachment has no duration
- **THEN** the bubble shows `--:--`

#### Scenario: Filename taken from body
- **WHEN** an image has no `filename` but its body is `cat.png` with mimetype `image/png`
- **THEN** the bubble reads `󰋩  Image: cat.png` and no caption line is added

#### Scenario: No filename at all
- **WHEN** an image has no filename and its body is `look at this`
- **THEN** the bubble reads `󰋩  Image` and `look at this` appears on the next line

#### Scenario: Empty filename counts as none
- **WHEN** an image has `filename` `""` and its body is `cat.png` with mimetype `image/png`
- **THEN** the bubble reads `󰋩  Image: cat.png` and no caption line is added, matching the attachment name of the edit prefill

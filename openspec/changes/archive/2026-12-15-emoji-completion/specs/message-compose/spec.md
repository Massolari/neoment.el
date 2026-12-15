# Spec Delta

## ADDED Requirements

### Requirement: Emoji completion
After `:` and a name prefix, `completion-at-point` SHALL offer entries of the emoji table whose name contains the typed text, case-insensitively. Each candidate SHALL be shown as `:<name>:` annotated with the emoji. Choosing one SHALL replace the typed `:` and text with the emoji key itself, not the shortcode.

#### Scenario: Complete by a word inside the name
- **WHEN** the user types `lol :joy` and asks for completion
- **THEN** `:face_with_tears_of_joy:` and `:cat_with_tears_of_joy:` are offered, annotated with 😂 and 😹

#### Scenario: Insert the emoji
- **WHEN** the user types `nice :thumbs` and chooses `:thumbs_up:`
- **THEN** the buffer text is `nice 👍`

#### Scenario: Insert the standard heart
- **WHEN** the user types `:red_he` and chooses `:red_heart:`
- **THEN** the inserted text is ❤️ (U+2764 U+FE0F)

### Requirement: Emoji completion trigger
Emoji completion SHALL start only when the `:` is at the start of a line or follows whitespace, and is followed by at least two characters from `a-z`, `A-Z`, `0-9`, `_`, `+` and `-`. Otherwise it SHALL offer nothing, so other completions such as mentions still apply.

#### Scenario: Times and URLs
- **WHEN** point is after `10:30` or after `https://ex`
- **THEN** no emoji are offered

#### Scenario: Emoticon
- **WHEN** point is after `:D` or `:)`
- **THEN** no emoji are offered

#### Scenario: Start of a line
- **WHEN** the buffer starts with `:smi` and point is after it
- **THEN** emoji whose name contains `smi` are offered

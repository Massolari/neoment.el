# emoji-table Specification

## Purpose

Defines the single emoji table that the reaction picker, the reaction popup label and compose emoji completion all read: which emoji it holds, how each is labelled and which exact string each one sends.

## Requirements

### Requirement: Emoji table source
The emoji table SHALL hold the base emoji Emacs provides for `C-x 8 e` (CLDR names, no skin-tone variants), in CLDR group order. Multi-code-point emoji (ZWJ sequences, flags) SHALL be included. In a graphic frame, entries whose glyph cannot be displayed SHALL be left out.

#### Scenario: Group order
- **WHEN** the emoji table is listed
- **THEN** its first entry is 😀 (grinning face)

#### Scenario: Multi-code-point emoji
- **WHEN** the emoji table is listed
- **THEN** it has an entry for 😮‍💨 (face exhaling, U+1F62E U+200D U+1F4A8)

### Requirement: Emoji keys use the standard form
The key of each entry, which is what a reaction sends and what completion inserts, SHALL be the fully qualified emoji string, including a trailing variation selector U+FE0F when the standard form has one. The key SHALL be the same string other Matrix clients send for that emoji.

#### Scenario: Same heart as Element
- **GIVEN** a message has a ❤️ reaction (U+2764 U+FE0F) from another user sent by Element
- **WHEN** the user reacts with `a` and picks `❤️ :red_heart:`
- **THEN** the `m.reaction` key is U+2764 U+FE0F
- **AND** the reaction line shows a single ❤️ bubble with count 2

#### Scenario: Heart label in the popup
- **WHEN** the cursor rests on a ❤️ reaction (U+2764 U+FE0F) sent by another client
- **THEN** the popup title is `❤️ :red_heart:`

### Requirement: Emoji labels
The label of each entry SHALL be the emoji, a space, and its CLDR name between colons, lowercased, with every run of characters other than `a-z` and `0-9` replaced by `_`. Looking up the label of a key not in the table SHALL return nothing.

#### Scenario: Label of a smiley
- **WHEN** the label of 😄 is requested
- **THEN** it is `😄 :grinning_face_with_smiling_eyes:`

#### Scenario: Label of a flag
- **WHEN** the label of 🇧🇷 is requested
- **THEN** it is `🇧🇷 :flag_brazil:`

#### Scenario: Unknown key
- **WHEN** the label of the text reaction `custom` is requested
- **THEN** no label is returned

### Requirement: Emoji table fallback
When the Emacs `C-x 8 e` emoji data is not available, the table SHALL be built from the Unicode character names of single-code-point emoji instead, with the same label format. The table SHALL never be empty because of a missing data source.

#### Scenario: Emacs emoji data missing
- **WHEN** the `C-x 8 e` emoji data cannot be loaded
- **THEN** the emoji table still has more than 500 entries
- **AND** 👍 is in it

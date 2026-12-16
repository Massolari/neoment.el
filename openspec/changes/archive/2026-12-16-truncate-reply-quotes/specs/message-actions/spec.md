# Spec Delta

## MODIFIED Requirements

### Requirement: Room mode message keys
`neoment-room-mode` SHALL bind:
- `RET` compose, `r` reply, `e` edit, `t` thread
- `n`/`p` next/previous message
- `a`/`A` react (emoji/text), `d` redact, `w` forward
- `R` go to replied message, `m` set read marker, `V` show event
- `W` show who read the message
- `TAB` expand or cut the reply quote

Each of these keys SHALL call a named interactive command.

#### Scenario: Remap
- **WHEN** the user binds another key to `neoment-room-reply` in `neoment-room-mode-map`
- **THEN** that key starts a reply

## ADDED Requirements

### Requirement: Toggle reply quote
`TAB` SHALL switch the reply quote of the message at point between cut and full, with the cursor on any line of that message: quote, body, inline image, reactions, thread bubble or receipts. Other messages SHALL NOT change.

#### Scenario: Expand from the body
- **WHEN** the cursor is on the body of a reply whose quote is cut and the user presses `TAB`
- **THEN** the whole quote is shown without `…`

#### Scenario: Cut again
- **WHEN** the user presses `TAB` on a reply whose long quote is expanded
- **THEN** the quote is cut to the limit again

#### Scenario: From the menu
- **WHEN** the user presses `M TAB` on a reply whose quote is cut
- **THEN** the quote is expanded, as with `TAB`

### Requirement: Cursor after toggling a reply quote
Toggling a quote SHALL keep the cursor on the same text of the message, also when the toggle draws other changes of the timeline not shown yet. When that text is gone, the cursor SHALL stay in the message. When the quoted text under the cursor gets hidden, the cursor SHALL move to the last quoted line shown.

#### Scenario: Cursor on the body
- **WHEN** the cursor is on the word `agree` in the body of a reply and the user presses `TAB` twice
- **THEN** the cursor is on `agree` after each press

#### Scenario: Reaction not shown yet
- **WHEN** the cursor is on the word `agree` in the body of a reply, a reaction to it arrived but is not drawn yet, and the user presses `TAB`
- **THEN** the reaction is shown and the cursor is on `agree`

#### Scenario: Cursor on text that gets hidden
- **WHEN** the cursor is on the tenth line of an expanded quote and the user presses `TAB`
- **THEN** the cursor is on the last quoted line shown, the one ending in `…`

### Requirement: Toggle without a cut quote
When there is no quote to switch, `TAB` SHALL change nothing and say why: `No message under the cursor` off a message, `This message is not replying to another message` on a message that is not a reply, and `The reply quote is already shown in full` when the quote fits in the limit, there is no limit, or the replied message is not loaded yet.

#### Scenario: Not a reply
- **WHEN** the user presses `TAB` on a message that is not a reply
- **THEN** `This message is not replying to another message` is shown

#### Scenario: Short quote
- **WHEN** the user presses `TAB` on a reply to `hi`
- **THEN** `The reply quote is already shown in full` is shown and the buffer does not change

#### Scenario: Attachment without a caption
- **WHEN** the user presses `TAB` on a reply to an audio message without a caption
- **THEN** `The reply quote is already shown in full` is shown

#### Scenario: Date separator
- **WHEN** the user presses `TAB` on a date separator
- **THEN** `No message under the cursor` is shown

# Spec Delta

## ADDED Requirements

### Requirement: Emote messages
A message whose shown version has msgtype `m.emote` and no attachment SHALL start its first body line (after any reply quote) with `* <sender name> `, the name in the sender's per-room name face. That prefix SHALL be decoration, so copying the line yields only the body. Later body lines SHALL have no prefix. The header margin SHALL be unchanged.

#### Scenario: Emote shows the sender prefix
- **WHEN** Alice sends an `m.emote` with body `waves` at 09:12:44
- **THEN** the margin shows `09:12:44               Alice ` and the text area of that line shows `* Alice waves`
- **AND** `Alice` in the text area has the same face as `Alice` in the margin

#### Scenario: Copy an emote line
- **WHEN** the user copies the line showing Alice's emote `* Alice waves`
- **THEN** the kill ring receives `waves`

#### Scenario: Multi-line emote
- **WHEN** Alice sends an `m.emote` whose body has the lines `waves` and `again`
- **THEN** the first line shows `* Alice waves` and the second shows `again` at column 0 of the text area

#### Scenario: Formatted emote keeps its styling
- **WHEN** Alice sends an `m.emote` with `formatted_body` `<strong>waves</strong>`
- **THEN** the line shows `* Alice waves` and `waves` has the face `neoment-bold`

#### Scenario: Emote that replies to a message
- **WHEN** Bob sends an `m.emote` with body `nods` replying to Alice's `hi`
- **THEN** the lines show `┃ Alice:`, `┃ hi`, then `* Bob nods`

#### Scenario: Edited emote
- **WHEN** Alice edits her `m.emote` `waves` with an `m.new_content` of msgtype `m.emote` and body `waves hello`
- **THEN** the line shows `* Alice waves hello (edited)`

#### Scenario: Edit turns an emote into text
- **WHEN** Alice edits her `m.emote` `waves` with an `m.new_content` of msgtype `m.text` and body `hello`
- **THEN** the line shows `hello (edited)` with no `* Alice ` prefix

#### Scenario: Redacted emote
- **WHEN** Alice's `m.emote` is redacted
- **THEN** the text area shows `[Redacted]` with no `* Alice ` prefix

#### Scenario: Emote in a thread buffer
- **WHEN** Alice sends an `m.emote` `waves` in a thread and the thread buffer is shown
- **THEN** that line shows `* Alice waves`

### Requirement: Notice messages
A message whose shown version has msgtype `m.notice` and no attachment SHALL render its body lines with the customizable face `neoment-notice`, which SHALL differ from the default face and from `neoment-comment`. Faces that body styling, links and mentions give SHALL take precedence over it. Reply-quote lines, ` (edited)`, reactions and the margin SHALL keep their own faces.

#### Scenario: Notice is muted
- **WHEN** a bot sends an `m.notice` with body `Build passed`
- **THEN** the text area shows `Build passed` with the face `neoment-notice`

#### Scenario: Plain text is not muted
- **WHEN** Alice sends an `m.text` with body `hi`
- **THEN** `hi` does not have the face `neoment-notice`

#### Scenario: Notice with markdown keeps its styling
- **WHEN** a bot sends an `m.notice` with `formatted_body` `Build <strong>failed</strong>`
- **THEN** `failed` has the face `neoment-bold` and is still shown with `neoment-notice` beneath it

#### Scenario: Notice that replies to a message
- **WHEN** a bot sends an `m.notice` `ok` replying to Alice's `deploy`
- **THEN** `┃ deploy` keeps the comment face without `neoment-notice`, and `ok` has `neoment-notice`

#### Scenario: Edit turns a notice into text
- **WHEN** notice `$n` with body `ok` is edited by its sender with an `m.new_content` of msgtype `m.text` and body `fine`
- **THEN** `fine` does not have the face `neoment-notice`

### Requirement: Emote reply quotes
When the replied message's shown version has msgtype `m.emote` and no attachment, the first quoted body line SHALL read `┃ * <replied sender name> <line>`, after the `┃ <replied sender name>:` line. The `* <name> ` part SHALL be decoration. Quotes of other msgtypes, including `m.notice`, SHALL be unchanged.

#### Scenario: Reply to an emote
- **WHEN** Bob replies `hi` to Alice's `m.emote` `waves`
- **THEN** the lines show `┃ Alice:`, `┃ * Alice waves`, then `hi`

#### Scenario: Reply to a notice
- **WHEN** Alice replies `thanks` to a bot's `m.notice` `Build passed`
- **THEN** the quote shows `┃ Build passed` in the comment face, without `neoment-notice`

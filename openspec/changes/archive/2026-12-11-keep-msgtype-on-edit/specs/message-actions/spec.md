## ADDED Requirements

### Requirement: Edit keeps an emote or notice
Editing the user's own `m.emote` or `m.notice` message with `e` SHALL send an edit that keeps that msgtype (see message-compose "Edit msgtype"), so other clients still show it as an emote or a notice. This SHALL hold for a message whose current version came from an earlier edit, and for the room's last message loaded from the cache.

#### Scenario: Edit an emote
- **WHEN** the user presses `e` on their own `m.emote` message `waves`, changes the text to `waves back` and sends
- **THEN** the sent edit has `msgtype` `m.emote` and `m.new_content` `{msgtype:"m.emote", body:"waves back", ...}`

#### Scenario: Edit a notice
- **WHEN** the user presses `e` on their own `m.notice` message and sends a new text
- **THEN** the sent edit and its `m.new_content` have `msgtype` `m.notice`

#### Scenario: Edit an emote edited before
- **WHEN** the user's own emote was already edited by an edit whose `m.new_content` has msgtype `m.emote`, and the user edits it again
- **THEN** the new edit's `m.new_content` has `msgtype` `m.emote`

#### Scenario: Edit a cached emote
- **WHEN** the room's last message, the user's own emote, was loaded from the cache and the user edits it
- **THEN** the edit's `m.new_content` has `msgtype` `m.emote`

#### Scenario: Edit a text message
- **WHEN** the user edits their own `m.text` message
- **THEN** the sent edit and its `m.new_content` have `msgtype` `m.text`

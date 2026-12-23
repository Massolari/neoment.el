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
- `x` pin or unpin the message, `v` list the pinned messages

Each of these keys SHALL call a named interactive command.

#### Scenario: Remap
- **WHEN** the user binds another key to `neoment-room-reply` in `neoment-room-mode-map`
- **THEN** that key starts a reply

#### Scenario: Pin keys
- **WHEN** the user presses `x` on a message, or `v`, in a room or thread buffer
- **THEN** `x` toggles the pin of that message and `v` lists the room's pinned messages

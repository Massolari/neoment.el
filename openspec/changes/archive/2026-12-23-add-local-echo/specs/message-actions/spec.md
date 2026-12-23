# Spec Delta

## ADDED Requirements

### Requirement: Send again and discard keys
With the cursor on any line of a message that was not sent, `y` SHALL send it again and `k` SHALL discard it. While a message is being sent, or is confirmed and has not come back through sync yet, both SHALL show `This message is already being sent` and do nothing. Anywhere else they SHALL show `No unsent message under the cursor`. In the room command menu both SHALL be greyed out unless the cursor is on a message that was not sent.

#### Scenario: Send again
- **WHEN** the user presses `y` on the reason line of a failed message
- **THEN** the message is sent again and is marked as being sent

#### Scenario: Discard
- **WHEN** the user presses `k` on a failed message
- **THEN** it disappears from the timeline and nothing is sent

#### Scenario: Pressed while sending
- **WHEN** the user presses `y` or `k` on a message being sent
- **THEN** no request is sent, the message stays, and `This message is already being sent` is shown

#### Scenario: On a normal message
- **WHEN** the user presses `k` on a received message
- **THEN** `No unsent message under the cursor` is shown and nothing changes

### Requirement: Message commands on a local echo
On a line of a local echo, the commands that act on the message under the cursor SHALL show `This message is not in the room yet` and send nothing. Moderation commands SHALL ask for the member, as they do off a message. `n` and `p` SHALL stop on echoes, and copying their text SHALL work as for any message.

#### Scenario: Reply to an echo
- **WHEN** the user presses `r`, `e`, `t`, `a`, `d`, `w`, `m`, `x`, `V`, `W` or `o` on a message being sent
- **THEN** `This message is not in the room yet` is shown, no request is sent and no buffer opens

#### Scenario: Compose after a failure
- **WHEN** the cursor is on a failed message and the user presses `RET`
- **THEN** an empty compose buffer opens and the failed message is not sent again

#### Scenario: Copy
- **WHEN** the user copies the text of a failed message `**hello**`
- **THEN** the kill ring receives `**hello**`, without the mark or the reason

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
- `y` send the failed message again, `k` discard it

Each of these keys SHALL call a named interactive command.

#### Scenario: Remap
- **WHEN** the user binds another key to `neoment-room-reply` in `neoment-room-mode-map`
- **THEN** that key starts a reply

#### Scenario: Pin keys
- **WHEN** the user presses `x` on a message, or `v`, in a room or thread buffer
- **THEN** `x` toggles the pin of that message and `v` lists the room's pinned messages

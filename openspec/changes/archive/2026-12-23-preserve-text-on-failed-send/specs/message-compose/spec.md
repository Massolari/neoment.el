# Spec Delta

## ADDED Requirements

### Requirement: Compose buffer while sending
After `C-c C-c` starts a send, the compose buffer SHALL stay open, read-only and with `Sending...` in its mode line, and focus SHALL go to the room window at once. The buffer SHALL close when the server confirms the message. This holds for new messages, replies, thread messages, edits and attachments.

#### Scenario: Waiting for the server
- **WHEN** the user writes `hello`, presses `C-c C-c` and the server has not answered yet
- **THEN** the room window is selected, and the compose buffer still holds `hello`, is read-only and shows `Sending...`

#### Scenario: Send succeeds
- **WHEN** the server answers with the event id
- **THEN** the compose buffer is killed and the room window gets its height back

### Requirement: Failed send keeps the message
When a send fails, the client SHALL show `Error sending message: <e>` and make the compose buffer editable again, with its text, reply target, thread, edited message and attachment unchanged. It SHALL NOT move focus. `C-c C-c` SHALL then send again. An error raised while starting the request, or quitting out of it with `C-g`, SHALL count as a failure.

#### Scenario: Network error
- **WHEN** the user sends `hello` and the request fails with `Network error`
- **THEN** `Error sending message: Network error` is shown, and the compose buffer is open and editable with the text `hello` and no `Sending...`

#### Scenario: Send again
- **WHEN** a reply in a thread with the attachment `a.png` failed and the user presses `C-c C-c` in its buffer again
- **THEN** the message is sent with the same body, reply target, thread and attachment, and the buffer closes on success

#### Scenario: Failed edit
- **WHEN** an edit of message `$m` fails, and the user changes the text and sends it again
- **THEN** the new text is sent as a replacement of `$m`

#### Scenario: Request cannot start
- **WHEN** the request signals an error before it is sent, for example because curl is missing
- **THEN** the error is shown as a failed send and the buffer is editable with its text

### Requirement: Buffer closed while sending
Closing the compose buffer while its message is being sent, with `C-c C-k` or by killing it, SHALL discard its text and SHALL NOT stop the send. If that send then fails, the client SHALL only show `Error sending message: <e>`.

#### Scenario: Closed and then failed
- **WHEN** the user sends `hello`, closes the compose buffer before the answer, and the send fails with `Network error`
- **THEN** `Error sending message: Network error` is shown and no compose buffer is opened

#### Scenario: Closed and then sent
- **WHEN** the user closes the compose buffer before the answer and the send succeeds
- **THEN** no error is shown

### Requirement: No double send
While the message of a compose buffer is being sent, `C-c C-c` SHALL send nothing and show `This message is already being sent`. When a failed message is sent again from the same buffer with unchanged content, the request SHALL use the same transaction id, so that a server that had received it does not create a second event. Changed content SHALL use a new transaction id.

#### Scenario: Pressed twice
- **WHEN** the user returns to a compose buffer whose message is being sent and presses `C-c C-c`
- **THEN** no second request is sent and `This message is already being sent` is shown

#### Scenario: Answer lost
- **WHEN** a send of `hello` times out and the user sends it again unchanged
- **THEN** both requests have the same URL, transaction id included

#### Scenario: Changed before sending again
- **WHEN** a send of `hello` fails and the user changes the text to `hello all` and sends it
- **THEN** the second request has another transaction id

#### Scenario: Same text in two messages
- **WHEN** the user sends `ok` from one compose buffer and then `ok` from another
- **THEN** the two requests have different transaction ids

### Requirement: Send without an answer
A send SHALL fail with an error when its request gets no complete answer within 60 seconds. When the session ends while a message is being sent, its compose buffer SHALL become editable again with its text, since the result of that send is discarded.

#### Scenario: Dead connection
- **WHEN** the server never answers a send
- **THEN** after 60 seconds the send counts as failed and the buffer is editable with its text

#### Scenario: Session ended while sending
- **WHEN** the session expires while `hello` is being sent
- **THEN** the compose buffer stays open and editable with the text `hello`

## MODIFIED Requirements

### Requirement: Compose window
The compose buffer SHALL be temporary and open in a fixed window 10 lines high below the room window, with word wrap, no line numbers and a highlighted current line. Closing it SHALL give the height back to the room window and, when the compose window is selected, return focus to the room window. Closing it while another window is selected SHALL NOT move focus.

#### Scenario: Cancel compose
- **WHEN** the user presses `C-c C-k`
- **THEN** the compose buffer is killed and the room window gets focus and its original height back

#### Scenario: Closed while the user is elsewhere
- **WHEN** the user sends a message, moves to another window, or starts a command that reads from the minibuffer, and the send then succeeds
- **THEN** the compose buffer and its window are gone and the selected window does not change

### Requirement: Send and cancel keys
`C-c C-c` SHALL send and `C-c C-k` SHALL cancel. Sending joins lines with `\n`, does nothing if the text is empty and there is no attachment, and otherwise sends and closes the buffer once the message is sent. Errors show `Error sending message: <e>`. When the user cannot send `m.room.message` in the compose buffer's room, `C-c C-c` SHALL show `You do not have permission to post to this room`, send nothing, and keep the buffer open with its text.

#### Scenario: Empty send
- **WHEN** the buffer is empty and there is no attachment
- **THEN** nothing is sent and the buffer stays open

#### Scenario: Permission lost while composing
- **WHEN** the user wrote `hello` in a compose buffer, the room's power levels then changed so they cannot send `m.room.message`, and they press `C-c C-c`
- **THEN** `You do not have permission to post to this room` is shown, nothing is sent, and the compose buffer stays open containing `hello`

### Requirement: End of the typing notification
While a typing notice is active, the client SHALL send `{"typing": false}` to the same endpoint once 10 seconds pass without a change, when the buffer's text becomes blank, when the user sends the message, or when the buffer is closed by cancelling or killing it. It SHALL send it once per notice, and nothing when no notice is active. The next change to non-blank text SHALL send `typing: true` at once.

#### Scenario: Pause
- **WHEN** the user types and then makes no change for 10 seconds
- **THEN** `{"typing": false}` is sent once

#### Scenario: Typing after a pause
- **WHEN** `typing: false` was sent after a pause and the user types again
- **THEN** `typing: true` is sent at once

#### Scenario: Text cleared
- **WHEN** the user types `hi` and deletes it
- **THEN** `{"typing": false}` is sent

#### Scenario: Buffer closed
- **WHEN** the user types and then presses `C-c C-c` or `C-c C-k`, or kills the buffer
- **THEN** `{"typing": false}` is sent once and nothing more is sent for that notice

#### Scenario: Send still waiting
- **WHEN** the user types, presses `C-c C-c` and the server has not answered the message yet
- **THEN** `{"typing": false}` has already been sent

#### Scenario: Closed without typing
- **WHEN** the user opens a compose buffer and cancels it without changing its text
- **THEN** no typing request is sent

# Spec Delta

## ADDED Requirements

### Requirement: Local echo of a new message
When the user sends a new message, a reply, a thread message or an attachment, the client SHALL show it in the timeline before the server answers, built from the content sent, and SHALL close the compose buffer and return to the room window at once. An echo SHALL be kept in memory only: it is never saved, and never counts as the room's last message or activity, or as the target of a read receipt or read marker.

#### Scenario: Waiting for the server
- **WHEN** the user writes `hello`, presses `C-c C-c` and the server has not answered yet
- **THEN** the compose buffer is gone, the room window is selected and the room's timeline ends with `hello` marked as being sent

#### Scenario: Echo of a reply
- **WHEN** the user replies `**yes** @bob:s` to a message
- **THEN** the echo shows the reply quote, the bold text and the mention as the final message does

#### Scenario: Echo of an attachment
- **WHEN** the user sends the image `a.png` with the caption `look`
- **THEN** the echo shows the image bubble with `a.png` and the caption

#### Scenario: Nothing else changes
- **WHEN** a room has an echo and the room is marked as read and the session is saved
- **THEN** the read receipt and fully read marker name the last received event, the rooms list shows the last received message, and `cache.json` does not hold the echo

### Requirement: Sending to a room the user is no longer in
When the user is no longer in the compose buffer's room, `C-c C-c` SHALL show `You are not in this room`, send nothing and keep the buffer open with its text.

#### Scenario: Room left while composing
- **WHEN** the user presses `C-c C-c` in a compose buffer after leaving its room, or after the session ended
- **THEN** `You are not in this room` is shown, nothing is sent, and the compose buffer keeps its text

### Requirement: Local echo of a forwarded message
Forwarding a message SHALL show its echo in the target room, with the same states, retry and discard as any other new message.

#### Scenario: Forward fails
- **WHEN** the user forwards a message to `dev` and the request fails
- **THEN** the message is shown in `dev` as not sent and can be sent again from there

### Requirement: Failed new message
When sending a new message fails, the client SHALL keep it in the timeline marked as not sent, with the reason, and show `Message to <room> not sent: <e>`. An error raised while starting the request, or quitting out of it with `C-g`, SHALL count as a failure. A failed message SHALL stay available while the room is joined, also after its buffer is closed and opened again. A failure reported after the message arrived through sync SHALL show nothing.

#### Scenario: Network error
- **WHEN** the user sends `hello` to `dev` and the request fails with `Network error`
- **THEN** `Message to dev not sent: Network error` is shown, `hello` stays in the timeline marked as not sent, and no compose buffer opens

#### Scenario: Request cannot start
- **WHEN** the request signals an error before it is sent, for example because curl is missing
- **THEN** the message is in the timeline marked as not sent

#### Scenario: Room closed meanwhile
- **WHEN** the user closes the room buffer while `hello` is being sent, the send fails, and the user opens the room again
- **THEN** the timeline shows `hello` marked as not sent

#### Scenario: Received although the answer was lost
- **WHEN** the event of a message arrives through sync and its request then times out
- **THEN** the message is shown once, as a normal message, and no error is shown

### Requirement: Failure after confirmation
A failure of one attempt to send a message, reported after the server confirmed another attempt, SHALL show nothing and change nothing.

#### Scenario: Late failure of an earlier attempt
- **WHEN** the user quits the start of a send with `C-g`, sends the message again, the server confirms it, and the first request then times out
- **THEN** the message stays confirmed and no error is shown

### Requirement: Fully read marker after sending
When the server confirms a new message, the client SHALL move the room's fully read marker to it, unless the server had already confirmed a message that was first sent later to the same room; then the marker SHALL stay where it is.

#### Scenario: Old message sent again
- **WHEN** the send of `one` failed although the server received it, `two` was then sent and confirmed as `$2`, and the user sends `one` again and gets `$1`
- **THEN** the fully read marker stays on `$2`

#### Scenario: Answers in reverse order
- **WHEN** the user sends `one` and then `two`, and the server confirms `two` first and then `one`
- **THEN** the fully read marker stays on `two`

### Requirement: Send a failed message again
Sending a failed message again SHALL send the same content with the same transaction id, so that a server that had received it does not create a second event, and mark it as being sent again. When the user can no longer send `m.room.message` in the room, it SHALL show `You do not have permission to post to this room` and keep the failed message.

#### Scenario: Answer lost
- **WHEN** a send of `hello` times out and the user sends it again
- **THEN** both requests have the same URL, transaction id included, and the same content

#### Scenario: Reply with an attachment
- **WHEN** a reply in a thread with the attachment `a.png` failed and the user sends it again
- **THEN** it is sent with the same body, reply target, thread and attachment, without a new upload

#### Scenario: Same text in two messages
- **WHEN** the user sends `ok` twice as two messages
- **THEN** the two requests have different transaction ids

### Requirement: Discard a failed message
Discarding a failed message SHALL remove it from the timeline and put its text, as written, in the kill ring, and show `Message discarded; its text is in the kill ring`.

#### Scenario: Write it again
- **WHEN** the user discards the failed message `**hello** all`, opens a compose buffer and yanks
- **THEN** the compose buffer holds `**hello** all`

### Requirement: Unsent messages when the session or room ends
When the session ends, or a room is left or removed, while new messages of that session or room are being sent or have failed, the client SHALL drop their echoes, append their texts with the room's name to the buffer `*neoment-unsent*`, and display that buffer without selecting it. `neoment-quit` SHALL discard them, as it discards unsent compose text.

#### Scenario: Session expires while sending
- **WHEN** the session expires while `hello` is being sent to `dev`
- **THEN** `*neoment-unsent*` shows `hello` and `dev`, and logging in again shows no echo

#### Scenario: Removed from the room
- **WHEN** the user is kicked from a room that has a failed message
- **THEN** its text is in `*neoment-unsent*`

#### Scenario: Confirmed message
- **WHEN** the session ends after the server confirmed a message that has not come back through sync yet
- **THEN** its text is not added to `*neoment-unsent*`

#### Scenario: Quit
- **WHEN** the user runs `neoment-quit` while a message is being sent and then runs `neoment`
- **THEN** no question is asked and no message is shown as being sent

## MODIFIED Requirements

### Requirement: Compose window
The compose buffer SHALL be temporary and open in a fixed window 10 lines high below the room window, with word wrap, no line numbers and a highlighted current line. Closing it SHALL give the height back to the room window and, when the compose window is selected, return focus to the room window. Closing it while another window is selected SHALL NOT move focus.

#### Scenario: Cancel compose
- **WHEN** the user presses `C-c C-k`
- **THEN** the compose buffer is killed and the room window gets focus and its original height back

#### Scenario: Closed while the user is elsewhere
- **WHEN** the user sends an edit, moves to another window, or starts a command that reads from the minibuffer, and the send then succeeds
- **THEN** the compose buffer and its window are gone and the selected window does not change

### Requirement: Send and cancel keys
`C-c C-c` SHALL send and `C-c C-k` SHALL cancel. Sending joins lines with `\n`, does nothing if the text is empty and there is no attachment, and otherwise sends. The buffer of a new message closes at once; that of an edit closes once it is sent. When the user cannot send `m.room.message` in the compose buffer's room, `C-c C-c` SHALL show `You do not have permission to post to this room`, send nothing, and keep the buffer open with its text.

#### Scenario: Empty send
- **WHEN** the buffer is empty and there is no attachment
- **THEN** nothing is sent and the buffer stays open

#### Scenario: Permission lost while composing
- **WHEN** the user wrote `hello` in a compose buffer, the room's power levels then changed so they cannot send `m.room.message`, and they press `C-c C-c`
- **THEN** `You do not have permission to post to this room` is shown, nothing is sent, and the compose buffer stays open containing `hello`

### Requirement: Compose buffer while sending
After `C-c C-c` starts to send an edit, the compose buffer SHALL stay open, read-only and with `Sending...` in its mode line, and focus SHALL go to the room window at once. The buffer SHALL close when the server confirms the edit. This holds for edits only, which have no local echo.

#### Scenario: Waiting for the server
- **WHEN** the user changes a message to `hello`, presses `C-c C-c` and the server has not answered yet
- **THEN** the room window is selected, and the compose buffer still holds `hello`, is read-only and shows `Sending...`

#### Scenario: Send succeeds
- **WHEN** the server answers with the event id
- **THEN** the compose buffer is killed and the room window gets its height back

### Requirement: Failed send keeps the message
When sending an edit fails, the client SHALL show `Error sending message: <e>` and make the compose buffer editable again, with its text, edited message, thread and attachment unchanged. It SHALL NOT move focus. `C-c C-c` SHALL then send again. An error raised while starting the request, or quitting out of it with `C-g`, SHALL count as a failure.

#### Scenario: Network error
- **WHEN** the user sends an edit with the text `hello` and the request fails with `Network error`
- **THEN** `Error sending message: Network error` is shown, and the compose buffer is open and editable with the text `hello` and no `Sending...`

#### Scenario: Send again
- **WHEN** an edit of a thread message with the attachment `a.png` failed and the user presses `C-c C-c` in its buffer again
- **THEN** the edit is sent with the same body, edited message and attachment, and the buffer closes on success

#### Scenario: Failed edit
- **WHEN** an edit of message `$m` fails, and the user changes the text and sends it again
- **THEN** the new text is sent as a replacement of `$m`

#### Scenario: Request cannot start
- **WHEN** the request of an edit signals an error before it is sent, for example because curl is missing
- **THEN** the error is shown as a failed send and the buffer is editable with its text

### Requirement: Buffer closed while sending
Closing the compose buffer while its edit is being sent, with `C-c C-k` or by killing it, SHALL discard its text and SHALL NOT stop the send. If that send then fails, the client SHALL only show `Error sending message: <e>`.

#### Scenario: Closed and then failed
- **WHEN** the user sends an edit, closes the compose buffer before the answer, and the send fails with `Network error`
- **THEN** `Error sending message: Network error` is shown and no compose buffer is opened

#### Scenario: Closed and then sent
- **WHEN** the user closes the compose buffer of an edit before the answer and the send succeeds
- **THEN** no error is shown

### Requirement: No double send
While the edit of a compose buffer is being sent, `C-c C-c` SHALL send nothing and show `This message is already being sent`. When a failed edit is sent again from the same buffer with unchanged content, the request SHALL use the same transaction id, so that a server that had received it does not create a second event. Changed content SHALL use a new transaction id.

#### Scenario: Pressed twice
- **WHEN** the user returns to a compose buffer whose edit is being sent and presses `C-c C-c`
- **THEN** no second request is sent and `This message is already being sent` is shown

#### Scenario: Answer lost
- **WHEN** sending an edit with the text `hello` times out and the user sends it again unchanged
- **THEN** both requests have the same URL, transaction id included

#### Scenario: Changed before sending again
- **WHEN** sending an edit with the text `hello` fails and the user changes the text to `hello all` and sends it
- **THEN** the second request has another transaction id

#### Scenario: Same text in two messages
- **WHEN** the user sends `ok` from one compose buffer and then `ok` from another
- **THEN** the two requests have different transaction ids

### Requirement: Send without an answer
A send SHALL fail with an error when its request gets no complete answer within 60 seconds. When the session ends while an edit is being sent, its compose buffer SHALL become editable again with its text, since the result of that send is discarded.

#### Scenario: Dead connection
- **WHEN** the server never answers a send
- **THEN** after 60 seconds the send counts as failed: a new message is marked as not sent, and the buffer of an edit is editable with its text

#### Scenario: Session ended while sending
- **WHEN** the session expires while an edit with the text `hello` is being sent
- **THEN** the compose buffer stays open and editable with the text `hello`

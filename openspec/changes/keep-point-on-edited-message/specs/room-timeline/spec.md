# Spec Delta

## MODIFIED Requirements

### Requirement: Stable re-render
Re-rendering MUST keep the cursor on the same message and offset, and keep the window start. New messages MUST NOT make the cursor jump. On the first page load (no previous `prev_batch`) with the buffer visible, the cursor SHALL move to the last line. `revert-buffer` (`g`) SHALL re-render.

#### Scenario: Message arrives while reading
- **WHEN** the cursor is on an older message and a new message arrives
- **THEN** the cursor stays on the same message and column

#### Scenario: Message under the cursor is edited
- **GIVEN** the cursor is on the body of a message that is not the last one
- **WHEN** an edit of that message arrives, sent by the user or by another user, and the buffer re-renders
- **THEN** the cursor stays on that message, at the same offset when the edited message is still long enough, else at its last character
- **AND** the cursor does not move to the end of the buffer

#### Scenario: Message edited again
- **GIVEN** the cursor is on a message that was already edited
- **WHEN** another edit of that message arrives and the buffer re-renders
- **THEN** the cursor stays on that message

#### Scenario: Window start on an edited message
- **GIVEN** the room buffer is shown in a window whose first line is on a message, and the window's point is on that message too
- **WHEN** an edit of that message arrives and the buffer re-renders
- **THEN** the window still starts on that message and its point stays on that message

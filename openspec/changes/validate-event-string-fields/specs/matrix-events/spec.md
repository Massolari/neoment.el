# Spec Delta

## ADDED Requirements

### Requirement: Non-string event text fields count as absent
A message's `body`, an attachment's `filename`, an `m.room.topic` `topic`, an `m.room.avatar` `url` and an `m.room.tombstone` `body` SHALL be used only when they are strings. Any other value (number, boolean, object, array) SHALL be treated as absent: no message content, no file name, the topic `""`, no avatar URL, the default tombstone body `This room has been upgraded`. Handling the event, rendering the room, the room list or room info, and saving the session SHALL signal no error.

#### Scenario: Fetched reply with a non-string body
- **WHEN** a reply's quoted event is fetched from the server and its content has `body` `5`, `{"a": 1}` or `["x"]`
- **THEN** the reply quote is filled with no content, and rendering the room signals no error

#### Scenario: Attachment with a non-string filename
- **WHEN** an `m.file` message with url `mxc://s/f` has `filename` `5`, `true` or `["a.txt"]`
- **THEN** it has an attachment with mxc url `mxc://s/f` and no file name, and rendering the room and the room list signals no error

#### Scenario: Non-string topic
- **WHEN** a joined room with topic `Old` receives an `m.room.topic` whose `topic` is `5`, `{"a": 1}` or `["x"]`
- **THEN** the room topic is `""`, the state message is `<sender> removed the room topic`, and rendering the room and room info signals no error

#### Scenario: Non-string avatar url
- **WHEN** a joined room with avatar url `mxc://s/a` receives an `m.room.avatar` whose `url` is `5` or `{"a": 1}`
- **THEN** the room has no avatar url, the state message is `<sender> removed the room avatar`, and rendering room info and saving the session signal no error

#### Scenario: Non-string tombstone body
- **WHEN** a joined room receives an `m.room.tombstone` whose `body` is `5` and that has no `replacement_room`
- **THEN** the stored tombstone body is `This room has been upgraded`, and rendering the room signals no error

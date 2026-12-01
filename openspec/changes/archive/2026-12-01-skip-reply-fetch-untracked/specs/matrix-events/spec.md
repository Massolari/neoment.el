# Spec Delta

## ADDED Requirements

### Requirement: Untracked rooms do not resolve replies
The Replies requirement applies only to tracked rooms: a reply processed in an untracked room SHALL have no `replying_to`. It MUST NOT send `GET /rooms/<r>/event/<id>` and MUST NOT add to the reply cache, even when the replied event was fetched or failed before. The message itself SHALL still be stored, update the room list preview and be a notification candidate as any other message. Opening the buffer reloads history as a tracked room, which resolves the reply.

#### Scenario: Reply in an untracked room
- **WHEN** an untracked room receives a reply `$reply` to the unloaded event `$orig`
- **THEN** no request to `/rooms/<r>/event/$orig` is sent, the reply cache has no entry for `$orig`, and the stored `$reply` has no `replying_to`

#### Scenario: Untracked reply still updates the preview and notifies
- **WHEN** an untracked room receives a reply from another user with body `answer`
- **THEN** the room's last message is that reply with content `answer`, and it is a notification candidate

#### Scenario: Reply quote after opening the room
- **WHEN** an untracked room received a reply `$reply` to `$orig`, and the room is then tracked and history delivers `$reply` again
- **THEN** `$reply` has a placeholder reply to `$orig` and `GET /rooms/<r>/event/$orig` is sent

#### Scenario: Earlier failed fetch is not retried while untracked
- **WHEN** a fetch of `$orig` failed transiently while the room was tracked, the buffer is closed, and a new reply to `$orig` arrives
- **THEN** no new request for `$orig` is sent

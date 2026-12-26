# Proposal

## Why

Neoment drops `m.room.encrypted` events without a trace (issue #352, phase 0 of #320), so an encrypted room or DM looks empty or stale. It also sends plaintext into encrypted rooms, which leaks the message to the server. Encrypted rooms must be honest before any decryption exists.

## What Changes

- Each encrypted message shows a placeholder, `Unable to decrypt: encryption is not supported yet`, with the original event id, sender, time, reply quote and thread, in a new face. It works for sync, history pages, missing messages, the window around an event, threads, room previews and reply quotes. The raw event is kept, so later phases can replace the placeholder.
- An encrypted edit, reaction or poll vote (its relation is in the clear) adds no placeholder.
- The room list preview and desktop notifications say `Encrypted message`.
- **BREAKING** (intended): Neoment refuses to send any room event into an encrypted room, with `This room is encrypted; Neoment cannot send encrypted messages yet`. This covers messages, replies, edits, thread replies, attachments, stickers, reactions, poll votes and ends, forwards and "send again". One check sits in the function every such send goes through; the commands also refuse early, before asking for anything.
- When a room's encryption is unknown it is fetched first. The send goes on only when the room is known to be unencrypted (`404 M_NOT_FOUND`), and is refused when the fetch fails. For an attachment this happens before the file is uploaded. Typed text is never lost.
- State events, redactions, receipts, read markers, typing notices and avatar uploads stay allowed: they are never encrypted.
- A placeholder cannot be edited or forwarded. Redacting, pinning, reporting, `V`, read markers and opening its thread keep working.
- The room info buffer has an `Encryption:` line, and the header line of room and thread buffers shows ` [encrypted]`.
- README: an "Encrypted rooms" section, with pantalaimon as an unsupported stopgap. It states only what was tested.

## Capabilities

### New Capabilities

- `matrix-encryption`: how encrypted events are shown without decryption, and when sending to a room is refused because of its encryption.

### Modified Capabilities

- `matrix-events`: encrypted messages count as messages for activity, unread state and thread counts; plaintext edits of them are ignored; they can be redacted; a state refresh shows that a room is unencrypted only when its state is complete.
- `message-compose`: `C-c C-c` and "send again" refuse in an encrypted room and keep the text; the local echo while the encryption is being checked.
- `message-actions`: composing, reacting, voting and forwarding refuse in an encrypted room; placeholders cannot be edited or forwarded.
- `media-attachments`: no upload for an encrypted room.
- `rooms-list`: `Encrypted message` preview.
- `desktop-notifications`: `Encrypted message` body.
- `room-info`: `Encryption:` line.
- `room-timeline`: placeholder rendering and the ` [encrypted]` header marker.
- `session-management`: the cached message remembers that it is a placeholder.

## Impact

- `neoment-client.el`: `undecryptable` slot on `neoment-message` and the shared texts.
- `neoment-http.el`: `neoment-api-with-room-encryption` (moved from `neoment-media.el`), `neoment-api-check-can-send`, and the check in `neoment-api-send-event`.
- `neoment-events.el`, `neoment-gap.el`, `neoment-room.el`, `neoment-compose.el`, `neoment-media.el`, `neoment-rooms.el`, `neoment-notify.el`, `neoment-room-info.el`, `neoment-storage.el`, `neoment-faces.el`, `README.md`, tests.
- No new dependency. Users who post plaintext into encrypted rooms today can no longer do so, also through pantalaimon (see design.md).

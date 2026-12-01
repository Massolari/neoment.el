# Proposal

Closes #35.

## Why

Matrix display names are per room: each `m.room.member` event carries the name the user has *in that room*. Neoment keeps a single client-wide table (`neoment-client-display-names`, user → `(NAME . TS)`). As a result, whichever room's member event is newest sets the user's name everywhere. A `join` that drops `displayname` also never clears the stored name, because `neoment-events-member-message` stores the name only when it is a string (`neoment-events.el:453-457`), so a removed name stays visible.

## What Changes

- Each joined room keeps its own member-name table (user → name or "no name", with the timestamp ordering and history rules that apply to the global table today).
- `m.room.member` events (sync, `GET /rooms/<r>/state`, history) and `GET /rooms/<r>/joined_members` update the per-room table instead of the global one. A member event without `displayname` (or with a non-string one) clears the room name instead of being ignored.
- The client-wide table only holds global profile names from `GET /profile/<user>/displayname`. A lookup with a room uses the room name, then the global profile name, then the user id. An unknown global name is still fetched in the background.
- `neoment-display-name` and `neoment-has-display-name` take an optional room id. Every caller that renders something inside a room passes it: timeline margin, reply quote, typing line, thread buffer name, membership/alias/redaction state texts, room names from heroes or members, mention completion and mention links in compose, compose buffer name, reaction popup, room-info member list, room-list previews, desktop notifications.
- A left room's acknowledgement text is built before the room (and its names) is removed.
- Invited rooms use the names from their stripped member state, which they already keep per room.
- **BREAKING (internal API)**: `neoment-set-display-name` no longer stores member-event names; per-room setters replace it. Tests that write the global table directly must be updated.

## Capabilities

### New Capabilities
None.

### Modified Capabilities
- `matrix-events`: "Display names and effective ids" becomes per room with a profile fallback; "Membership events and text" clears a removed name; a new requirement says room-context displays use the room's name.
- `message-compose`: "Mention completion" and "Text message event" use the member's display name in the current room.

## Impact

- `neoment-client.el`: `neoment-room` struct gains a `member-names` table; display-name lookup, setters and room-name derivation (`neoment--name-from-heroes`, `neoment-room-display-name`, `neoment-room-other-members`).
- `neoment-events.el`: member handling, history rule, profile fetch callback, `neoment-events--redaction-text`, `neoment-events-event-to-message`, canonical alias text.
- `neoment-sync.el` (left-room message), `neoment-room.el` (margin, reply quote, typing, thread buffer name, `joined_members`), `neoment-compose.el`, `neoment-notify.el`, `neoment-rooms.el`, `neoment-room-info.el`, `neoment-media.el`.
- Tests in `test/` that touch `neoment-client-display-names` or `neoment-set-display-name` (9 files).
- No change to persisted storage format: display names were never persisted, and per-room names aren't either.

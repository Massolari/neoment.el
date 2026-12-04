# Proposal

## Why

In some rooms the user's power level is below what the room requires to send messages (announcement rooms, upgraded old rooms, read-only bridges). Neoment ignores `m.room.power_levels`, so the user can open the compose window, write a message, and only find out from a server error after sending, losing time and possibly the text. Element and other clients hide the composer in these rooms; Neoment should say up front that posting is not allowed, and refuse the actions that would fail.

## What Changes

- Track each joined room's `m.room.power_levels` state, plus the privileged creators of version-12 rooms from `m.room.create`, from sync and from a fetch on open when unknown. Keep both in the compact room cache.
- Add a rule that decides whether the user may send a given event type in a room, following the Matrix power-level defaults. When the room's power levels are unknown, the user is assumed allowed (today's behavior).
- Room and thread buffers of a room where the user cannot send `m.room.message` end with the notice `You do not have permission to post to this room`. Element hides its input; Neoment's equivalent is this notice plus refusing the compose commands.
- Compose, reply, edit, start-a-thread, upload and clipboard-image upload refuse to open a compose buffer (and refuse to upload) in such a room, showing that same message instead.
- Sending from a compose buffer that was opened before permission was lost is refused locally: the error is shown and the buffer and its text are kept.
- Forwarding only offers target rooms where the user can send `m.room.message`.
- Reacting (`a`/`A`) is refused with `You do not have permission to react in this room` when the user cannot send `m.reaction`. Removing an existing own reaction is still allowed.

Out of scope: redaction permissions, invite/kick/ban levels, editing power levels, indicators in the room list, and permissions in invited rooms.

## Capabilities

### New Capabilities
- `room-permissions`: Tracking of a room's power levels and the rule that decides whether the user may send an event type in it.

### Modified Capabilities
- `message-actions`: The compose, reply, edit, thread, upload, react and forward commands check send permission first.
- `message-compose`: Sending from a compose buffer checks send permission and keeps the buffer when refused.
- `room-timeline`: A read-only notice ends the buffer of a room the user cannot post to.
- `session-management`: The compact room cache also holds each room's power levels and creators.

## Impact

- `neoment-client.el`: new `power-levels` and `creators` slots on `neoment-room` and the permission predicate.
- `neoment-events.el`: handle `m.room.power_levels` and `m.room.create` (ignored in paginated history).
- `neoment-room.el`: footer notice, permission checks in `neoment-room-compose`, `-reply`, `-edit`, `-open-thread`, `-react`, `-forward`, and a power-levels fetch on open.
- `neoment-media.el`: check before uploading in `neoment-room-upload` and `neoment-room-upload-clipboard-image`.
- `neoment-compose.el`: check in `neoment-compose-send-and-close`.
- `neoment-storage.el`: save and restore `power_levels`; older caches load with unknown power levels.
- New API calls: `GET /rooms/<r>/state/m.room.power_levels/` and `GET /rooms/<r>/state/m.room.create/`, only when power levels are unknown.
- Tests in `test/`.

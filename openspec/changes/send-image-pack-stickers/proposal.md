# Proposal

## Why

Neoment shows stickers other people send, but cannot send any (issue #315). In rooms where stickers are common the user can only read, not answer in kind. The stickers most Matrix clients (Cinny, FluffyChat, Nheko) offer come from MSC2545 image packs, which Neoment currently drops: their account data is ignored in sync, and room packs use non-empty state keys that the room state code rejects.

## What Changes

- Keep the user's image pack data on the client: `im.ponies.user_emotes` (the user's own pack) and `im.ponies.emote_rooms` (room packs enabled everywhere), from the top-level account data of `/sync`. A newer event replaces the stored content; an initial sync without one means none.
- Keep each joined room's packs: one per `im.ponies.room_emotes` state key, from live timelines and sync state blocks but never from paginated history. An empty content, a redacted event, or a later redaction of the current pack event removes that pack.
- Save both in `cache.json` so they survive a restart, as incremental syncs do not resend unchanged account data or state. A cache from an older version leaves them unknown: the account data is fetched once after the session is restored, and a room's packs are fetched (`GET /rooms/{roomId}/state`) when the sticker command needs them.
- Parse packs into sticker candidates: the user pack, then the current room's packs, then the enabled packs of rooms that are joined and loaded. Only images whose effective `usage` allows `sticker` and whose `url` is a valid `mxc://` URI are offered. A shortcode shared by two packs gets a ` (pack name)` suffix; the pack name is shown as a completion annotation.
- New command `neoment-room-send-sticker`, bound to `S` in room and thread buffers and listed as `("S" "Send sticker" ...)` in the "Attachments" group of `neoment-room-menu`. It reads a sticker by shortcode with `completing-read` and sends an `m.sticker` event (`body`, `url`, always an `info` object and an `m.mentions` object naming the replied sender for a reply) to the room, or to the thread in a thread buffer. With a prefix argument it replies to the message at point. Everything works from the keyboard.
- The command checks the `m.sticker` power level (separate from `m.room.message`) and refuses with "You do not have permission to send stickers in this room". With no candidates it shows "No stickers in your image packs" and sends nothing.
- Optional user option `neoment-sticker-preview` (default nil): show the chosen sticker's image and ask for confirmation before sending.

Out of scope (as in the issue): the `m.widgets` sticker picker, custom emoji and custom reactions from packs, creating or editing packs, enabling or disabling room packs, fetching packs of rooms the user has not joined or loaded, and sending locations. Sticker editing stays refused.

## Capabilities

### New Capabilities
- `image-packs`: MSC2545 image pack storage (user, enabled-room and room packs, across syncs and restarts), parsing packs into sticker candidates, and the sticker sending command with its content, permission check and keyboard flow.

### Modified Capabilities
- `matrix-sync`: "Global account data" also handles `im.ponies.user_emotes` and `im.ponies.emote_rooms`.
- `session-management`: "Compact joined room fields" adds each room's `image_packs` (the client-level pack data saved in `cache.json` is specified in `image-packs`).
- `room-permissions`: "Send permission rule" gains a scenario for the separate `m.sticker` level.
- `message-actions`: "Room mode room keys" adds `S`, "Room command menu entries" gains the *Attachments* `S` "Send sticker" scenario, and "Moderation groups in the room command menu" moves "change a permission" from `S` to `=`.

## Impact

- Code: `neoment-client.el` (client `user-image-packs` slot, room `image-packs` slot), `neoment-sync.el` (account data), `neoment-events.el` (room pack state and redaction), `neoment-storage.el` (cache), `neoment-auth.el` (one-time account data fetch on restore), new `neoment-image-packs.el` (parsing, candidates, fetching unknown packs), `neoment-compose.el` (sticker content and send), `neoment-room.el` (command, key, menu, generalised `neoment-room--ensure-can-post`), `README.md`.
- Tests: `test/neoment-sync-test.el`, `test/neoment-events-test.el`, `test/neoment-compose-test.el`, `test/neoment-room-test.el`, a new `test/neoment-image-packs-test.el`, and the cache round-trip tests.
- API: `PUT /_matrix/client/v3/rooms/{roomId}/send/m.sticker/{txnId}`, `GET /user/{userId}/account_data/{type}` (existing helper), `GET /rooms/{roomId}/state`. No new dependencies.

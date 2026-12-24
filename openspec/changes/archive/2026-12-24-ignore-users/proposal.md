# Proposal

## Why

neoment has no way to stop seeing a spammer or an abusive user short of leaving the room or, with enough power, kicking or banning them. Matrix defines per-user ignoring through the `m.ignored_user_list` global account data (issue #311): it works in every room, needs no power level, makes the server stop delivering that user's events and invites, and is shared by every client on the account. neoment currently drops that event in sync, so a list set from another client is not honoured either.

## What Changes

- Read `m.ignored_user_list` from the top-level account data of `/sync`, keep the ignored set on the client, and save it in `cache.json` so it survives a restart (fetched once with `GET .../account_data/m.ignored_user_list` when a cache from an older version has no saved list).
- Add global account data helpers to the HTTP layer (`PUT` and `GET` `/user/{userId}/account_data/{type}`).
- Hide everything an ignored user sends from the timeline (room buffers and thread buffers), including messages held locally from before the ignore, their reactions, their read receipts, the room list's last message preview, and the content of a reply quote that quotes them (a short placeholder is shown instead). Room state from their state events still applies.
- Do not notify for, or count as unread activity, a message from an ignored user.
- Drop an invite whose inviter is ignored, including one already held or loaded from the cache; invited rooms remember their inviter for this.
- New commands, all usable from point:
  - `neoment-room-ignore-user` (`h` in room buffers, and in the room menu): ignores the sender of the message at point; with a prefix argument or no message at point, reads a room member, accepting any typed `@user:server`. Asks `yes-or-no-p` first. Refuses the user's own id.
  - `neoment-unignore-user`: global, reads one of the ignored users; in the room menu and the main `neoment-menu`.
  - Room info: `h` toggles ignore on the member line; `RET` offers `Ignore` or `Unignore`; ignored members are marked `(ignored)`.
- Every change PUTs the whole `ignored_users` object built from the latest known list; the local set changes only when the server accepts it; errors are reported. A second change is refused while one is in flight.

Out of scope (as in the issue): reporting, policy lists and server ACLs, user directory search, server or pattern ignores, and the optional `neoment-ignored-placeholder` option (ignored messages disappear; only reply quotes get a placeholder).

## Capabilities

### New Capabilities
- `ignored-users`: ignoring and unignoring users through `m.ignored_user_list`: the commands, the write path, the confirmation and self check, hiding an ignored user's timeline content, notifications and invites, and keeping the list across restarts.

### Modified Capabilities
- `matrix-sync`: "Global account data" also handles `m.ignored_user_list`.
- `session-management`: "Compact room cache" saves `ignored_users` and each invited room's `inviter`.
- `room-info`: member lines mark ignored users, `RET` offers `Ignore`/`Unignore`, `h` toggles it, and the members hint names `h`.

## Impact

- Code: `neoment-http.el` (account data helpers), `neoment-client.el` (slot, accessors, setter, hook; `inviter` slot on invited rooms), `neoment-sync.el` (account data, invites), `neoment-storage.el` (cache), `neoment-events.el` (invite inviter, unread activity), `neoment-notify.el` (candidates), `neoment-room.el` (visible messages, reactions, receipts, quotes, command, key and menu, refresh on change), `neoment-rooms.el` (preview), `neoment-room-info.el` (marker, actions, key, hint), `neoment-moderation.el` (ignore/unignore write path and user reading), `neoment-auth.el` (one-time fetch on restore), `neoment.el` (menu entry).
- Tests: `test/neoment-sync-test.el`, `test/neoment-room-test.el`, `test/neoment-moderation-test.el`, `test/neoment-notifications-test.el`, `test/neoment-rooms-test.el`, `test/neoment-space-info-test.el` or the room info tests, storage round-trip in `test/neoment-foundation-test.el` (wherever the cache tests live).
- API: uses `PUT`/`GET /_matrix/client/v3/user/{userId}/account_data/m.ignored_user_list`. No new dependencies.

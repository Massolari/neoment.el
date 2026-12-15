# Proposal

## Why

Rooms whose join rule is `knock` or `knock_restricted` cannot be joined directly: the user has to knock and wait for a member to accept. neoment cannot knock today, so `neoment-join` on such a room just shows `Failed to join room <x>: ...` and the room is out of reach (issue #216). The room directory (#213) will also need to know which rooms the user has knocked on, so the knocked state has to exist in the client before that lands.

## What Changes

- New autoloaded command `neoment-knock`: asks for `Room id or alias: ` and an optional reason, opens the room when the user is already a member, otherwise sends the knock and reports the result.
- New API function `neoment-api-knock` (`POST /_matrix/client/v3/knock/{roomIdOrAlias}?via=...`, body `{"reason": ...}` only when the reason is not empty), with `via` built like `neoment-api-join`.
- `neoment-join` now offers to knock when a join fails with `M_FORBIDDEN` and the room's summary says its join rule is `knock` or `knock_restricted`. Because the join is always tried first, a `knock_restricted` room the user can join through an allowed room is joined directly, and the knock is offered only when that join is refused (join-then-knock).
- New room summary request (`GET /_matrix/client/v1/room_summary/{roomIdOrAlias}`) used only to read the join rule after a refused join. When the summary is unavailable, the original join error is shown as today.
- Sync stores the room ids from `rooms.knock` as the client's knocked set, and clears an id when that room arrives in `rooms.invite` (knock accepted), `rooms.join`, or `rooms.leave` (knock refused or withdrawn). A refused knock outside the initial sync shows a message. The knocked set is queryable (`neoment-room-knocked-p`, `neoment-knocked-room-ids`) and saved in the room cache.
- Entry points: `knock` subcommand in `neoment-subcommands` and `k` "Knock on a room" in the Rooms column of `neoment-menu`. README command table gains `neoment-knock`.
- Out of scope: a "Knocked" section in the room list (and cancelling a knock from it), and the room directory connection (`[knock]`/`[knocked]` markers, `RET` on a knock room). Those land with or after #213.

## Capabilities

### New Capabilities
<!-- none -->

### Modified Capabilities
- `room-membership`: new knock command and its results; `neoment-join` offers a knock for knock rooms (including the `knock_restricted` join-then-knock fallback).
- `matrix-sync`: `rooms.knock` is processed into the knocked set, which `rooms.invite`, `rooms.join` and `rooms.leave` clear; processing order gains `rooms.knock`.
- `session-management`: the compact room cache also holds `knocked_rooms`.
- `client-configuration`: `neoment-knock` joins the top-level commands, the `neoment-command` subcommands and the Neoment menu.

## Impact

- `neoment-http.el`: `neoment-api-knock`, `neoment-api-room-summary`.
- `neoment-client.el`: `knocked-rooms` slot on `neoment-client`, accessors `neoment-room-knocked-p`, `neoment-knocked-room-ids`, and set/clear helpers.
- `neoment-sync.el`: `rooms.knock` processing; clearing in invite/join/leave processing.
- `neoment-room.el`: `neoment-knock`, the knock prompt in `neoment-join`.
- `neoment-storage.el`: `knocked_rooms` in `cache.json` (missing key loads as empty, so old caches stay valid).
- `neoment.el`: subcommand and menu entry.
- `README.md`: command table.
- Tests in `test/neoment-actions-test.el`, `test/neoment-sync-test.el`, `test/neoment-finishing-test.el`, and the storage tests.
- No new dependencies. Servers without the stable room summary endpoint keep today's join error (no knock offer from `neoment-join`), but `neoment-knock` still works.

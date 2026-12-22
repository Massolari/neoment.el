# Proposal

## Why

#255 lets the user change a *member's* power level, but the level a room *requires* for each action (send messages, invite, kick, ban, remove others' messages, notify `@room`, change the name, topic, avatar, settings or permissions) can neither be seen nor changed in neoment (issue #262). Making a room read-only, the most common use, needs another client. The "Room settings" entry points of #255 (room info buffer, room menu `M`), its permission checks and its power-levels round trip (`GET` the content, change one key, `PUT` it back) are already in place to build on.

## What Changes

- The parsed power levels (`neoment-power-levels-from-content`) also hold `notifications` (string → level), with `room` defaulting to 50. The room cache writes them; a cached `power_levels` without `notifications` (older version) loads as unknown and is fetched again.
- A fixed list of **permissions**, each an action label and the power-levels key it edits:
  `Default level for members` (`users_default`), `Send messages` (`events["m.room.message"]` when the room has that entry, else `events_default`), `Invite users` (`invite`), `Kick users` (`kick`), `Ban users` (`ban`), `Remove others' messages` (`redact`), `Notify everyone (@room)` (`notifications.room`), `Change the name` / `topic` / `avatar` / `who can join` / `history visibility` / `guest access` / `addresses` (the `events` entry of `m.room.name`, `m.room.topic`, `m.room.avatar`, `m.room.join_rules`, `m.room.history_visibility`, `m.room.guest_access`, `m.room.canonical_alias`, shown with its effective level, else `state_default`), `Change other settings` (`state_default`) and `Change permissions` (`events["m.room.power_levels"]`).
- Levels are shown as roles: `Admin (100)`, `Moderator (50)`, `Default (<users_default>)`, else `Custom (<n>)`.
- **Room info buffer** (joined rooms): a `── Permissions ──` section between the Links and the Members, one line per permission (`Send messages: Default (0)`), each line carrying its permission. `RET` on a permission line changes it; `S` changes the permission at point directly on a permission line, and elsewhere reads the permission to change; `!` toggles read-only. Unknown power levels show `Permissions unknown` and are fetched when the buffer opens.
- New `neoment-moderation-set-required-level`: checks that the user may send `m.room.power_levels` (else `You need power level <n> to change permissions in <room>`), fetches the current content, reads the new level with `completing-read` offering `Admin (100)`, `Moderator (50)`, `Default (<d>)` and `Custom...` with the current value as default (`Custom...` reads a number, the current one as default), refuses a current or new level above the user's own, asks with `yes-or-no-p` before a change that lowers the effective level of `Change permissions` (its `events` entry, else `state_default`) or makes `users_default` newly reach it, and `PUT`s the content back with only that key changed. An unchanged choice sends nothing. On success the room's power levels update at once and the room info buffer re-renders.
- New `neoment-moderation-toggle-read-only`: when regular members can send messages, sets `Send messages` to 50 (moderators only); otherwise back to `users_default`. When `users_default` is already 50 or more, it refuses (`Members already have moderator level in <room>`). Same checks and request as above.
- Room menu `M`, *Room settings* group: `S` "Permissions" (reads the permission with `completing-read`, each candidate annotated with its current level) and `!` "Toggle read-only", both inapt when the user may not send `m.room.power_levels`. Wrappers `neoment-room-set-required-level`, `neoment-room-toggle-read-only` and their `neoment-room-info-*` counterparts.
- The member power-level prompt of #255 shares the level reader, so it gains the member's current level as its default (shared accessibility rule: the current value is the default).
- Adjacent fix: a successful member power-level change also re-renders the open room info buffer, as a required-level change does; today it updates the levels but leaves stale role labels until the next render.
- The power-levels fetch of the room buffer (`neoment-room--fetch-power-levels`) moves into `neoment-moderation.el` so the room info buffer reuses it.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `room-permissions`: power levels also hold the `notifications` levels; new rule for changing a required level (own level, current and new value, creators).
- `room-moderation`: new requirements for the permission list and labels, changing a required level (prompt, request keeping the other content, refusals, the warning for `Change permissions`, local update) and the read-only toggle; a successful member power-level change re-renders the room info buffer at once; the member power-level prompt gains its default.
- `room-info`: the layout gains the Permissions section; permission lines, `RET` on them, `S` and `!`; power levels fetched on open when unknown.
- `message-actions`: the *Room settings* group gains `S` and `!`; the regular member's menu lists them as inapt.
- `session-management`: cached power levels include `notifications`; caches without it load as unknown.

## Impact

- `neoment-client.el` (`notifications` parsing, required-level rule), `neoment-moderation.el` (permission list, labels, level reader shared with the member prompt, set-required-level, read-only toggle, power-levels fetch), `neoment-room-info.el` (section, line property, `RET`/`S`/`!`, fetch on open, point kept on the permission line), `neoment-room.el` (menu entries, wrappers, predicates, fetch moved out), `neoment-storage.el` (`notifications` in the cache).
- `README.md`: room info keys and the `M` row (also the missing comma after `D` (`neoment-room-remove-avatar`)).
- Tests: `test/neoment-moderation-test.el`, `test/neoment-space-info-test.el` (room info), `test/neoment-actions-test.el` (menu), `test/neoment-events-test.el` / storage tests for the cache, `test/neoment-room-test.el` for the moved fetch.
- Matrix API: `GET` and `PUT /rooms/<r>/state/m.room.power_levels/` (already used by #255).

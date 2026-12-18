# Proposal

## Why

neoment has no room moderation or administration (issue #255). To invite, kick or ban someone, lift a ban, change a member's power level, or rename a room, the user has to switch to another client. The client also cannot tell which of these actions the user may take: `neoment-power-levels-from-content` ignores the `invite`, `kick`, `ban` and `redact` levels, so `neoment-room-redact` only learns from the server error that the user may not redact someone else's message.

## What Changes

- New HTTP functions in `neoment-http.el`: `neoment-api-invite`, `neoment-api-kick`, `neoment-api-ban`, `neoment-api-unban` (`POST /rooms/<r>/{invite,kick,ban,unban}` with `user_id` and an optional `reason`), and `neoment-api-room-members` (`GET /rooms/<r>/members?membership=invite` and `?membership=ban`) to learn invited and banned users.
- `neoment-power-levels-from-content` also parses `invite` (default 0), `kick` (50), `ban` (50) and `redact` (50). The power-levels cache writes these keys; a cached room whose power levels lack them loads with unknown power levels, so they are fetched again on open.
- Permission rules for invite, kick, ban, unban, redacting other people's messages and changing a member's power level. A member's level is `users[<id>]`, else `users_default`, else 0, and creators of a room version 12+ room have unlimited power. Kick, ban, unban and changing someone's level need the user's level to be higher than the target's.
- New commands, each refusing up front with a message that names the level needed:
  - Invite (user id read with `completing-read` over known users), kick and ban (optional reason, confirmation that names the user and the room), unban (`completing-read` over the banned users).
  - Set power level, with the presets *Admin (100)*, *Moderator (50)*, *Default (users_default)* and *Custom*. The command re-reads the room's `m.room.power_levels` content, changes only `users`, and sends the rest back as it was. It warns before the user lowers their own level or gives someone a level equal to their own.
  - Set the room name and the room topic (`m.room.name`, `m.room.topic`).
- `M_FORBIDDEN` from these requests is shown as a clear permission message.
- Room buffer: the commands act on the sender of the message at point (or prompt with `completing-read` when there is no message or with a prefix argument). New keys `I` invite, `K` kick, `B` ban and `+` set power level, plus a *Moderation* group and a *Room settings* group in `neoment-room-menu` (`M`). Menu entries the user's power level does not allow are shown as inapt (greyed out).
- `neoment-room-redact` (`d`) refuses before asking for a reason when the user may not redact someone else's message.
- Room info buffer: each member line carries the member's user id and membership, shows a role label (`Creator`, `Admin`, `Mod`, or the custom level), and the expanded member list adds `── Invited (N) ──` and `── Banned (N) ──` sections. On a member line `k` kicks (or revokes an invite), `b` bans, `u` unbans, `P` sets the power level and `RET` offers the member's actions with `completing-read`, including opening a direct message. `I` invites, `E` renames the room and `T` changes its topic. Off a member line, the member commands prompt with `completing-read`. The info buffer re-renders after each sync that changed its room.

## Capabilities

### New Capabilities
- `room-moderation`: membership actions (invite, kick, ban, unban), changing a member's power level, renaming the room and changing its topic, with their requests, prompts, confirmations, warnings and error messages, and the tracking of invited and banned members.

### Modified Capabilities
- `room-permissions`: power levels also hold `invite`, `kick`, `ban` and `redact`; new rules for member levels and for each moderation action, creators included.
- `message-actions`: new room-mode keys `I`, `K`, `B`, `+`; *Moderation* and *Room settings* groups in the room command menu; the redact permission check.
- `room-info`: member lines with user id, role label and actions; invited and banned sections; new keys `RET`, `k`, `b`, `u`, `P`, `I`, `E`, `T`; re-render after sync.
- `session-management`: the cached power levels include `invite`, `kick`, `ban` and `redact`, and an older cache without them loads with unknown power levels.

## Impact

- Code: `neoment-http.el` (API functions), `neoment-client.el` (power-level parsing, permission predicates, invited/banned slots on `neoment-room`), `neoment-events.el` (membership tracking), `neoment-storage.el` (power-levels cache), new `neoment-moderation.el` (shared prompts, checks and actions), `neoment-room.el` (keys, menu, redact check, commands acting on the sender), `neoment-room-info.el` (member lines, sections, keys), `neoment-faces.el` (role face), `neoment.el` (require, room info refresh after sync), `README.md` (key tables).
- Tests: new ERT tests under `test/`; existing power-level parsing tests change because the parsed plist gains keys.
- No new dependencies. Out of scope: server-wide moderation (policy lists, server ACLs, reporting), creating rooms, room upgrades, room avatar, join rules, history visibility, aliases, and accepting or declining knocks.

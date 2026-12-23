# Design

## Context

See proposal.md for the motivation and specs/ for the behaviour. Existing pieces this change builds on:

- `neoment-api-capabilities` (`neoment-http.el`) already reads `GET /capabilities` and returns the parsed `capabilities` object; `m.room_versions` is an alist whose `available` keys are symbols (`10`, `org.example.v1`) and whose values are `"stable"`/`"unstable"`. `neoment-create.el` reads it for restricted rooms only, through the private `neoment-create--version-number` and `neoment-create--restricted-version`; it never prompts for a version.
- `neoment-room-room-version` holds the version parsed by `neoment-room-version-from-create-content` (`neoment-client.el`); it can be nil for rooms restored from an older cache. `neoment-moderation--fetch-room-version` fetches `m.room.create` and applies it with `neoment-events-apply-fetched-create`, but only marks the room changed for creator, type or predecessor changes, not for `:version-changed`.
- Room settings live in `neoment-moderation.el`: `neoment-moderation--ensure-joined`, `neoment-moderation--state-check` (which builds `You need power level N to ACTION in ROOM` from `neoment-room-can-send-state-p`), `neoment-moderation--allowed-p`, `neoment-moderation--prompt-later` (prompting from an HTTP callback) and `neoment-moderation--report-error` (the `M_FORBIDDEN` / `Failed to ...` wording).
- Menu predicates in `neoment-room.el` use `neoment-room--menu-allows-p` with a check function, as `neoment-room--may-pin-p` does for `m.room.pinned_events`. Thin room-buffer wrappers (`neoment-room-set-join-rule`) call `neoment-room--ensure-room-buffer` then the moderation command; room info wrappers pass `neoment--room-id`.
- `neoment-rooms-open-room-when-free` opens a room from a callback without interrupting a busy minibuffer; `neoment-create--send` already uses it for a room the client has not synced yet.

## Goals / Non-Goals

**Goals:**
- One upgrade command shared by the room menu and room info, built from the existing room-settings helpers.
- One parser of `m.room_versions`, shared by room creation, the upgrade prompt and the room info mark.

**Non-Goals:**
- `additional_creators` (room version 12) in the upgrade body; the server's defaults are used.
- An "Upgrade the room" line in the Permissions section (`neoment-moderation-permissions`); the refusal message already names the needed level.
- Offering the upgrade from the room list or `neoment-command`.
- Inviting or notifying members of the old room; the server's tombstone and the existing "follow upgrade" support cover moving them.

## Decisions

### Shared room version helpers in `neoment-client.el`
Add next to `neoment-room-version-from-create-content`:
- `neoment-room-version-number (version)`: the current `neoment-create--version-number`, moved and made public (symbol or string in, number or nil out).
- `neoment-room-versions-from-capabilities (capabilities)`: returns `(:default STRING :available ((VERSION-STRING . STABILITY-STRING) ...))`, or nil when `m.room_versions` is absent or `available` is empty. Symbol keys become strings here, once.

`neoment-create--restricted-version` is rewritten on top of these, with its tests unchanged. Alternative: keep a second private parser in the moderation code; rejected because the issue asks to reuse the creation logic and the symbol/string handling is easy to get subtly different.

### Version candidates as a label alist
`neoment-moderation--upgrade-version-choices (versions current)` returns `((LABEL . VERSION) ...)` ordered as the spec says (default first, then by number descending, non-numeric by name), labels built as `V`, then ` (default)`, ` (unstable)`, ` (current)`. The prompt uses `completing-read` with `require-match` and the default's label as default, mirroring `neoment-moderation--read-join-rule`. A pure function keeps the ordering testable without a minibuffer. Alternative: completion annotations; rejected because annotations do not show in every completion UI and the label must also disambiguate on plain `completing-read`.

### One "upgrade offered" predicate
`neoment-moderation--may-upgrade-p (room)` in `neoment-moderation.el` returns non-nil when ROOM has no tombstone and `(neoment-room-can-send-state-p room "m.room.tombstone")`, so unknown power levels allow it. It is the single source of the condition: `neoment-room--may-upgrade-p` (menu) wraps it through `neoment-room--menu-allows-p`, and the room info renderer calls it to decide whether the `Room version:` line ends with ` [^] upgrade`. The command keeps its own ordered checks (joined, tombstone, `neoment-moderation--state-check`), because it must say *why* it refuses; the predicate only answers whether to offer. Alternative: room info always shows the hint and lets `^` refuse; rejected because issue #303 asks to offer the upgrade only when the user can send `m.room.tombstone`, and a hint for an action that will be refused misleads.

The `^` key stays bound in `neoment-room-info-mode-map` whatever the predicate says, so pressing it without the hint gives the command's refusal message rather than `^ is undefined`.

### Command flow in `neoment-moderation-upgrade-room (room-id)`
1. `neoment-moderation--ensure-joined`; refuse a tombstoned room (`This room has already been upgraded`); `neoment-moderation--allowed-p` on `(neoment-moderation--state-check room "m.room.tombstone" "upgrade the room")`.
2. `neoment-api-capabilities`; record the parsed versions in the session cache (below); on error `Failed to upgrade the room: ...`; on no versions the spec's message.
3. In `neoment-moderation--prompt-later`: read the version, then `yes-or-no-p` (keyboard only, with the full explanation as the spec words it).
4. `neoment-api-upgrade-room`; on success message and `neoment-rooms-open-room-when-free` with `is-space` from `neoment-room-is-space` of the old room and the old room's display name as NAME (for the busy-minibuffer message); on error `neoment-moderation--report-error err "upgrade the room" nil room-id`.

The command always fetches capabilities fresh rather than relying on the cache, so a long session sees the server's current default.

### `neoment-api-upgrade-room (room-id new-version callback)` in `neoment-http.el`
`POST (neoment-api-room-path room-id "upgrade")` with data `((new_version . V))`; CALLBACK receives `(:ok REPLACEMENT-ROOM-ID)` or `(:error ERR)`, like `neoment-api-create-room`. Tests assert the URL and the JSON body.

### Session cache of room versions for room info
`neoment-moderation--room-versions` holds the last parsed versions (or nil when not yet read), set by every successful capabilities read made by the upgrade command or by room info. It is reset from `neoment-client-reset-hook`, which runs on login and logout, so another account or homeserver never sees stale versions. Room info renders the `(unstable)` mark from it and, on open, reads capabilities only while it is nil, then refreshes the open room info buffers. Alternative: read capabilities on every open; rejected as one extra request per open for data that rarely changes.

### Room version fetch on room info open
On open, when `neoment-room-room-version` is nil, call `neoment-moderation--fetch-room-version` with a callback that calls `neoment-room-info-refresh room-id`. The existing function is reused unchanged; the explicit refresh avoids depending on `neoment-client-mark-room-changed`, which it skips for a version-only change.

### Keys
`^` (mnemonic "up") is free in `neoment-room-menu` (`U` is "Upload clipboard image") and in `neoment-room-info-mode-map`, so the same key works in both. `neoment-room--may-upgrade-p` is inapt when `neoment-moderation--may-upgrade-p` is nil (tombstoned, or `m.room.tombstone` not allowed). No direct key is added to `neoment-room-mode-map`, as for the other room settings.

The issue says "the room section of `neoment-menu`"; the global `neoment-menu` has no room-specific section, so the entry goes in the *Room settings* group of `neoment-room-menu`, next to the other room settings.

## Risks / Trade-offs

- [Unknown power levels allow the action, so the menu entry and the room info hint may be active and the server then refuses] → the `M_FORBIDDEN` wording reports it, as for other settings.
- [The replacement room may not be synced when it opens] → same situation as room creation, which already opens a not-yet-synced room through `neoment-rooms-open-room-when-free`.
- [Moving `neoment-create--version-number` could change room creation] → no test names it directly; the existing `neoment-create-restricted-version` and `neoment-create-run-*-version` tests guard the behaviour.
- [The room info hint is computed at render time, so a power level or tombstone change shows only after the buffer re-renders] → room info already re-renders when the room is marked changed; `^` re-checks in the command anyway.
- [The cached versions can go stale in a long session] → only the room info mark uses the cache; the upgrade command reads fresh capabilities and refreshes the cache.

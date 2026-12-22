# Design

## Context

See proposal.md (Why). Pieces this change reuses, all from #255 and its follow-ups:

- `neoment-client.el`: `neoment-power-levels-from-content` (plist `:users :users-default :events :events-default :state-default :invite :kick :ban :redact`), `neoment--power-level`, `neoment--power-level-map`, `neoment--levels-member-level` (returns `creator` for creators), `neoment--level<`, `neoment--levels-event-level`, `neoment--levels-state-level`, `neoment-room-can-send-state-p`, and `neoment-room-can-set-level-p` (the model for the new rule).
- `neoment-moderation.el`: `--ensure-joined`, `--allowed-p`, `--report-error`, `--prompt-later`; `neoment-moderation-set-power-level` / `--apply-level`, which already `GET` the power-levels content, check against it, change one key with `--content-with-level`, `PUT` it, set `neoment-room-power-levels` from the new content and `neoment-client-mark-room-changed`; `--read-level`, the preset reader (`Admin (100)`, `Moderator (50)`, `Default (d)`, `Custom...`).
- `neoment-room-info.el`: the render function (lines with text properties: `neoment-member`, `neoment-address`), point restoration in `neoment-room-info-render-buffer` (`--line-member` / `--line-address` then `--goto-*`), `RET` dispatch in `neoment-room-info-member-actions`, fetches on open in `neoment-room-info-open`, `neoment-room-info-refresh` (called from moderation via `fboundp`).
- `neoment-room.el`: `neoment-room--fetch-power-levels` (GET, `404` → `(plist-put (neoment-power-levels-from-content nil) :state-default 0)`, only while still unknown, then `neoment-room-refresh`), the *Room settings* group of `neoment-room-menu` with `:inapt-if-not` predicates over `neoment-room--menu-allows-p`.
- `neoment-storage.el`: `--power-levels-to-json` writes every key; the loader treats a `power_levels` without `redact` as unknown (the marker pattern for an older cache).

Matrix auth rules for `m.room.power_levels`: the sender needs the event's own level; for every changed top-level level (`users_default`, `events_default`, `state_default`, `ban`, `redact`, `kick`, `invite`) and every changed/removed `events` or `notifications` entry, both the old and the new value must be at most the sender's level. Creators (v12+) are unlimited.

## Goals / Non-Goals

**Goals:**
- See every required level in the room info buffer and change it from point, keyboard only, with `completing-read` and the current value as the default.
- One-step read-only toggle.
- Refuse up front what the server would refuse, with a clear message; warn before lowering the permissions level.
- Reuse the #255 round trip and level reader instead of a parallel implementation.

**Non-Goals:**
- Editing arbitrary `events` entries (stickers, reactions, widgets, server ACL, tombstone, encryption…) or arbitrary `notifications` keys. Only the listed permissions. A generic "other event type" editor can follow.
- A separate permissions buffer: the room info buffer already re-renders on sync and on changes, and the issue's shared requirements ask that values be shown there.
- Collapsing the Permissions section (it is ~16 lines; Members stays the only collapsible section).
- Changing the member role labels (`Admin`/`Mod`/`Level n`) of the members list.

## Decisions

**Notifications in the plist.** `neoment-power-levels-from-content` adds `:notifications`, an alist via `neoment--power-level-map` with `"room"` forced to its default 50 when missing or invalid (so callers never need a default, as with `:kick`). A helper `neoment--levels-notification-level (levels key)` reads it. Alternative: a flat `:notifications-room` — rejected, the issue asks to parse `notifications`, and other keys may come.

**Permission descriptors.** A `defconst neoment-moderation-permissions`, a list of plists in display order:
`(:label "Kick users" :key (top kick))`, `(:label "Notify everyone (@room)" :key (notifications room))`, `(:label "Change the topic" :key (event "m.room.topic"))`, `(:label "Send messages" :key messages)`, `(:label "Default level for members" :key (top users_default))`, etc.
Three functions work on a descriptor:
- `neoment-moderation--permission-level (permission levels)` — current effective level from the *parsed* plist (for display, annotations and read-only state): `top` keys read the plist key (defaults 0 for `users_default`/`events_default`, else the parsed defaults), `event` uses `neoment--levels-state-level`, `notifications` the helper, `messages` `neoment--levels-event-level` on `m.room.message`.
- `neoment-moderation--permission-target (permission content)` — resolves `messages` against the fetched raw content to `(event "m.room.message")` when `events` has that entry, else `(top events_default)`.
- `neoment-moderation--content-with-permission (content target level)` — copy of CONTENT with only that key set, keeping key order (same technique as `--content-with-level`: `copy-alist` of the top level and of the nested `events`/`notifications` object, `setcdr` when present, `append` at the end when absent).
The current level for the checks is computed from the fetched content (parsed with `neoment-power-levels-from-content`), not the cached one, as `--apply-level` does.

**Level labels.** `neoment-moderation-level-label (level users-default)`: 100 → `Admin (100)`, 50 → `Moderator (50)`, `= (or users-default 0)` → `Default (n)`, else `Custom (n)`. Admin/Moderator are checked first, so a room with `users_default` 50 shows `Moderator (50)`.

**Shared level reader.** `--read-level` is generalised to `(prompt current default)`: same presets, DEF is the preset label whose level equals CURRENT, else `Custom...`; `Custom...` calls `read-number` with CURRENT as default. The member prompt keeps its exact prompt string (`Power level for <member> (now <n>): `, no `format-prompt`, so existing tests of the prompt text hold) and its `Power level: ` custom prompt; the required-level prompt uses `format-prompt "Required level for <label>" <def label>` and `Level: `. The function takes the custom prompt as an argument too. Alternative: a second reader — rejected, it would be a copy.

**Member change refreshes room info.** `--apply-level`'s success branch, after setting `neoment-room-power-levels` and `neoment-client-mark-room-changed`, calls `neoment-room-info-refresh` (when `fboundp`), as step 5 of the required-level flow does, so the members' role labels update at once. Folded in here because this change already touches `--apply-level` (shared reader) and adds the same refresh for required levels.

**Required-level rule.** New `neoment-room-can-set-required-level-p (room current new &optional levels)` in `neoment-client.el`, beside `neoment-room-can-set-level-p`: unknown levels → t; own below `neoment--levels-state-level levels "m.room.power_levels"` → `You need power level N to change permissions in ROOM`; own `creator` → t; CURRENT above own → `You cannot change a level above your own (N)`; NEW (non-nil) above own → `You cannot set a level above your own (N)`. With CURRENT/NEW nil the checks are skipped (used for the menu predicate and the up-front check). Using the *effective* current value (default when the key is absent) is slightly stricter than the server for keys absent from the content; accepted for a simpler, predictable rule.

**Command flow** (`neoment-moderation-set-required-level (room-id &optional permission)`), mirroring `set-power-level`:
1. `--ensure-joined`; `--allowed-p (neoment-room-can-set-required-level-p room nil nil)`.
2. PERMISSION nil → `completing-read "Change permission: "` over the labels in list order (`display-sort-function identity`), `annotation-function` showing `  <level label>` from the cached levels, `require-match` t.
3. `GET` the content (`404` → `<room> has no power levels to change`; other errors → `--report-error` with `change permissions`), then `--prompt-later`.
4. Resolve target, compute current; check current (`can-set-required-level-p room current nil levels`), read the level, unchanged → `<label> already needs <level label>`; check new; build the new content and compare old and new, both parsed with `neoment-power-levels-from-content`, in `--permissions-warning`: when the new `users_default` (or 0) reaches the new effective `m.room.power_levels` level (`neoment--levels-state-level`) and the old one did not → `yes-or-no-p "Let every member change every permission in <room>? "`; else when the effective level drops → `yes-or-no-p "Let members at level <new> change every permission in <room>? "`. Deciding on the effective level also covers lowering `state_default` when the content has no `events["m.room.power_levels"]` entry.
5. `neoment-api-send-state` with the new content; on success set `neoment-room-power-levels` from it, `neoment-client-mark-room-changed`, `neoment-room-info-refresh` (when `fboundp`), message `<label> now needs <level label> in <room>`.
Steps 3–5 are a function `--change-required-level (room-id permission choose)` where CHOOSE is a function `(current users-default) → level or nil`; the interactive command passes the reader, read-only passes a constant chooser. This keeps one request/check/send path.

**Read-only.** `neoment-moderation-toggle-read-only (room-id)` uses the `messages` descriptor; CHOOSE returns `users_default` (or 0) when current > it; else 50, unless `users_default` is already ≥ 50, where 50 would restrict nobody: it shows `Members already have moderator level in <room>` and returns nil (nothing sent); success messages per spec instead of the generic one (a `:done` function argument). No confirmation: the change is undone with the same key. Why 50 and not "one above the default": the issue asks for "a moderator action (`events_default: 50`)".

**Warning wording.** The permissions-level warning is asked for creators too (unlike the irreversible member warnings): the risk is other members gaining control, not losing one's own.

**Room info section.** Rendered after the Links lines, before the members header, for joined rooms: title `── Permissions ──` in `neoment-section-title`, hint in `neoment-comment`, then each line `"<label>: <level label>"` propertized with `neoment-permission` = the descriptor's label (a string, stable and comparable with `equal`). Unknown levels → `Permissions unknown`. `neoment-room-info--line-permission` and `--goto-permission` follow the address helpers; `render-buffer` restores member, then address, then permission, then line number. `RET`: `neoment-room-info-member-actions` gains a permission branch before the "No member" message. Keys: `S` → `neoment-room-info-set-required-level` (permission at point or nil), `!` → `neoment-room-info-toggle-read-only`. Both free in `neoment-room-info-mode-map` and its parent `special-mode-map`; also not bound in `neoment-room-mode-map` or the room menu.

**Power-levels fetch.** `neoment-room--fetch-power-levels`' power-levels half moves to `neoment-moderation-fetch-power-levels (room-id &optional callback)` (same semantics, then `neoment-room-info-refresh` when `fboundp` and CALLBACK); `neoment-room--fetch-power-levels` calls it with a callback doing `neoment-room-refresh`. `neoment-room-info-open` calls it when `neoment-room-power-levels` is nil. Room info cannot call into `neoment-room.el` (that file requires moderation and room info would create a cycle), hence moderation.

**Room menu.** In *Room settings* before `#`: `("S" "Permissions" neoment-room-set-required-level :inapt-if-not neoment-room--may-set-required-level-p)` and `("!" "Toggle read-only" neoment-room-toggle-read-only :inapt-if-not neoment-room--may-set-required-level-p)`. The predicate is `(neoment-room-can-set-required-level-p room nil nil)` via `--menu-allows-p`. `S` and `!` are unused in the menu and in `neoment-room-mode-map`; not bound in the room keymap, so `neoment-room-menu-covers-room-keys` is unaffected. The room wrapper `neoment-room-set-required-level` always reads the permission.

**Cache.** `--power-levels-to-json` writes `notifications` (always non-empty: `room` present). The loader additionally requires `(assq 'notifications levels)`, so older caches load as unknown and get fetched (room buffer and now room info).

## Risks / Trade-offs

- [Stale cached levels in the display] → Every change re-fetches the content first; display updates on sync and right after a successful change.
- [Effective-current check stricter than the server for absent keys] → Only refuses edge cases (e.g. adding an `events` entry for a type whose fallback is above the user); the message says why.
- [Read-only via `events_default` also restricts reactions/stickers etc.] → Matches the issue and Element; when the room has an explicit `m.room.message` entry, that entry is edited instead so the toggle takes effect.
- [Older caches refetch power levels once] → One request per room on first open after upgrade; same as the `redact` migration.
- [Member change re-renders room info] → One extra render of an open room info buffer per successful change; none when no buffer is open.
- [Member prompt gains a default] → Behaviour change limited to `RET` at an empty prompt choosing the current level, which then reports "already has power level"; covered by a new scenario.

## Migration Plan

None beyond the cache marker: caches without `notifications` load as unknown power levels and are fetched on demand.

## Open Questions

- Key choice `S` / `!` (room info and room menu) is a proposal; any free keys work without changing the design.

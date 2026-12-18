# Design

## Context

See proposal.md for the motivation. Current state that shapes the approach:

- `neoment-room` (struct in `neoment-client.el`) keeps `members` (a hash of joined user ids only), `power-levels` (the parsed plist from `neoment-power-levels-from-content`, not the raw content) and `creators` (from `neoment-creators-from-create-event`). The `m.room.member` branch of the state handler in `neoment-events.el` adds on `join` and removes on `leave`/`ban`; invites and bans are not recorded anywhere.
- Permission checks go through `neoment--room-level-allows-p`, used by `neoment-room-can-send-p` and `neoment-room-can-send-state-p`. Unknown power levels allow everything; creators are allowed everything.
- `neoment-storage--power-levels-to-json` writes five keys; loading treats power levels without `state_default` as unknown (refetched on open by `neoment-room--fetch-power-levels`).
- `neoment-room.el` requires `neoment-rooms` but not `neoment-room-info`, which it loads lazily in `neoment-room-show-info`. `neoment-room-info.el` does not require `neoment-room`. The room info buffer is only re-rendered by its own commands and by `neoment-rooms` state refresh (`neoment-room-info-refresh`); `neoment--after-sync` in `neoment.el` refreshes room buffers only.
- Key availability (checked against the keymaps and `special-mode-map`):
  - `neoment-room-mode-map` uses `RET r e t n p a A d w R m V W TAB P L o s u U z O i N f F l q g ? M`. `I`, `K`, `B`, `+`, `X`, `E`, `T` are unbound there and in `special-mode-map`.
  - `neoment-room-info-mode-map` uses `TAB a l d o z q g f F ?`. `RET`, `k`, `b`, `u`, `P`, `I`, `E`, `T` are unbound there and in `special-mode-map`.
  - `neoment-room-menu` uses the room keys plus `M` (player menu). `X`, `E`, `T` are free in it.
- `test/neoment-actions-test.el` checks that every key bound directly in `neoment-room-mode-map` has a menu entry under the same key (`neoment-room-menu-covers-room-keys`) and lists the expected bindings; `test/neoment-finishing-test.el` checks that backquoted `neoment-` symbols in `README.md` exist.

## Goals / Non-Goals

**Goals:**
- One implementation of each action (checks, prompts, request, messages), reached from the room buffer, the room info buffer and the menu.
- Every action usable from point and through `completing-read`; no mouse-only path.
- Never send a power-levels content that drops keys the client does not model.

**Non-Goals:**
- Persisting invited/banned users in `cache.json` (they are fetched when needed).
- A transient menu for the room info buffer (its keys are listed in a hint line and in `describe-mode`).
- Knock approval, room avatar, join rules, history visibility, aliases, server ACLs, policy lists, reporting.

## Decisions

### A new `neoment-moderation.el` holds the shared logic
Core functions take an explicit room id and user id: `neoment-moderation-invite`, `neoment-moderation-kick`, `neoment-moderation-ban`, `neoment-moderation-unban`, `neoment-moderation-set-power-level`, `neoment-moderation-set-name`, `neoment-moderation-set-topic`. Each does the permission check, the prompts (confirmation, reason, preset, warnings), the request, the success message and the error report. Helpers: `neoment-moderation--member-label` (`Name (@id)`), `neoment-moderation--read-member` (completing-read over members, user id as the candidate with the display name as annotation via `annotation-function`), `neoment-moderation--read-user` (invite candidates: members of every joined room plus users in the client display-name table, minus the room's joined members), `neoment-moderation--report-error` (`M_FORBIDDEN` vs other), `neoment-moderation--ensure-joined`, and `neoment-moderation-fetch-members`.
It requires only `neoment-client`, `neoment-http` and `neoment-notify`, so both `neoment-room.el` and `neoment-room-info.el` can require it without a cycle.
*Alternative*: put everything in `neoment-room.el` (already 2700+ lines, and `neoment-room-info` would then have to require it, pulling in the whole timeline code).

### Thin entry-point commands per buffer
- Room buffer (`neoment-room.el`): `neoment-room-invite` (`I`), `neoment-room-kick` (`K`), `neoment-room-ban` (`B`), `neoment-room-set-power-level` (`+`), `neoment-room-unban`, `neoment-room-set-name`, `neoment-room-set-topic`. A shared `neoment-room--moderation-target` returns the sender of `neoment-room-message-at-point` (silent), or reads a member when there is none or with `current-prefix-arg`. They call `neoment-room--ensure-room-buffer` first (so previews are refused).
- Room info buffer (`neoment-room-info.el`): `neoment-room-info-member-actions` (`RET`), `neoment-room-info-kick` (`k`), `neoment-room-info-ban` (`b`), `neoment-room-info-unban` (`u`), `neoment-room-info-set-power-level` (`P`), `neoment-room-info-invite` (`I`), `neoment-room-info-set-name` (`E`), `neoment-room-info-set-topic` (`T`). The target comes from the `neoment-member` text property (user id) and `neoment-membership` (`join`/`invite`/`ban`) put on each member line by `neoment-room-info-render`; off a line they read a member.
- Keys `K`/`B` in the room buffer mirror `k`/`b` in the info buffer; `+` is used for the power level in the room buffer because `P` there loads history. `X` (unban), `E` (name), `T` (topic) are menu-only in the room buffer, to keep the main keymap for frequent actions.
- *Alternative considered*: a single `completing-read` "moderate" command. Rejected as the only path because the issue asks for direct keys; `RET` in the info buffer provides that style as well.

### Menu groups with inapt entries
`neoment-room-menu` gains a `"Moderation"` group (`I`, `K`, `B`, `+`, `X`) and a `"Room settings"` group (`E`, `T`), placed in the second row next to `"Room"`. Entries use `:inapt-if-not` with predicates such as `neoment-room--may-kick-p` that apply the user-level half of the rules (no target), evaluated in the room buffer. `:inapt-if-not` exists in the transient bundled with Emacs 29.1 (0.4.x), the package minimum. The commands still check fully when run by key, so a direct key press gets the explanatory message.

### Permission functions in `neoment-client.el`
Next to the existing rules:
- `neoment-power-levels-from-content` adds `:invite`, `:kick`, `:ban`, `:redact`, with the defaults applied at parse time (0/50/50/50), so every caller sees concrete numbers.
- `neoment-room-member-level (room user-id)` returns the level, or the symbol `creator` for a recorded creator; `neoment--level-compare` treats `creator` as above any number. `neoment-room-user-level` is the user's own level.
- `neoment-room-can-invite-p`, `neoment-room-can-kick-p (room target)`, `neoment-room-can-ban-p (room target)`, `neoment-room-can-unban-p (room target)`, `neoment-room-can-redact-p (room sender)`, `neoment-room-can-set-level-p (room target level)`. With a nil target they check only the user's own level (used by the menu). Each returns t or a refusal string (`You need power level 50 to kick in Dev`, ...), so the commands show the reason without duplicating the rule. Unknown power levels return t.
- `neoment--room-level-allows-p` is kept as is for send checks.

### Set power level reads the live content
`neoment-moderation-set-power-level` first fetches `GET /rooms/<r>/state/m.room.power_levels/` (raw alist from `neoment-json-decode`), parses it with `neoment-power-levels-from-content` for the checks (so they use current data, not a possibly stale cache), changes only the `users` entry (with `setf (alist-get ...)` on a copy, keys as symbols; removal when the level equals `users_default`), and sends the alist with `neoment-api-send-state`. On success it also stores the new parsed levels on the room so labels and checks update before the sync echo.
*Alternative*: keep the raw content on the room struct from sync. Rejected: it adds cache and struct churn for one command, and a fetched copy is fresher. A `404` is refused rather than sending a fresh content, which would demote the creator in older room versions.

### Membership tracking
`neoment-room` gains `invited` and `banned` slots (hash tables, `equal` test), not written by `neoment-storage`. The `m.room.member` branch in `neoment-events-handle` (non-history events) moves the target between `members`, `invited` and `banned`. New `neoment-api-room-members (room-id memberships callback)` sends one `GET /rooms/<r>/members?membership=<m>` per membership and calls back once, with the events of all answers or the first error. `neoment-moderation-fetch-members` asks for `("invite" "ban")` only, so large rooms do not download every joined member, and leaves `members` alone (`joined_members` keeps it). It replaces `invited`/`banned` from the answers and stores display names like `neoment-room--fetch-members` does (timestamp 0, not overriding newer live names). A `membership-times` slot records, for each user, when a live member event last changed their membership (local `neoment--now-ms`, set by `neoment-room-note-live-membership`); the fetch skips, both when clearing and when filling, users changed at or after it started, so an older snapshot never undoes a live ban, kick or invite. Kick and ban refuse a target whose membership is `ban` (in `neoment-room-can-kick-p` / `-can-ban-p`), since a kick would lift the ban. Accessors: `neoment-room-invited-list`, `neoment-room-banned-list`.

### Prompts after a request
The unban prompt (after the members fetch) and the power level prompts (after the power levels `GET`) run from the command loop through `neoment-moderation--prompt-later`, which defers with `neoment--defer` and wraps the prompt in `condition-case`: `quit` cancels silently, other errors are shown. This follows `neoment-room--knock-prompt`; prompting inside a process callback is unreliable and `C-g` there would escape the callback.

### API functions
`neoment-api-invite`, `neoment-api-kick`, `neoment-api-ban`, `neoment-api-unban` share `neoment-api--membership (room-id action user-id reason callback)`: `POST (neoment-api-room-path room-id action)` with `user_id` and `reason` only when non-empty. Name and topic use the existing `neoment-api-send-state` with state key `""`.

### Room info re-render
`neoment--after-sync` calls `neoment-room-info-refresh` for each changed room. Re-rendering keeps point on the same member line, or else on the same line number counted without the avatar image line: the image is inserted after rendering (with the `neoment-avatar-image` property), so counting it would move point down one line on every refresh. `neoment-room-info-open` calls `neoment-moderation-fetch-members` for joined rooms and refreshes when it returns. Role labels use a new face `neoment-room-info-role` (inherits `font-lock-keyword-face`) in `neoment-faces.el`.

### Redact pre-check
`neoment-room-redact` calls `neoment-room-can-redact-p` with the message's sender before `read-string`, showing the refusal with `neoment-notify--error`.

## Risks / Trade-offs

- [`neoment-json-decode` turns `[]` and `null` into nil, which encodes back as `{}`] → `m.room.power_levels` has no array fields in the spec, so the round trip is safe for it; a test covers a content with nested objects. Note it in the docstring.
- [Changing the plist shape breaks `equal` assertions in existing power-level tests] → update those tests in the same task as the parser change.
- [Old caches load power levels as unknown, so menus show everything enabled until the room is opened] → opening a room already fetches them; unknown levels fall back to the server's verdict with `M_FORBIDDEN` handled.
- [Inapt predicates evaluated in the wrong buffer would grey out wrongly] → the predicates read `neoment--room-id` of the buffer the menu was opened from; a test calls the predicates directly in a room buffer.
- [Re-rendering the info buffer on every sync of its room] → render is cheap text; avatar image is cached by `neoment-media-image-file`.
- [Invited/banned lists are empty after a restart until fetched] → fetched on info open and before the unban prompt.

## Migration Plan

No migration step: caches without `redact` in `power_levels` load as unknown and are refetched on open. Rollback is reverting the change; the extra cached keys are ignored by the older parser.

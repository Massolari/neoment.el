# Design

## Context

#255, #258 and #259 put the room settings in `neoment-moderation.el`. The pieces this change reuses:

- `neoment-moderation--ensure-joined`, `neoment-moderation--allowed-p` and `neoment-moderation--state-check` (power level vs `events[type]`, else `state_default`, through `neoment-room-can-send-state-p`, which reads the plist of `neoment-power-levels-from-content`); `neoment-moderation--report-error` (`M_FORBIDDEN` → `Not allowed to ... in <room>: ...`, else `Failed to ...: ...`); `neoment-moderation--prompt-later`.
- The history visibility setting (#259), which has exactly the shape guest access needs: a string slot on `neoment-room` (nil = unknown), set by `neoment-events-handle` through `neoment-events--set-room-state`; `neoment-moderation--fetch-history-visibility` (GET, 404 = default, records only while still unknown, re-renders the room info); `neoment-moderation--history-visibility-table` (completion table keeping the order); `neoment-moderation--read-history-visibility` (`completing-read` with `format-prompt`, unchanged message, `neoment-api-send-state`, local update, `neoment-client-mark-room-changed`, `neoment-room-info-refresh` when `fboundp`); and the command `neoment-moderation-set-history-visibility` (check, then prompt or fetch-then-prompt).
- The join rules (#258): `neoment-room-join-rules` and `neoment-join-rules-access-label`, used for the `Access:` line (the prompt uses a shorter label of the same wording).
- Entry points: `neoment-room-info-mode-map` with thin `neoment-room-info-*` wrappers on `neoment--room-id`; the *Room settings* group of `neoment-room-menu` with `:inapt-if-not` predicates built on `neoment-room--menu-allows-p`; wrappers in `neoment-room.el` calling `neoment-room--ensure-room-buffer`.
- Cache (`neoment-storage--room-to-json` / `--room-from-json`, one explicit key per slot) and the room-list state refresh (`neoment-rooms--refreshed-state-types`, `neoment-rooms--state-snapshot`).

Incremental syncs only send changed state, so rooms joined before this change and rooms restored from an older cache will not learn their guest access from sync; hence the fetch on demand, as for the history visibility.

## Goals / Non-Goals

**Goals:**
- See the guest access in the room info buffer and change it from point (`G` there, `M G` in the room menu), keyboard only, with `completing-read` and the current value as default.
- Say up front when the power level is too low; explain in the prompt that guests can join without an invite only while the room is public.
- Share the "state value from a fixed list" code with the history visibility rather than copying it a second time.

**Non-Goals:**
- Prompting about guest access when a room is made public by the join rule command (#258 left "the guest access check" here). The `Guests:` line next to `Access:` and the prompt's explanation already show the interplay; an extra question after every change to `public` would be noise, and Matrix guests are rare (many servers disable guest registration). Can be a follow-up if wanted.
- Setting guest access at room creation, for invites, previews or from the space buffer.
- A timeline message for `m.room.guest_access` events (silent, like join rules and history visibility).
- Changing the room directory's `Guest access:` line, which shows the directory's `guest_can_join` for rooms the user may not be in.

## Decisions

**State slot.** A new `guest-access` slot on `neoment-room` after `history-visibility`: nil means unknown, otherwise the string. `neoment-events-handle` gets an `"m.room.guest_access"` case through `neoment-events--set-room-state` computing `(or (neoment-events--non-empty-string (and (consp content) (alist-get 'guest_access content))) "forbidden")`, so history pages and non-empty state keys are ignored and no message is added. `forbidden` for a missing value follows the spec ("if not present, behave as forbidden"). Other strings are kept and shown raw (forward compatible), as for the history visibility. Alternative: a boolean — rejected, it loses unknown values and differs from the sibling settings.

**Labels.** `neoment-moderation-guest-access-choices`, an alist `(("can_join" . "Allowed") ("forbidden" . "Forbidden"))`, and `neoment-moderation-guest-access-label (value)`: label, raw value for others, `Unknown` for nil. The issue's example is `Guests: Allowed`. The room info buffer uses the label function, so the line and the prompt agree.

**Shared choice helpers (refactor of #259's code).** The history visibility functions are generalised over a setting plist and both settings use them, rather than copying ~90 lines:

```
(:type "m.room.guest_access" :key guest_access :default "forbidden"
 :choices neoment-moderation-guest-access-choices
 :get neoment-room-guest-access :set <setter function>
 :action "change guest access" :read-action "read guest access"
 :subject "Guest access" :prompt <function of the room returning the question>)
```

- `neoment-moderation--fetch-state-choice (room-id setting callback)` — the current `--fetch-history-visibility` with type, key, default, getter and setter taken from SETTING.
- `neoment-moderation--choice-table (choices)` — the current `--history-visibility-table`.
- `neoment-moderation--read-state-choice (room-id setting)` — the current `--read-history-visibility`; messages `<subject> unchanged: <label>` / `<subject> changed: <label>`.
- `neoment-moderation--set-state-choice (room-id setting)` — the body of the current command (ensure joined, state check, prompt or fetch-then-prompt, fetch error via `report-error` with `:read-action`).

`neoment-moderation-set-history-visibility` and `neoment-moderation--fetch-history-visibility` stay as named functions (the room info and tests call them) and become one-liners over a `neoment-moderation--history-visibility-setting` constant; their messages and prompt keep the exact current strings (`History visibility unchanged: …`, `Failed to read the history visibility: …`), which the existing tests check, so the refactor is verified by the unchanged history visibility tests. The setter is a lambda in the plist because `setf` on a slot accessor cannot be passed by name. Alternative: copy the history functions — rejected, it would be the third copy of the same flow (counting the avatar's local update) and the next simple setting would make a fourth. Alternative: also move name/topic or join rules onto it — rejected, they read free text or have extra steps (spaces, version, publish offer).

**Prompt.** `format-prompt` with the question built from the room: `Guests can join without an invite only while the room is public (now: <access>). Guest access` when `neoment-room-join-rules` is known, `<access>` being `neoment-moderation--join-rule-short-label` (`Public`, `Invite only`, `Ask to join`, `Space members`, `Space members or ask to join`, any other rule as it is: the `Access:` wording without parentheses or the list of allowed spaces, so the question stays short and on one line), else `Guests can join without an invite only while the room is public. Guest access`. The explanation is in the prompt itself, as the issue asks, so it is visible and read by screen readers without extra keys, and `(default …)` attaches to the question. The command does not fetch unknown join rules: opening the room info already does, and the generic wording is still correct. Collection: the two labels in order (`display-sort-function`/`cycle-sort-function` `identity`), `require-match` t, DEF the current label (nil when the value is neither, so no default shows).

**Toggle naming.** The issue names the command `neoment-room-toggle-guest-access` and says "switch between can_join and forbidden"; the shared requirements say prompts use `completing-read` with the current value as default. Both hold: the commands keep the issue's `toggle` names for the user-facing wrappers (`neoment-room-toggle-guest-access`, `neoment-room-info-toggle-guest-access`), and they read the choice of the two values with the current one as default, so `G` then picking the other label (`TAB`/`M-n`/typing `a` or `f`) switches. The moderation function is `neoment-moderation-set-guest-access`, like its siblings. Alternative: flip immediately with a `y-or-n-p` confirmation — rejected, it breaks the shared prompt rule and differs from `H`.

**Success.** `neoment-api-send-state` with `((guest_access . VALUE))`, state key `""`. On success: set the slot, `neoment-client-mark-room-changed`, `neoment-room-info-refresh` when `fboundp`, `Guest access changed: <label>`. Errors: `neoment-moderation--report-error` with `change guest access`, giving `Not allowed to change guest access in Dev: …`.

**Room info.** After the `History:` line, joined rooms only: `Guests: <label>` plus ` [G] change` in `neoment-comment`. `neoment-room-info-open` calls `neoment-moderation--fetch-guest-access` with `ignore` when the slot is nil, next to the history visibility fetch; the helper re-renders on record, errors are silent. `G` in `neoment-room-info-mode-map` → `neoment-room-info-toggle-guest-access`. `G` is free there (its parent `special-mode-map` binds only `g`), in `neoment-room-mode-map` and in the room menu.

**Room menu.** `("G" "Set guest access" neoment-room-toggle-guest-access :inapt-if-not neoment-room--may-set-guest-access-p)` at the end of *Room settings*; the predicate is `neoment-room-can-send-state-p` on `m.room.guest_access` through `neoment-room--menu-allows-p`. Not bound in the room keymap (like `E`/`T`/`J`/`H`), so `neoment-room-menu-covers-room-keys` is unaffected.

**Cache.** `guest_access` string or `:null` in `neoment-storage--room-to-json`; on load a string becomes the slot, anything else nil, so older caches fetch on first room info open.

**State refresh.** Add `"m.room.guest_access"` to `neoment-rooms--refreshed-state-types` and the slot to `neoment-rooms--state-snapshot`.

**Spec housekeeping.** Two touched requirements had drifted from the code after #258: the `Compact joined room fields` list lacked `join_rules` and `room_version` (the code writes them and `test/neoment-events-test.el` expects them), and `Refresh room state` said "applying only" a list without `join_rules`. The deltas that add guest access also list those keys.

## Risks / Trade-offs

- [Refactor changes history visibility behaviour] → The helpers keep the exact strings; the existing history visibility tests run unchanged and must pass.
- [Users expect guests to get in after `Allowed` in an invite-only room] → The prompt names the current access and says guests can join without an invite only while the room is public.
- [Value unknown for long-joined rooms] → Fetched on room info open and before the prompt, then cached.
- [Local update racing a sync event] → The callback sets only the value the server accepted; a later sync event overwrites it, as for the history visibility.
- [Server has guest access disabled] → The setting is still a valid room state event; the server decides whether guest accounts exist.

## Migration Plan

None beyond the cache: a cache without `guest_access` loads as unknown and is filled on demand.

# Design

## Context

#255 and #257 put the room settings in `neoment-moderation.el`: `neoment-moderation--set-state-text` drives name and topic (`neoment-moderation--ensure-joined`, `neoment-moderation--state-check` over `neoment-room-can-send-state-p`, a prompt, `neoment-api-send-state`, `neoment-moderation--report-error`), and the avatar commands add a local update after success (`neoment-moderation--avatar-changed`: set the slot, `neoment-client-mark-room-changed`, `neoment-room-info-refresh` when `fboundp`). The room info buffer (`neoment-room-info.el`) and the room menu (`neoment-room-menu`, *Room settings* group with `:inapt-if-not` predicates) call thin wrappers. `neoment-moderation--prompt-later` runs a prompt from the command loop after an HTTP answer, as set power level does after fetching `m.room.power_levels`.

Room state lives in `neoment-room` slots (`neoment-client.el`), set by `neoment-events-handle`; `neoment-events--set-room-state` already handles the "state key `""`, not from history, only when changed" rule used by `m.room.power_levels` and `m.room.create`. The cache (`neoment-storage.el`) writes each slot explicitly. The room-list state refresh (`neoment-rooms-refresh-room-state`) filters events by `neoment-rooms--refreshed-state-types` and compares `neoment-rooms--state-snapshot` before and after.

Incremental syncs only send state that changed, so rooms already joined before this change (and rooms loaded from an older cache) will not learn their history visibility from sync. Hence the fetch on demand.

## Goals / Non-Goals

**Goals:**
- See and change the history visibility from point, from the room info buffer and the room menu, with the same permission and error behaviour as the other room settings.

**Non-Goals:**
- A timeline message for `m.room.history_visibility` events (other clients show one; it can come later with the other unhandled state events, e.g. join rules).
- Showing or changing it for invites, previews or from the space buffer.
- Fetching it when a room buffer opens: only the room info buffer shows it, so only it (and the command) fetch.
- Warning about the consequences of `world_readable` beyond the label (no extra confirmation; the change is reversible).

## Decisions

**State slot.** A new `history-visibility` slot on `neoment-room`: nil means unknown, otherwise the string. `neoment-events-handle` gets an `"m.room.history_visibility"` case through `neoment-events--set-room-state`, computing `(or (neoment-events--non-empty-string value) "shared")`, so it gets the history/state-key rules and the "changed" return value for free, and adds no state message. Values other than the four are kept as-is (forward compatible) and shown raw. Alternative: store a symbol — rejected, the string round-trips straight to JSON and the cache.

**Labels in one place.** `neoment-moderation-history-visibility-choices`, an alist `(VALUE . LABEL)` in the order world_readable, shared, invited, joined, and `neoment-moderation-history-visibility-label (value)` returning the label, the raw value for others, `Unknown` for nil. The room info buffer uses the same function (it already requires `neoment-moderation`), so the line and the prompt never disagree. Labels follow the issue's wording.

**Command shape.** `neoment-moderation-set-history-visibility (room-id)`: `neoment-moderation--ensure-joined`, then `neoment-moderation--state-check` with `m.room.history_visibility` / `change the history visibility` (so the refusal text and level come from `neoment-power-levels-from-content` data, `events` entry else `state_default`), all before any request or prompt. If the slot is known it prompts right away; otherwise it `GET`s `state/m.room.history_visibility/`, records the value (404 → `shared`; only if the slot is still nil, so a sync that arrived meanwhile wins), and prompts through `neoment-moderation--prompt-later`. A fetch error goes through `neoment-moderation--report-error` with `read the history visibility` and prompts nothing. A shared helper `neoment-moderation--fetch-history-visibility (room-id callback)` does the GET and recording for both the command and the room info buffer; when it records a value it also calls `neoment-room-info-refresh` when `fboundp`, so the room info buffer stops showing `Unknown` even if the user then cancels the prompt. It does not reuse `neoment-moderation--set-state-text`: that one uses `read-string` with initial input; the choice here is a `completing-read`, and it needs the async fetch.

**Prompt.** `completing-read` with `(format-prompt "Earlier messages keep their visibility. Who can read messages sent from now on?" default-label)`, giving e.g. `Earlier messages keep their visibility. Who can read messages sent from now on? (default Members, all history): `: the explanation comes first so the `(default …)` attaches to the question. The collection is a completion table over the four labels whose metadata has `(display-sort-function . identity)` and `(cycle-sort-function . identity)`, so completion UIs keep the defined order (as in `neoment-media.el` and `neoment-room-directory.el`), with `require-match` t and the current label as DEF (nil when the value is not one of the four, so `format-prompt` shows no default). The explanation is in the prompt itself, as the issue asks, so it is visible without extra keys and read by screen readers. Choosing the current value, or an empty answer with no default, sends nothing and shows `History visibility unchanged: <current label>`, so the user knows the command did not just fail silently.

**Success.** `neoment-api-send-state` with `((history_visibility . VALUE))`. On success, set the slot, `neoment-client-mark-room-changed` (so the cache is saved) and `neoment-room-info-refresh` when `fboundp` (cycle: `neoment-room-info` requires `neoment-moderation`), then `History visibility changed: <label>`. Errors use `neoment-moderation--report-error` with `change the history visibility`.

**Room info.** The line goes right after `Room Type:` (before its blank line), joined rooms only: `History: <label>` plus ` [H] change` in `neoment-comment`, mirroring the status `[a] toggle` hints. `neoment-room-info-open` calls the fetch helper when the slot is nil (alongside the members fetch), with `ignore` as the callback, since the helper itself re-renders the buffer when it records a value; errors other than 404 are silent there, like the power-levels fetch on room open. `H` is bound in `neoment-room-info-mode-map` to `neoment-room-info-set-history-visibility` (wrapper on `neoment--room-id`); `H` is free in that map, in the room keymap and in the room menu.

**Room menu.** `("H" "Set history visibility" neoment-room-set-history-visibility :inapt-if-not neoment-room--may-set-history-visibility-p)` in *Room settings*. `neoment-room-set-history-visibility` calls `neoment-room--ensure-room-buffer` then the moderation function, like `neoment-room-set-name`. The issue names `neoment-room-set-history-visibility`, so that is the interactive entry point from a room buffer; it is not bound directly in the room keymap (name, topic and avatar are not either), the menu covers it.

**Cache.** `history_visibility` string or `:null` in `neoment-storage--room-to-json`; on load, a string becomes the slot, anything else nil (unknown), so older caches trigger the fetch on first room info open.

**State refresh.** Add `"m.room.history_visibility"` to `neoment-rooms--refreshed-state-types` and the slot to `neoment-rooms--state-snapshot`, so `u` applies it and reports `State updated`.

## Risks / Trade-offs

- [Value unknown for long-joined rooms until the room info is opened] → Only the room info and the command need it; both fetch on demand. After the first fetch it is cached.
- [Local update races with a sync event] → The callback only sets the value the server just accepted; a later sync event overwrites it, as for the avatar.
- [Users may think the change hides old messages] → The prompt says earlier messages keep their visibility; the success message names the new label.
- [Server rejects `world_readable` in some rooms, e.g. encrypted policy] → The server's error is shown with the forbidden wording.

## Migration Plan

None beyond the cache: a cache without `history_visibility` loads as unknown and is filled on demand.

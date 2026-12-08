# Design

## Context

See proposal.md - Why. Facts that shape the approach:

- `neoment-space.el` renders the `/hierarchy` response as a flat list of lines. Each line carries a `neoment-space-item` property `(:room-id :via :is-space)`. `neoment-space--tree` walks `children_state` recursively and lists each room once, at its first parent.
- Power levels are stored normalized as `(:users :users-default :events :events-default)`, parsed by `neoment-power-levels-from-content`, and checked by `neoment-room-can-send-p`. That predicate falls back to `events_default`, which is the rule for message events. State events fall back to `state_default`, which is not parsed today.
- `neoment-room--fetch-power-levels` (in `neoment-room.el`) is called only when a room buffer opens. A `404` stores the empty plist. Space rooms are often never opened as room buffers, so their power levels may be unknown when the space buffer is shown. `neoment-room.el` does not require `neoment-space.el`, so the space buffer can require it without a cycle.
- The `m.space.child` handler in `neoment-events.el` only adds, through `neoment-room-add-space-child`. Content that decodes to nil (`{}`) is skipped, so removals never reach `space_rooms`.
- `cache.json` writes power levels as `{users, users_default, events, events_default}`, and a missing or `null` key loads as unknown.

## Goals / Non-Goals

**Goals:**
- One state-event permission predicate, which can be tested without HTTP and fails open like the send predicate.
- Refuse before prompting when the client knows the user lacks permission, so a keyboard-only user is not walked through a picker or a confirmation that cannot succeed.
- Keep the room list's space tree correct after a removal, whether it came from this client or another one.

**Non-Goals:**
- Showing in the buffer whether the user may manage the space (no hint line, no greyed-out keys).
- `m.space.parent`, editing `order`, and creating rooms inside a space.
- Checking permission for sub-spaces the user has not joined: their power levels are not known locally, so the check fails open and the server decides.

## Decisions

**`state_default` resolved at parse time.** `neoment-power-levels-from-content` adds `:state-default`. When the content has no valid `state_default`, it uses 50, the Matrix default when a power-levels event exists. The `404` branch of `neoment-room--fetch-power-levels` stores the same plist with `:state-default 0`, the Matrix default when there is no power-levels event. The plist then always holds a concrete required level, and the predicate does not need to know where it came from. *Alternative:* keep `nil` for absent and add an `:absent` flag that the predicate interprets. Rejected because it adds a second representation of the same fact, which the cache would also have to carry.

**New predicate `neoment-room-can-send-state-p (room event-type)`.** It allows the action when the power levels are unknown or the user is a creator. Otherwise it compares the user's level (`users`, else `users-default`, else 0) with `events[T]`, else `:state-default`. Without a `:state-default` (a plist built before this change, in memory only) it uses 50. It shares the user-level lookup with `neoment-room-can-send-p` through a small helper. *Alternative:* add a `state` flag to `neoment-room-can-send-p`. Rejected because the two rules differ only in their fallback and read better as two names.

**Cache: `state_default` is the version marker.** `neoment-storage--power-levels-to-json` also writes `state_default`. On load, a `power_levels` object without the `state_default` key loads as unknown power levels. This avoids treating an old cache's levels as "state_default 50" when the room actually has `state_default: 0`, which would refuse falsely. The levels are fetched again on the next room or space open, or arrive with the next change from sync. *Alternative:* load old levels and leave `:state-default` nil, so it means 50. Rejected because it gives a false refusal.

**Space buffer fetches power levels.** `neoment-space-open` and `neoment-space-reload` call `neoment-room--fetch-power-levels` for the space when `neoment-has-room` knows it. The function already does nothing when both values are known. Because its callback calls `neoment-room-refresh`, which only touches room buffers, the space buffer does not re-render, and does not need to. The permission is read when a key is pressed. `neoment-space.el` adds `(require 'neoment-room)`.

**Tree items carry their parent.** `neoment-space--tree` passes the parent space id down. The item plist becomes `(:room-id :via :is-space :parent :content)`, and the root has `:parent nil`. `:content` is the raw `content` of the `children_state` entry that placed the line, so the suggested toggle can re-send it exactly. Removal targets `:parent`. This is the space whose `children_state` placed the line, and so the one whose state event creates that edge. *Alternative:* always remove from the buffer's space. Rejected because for a nested room that space has no such child, and the request would silently do nothing.

**One state-send helper.** `neoment-api-send-state (room-id type state-key content callback)` sends `PUT (neoment-api-room-path room-id "state" type state-key)` with `:json content` and calls back with `(:ok EVENT-ID)` or `(:error ERR)`, mirroring `neoment-api-send-event`. Empty content is sent as a JSON object `{}`, not `null`; the implementation uses whatever object encoding the client already uses for empty maps (see the `json--normalize` note in respect-send-permissions' design).

**Add flow (`neoment-space-add-room`).**
1. Check permission on the buffer's space.
2. Build the candidates: `neoment-rooms--member-rooms`, minus the space itself, minus every space whose subtree contains it (walking up the local `space_rooms` of the joined rooms with a visited set, so adding cannot create a cycle and an existing cycle ends), and minus the ids in the hierarchy root's `children_state`. The local `space_rooms` of the space is not excluded: before this change removals never reached it, so an older cache may hold stale children that must stay addable; `children_state` is the server's view.
3. If no candidates are left, show the message. Otherwise call `neoment-rooms-pick` (sorted like `neoment-pick-room`, by activity) with prompt `Add room to space:`.
4. Send `m.space.child` with `via` set to `(list (neoment-api-server-name))`. The room id's server part is not used, because version 12 room ids have none. Element also uses the user's own server.
5. On success, show the message and call `neoment-space-reload` on the buffer, if it is still live.

The local `space_rooms` is not updated optimistically. The sync echo of the state event updates it through the handler.

**Remove flow (`neoment-space-remove-room`).** Read the item at the line start, as `neoment-space-enter` does. With no item, or with the root item (`:parent` nil), show the message. Check permission on `:parent` (`neoment-has-room` may return nil there, which fails open). Confirm with `read-multiple-choice` (`?r` Remove / `?c` Cancel), matching the existing join prompt. Send empty content. On success, also call `neoment-room-remove-space-child` on the parent room when it is known, so the room list is right before the sync echo arrives. Then reload. Names in messages use `neoment-room-display-name` for known rooms and otherwise the hierarchy entry's `name`, then the room id.

DMs are not filtered. A DM is marked only in the user's own `m.direct` account data, the spec puts no limit on which rooms a space may contain, and `/hierarchy` shows other members only children they can see or join. So a private DM is not exposed by being added.

**Suggested toggle (`neoment-space-toggle-suggested`).** The toggle uses the same item lookup, root guard and parent permission check as removal. It builds the new content from `:content`: it copies the alist, drops keys whose value is nil (a JSON `null`, which would otherwise be sent as `{}`), sets `suggested` to `t`, or to `:false` when it was `t` (so the JSON is `false`), and keeps every other key. If the copied content has no non-empty `via` list, it puts `(list (neoment-api-server-name))` there, because a `via`-less child event means removal (see the matrix-events delta). The content goes through `neoment-api-send-state`, and success reloads the buffer. There is no confirmation: the action is not destructive and pressing `s` again undoes it. *Alternative:* send only `{"via": …, "suggested": …}`. Rejected because it would drop `order` and any keys from other clients.

**Suggested badge.** `neoment-space--room-line` receives the line's child content and, when `suggested` is `t`, adds `(neoment-faces-bubble "Suggested")` after the `Joined` bubble. It is specified as its own requirement, not as an edit to "Space layout", because the unarchived space-avatar change also modifies "Space layout".

**Event handler removal.** In the `m.space.child` branch, outside history, a content with a non-empty list `via` adds (as today), and anything else calls the new `neoment-room-remove-space-child`. That function removes the id from `space-rooms` and clears the client's space cache, like the add function does. The handler returns non-nil when `space_rooms` changed, so the room list re-renders. This also fixes stale entries when another client removes a child.

**Space identity.** Before this change a room was a space only while its `space_rooms` was non-empty, so removing the last child turned a space into a plain room. The `type` of `m.room.create` content is now stored on the room as `room-type` (from sync state and from the create event fetched on open) and saved in `cache.json` as `room_type`. `neoment-room-is-space` is true when the type is `m.space` or `space_rooms` is non-empty, the latter as a fallback for rooms whose type is unknown. Every call site (room list sections, icons, space tree, pickers, room info) uses `neoment-room-is-space`. A cache without the `room_type` key loads with `creators-known` nil, so the create event is fetched again on the next open and the type is learnt.

**Room list cycles.** `neoment-rooms--space-lines` passes down the ids of the spaces above, and skips a child among them, so a cycle of spaces made by another client ends.

**Keys.** `a`, `d` and `s`, which are free in `neoment-space-mode-map`, follow the room list's convention of single-letter verbs. Only `d` asks for confirmation.

## Risks / Trade-offs

- [Spaces whose children were added without `via` (non-compliant data) disappear from the room list tree] → This matches the Matrix spec and Element, which ignore such children. `/hierarchy` is unaffected, so the space buffer still shows what the server returns.
- [A room listed under two parents is removed only from the parent it is shown under, and may reappear under the other one after reload] → This is what the edge model means. The confirmation prompt names the parent, so the user sees which edge is removed.
- [The `/hierarchy` response lags right after the state change on some servers] → The reload shows the server's view. Pressing `g` later corrects it. No client-side patching of the tree.
- [An old cache loads with unknown power levels, so the first message-send check after upgrading fails open until the fetch completes] → This is the same fail-open window as the respect-send-permissions migration. A fetch runs on the next open.
- [A space from an older cache whose type is not known yet and whose last child is removed shows as a room until its create event is fetched] → The fetch runs on the next open of the room or space buffer.
- [False refusal from a predicate bug] → Unit tests cover each scenario in `specs/spaces`, and the server remains the authority when the check allows the action.

## Migration Plan

No user action. On the first start, cached power levels without `state_default` load as unknown and are fetched again on demand. Rollback: older versions ignore the extra `state_default` key in `cache.json`.

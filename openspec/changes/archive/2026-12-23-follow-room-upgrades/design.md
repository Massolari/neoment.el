# Design

## Context

See proposal.md for the motivation. Here is the current state of the code:

- `neoment-events-handle` (`neoment-events.el`, the `m.room.tombstone` branch) stores `(:body B :replacement-room R)` in the `tombstone` slot. `R` is stored as it arrives, without checking its type. The `m.room.create` branch uses `neoment-events--set-room-state` for the creators, the room type and the room version, and then sets `creators-known`. `neoment-events-apply-fetched-create` does the same for the create event fetched by `neoment-room--fetch-power-levels` (`neoment-room.el`) and `neoment-moderation.el`. It returns `:creators-changed`, `:type-changed` and `:version-changed`.
- `neoment-room-render-room` (`neoment-room.el`) builds a list of `(TEXT . PROPS)` lines, and `neoment-room--join-lines` puts PROPS on the text and its newline. The tombstone block pushes an empty line and then the notice lines with `(neoment-tombstone t)`. Reaction bubbles show the existing pattern for keys that work only on part of the buffer: a `keymap` text property (`neoment-room-reaction-map`) that binds only `RET` and so takes precedence over `neoment-room-mode-map` (`RET` → `neoment-room-compose`). Read-only (preview) renders leave that keymap out.
- `neoment-join` (`neoment-room.el`) opens a joined room, or calls `neoment-api-join` with `via` nil. It handles `M_FORBIDDEN` with `neoment-room--offer-knock` and other errors with `neoment-room--join-failed`, and it opens the room with `neoment-rooms-open-room-when-free`. `neoment-api--via` always puts the user's server and `matrix.org` first.
- `neoment-storage--room-to-json` saves `tombstone` through the generic `neoment-storage--plist-to-alist`, so an added `:sender` key round-trips with no change to that code. `creators-known` is restored only when the `room_type` and `room_version` keys are both present, so a cache from an older version refetches the create event.
- Keys `[` and `]` are free in `neoment-room-mode-map` and its `special-mode-map` parent. `<` and `>` are not free: `special-mode-map` binds them to beginning and end of buffer.

## Goals / Non-Goals

**Goals:**
- Every action can be reached from point (`RET` on the line) and from anywhere in the buffer (a key). Nothing needs the mouse.
- One code path for going to a room (open or join), shared by `neoment-join` and the upgrade commands.

**Non-Goals:**
- Mouse bindings on the notice. The reaction map binds `mouse-1`, but these lines don't need it. Adding one later would be harmless.
- Following a chain of upgrades in one step: each step goes one room.
- Changing the room list, room info, or the existing `M-x neoment-join` messages.

## Decisions

### Data model
- Add a `predecessor` slot to `neoment-room`, holding nil or the plist `(:room-id R :event-id E :sender S)`, with `:event-id` left out when it is missing. Add `neoment-room-predecessor-from-create-event (event)` next to `neoment-room-type-from-create-content` in `neoment-client.el`. It needs the whole event because it also records the sender.
- The tombstone plist gains `:sender`. `replacement_room` is kept only when it is a non-empty string, through `neoment-events--non-empty-string`.
- The `m.room.create` branch gets a fourth `neoment-events--set-room-state` call, and the predecessor is included in its `or` result so that a change re-renders. `neoment-events-apply-fetched-create` sets the slot and returns `:predecessor-changed`. `neoment-room--fetch-power-levels` refreshes the room buffers when either `:creators-changed` or `:predecessor-changed` is set.
- Storage: save `predecessor` with `neoment-storage--plist-to-alist`, or as `:null`. Add `(assq 'predecessor data)` to the `creators-known` conjunction, following the `room_version` precedent. Then a room cached by an older version gets its predecessor once it is opened. *Alternative:* a separate "predecessor known" flag. That means more state to keep for a slot that is known exactly when the creators are, so it was rejected.
- Add the predecessor to `neoment-rooms--state-snapshot`, so a state refresh from the room list notices the change.

### Going to a room
Take the non-DM branch of `neoment-join` out into `neoment-room--join-or-open (target via &optional name)`, which has the same messages and the same knock offer, now with `via` passed through to `neoment-api-join` and `neoment-room--offer-knock`. `neoment-join` calls it with `via` nil, so its behavior is unchanged and the existing room-membership specs still hold. The upgrade commands, not the helper, show `Joining <room>...` before calling it when the user is not a member, so the user sees that something is happening and `neoment-join`'s messages stay as they are. *Alternative:* `neoment-rooms--join`. It has no knock fallback and a different error message, so it was rejected.

The replacement room is joined without asking. Pressing `RET` on a line that says "go to the new room" is already an explicit choice, as the issue asks. The predecessor works differently: an old room the user is not in is often one they left on purpose, or one they never joined. So Neoment asks Join, Preview or Cancel with `read-multiple-choice` (one key, no mouse), and Preview uses `neoment-preview-room` with the same `via` servers.

### Via servers
`neoment-room--upgrade-via (room target-id sender)` returns, without repeats: the server part of TARGET-ID (when the id has a `:server` part, so room version 12 ids are skipped), the server of SENDER, and the three most common servers among `neoment-room-members-list` of ROOM. Server names are taken after the first `:` of the id. The spec lists the upgrade sender because it is guaranteed to be in both rooms, and member servers make the list longer for federation. Three member servers, plus what `neoment-api--via` adds, keeps the query short. The user's own server is left out of the member count, since `neoment-api--via` already puts it first; otherwise it would often take one of the three places.

### Rendering and keys
- Add a new keymap `neoment-room-upgrade-map`, binding `RET` to `neoment-room-follow-upgrade-at-point`. That command reads a `neoment-upgrade` text property (`replacement` or `predecessor`) at point and calls the matching command. The tombstone lines get `neoment-upgrade replacement` and the keymap only when a replacement exists and the render is not read-only.
- The predecessor line is pushed first, when the room has a predecessor and the render is neither a thread nor read-only. It has `(neoment-decoration t neoment-upgrade predecessor keymap …)` and is followed by an empty decoration line. The existing "Line 1 holds the date of the first message" logic changes the `car` of the first pushed line, so it must run before the predecessor lines are added, or the date line must be pushed fresh when the predecessor line is present. Pushing the predecessor lines after the message loop and then putting them at the front is the simplest way. The empty line is left out when the next line is already empty (no messages, then the tombstone or read-only notice) or when there is no next line.
- Both predecessor lines carry `neoment-predecessor t`. The position-preserving re-render remembers a position that is not on a message by its line number and column; the line number leaves out these lines as it leaves out inline image lines, so the predecessor lines appearing in a later render (for example after the `:predecessor-changed` refresh, which the cache migration triggers for every cached room) do not move the cursor two lines up.
- `neoment-room-follow-upgrade-at-point` reads `neoment-upgrade` with `get-pos-property`, which follows text property stickiness as the `keymap` property does. At `point-max`, after the last notice line, `RET` reaches the command through the rear-sticky keymap, and the property comes from the character before point.
- The key in the text comes from `substitute-command-keys` with `\\<neoment-room-mode-map>\\[neoment-room-goto-replacement]`, so rebinding stays accurate (the same idea as the README's note on the room menu).
- Add `]` and `[` to `neoment-room-mode-map`, and add "Go to new room" and "Go to old room" to the Room group of `neoment-room-menu`, with `:inapt-if-not` predicates.

## Risks / Trade-offs

- [The first open of every cached room fetches `m.room.create` once more] → This is the same one-time cost the `room_version` migration had. The request is small and runs in the background.
- [The predecessor line shows above only the loaded messages, even when older messages in the same room have not been loaded yet] → The line states a fact about the room, not about where the history begins. Putting it at the top makes it reachable with `M-<` without paging through the history.
- [The replacement room may refuse the join (for example, an invite-only room)] → The knock offer and the server's error are shown. The old room stays open.
- [Changing the notice text breaks existing tests and the `Tombstone lines` scenario] → The tests are updated in the same change, and the scenario is modified in the delta spec.

## Open Questions

- Key choice: `]` and `[` are proposed because `<` and `>` are taken by `special-mode-map`. The user may prefer other keys. Changing them changes only the keymap, the menu, the README, and the spec scenarios that quote the defaults.

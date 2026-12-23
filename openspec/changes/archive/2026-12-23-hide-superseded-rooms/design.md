# Design

## Context

See proposal.md for the motivation and specs/rooms-list/spec.md for the behavior. Current state of the code:

- `neoment-events-handle` (`neoment-events.el`, the `m.room.tombstone` branch) stores the `tombstone` slot of `neoment-room` as `(:body B :replacement-room R :sender S)`, with `:replacement-room` nil unless `replacement_room` is a non-empty string (#301). The slot round-trips through the cache (`neoment-storage.el`).
- `neoment-room-is-member-p` (`neoment-client.el`) checks the user in the room's `members` table, and is false for rooms Neoment does not know.
- `neoment-rooms-render` (`neoment-rooms.el`) builds the list from `neoment-rooms--classify`, which walks `neoment-invited-rooms` and `neoment-rooms--member-rooms`. The header count is `(length rooms)` of each section, so filtering in `classify` keeps the counts right with no other change. Spaces children are added by `neoment-rooms--space-lines`, which reads `neoment-room-space-rooms` and keeps joined children only.
- Unread indicators are per line (`neoment-rooms--badge`, `neoment-rooms--has-counts`, line faces). Nothing in the list adds up unread counts across rooms, and space lines in the room list carry no unread badge, so a hidden room's unread state cannot leak into another line. The only space "bubbles" are the Joined/Suggested/Preview bubbles of the space hierarchy buffer (`neoment-space.el`), which describe the server's hierarchy and are left alone.
- `neoment--after-sync` (`neoment.el`) schedules a room list refresh after every sync, so a join of the replacement room or a new tombstone re-renders the list with no new hook.
- `neoment-rooms--member-rooms` is also used by `neoment-pick-room`, the forward target list (`neoment-room.el`) and space "add room" candidates (`neoment-space.el`).
- Room list keys: lower-case `u` is `neoment-rooms-refresh-room-state`; `U` is free in `neoment-rooms-mode-map` and in `special-mode-map`. Boolean options are not listed in `neoment-config--choices`.

## Goals / Non-Goals

**Goals:**
- One predicate decides "superseded", used by both the sections and the Spaces tree.
- The toggle is one key from any line of the list, as the other list-wide keys (`s`, `P`, `C`) are.

**Non-Goals:**
- Changing `neoment-rooms--member-rooms` or the pickers. A hidden room stays reachable with `f` and with `[` from its replacement.
- Following upgrade chains: a room is superseded only by its direct replacement. In `A → B → C` with all three joined, both `A` and `B` are hidden by their own replacements; if the user left `B`, `A` is shown, as the spec says.
- Saving the toggle across sessions.

## Decisions

### Predicate
`neoment-rooms--superseded-p (room)` returns non-nil when `(plist-get (neoment-room-tombstone room) :replacement-room)` is non-nil, differs from the room's own id (a tombstone naming the room itself does not hide it), and `neoment-room-is-member-p` holds for it. It does not look at `predecessor`: the tombstone is what the old room knows about itself, and a new room's `predecessor` can claim any room. *Alternative:* also hide a room named as the `predecessor` of a joined room. Rejected: a room cannot mark another room superseded, and the old room without a tombstone is still live.

`neoment-rooms--hidden-p (room)` is `(and (not neoment-rooms-show-superseded-rooms) (neoment-rooms--superseded-p room))`.

### Where to filter
- In `neoment-rooms--classify`, skip a member room when `neoment-rooms--hidden-p` holds, but only after the Buffers test: a room open in a buffer still goes to Buffers. The user opened it on purpose, and the Buffers section must match the open buffers, or point tracking in `neoment-rooms-refresh` (which follows a room into Buffers) would lose it.
- In `neoment-rooms--space-lines`, skip a child that is hidden, next to the existing membership and cycle checks. This also covers a superseded sub-space.
- The "Sections and classification" requirement ("exactly one section") gets the hidden-room exception. Its section visibility and header rules move to a new "Section visibility and headers" requirement, unchanged, so the modified requirement stays under the `--strict` length limit.
- *Alternative:* filter in `neoment-rooms--member-rooms`. Rejected: it would also hide the room from the pickers, forwarding and the space add-room list, which this issue does not ask for, and it would leave no keyboard path to a hidden room other than `[`.

### Option and toggle
- `neoment-rooms-show-superseded-rooms`, a `boolean` defcustom in `neoment-config.el` next to the other `neoment-rooms-*` options, default nil.
- `neoment-rooms-toggle-superseded` sets the variable (`setq`, global, session only), shows the message through `neoment-notify--message`, and calls `neoment-rooms-refresh`. Customizing the option keeps the choice across sessions. *Alternative:* save it in `ui_state.json` with the fold state. Rejected for now: the option already covers persistence and the fold-state file has a fixed `:sections`/`:spaces` shape.
- Key `U`, mnemonic for "upgraded", next to `u` (refresh room state). Point stays as `neoment-rooms-refresh` already handles a room that leaves the list (the same line number).

## Risks / Trade-offs

- [A sub-space whose first parent (`neoment-room-space`) is a hidden superseded space is neither at the top of Spaces nor under a shown parent] → The upgraded space normally lists the same children, so the sub-space shows under it. The room still shows in pickers. Fixing it would need all parents of a space, which `neoment-room-space` does not give.
- [The `Space/Room` name of a room can use the old space's name when the old space is its first parent] → Upgraded spaces usually keep the name; unchanged from today.
- [A user who never noticed the old room can't tell it is hidden] → The `U` key is in the README and `?` (describe-mode); the old room is still reachable from the new room with `[`.

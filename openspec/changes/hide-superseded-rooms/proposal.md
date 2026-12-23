# Proposal

## Why

When a room is upgraded and the user joins the replacement room, the old (tombstoned) room stays in the room list next to the new one, so the same conversation shows up twice (issue #302). Since #301 Neoment knows how the two rooms are linked (the tombstone's `replacement_room` and the create event's `predecessor`), so it can tell which room is superseded and leave it out, as other clients do.

## What Changes

- The room list leaves out a joined room that is **superseded**: its tombstone names a replacement room and the user is a member of that replacement room. This applies to every section and to the children shown in the Spaces tree, and the `(<n>)` count of each section header counts only the rooms shown.
- A tombstoned room whose tombstone names no replacement, or whose replacement the user has not joined, stays in the list, so the user can still reach its notice and go to the new room from it.
- A superseded room that is open in a room buffer still shows under Buffers, because the user opened it on purpose (for example with `[` from the new room).
- New option `neoment-rooms-show-superseded-rooms` (default `nil`). When non-nil, superseded rooms are shown as before.
- New room list command `neoment-rooms-toggle-superseded` (key `U`, any line) flips the option for the session, shows `Superseded rooms shown` or `Superseded rooms hidden`, and re-renders the list.
- Room pickers (`f`, `F`) and other commands that list rooms are unchanged, so a hidden room is still reachable from the keyboard with `f`, or with `[` from its replacement.
- README: `U` in the room list key table, the option in the options table.

## Capabilities

### New Capabilities
<!-- none -->

### Modified Capabilities
- `rooms-list`: new requirement for hiding superseded rooms and the toggle key; "Spaces tree" says superseded children are left out.

## Impact

- `neoment-rooms.el`: a superseded-room predicate, `neoment-rooms--classify` and `neoment-rooms--space-lines` filter with it, the new toggle command and its `U` binding in `neoment-rooms-mode-map`.
- `neoment-config.el`: the new boolean option (booleans are not in `neoment-config--choices`, so validation is unchanged).
- `README.md`: room list key table and options table.
- `test/neoment-rooms-test.el`: tests for the filter, the toggle, the section counts, the Spaces tree, Buffers, and a replacement that is not joined.
- No storage, sync or event changes: the tombstone (`:replacement-room`) and membership data from #301 are already kept and refreshed, and every sync already re-renders the room list.
- Out of scope: hiding superseded rooms from pickers, the forward target list and space "add room" candidates; following a chain of upgrades past a replacement the user left; upgrading a room (#303).

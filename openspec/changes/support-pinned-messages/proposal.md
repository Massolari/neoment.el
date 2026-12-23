# Proposal

## Why

Neoment ignores pinned messages (issue #305). Matrix keeps them in the `m.room.pinned_events` state event, whose `pinned` field lists event ids, and other clients let users view, pin and unpin them. In Neoment the user can't see which messages are pinned, can't list them, can't pin or unpin a message, and pin changes made by others leave no trace in the timeline. The README lists pinned messages under "Not supported".

## What Changes

- `m.room.pinned_events` is read from room state (sync state blocks, live timeline and fetched state). Its `pinned` list (strings only, repeats dropped, order kept) is stored on the room and kept in the room cache. Paginated history does not change it.
- Pinned messages get a ` (pinned)` decoration at the end of their last body line, after ` (edited)`, in room and thread buffers.
- Each live or history `m.room.pinned_events` event adds a timeline notice: `X pinned a message`, `X unpinned a message`, or `X changed the pinned messages`. The old list comes from `unsigned.prev_content` (or, for a live event without it, the list stored on the room). When exactly one id was added or removed, `RET` on the notice jumps to that message.
- New command `neoment-room-list-pinned` (key `v`): fetches the room's current pin list, fetches the pinned events that are not loaded with `GET /rooms/{roomId}/event/{eventId}`, and asks with `completing-read` for one, newest pin first. The chosen message is jumped to in the room buffer, or in its thread buffer for a thread reply. A message older than the loaded timeline is reached by loading history, after one confirmation, until the message or its timestamp is reached.
- New command `neoment-room-toggle-pin` (key `x`): pins or unpins the message at point. It checks `neoment-room-can-send-state-p` for `m.room.pinned_events` first (`You need power level N to pin messages in ROOM`), reads the current state from the server, adds or removes the message's id and sends `PUT /rooms/{roomId}/state/m.room.pinned_events/`.
- `neoment-room-menu` gets `x` "Pin or unpin" (greyed out without permission) in the Message group and `v` "Pinned messages" in the Navigate group.
- The jump-and-load helpers used by `R` (`neoment-room--goto-message`, `neoment-room--load-and-find`) take the wording of what they look for, so `R` keeps its messages and the pin jump has its own.
- README: features, room buffer key table, `M` row, a short paragraph on pins, and pinned messages removed from "Not supported".

## Capabilities

### New Capabilities
- `pinned-messages`: seeing, listing, jumping to, pinning and unpinning pinned messages of a room from the keyboard, and acting on pin-change notices.

### Modified Capabilities
- `matrix-events`: new requirements for applying `m.room.pinned_events` to the room's pin list and for its timeline text, which compares the old and new lists.
- `message-actions`: `neoment-room-mode` binds `x` (toggle pin) and `v` (list pinned messages).
- `session-management`: the cached room gains `pinned_events`.

## Impact

- `neoment-client.el`: new `pinned-events` slot on `neoment-room`, new in-memory `pinned-id` slot on `neoment-message` (the message a pin notice refers to).
- `neoment-events.el`: pure helpers to parse `pinned`, diff two lists and build the toggled content; a `m.room.pinned_events` branch in `neoment-events-handle`; the notice text.
- `neoment-room.el`: the `(pinned)` decoration and the notice keymap in `neoment-room--message-lines`; the two commands; a fetch helper for the pin state; generalized goto/load helpers; `neoment-room-mode-map` and `neoment-room-menu`.
- `neoment-storage.el`: save and restore `pinned_events`.
- `README.md`, `test/neoment-events-test.el`, `test/neoment-room-test.el`.
- Out of scope: pinning or unpinning from the list itself (an unavailable pinned event can't be unpinned from point), a dedicated pinned-messages buffer, redacted `m.room.pinned_events` text, actionable notices in previews, and showing an out-of-timeline message without loading history.

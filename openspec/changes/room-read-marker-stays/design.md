# Design

## Context

See proposal.md - Why. The pieces involved, as they are today:

- `neoment-room-render-buffer` calls `neoment-room-mark-read` for a room buffer (or `neoment-room-mark-thread-read` for a thread buffer) when the buffer is in the selected window and `neoment-room--skip-mark-read` is nil. `neoment-room--on-window-change` calls the same functions when the buffer is entered. Both take a room id (and a root id), not a buffer.
- `neoment-room-set-read-marker` (`m`) binds `neoment-room--skip-mark-read` only for its own immediate re-render; every later re-render marks read again.
- `neoment-room-mark-read` sends `read_markers` for `last-activity`'s event whenever `neoment-room-unread-p` is true. `unread-p` compares the read receipt and `fully_read` with `unread-activity` (the newest main-timeline message from another user, `(:timestamp :event-id :age)`).
- PR #210's thread rule, in `neoment-room-mark-thread-read`: send only when the own thread receipt's `:ts` or the newest reply's timestamp is not a number, or the newest reply's timestamp is greater than the receipt's `:ts`. Because automatic receipts also carry a send-time `:ts`, a reply sent shortly before an automatic receipt but delivered after it is held by mistake.
- Explicit mark-read paths outside automatic read marking: `neoment-rooms-toggle-read` (`r` in the room list, sends a private receipt on `last-activity`) and `neoment-compose-send` (on success, moves `fully_read` to the sent event). Nothing else sends `read_markers` or receipts besides `m` and automatic read marking.

## Goals / Non-Goals

**Goals:**
- A marker moved back with `m` stays, in room and thread buffers, until a newer message arrives.
- Automatic read marking never holds anything by itself, so a message delivered after an automatic receipt is still marked read.
- One mechanism for rooms and threads.

**Non-Goals:**
- Changing which event automatic read marking targets (still `last-activity` for rooms, the newest reply for threads).
- Changing `unread-p`, the room list's unread display, what `r` sends, or compose moving `fully_read` to a sent message.
- Keeping the hold across Emacs restarts.

## Decisions

1. **Only `m` creates a hold, stored in the room struct.** Add a slot to `neoment-room`, e.g. `read-holds`: a hash table from a thread key (`"main"` for the room timeline, the root id for a thread, as in `receipts`) to `(timestamp . event-id)`. It lives in the room struct rather than buffer-locally because `neoment-room-mark-read` and `neoment-room--on-window-change` work from a room id, and a hold must also survive the buffer being killed and reopened during the session. `neoment-room-set-read-marker` records, just before sending (so a callback run at once still sees it):
   - room buffer: `"main"` -> `unread-activity`'s `:timestamp` and `:event-id`;
   - thread buffer: root id -> the timestamp and id of the thread's newest reply (the same reply `neoment-room-mark-thread-read` would target).
   When that timestamp is not a number, no hold is recorded (any existing one for that key is removed). When the request fails, its callback removes the hold and shows `Failed to set the read marker: <e>`, in room and thread buffers alike.
   Alternative kept from the earlier draft: compare the receipt's `:ts` with the newest timestamp. Rejected: automatic receipts carry a send-time `:ts` too, so it holds messages that race an automatic receipt, and it mixes the local clock with server timestamps.

2. **Automatic read marking checks and clears the hold.** A shared helper, `neoment-room--read-held-p (room key newest-ts newest-id)`, returns non-nil when a hold exists for KEY and NEWEST-TS is a number lower than the hold's timestamp, or equal to it with NEWEST-ID being the hold's event id; for any other number it removes the hold and returns nil. The event id matters because `neoment-room--activity-newer-p` accepts a newer message with an equal timestamp (by its smaller age), so comparing timestamps alone would keep holding it. When NEWEST-TS is not a number it returns nil and leaves the hold.
   - `neoment-room-mark-read` skips the `read_markers` request (and its room list refresh) when the helper holds for `"main"` and `unread-activity`'s `:timestamp` and `:event-id`.
   - `neoment-room-mark-thread-read` skips the receipt when the helper holds for the root id and the newest reply's timestamp and id, replacing the receipt-`ts` condition. The "already on the newest reply" check stays.
   With no hold, both behave as before PR #210's ts rule for rooms, and as the plain "send unless already on the newest reply" rule for threads.

3. **Compare with `unread-activity`, not `last-activity`, for rooms.** `unread-p` is driven by `unread-activity`, so that is what decides whether the room is unread; the user's own messages and (outside a limited timeline) thread replies never make the room unread and so should not end the hold either. Using `last-activity` would let a thread reply from another member, which the room buffer does not show, undo `m`. For threads the newest reply of any sender is used, as the thread receipt already targets it; the user's own reply arriving therefore ends a thread hold.

4. **Explicit actions clear the room hold.** `neoment-rooms-toggle-read` clears the `"main"` hold when it marks a room as read (not when it marks it unread), and `neoment-compose-send` clears it on success, next to moving `fully_read`, but only for a plain main-timeline send (no `thread-root-id`, no `replace`). Both are explicit statements that the room is read; a thread reply or an edit is not, in line with Decision 3 (thread activity does not end the room hold). Thread holds are left alone by these: `r` is room level, and a reply sent in a thread ends that thread's hold by arriving with a newer timestamp (Decision 3).

5. **The hold only gates the read markers / receipt request.** The marked unread flag branch at the top of `neoment-room-mark-read` runs unchanged, matching the spec ("Clearing the marked unread flag").

6. **In memory only.** The slot is not written by `neoment-storage`. After an Emacs restart there is no hold, so the first automatic read marking marks the newest message read, as before this change. Accepted: `m` is an in-session tool, and persisting it would add a storage format change for little gain.

7. **`neoment-room-set-read-marker` keeps its immediate `skip-mark-read` re-render**; the hold covers every later re-render and window change.

## Risks / Trade-offs

- [A message sent before `m` but delivered after it, with a timestamp newer than the newest activity present at `m`, ends the hold and is marked read.] → It is a message the user had not seen when pressing `m`; marking read on arrival is the normal behaviour, and the window is one sync round trip.
- [The hold is lost on restart.] → Accepted, see Decision 6.
- [A marker moved back on another client is not held here.] → Such a move changes the receipt / `fully_read` but leaves no hold, so the next automatic read marking of a selected buffer moves it forward again. Same as before this change for rooms; for threads this drops the incidental coverage PR #210's ts rule gave.
- [While held, the room shows as unread in the room list even though its buffer is selected.] → Intended: that is the meaning of moving the marker back.

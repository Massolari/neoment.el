# Proposal

## Why

The only way to reach an old message in a room is to press `P` again and again, 20 messages a request; reaching last month's discussion in a busy room takes hundreds of key presses (issue #312). Matrix v1.6 (MSC3030) added `GET /_matrix/client/v1/rooms/{roomId}/timestamp_to_event`, which answers with the event closest to a time, so a date prompt can get there in one step, from the keyboard alone.

## What Changes

- New HTTP helper for `GET /_matrix/client/v1/rooms/{roomId}/timestamp_to_event?ts=<ms>&dir=f|b`, answering with the event id and its timestamp.
- New command `neoment-room-jump-to-date`, on `j` in room buffers and in the "Navigate" group of `neoment-room-menu`:
  - reads a date with `org-read-date` (typed dates, relative input such as `-2w`, and a keyboard-driven calendar; no mouse needed), keeping only the date;
  - turns it into midnight of that day in the time zone messages are shown in, and refuses a date in the future without sending a request;
  - asks for the first event on or after that day (`dir=f`), and when there is none, the last one before it (`dir=b`) with a message saying so;
  - sets the mark (so `C-u C-SPC` goes back) and moves point to the message, loading older history first when it is not loaded yet;
  - when the event is not a message the room buffer shows (state event, reaction, redaction, thread reply), puts point on the nearest shown message at or after its time, else the last one before it;
  - in a thread buffer, runs on the room buffer of the same room (the endpoint does not know threads);
  - shows a clear message for servers without the endpoint, for "no messages near that date" and for other errors.
- Interim loading: issue #321 (event context, `neoment-room-goto-event`) is not implemented. Until it is, a returned event that is not loaded is reached by loading older history automatically, without questions, in pages of 100, until the event is loaded, the oldest loaded message is older than it, or history ends. This one private helper is the only place #321 will replace.
- `neoment-room--fetch-history` takes an optional page size (default stays 20).
- README: `j` in the room buffer key table.

Out of scope (as in the issue): loading a timeline slice around an event with `/context`, forward pagination and going back to the live end (#321); jumping to a time of day; jumping by date inside a thread; clickable date separators; the optional `neoment-room-jump-to-date-read-function` user option (skipped: `org-read-date` already accepts typed dates, so a plain `read-string` prompt adds nothing).

## Capabilities

### New Capabilities
<!-- none -->

### Modified Capabilities
- `room-timeline`: new "Jump to date" requirements (request, date conversion, fallback, future guard, placement of point, interim loading, thread buffers, errors, bindings); "History pagination" allows the larger page size used by the jump.

## Impact

- Code: `neoment-http.el` (`neoment-api-timestamp-to-event`), `neoment-room.el` (command, interim loading helper, nearest shown message, optional page size in `neoment-room--fetch-history`, `j` binding, menu entry), `README.md` (key table).
- Tests: `test/neoment-room-test.el` (command, fallback, guards, placement, thread buffer, bindings), the HTTP helper URL and parsing next to the existing v1 endpoint tests (`test/neoment-actions-test.el` checks `room_summary` this way).
- API: uses `GET /_matrix/client/v1/rooms/{roomId}/timestamp_to_event` (spec v1.6) and the existing `GET /rooms/{roomId}/messages`. New runtime `require` of `org` (built into Emacs) only when the command runs. No new dependencies.

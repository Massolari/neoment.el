# Proposal

## Why

When a room buffer is closed while a history page is still loading, the late answer still sets the room's history token and applies its events, although closing the room had just reset them (issue #336). Opening the room again then starts from the end of that late page, so all newer messages are missing, or nothing loads at all when the page was the end of the history. The same happens when the room is reopened before the late answer arrives: the answer moves the new buffer's history token back.

## What Changes

- A history page that answers a request sent before the room stopped being tracked (its last room or thread buffer was killed) is ignored: it does not change the room's history token, its gaps or its messages, and does not start a gap load. This also holds when the room was opened again before the answer arrived.
- The caller's callback still runs for an ignored page, so a jump to a search result or pinned message still reports that the room buffer was closed.
- A jump whose room buffer was killed before its first page arrived reports that the buffer was closed and does nothing else, even when the room was opened again meanwhile (by hand or by another jump), whichever page arrives first.
- Unchanged: pages that answer a request made while the room stayed tracked (including while only a thread buffer of it stays open), previews of rooms not joined, failed requests, and gap loading.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `room-timeline`: the "Opening loads data" requirement gains scenarios for a history page that arrives after the room was closed, and after it was closed and reopened.
- `message-search`: the "Jump to a result" requirement gains scenarios for a room buffer killed and reopened before its first page arrives, by hand or by another jump.

## Impact

- `neoment-client.el`: a new in-memory field of the room struct, advanced when the room stops being tracked.
- `neoment-room.el`: `neoment-room--fetch-history` (drop a stale page), `neoment-room--show-room-buffer` (do not act once the room buffer it opened was closed, checked with the history generation).
- Tests in `test/neoment-room-test.el` and `test/neoment-search-test.el`.
- No change to the storage format, the API requests sent, or any public command.

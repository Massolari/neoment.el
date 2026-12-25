# Proposal

## Why

A thread buffer only shows the replies that are already in the room's loaded timeline. A thread that started before the loaded history shows nothing, or only its newest replies, and the only way to fill it is `P`, which pages the whole room 20 events at a time. There is also no way to see which threads a room has, so a thread whose root is older than the loaded history cannot be opened at all (issue #319).

Two client-server endpoints solve both problems: `GET /_matrix/client/v1/rooms/{roomId}/threads` lists a room's threads, and `GET /_matrix/client/v1/rooms/{roomId}/relations/{eventId}/m.thread` returns the replies of one thread, page by page.

## What Changes

- New API wrappers in `neoment-http.el` for the thread list (`/threads`) and thread replies (`/relations/<root>/m.thread`). Both use the `v1` path, which `neoment-api-room-path` cannot build because it always uses `v3`.
- Opening a thread buffer loads the newest page of the thread's replies from the server. If the root is not loaded, it is fetched with `GET /rooms/<r>/event/<root>`, or taken from the thread list entry when the thread was opened from the list.
- `P` in a thread buffer pages that thread with the `next_batch` token instead of the room timeline. At the end it shows `No more replies to load`.
- New option `neoment-thread-page-size` (default 50). It sets the `limit` of both endpoints.
- New command `neoment-room-list-threads`, bound to `M-t` in `neoment-room-mode-map` and in the *Navigate* group of `neoment-room-menu`. It lists the room's threads with `completing-read`, newest activity first (only the user's threads with a prefix argument). It adds a `Load more threads...` entry when the server has more, and opens the chosen thread. It needs no message at point.
- Messages loaded only for a thread (an old root, or replies from a thread page) are marked as thread-only. The room buffer does not show them, and they do not count as loaded room history, until the room timeline delivers them itself.
- Replies from a thread page never change a root's reply count, and a reply from `/messages` never adds to the count of a thread-only root. This prevents the reply count bug of #14 in the new paths.
- Servers that do not support the endpoints get `This server does not support thread lists` (list) or `This server does not support thread history` (thread buffer). The thread buffer then falls back to the loaded timeline, and `P` there pages the room as before.
- Going to a pinned (or found) thread reply waits for the thread buffer's first page. If the reply is still not shown, it pages the thread until the reply appears or the thread ends, and only then reports it was not found. How a root that is not loaded is reached stays the same.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `room-timeline`: new requirements for thread history ("Thread history", "Thread loading text", "Thread history pagination", "Thread history on unsupported servers", "Late thread pages are dropped"), "Thread-only messages", and the thread list ("Thread list", "Thread list entries", "More threads", "Thread list on unsupported servers"). "Thread filtering" changes to hide thread-only messages in the room buffer.
- `matrix-events`: new requirements "Thread counts with thread requests" (thread pages never add to a root's count; `/messages` replies never add to a thread-only root's count), "Events from thread requests", and "Thread-only flag cleared by the timeline".
- `message-actions`: "Room mode room keys" gains `M-t`. New requirement "Thread list entry in the room command menu".
- `pinned-messages`: new requirement "Pinned thread reply in an older thread page".

## Impact

- `neoment-http.el`: `neoment-api-room-threads` and `neoment-api-thread-replies`.
- `neoment-client.el`: a new `thread-batches` slot on `neoment-room` (in memory only) and a new `thread-only` slot on `neoment-message` (not persisted). The slot is cleared whenever the room's messages are cleared in `neoment-room-set-tracked`.
- `neoment-events.el`: thread-page handling, the thread-only flag, and changes to the reply count rule.
- `neoment-room.el`: thread fetching, `P` in thread buffers, `neoment-room-list-threads`, the keymap and menu entries, filtering in `neoment-room--visible-messages`, `neoment-room--oldest-timestamp`, and the pinned-reply path.
- `neoment-config.el`: `neoment-thread-page-size`.
- `README.md`: the key tables, the menu description, and the options table.
- Tests in `test/neoment-room-test.el`, `test/neoment-events-test.el` and `test/neoment-actions-test.el`.
- Requires Matrix v1.4 server support (Synapse, Conduit/conduwuit and Dendrite have it). Older servers degrade to today's behaviour.

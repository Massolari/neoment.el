# Spec Delta

## ADDED Requirements

### Requirement: Thread history
A new thread buffer, or one whose thread has no loaded page yet, SHALL request `GET /_matrix/client/v1/rooms/<r>/relations/<root>/m.thread?dir=b&limit=<neoment-thread-page-size>` (default 50). It SHALL store the replies as history, remember `next_batch` (or that the thread ended), and re-render. A root that is not loaded SHALL be fetched with `GET /rooms/<r>/event/<root>`.

#### Scenario: Open an old thread
- **WHEN** the user opens the thread `$root` of `!r:s`, and no thread page was loaded
- **THEN** `GET /_matrix/client/v1/rooms/!r:s/relations/$root/m.thread` is sent with `dir=b` and `limit=50`, and the returned replies are shown under the root, oldest first

#### Scenario: Root not loaded
- **WHEN** the user opens a thread whose root `$root` is not loaded
- **THEN** `GET /rooms/<r>/event/$root` is also sent, and the root is shown at the top of the thread buffer once it arrives

#### Scenario: Thread already loaded
- **WHEN** the user opens the thread `$root` again after a page of it was loaded, and the room stayed tracked
- **THEN** no relations request is sent, and the buffer shows the loaded replies and those that arrived live since

#### Scenario: Page size option
- **WHEN** `neoment-thread-page-size` is 20 and a thread page is requested
- **THEN** the request has `limit=20`

#### Scenario: Replies already loaded
- **WHEN** a thread page holds a reply that is already loaded from sync or room history
- **THEN** the reply is shown once

#### Scenario: Bundled edit of a reply
- **WHEN** a reply in a thread page carries an edit in `unsigned.m.relations.m.replace`
- **THEN** the thread buffer shows the edited text with the `(edited)` mark

### Requirement: Thread loading text
While the first thread page or the root is loading and the thread buffer has nothing to show, it SHALL show `Loading thread...`. When the first page fails and nothing is shown, it SHALL show `Could not load the thread` and the error SHALL be reported as `Error loading the thread: <e>`. Loaded replies and root SHALL still be shown.

#### Scenario: Waiting for the first page
- **WHEN** a thread buffer opens on a thread with no loaded root or reply, and its first page has not arrived
- **THEN** the buffer shows `Loading thread...`

#### Scenario: First page fails
- **WHEN** the first page of a thread with no loaded root or reply fails with a network error
- **THEN** the buffer shows `Could not load the thread` and `Error loading the thread: <e>` is shown

#### Scenario: First page fails with replies loaded
- **WHEN** the first page fails while the room timeline holds two replies of the thread
- **THEN** the thread buffer still shows those replies and the error is reported

### Requirement: Thread history pagination
In a thread buffer, `P` SHALL request the next page of that thread with `from=<next_batch>` and SHALL NOT request `/messages`. When the thread ended it SHALL show `No more replies to load` and send nothing. Messages: `Loading more replies...`, then `Replies loaded` or `Error loading the thread: <e>`. Point SHALL stay on the same message. While a page of the thread is loading, `P` SHALL only show `Already loading`.

#### Scenario: Next page
- **WHEN** the thread `$root` has `next_batch` `t2` and the user presses `P` in its buffer
- **THEN** a relations request with `from=t2` is sent, no `/messages` request is sent, and the older replies appear above the loaded ones

#### Scenario: End of the thread
- **WHEN** the last page of the thread `$root` had no `next_batch` and the user presses `P` in its buffer
- **THEN** `No more replies to load` is shown and no request is sent

#### Scenario: Point kept
- **WHEN** point is on the reply `$r5` and the user presses `P`
- **THEN** point is still on `$r5` after the page is shown

#### Scenario: Press while loading
- **WHEN** a page of the thread is loading and the user presses `P` in its buffer
- **THEN** `Already loading` is shown and no second request is sent

### Requirement: Thread history on unsupported servers
When a relations request fails with `M_UNRECOGNIZED`, or with status 404 or 405 and no `errcode` or `M_UNRECOGNIZED`, Neoment SHALL show `This server does not support thread history` once per thread. The thread buffer SHALL keep rendering from the loaded timeline, and `P` there SHALL load room history as in a room buffer.

#### Scenario: Old server
- **WHEN** the relations request of thread `$root` answers 404 with errcode `M_UNRECOGNIZED`
- **THEN** `This server does not support thread history` is shown, and the thread buffer shows the replies loaded from the room timeline

#### Scenario: P on an old server
- **WHEN** thread history is not supported and the user presses `P` in the thread buffer
- **THEN** a `/messages` request for the room is sent, as in the room buffer

### Requirement: Late thread pages are dropped
A thread page, thread root or thread list page that arrives after the room stopped being tracked, after the room's messages were cleared, or after the client changed SHALL change nothing and show nothing.

#### Scenario: Thread buffer killed before the page arrives
- **WHEN** the last buffer of a room is killed while a thread page of it is loading, and the page then arrives
- **THEN** no message is added to the room and no re-render happens

#### Scenario: Logged out before the page arrives
- **WHEN** the client is reset while a thread page is loading, and the page then arrives
- **THEN** the page is ignored

### Requirement: Thread-only messages
A root or reply stored from a thread request SHALL be thread-only until the room's timeline (sync or `/messages`) delivers the same event. A thread-only message SHALL be shown in its thread buffer only, and SHALL NOT count as loaded room history, for instance when deciding whether an older message is within the loaded messages.

#### Scenario: Old root hidden in the room buffer
- **WHEN** the root `$root`, far older than the loaded room history, was fetched for its thread buffer
- **THEN** the thread buffer shows `$root` at its top, and the room buffer does not show it

#### Scenario: Room history reaches the root
- **WHEN** `$root` is thread-only and a `/messages` page of the room later returns `$root`
- **THEN** `$root` is shown in the room buffer, at its place in the timeline, with its replies bubble

#### Scenario: Oldest loaded message
- **WHEN** the oldest message of the room timeline is from 2026-12-01 and a thread-only root is from 2025-01-01
- **THEN** the oldest loaded message of the room is still the one from 2026-12-01

### Requirement: Thread list
In a room or thread buffer of a joined room, `M-t` SHALL request `GET /_matrix/client/v1/rooms/<r>/threads?include=all&limit=<neoment-thread-page-size>` (`include=participated` with a prefix argument). It SHALL read one thread with `completing-read` (prompt `Thread: `), keeping the server's order, newest activity first, and open the chosen thread's buffer. It needs no message at point.

#### Scenario: List the threads
- **WHEN** the user presses `M-t` anywhere in the buffer of `!r:s`
- **THEN** `GET /_matrix/client/v1/rooms/!r:s/threads` is sent with `include=all` and `limit=50`, and the threads are offered newest activity first

#### Scenario: Only the user's threads
- **WHEN** the user presses `C-u M-t`
- **THEN** the request has `include=participated`

#### Scenario: Open the chosen thread
- **WHEN** the user picks the thread of root `$root`, which is older than the loaded room history
- **THEN** the thread buffer of `$root` opens with the root taken from the list (no `/event` request) and loads its first page of replies

#### Scenario: From a thread buffer
- **WHEN** the user presses `M-t` in a thread buffer of `!r:s`
- **THEN** the threads of `!r:s` are offered

#### Scenario: No threads
- **WHEN** the room has no threads
- **THEN** `No threads in this room` is shown and nothing is read

#### Scenario: Preview buffer
- **WHEN** the user runs the command in a preview buffer
- **THEN** `Only available in joined rooms` is shown and no request is sent

### Requirement: Thread list entries
Each thread list entry SHALL be `TIME  SENDER: FIRST-LINE  (N replies)` (or `(1 reply)`): TIME is the latest reply's `YYYY-MM-DD HH:MM`, else the root's, SENDER the root sender's display name, FIRST-LINE the root's first line cut to 80 columns, N the server's count. A root from an ignored user SHALL show `TIME  Thread from an ignored user`. Repeated labels SHALL get ` (2)`, ` (3)`...

#### Scenario: Entry
- **WHEN** Alice's root `Release plan` has `count` 4 and its latest reply was sent on 2026-12-20 at 14:05
- **THEN** the entry is `2026-12-20 14:05  Alice: Release plan  (4 replies)`

#### Scenario: Ignored sender
- **WHEN** the root of a thread was sent by an ignored user
- **THEN** its entry names neither the sender nor the text

### Requirement: More threads
When a thread list page has `next_batch`, the last entry SHALL be `Load more threads...`. Choosing it SHALL request the next page with `from=<next_batch>` and ask again with all entries loaded so far. Without `next_batch` there SHALL be no such entry.

#### Scenario: Load more
- **WHEN** the first page has `next_batch` `n1` and the user picks `Load more threads...`
- **THEN** a request with `from=n1` is sent and the question offers the threads of both pages

#### Scenario: Last page
- **WHEN** a thread list page has no `next_batch`
- **THEN** `Load more threads...` is not offered

### Requirement: Thread list on unsupported servers
When the thread list request fails with `M_UNRECOGNIZED`, or with status 404 or 405 and no `errcode` or `M_UNRECOGNIZED`, Neoment SHALL show `This server does not support thread lists`. Any other failure SHALL show `Failed to load the threads: <e>`.

#### Scenario: Old server
- **WHEN** the thread list request answers 400 with errcode `M_UNRECOGNIZED`
- **THEN** `This server does not support thread lists` is shown

#### Scenario: Network error
- **WHEN** the thread list request fails with a timeout
- **THEN** `Failed to load the threads: <e>` is shown

## MODIFIED Requirements

### Requirement: Thread filtering
The room buffer SHALL hide messages that have `thread_root_id`, and thread-only messages. A thread buffer SHALL show the root and the messages in that thread, thread-only or not. In the room buffer, a root with `thread_replies_count > 0` SHALL show a bubble line `↳ <n> reply` or `↳ <n> replies`.

#### Scenario: Root with replies
- **WHEN** a root has 3 thread replies
- **THEN** the room buffer shows the root followed by a `↳ 3 replies` bubble and none of the replies

#### Scenario: Thread-only root
- **WHEN** a root was loaded only for its thread buffer
- **THEN** the room buffer does not show it, and the thread buffer shows it at the top

# Design

## Context

See proposal.md (Why). The current state of the code:

- `neoment-room-render` (`neoment-room.el` ~722-746) loops over `neoment-room--visible-messages`, which are sorted by `neoment-message<` (timestamp, then larger age first). It pushes the marker after a message when `(equal (neoment-message-effective-id message) fully-read)` and `neoment-room--more-after-p` holds for the rest.
- A tracked room keeps every timeline event it handled in `neoment-room-events` (id -> raw event alist, `origin_server_ts` included): messages, edits, reactions, redactions, state events. Ids from `/sync` state blocks are only in `neoment-room-state-ids`, with no body. Only tracked rooms are rendered.
- For an edited message, `neoment-message-id` is the latest edit's id and `effective-id` is the original id (`neoment-events--apply-edit`). So a `fully_read` on the edit event never matches today.
- `neoment-room-event-timestamp` (`neoment-client.el` ~561) already returns an event's timestamp from the raw events table, then from the messages via `neoment-room-find-message`. The unread computation (`neoment-room--marker-covers-p`) already uses it for the same "where is the marker" question.

## Goals / Non-Goals

**Goals:**
- Put the marker at the right place when `fully_read` names a loaded event that is not a rendered message.
- Leave out the marker rather than guess when the event's position is unknown.

**Non-Goals:**
- Fetching the fully-read event or its context from the server (`/context`, `/event`) to place the marker. This would add a request per render for a cosmetic line.
- Showing the marker at the top of the buffer when the fully-read event is older than all loaded messages.
- Changing how `fully_read` is set or sent.

## Decisions

### Pick the anchor message once, before the loop
Add a helper, e.g. `neoment-room--unread-anchor (room messages fully-read)`, which returns the message (compared with `eq`) that the marker follows, or nil:
1. If `fully-read` is nil, return nil.
2. If a message in `messages` has `fully-read` as its effective id, return it. This keeps today's behaviour.
3. Otherwise let `ts` be `(neoment-room-event-timestamp room fully-read)`. If `ts` is a number, return the last message in `messages` (already in timeline order) whose timestamp, defaulting to 0 as the renderer does, is `<= ts`. Otherwise return nil.

The loop then tests `(eq message anchor)` together with `neoment-room--more-after-p rest`, which stays as it is.

*Alternative:* do the comparison inline in the loop, by tracking "last message at or before ts". This is rejected because the exact-match case must win over the timestamp case even when an exact match appears later in the list, and a precomputed anchor keeps the loop simple.

### Compare by timestamp only, ties count as "at or before"
Raw events carry `origin_server_ts`. `unsigned.age` is relative to when each batch was received, so comparing it across events from different syncs is unreliable. Ties go to the message, so the marker goes after messages sent in the same millisecond as the fully-read event. Such a tie is rare and harmless.

*Alternative:* order by position in the sync stream. This is rejected because the client does not record stream order, and adding it would change the data model for a low-severity bug.

### Raw event before message
`neoment-room-event-timestamp` looks in raw events first. For an edit event this gives the edit's own time, not the original message's time. This is correct: the user read up to when the edit happened. The messages lookup is a fallback for a message that has no raw event. Reusing the helper keeps the marker placement consistent with `neoment-room-unread-p`. When `neoment-compose-send` sets `fully_read` to the id of a just-sent event before its sync copy arrives, that id is unknown, so no marker is shown. That is correct, because nothing after the user's own message is unread. Once the event syncs, the id matches exactly.

### Same rule for thread buffers
The helper gets the thread buffer's visible messages, so a `fully_read` in the main timeline places the marker after the newest thread message at or before it. This is consistent with what "new messages" means, and there is no separate code path.

### Unknown event means no marker
State-block ids have no body, and events outside loaded history are absent. In both cases `neoment-room-event-timestamp` returns nil and no marker is drawn. This is the issue's suggested safe default. Loading more history (keyboard command, unchanged) can later make the event known, and the next render places the marker.

## Risks / Trade-offs

- [Clock skew between homeservers can misorder timestamps] → The message list is already sorted by timestamp, so the fallback is consistent with the order the user sees.
- [Raw events table is cleared when a room is untracked] → Rendering happens only for tracked rooms. After re-tracking, history is reloaded and the fallback applies again.
- [Linear scan per render] → One extra pass over the visible messages only when there is no exact match. This is negligible next to rendering.

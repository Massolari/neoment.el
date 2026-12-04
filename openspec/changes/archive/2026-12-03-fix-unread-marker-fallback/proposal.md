# Proposal

## Why

The "New messages" marker in a room buffer is drawn only after the rendered message whose id equals the room's `m.fully_read` event id (issue #87). Other clients and the server can set `m.fully_read` to any event: an edit, a reaction, a redaction, a hidden state event, a thread reply (in the main buffer), or the latest edit of an edited message (whose id is no longer the message's effective id). In all these cases no rendered message matches and the marker silently disappears, even though there are unread messages after the fully-read point.

## What Changes

- When no rendered message has the fully-read id as its effective id, the renderer looks up the timestamp of the fully-read event. It looks first in the room's raw events and then in its messages, as `neoment-room-event-timestamp` already does. It then places the marker after the newest rendered message whose timestamp is at or before that event's.
- When the fully-read event is unknown (not loaded, or known only as a state-block id without a body), or no rendered message is at or before it, no marker is shown. A missing marker is better than one in the wrong place.
- The existing rule that the marker shows only when a visible, non-redacted, non-state message follows it is kept.
- The same anchor rule applies to thread buffers. For example, a fully-read event in the main timeline puts the marker after the newest thread message at or before it.
- No change to keyboard interaction: the marker is still a decoration line, and point and navigation are not affected.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `room-timeline`: a new "Unread marker fallback" requirement is added; the existing "Unread marker" requirement still covers the exact match. When `fully_read` is not a rendered message, the marker falls back to the newest rendered message at or before the fully-read event, and is left out when that event's position is unknown.

## Impact

- `neoment-room.el`: `neoment-room-render` (the marker check at ~722-746) and a new helper that picks the anchor message.
- Reuses `neoment-room-event-timestamp` from `neoment-client.el`. No storage, network or API changes.
- `test/neoment-room-test.el`: new ERT cases for the fallback.

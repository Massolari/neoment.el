# Design

## Context

See proposal.md - Why. Current code (`neoment-events.el`):

- `neoment-events-handle` (around line 800) is the single entry point for room events. `m.room.canonical_alias` (`neoment-events--handle-canonical-alias`) and `m.room.member` (`neoment-events-member-message`) build a message with `neoment-events--state-message`. `m.room.name`, `m.room.topic`, `m.room.avatar` and `m.room.tombstone` only set fields.
- The handler has no idea where an event came from, apart from `is-history`. It is called the same way for:
  - `/sync` `state.events` and `timeline.events` (`neoment-sync--process-joined`, `neoment-sync.el:131-138`);
  - a history page, where `chunk` and `state` are appended and passed together with `is-history` t (`neoment-room-load-history`, `neoment-room.el:1146`);
  - the `u` refresh, which passes filtered `GET /state` events (`neoment-rooms-refresh-room-state`, `neoment-rooms.el:793`).
- The only thing that keeps state messages out of the timeline today is `neoment-room-add-message`, which drops them for untracked rooms (`neoment-client.el:231`). The initial sync and the cache load only see untracked rooms, so they add nothing. Opening a room clears its messages and loads history, so it is also safe. The remaining leaks are a tracked room's limited syncs and the `u` refresh.
- Every handled event id is put in `neoment-room-events` of a tracked room, and a seen id is skipped.

## Goals / Non-Goals

**Goals:**
- One rule for every state message type: timeline events (live and history `chunk`) add text, state-block events never do.
- Texts in the style of the alias text (`<sender> set the room … to …` / `<sender> removed the room …`).

**Non-Goals:**
- Comparing with `unsigned.prev_content` to say "changed from X to Y" or to skip no-op events. The alias text does not do this either.
- Text for other state types (`m.room.join_rules`, `m.room.power_levels`, `m.room.encryption`, `m.room.history_visibility`, `m.space.child`, …). Issue #32 is about the four user-visible ones.
- Invited rooms (stripped state has no timeline).
- Changing the tombstone banner lines.

## Decisions

### D1: Mark state blocks with a dynamic variable

Add `neoment-events--state-block` (defvar, nil). Callers bind it to t around state-block events:
- `neoment-sync--process-joined`: around the `state.events` call only.
- `neoment-room-load-history`: handle `chunk` and `state` in two calls; bind the variable for the `state` call (both still with `is-history` t). The chunk is handled first so its messages win, then the state.
- `neoment-rooms-refresh-room-state`: around its `neoment-events-handle-multiple` call.

While it is non-nil, `neoment-events-handle`:
- does not record the event id in `neoment-room-events` (and does not skip the event when its id was seen — re-applying state is idempotent);
- adds no state message, for all six types.

The membership branch still calls `neoment-events-member-message` (it also updates the display name) but does not add the returned message. Membership changes to `neoment-room-members` still apply.

Alternatives rejected:
- *A new `source` argument to `neoment-events-handle` / `-handle-multiple`.* More call-site churn, and the existing `is-history` already sets the precedent of a flag; but a dynamic variable matches `neoment-events--timeline-limited` and `neoment-events--batch-ids`, which already pass per-batch context the same way and survive the recursive pending-event calls.
- *Drop state messages whose timestamp is older than the newest loaded message.* Wrong for history pages, where old messages are exactly what we want.
- *Only suppress the four new types.* Would leave the existing membership/alias leak, and the issue asks for a consistent rule.

### D2: Do not mark state-block events as seen

If a state-block event were recorded, the same event arriving later in a history `chunk` would be skipped and its text would never show. Not recording it costs nothing: a repeat from another state block only re-applies the same state. A pending reaction/redaction targeting a state event is not affected, since pending events are resolved by id after handling.

### D3: Texts

Built by small helpers next to `neoment-events--aliases`, using `neoment-display-name` of the sender like the alias text:

| Event | Present | Missing/empty |
|---|---|---|
| `m.room.name` (`name`) | `<s> set the room name to <name>` | `<s> removed the room name` |
| `m.room.topic` (`topic`) | `<s> set the room topic to <topic>` | `<s> removed the room topic` |
| `m.room.avatar` (`url`) | `<s> changed the room avatar` | `<s> removed the room avatar` |
| `m.room.tombstone` | `<s> upgraded the room` | — |

- "set … to" matches `set the room aliases to`, which keeps the style uniform.
- The topic's newlines (and `\r`) become single spaces in the message only. The renderer splits a body on newlines and greys only the first line of a state message, so a multi-line topic would look like a normal message. The stored topic is unchanged.
- The avatar text has no URL: an mxc URL is noise to the user.
- The tombstone text omits the body and replacement room because the tombstone lines at the end of the buffer already show them. A tombstone from history adds the text but, as today, no banner.
- No `Membership:`-style prefix: the alias text, which these mirror, has none.

### D4: History keeps adding text

Like alias and membership text, the new texts are added for history `chunk` events, while `is-history` still leaves the current state untouched. This keeps the timeline a faithful history of the room.

## Risks / Trade-offs

- [A server sends a state change only in a limited sync's `state.events` (the change happened inside the gap)] → No text is shown for it. This is the same trade-off as for any message in the gap; paginating back over the gap delivers the event in a `chunk` and shows the text (D2).
- [Rooms that churn their topic or avatar get more state lines] → Same weight as membership lines, which are already shown; `n`/`p` already skip state messages.
- [Behaviour change for alias/membership text from state blocks] → Only removes old, misplaced lines; the history-page `state` of `/messages` is normally empty because the client sends no lazy-loading filter there.

## Migration Plan

None. No cache or API change; rollback is reverting the commit.

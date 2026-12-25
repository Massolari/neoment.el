# Design

## Context

The motivation is in proposal.md. The code today, checked against issue #318:

- `neoment-events-handle` (`neoment-events.el`) has no branch for `m.call.*`, `org.matrix.msc3401.call.member` or `m.rtc.member`, so they fall to `(_ nil)`. A `grep` for `m.call` over `*.el` and `test/*.el` finds nothing.
- `neoment-events--add-state-message` builds a state message with `:is-state t`. It adds nothing inside a state block (`neoment-events--state-block`), and it marks the message redacted when `neoment-events--redacted-state-p` is true. That predicate, and the live redaction branch of `neoment-events--handle-redaction`, only cover `neoment-events--redactable-state-types` (`m.room.name`, `m.room.topic`, `m.room.avatar`). The issue says call lines get "the existing redaction handling" for free. They do not: the call types must be added to that list.
- `neoment-room-add-message` keeps no state message in an untracked room, so call lines only exist in tracked rooms.
- `neoment-notify-add-candidate`, `neoment-notify--suppressed-p` and `neoment-notify--fallback-message` all skip `is-state` messages, so call lines never notify. This is already true, as the issue says.
- `neoment-events-handle-multiple` sorts each batch by `origin_server_ts`, so an invite and its hangup in one sync or one history page are handled in order. History pages arrive newest first, page by page.
- Sync applies `state.events` with `neoment-events--state-block` bound to t and `is-history` nil. History pages apply their `state` with both bound to t. `GET /rooms/<r>/state` (rooms list `u`) is applied as a state block.
- `neoment-room-mode-map` leaves `C` free, but the room command menu already uses `C` for "Set avatar from clipboard" ("Room settings" group). The test `neoment-room-menu-covers-room-keys` and the message-actions requirement "Room command menu entries" both require every key of the room keymap to run the same command in the menu. In the rooms list, `C` is `neoment-create-space`.
- `neoment-icon` falls back to `neoment-plain-icons` when a default Nerd Font glyph cannot be displayed, so a new icon must be in both alists.
- The header line is `(:eval (neoment-room--header-line))`, so it is computed again at each redisplay.
- `neoment-storage` writes each room field explicitly (see `image_packs`, `encrypted`), and the session-management spec lists the exact cached fields.

## Goals / Non-Goals

**Goals:**
- The new behaviour stays inside the existing state message, state slot and storage patterns. No new hooks or buffers.
- Group call state is cheap to check at render time (one hash table walk per room line).

**Non-Goals:**
- A timer that removes the call marker at the exact moment a member expires.
- Fixing the hangup text after the fact when backwards pagination loads an invite older than a hangup that is already shown.
- Using `m.call.invite`'s `lifetime` to mark an unanswered invite as missed when no hangup ever arrives.

## Decisions

### Call text is built when the event is handled

`neoment-events--call-text (room event)` returns the line or nil, and the handler adds it with `neoment-events--add-state-message`. This matches how room state text works. It also keeps rendering unaware of calls.

*Alternative:* store raw call data on the message and compute the text at render time. That would let a hangup line improve once its invite loads from older history. But it would add a new kind of message, and the renderer and the room-list preview would both need to understand it. That is not worth it for a rare case.

### Per-room call table as an in-memory room slot

A new slot `calls` on `neoment-room` (a hash table, `call_id` -> plist `(:caller :invite-ts :answer-ts)`) is marked "in memory only, never written by `neoment-storage`". It is filled only while the room is tracked, by invites and answers from both live sync and history. The entry is removed after its hangup or reject builds a line. The table is cleared from `neoment-client-room-untracked-functions`, as `neoment-events-forget-room-replies` does for the reply cache.

*Alternative (issue's wording):* a global table like `neoment-events--reply-cache`. A slot is simpler. It disappears with the room, and a client reset drops it with no extra hook.

Filling only tracked rooms keeps the table from growing in rooms that keep no lines anyway. A room that becomes tracked reloads its history, and that refills the table.

### Hangup text order

The order is: `invite_timeout` -> missed; known caller hung up and no answer -> missed; answer recorded -> `Call ended, <d>`; else `<sender> ended the call`. Deviation from the issue: an `invite_timeout` hangup whose invite was not seen still says `Missed call from <sender>`, because only the caller sends that reason. The duration uses the server timestamps of the answer and the hangup. The minute rounding is half-up, done in integer arithmetic (`(/ (+ ms 30000) 60000)`), because Emacs `round` rounds half to even.

Missed calls the user placed themselves read `Missed call from <own name>`. This is the issue's text. It can be reworded later without changing anything else.

### Video detection

The call is a video call when `offer.sdp` is a string that matches `^m=video` (multiline, so `\nm=video` and a leading `m=video` both count). Without an offer, or with an SDP that is not a string, it is a voice call.

### Redaction

`m.call.invite`, `m.call.hangup` and `m.call.reject` join `neoment-events--redactable-state-types`. Then `--add-state-message` marks an event that arrived redacted, and `--handle-redaction` redacts a loaded one live. `neoment-events--call-text` checks `neoment-events--redacted-state-p` first and returns `neoment-events--redaction-text`, like `--room-state-text`. Only then does it check `call_id`, because redaction strips the whole content. `m.call.answer` adds no line, so it is not in the list.

### Call members as a saved room slot

A new slot `call-members` (hash table, state key -> absolute expiry ms) is added. `neoment-events--handle-call-member (room event is-history)`:
- returns nil when `is-history` or the state key is not a string;
- computes the expiry from the content (see the matrix-events spec "Call member content formats"). The base time is `created_ts` when it is a number, else `origin_server_ts`, else `neoment--now-ms`;
- removes the key when the content is empty, has an empty `memberships`, has a non-`m.call` `application`, or has expired; otherwise it stores the expiry;
- drops the other members that have expired (`neoment-room-prune-call-members`);
- returns non-nil only when `neoment-room-call-active-p` changed (compared before and after, at one `now`), so a device refreshing its membership causes no re-render.

It runs in state blocks too, because it adds no message. The rooms list `u` (`neoment-rooms-refresh-room-state`) applies `org.matrix.msc3401.call.member` and `m.rtc.member` from `GET /rooms/<r>/state` as well, and its state snapshot includes whether a call is active, so a call found by the refresh counts as new state and re-renders.

`neoment-room-call-active-p (room &optional now-ms)` lives in `neoment-client.el`. It returns non-nil when some stored expiry is greater than NOW-MS (default `(neoment--now-ms)`). It is read-only, so rendering never changes the room: `neoment-rooms-render` passes its own `now` (in ms) down to the room lines. Expired entries are dropped by the call member handler, are not written to the cache, and are dropped when the cache loads.

`created_ts` and the relative `expires` of legacy memberships go beyond the issue. matrix-js-sdk computes expiry this way (`created_ts ?? origin_server_ts`), and Element Call sends these fields.

Storage writes `call_members` as an object, with state key strings as keys, the same way `image_packs` writes its keys. On load, entries that are already expired or not numbers are dropped.

### Display

- Header line: ` [call in progress]` goes right after the name, before ` - <topic>`, in room and thread buffers. It is text, not an icon, so it reads clearly in a terminal and in the header without a Nerd Font.
- Room line: ` <call icon>` goes right after the name, before the time, in a new face `neoment-room-call` (inherits `success`). Spaces tree child lines use the same function. Invited rooms have no call members and show nothing.
- Icons: `call` is added to `neoment-default-icons` (Nerd Font phone, `nf-md-phone` U+F03F2) and to `neoment-plain-icons` (`☎`).

### Key: `Z` instead of `C`

`C` cannot be used in the room buffer. The menu's `C` is taken, and the menu must mirror every keymap key (spec and test). Moving "Set avatar from clipboard" would break an existing key, which matters to a keyboard-only user. Every lowercase letter is used in the keymap or the menu, and the only free uppercase letters in both are `Q` and `Z`. `Q` reads as "quit" in Emacs, so `Z` is used. `Z` is also free in the rooms list, so both buffers share one key.

### URL

`neoment-call-url-format` is a `defcustom` string in `neoment-config.el`. The command does `(browse-url (string-replace "%s" (url-hexify-string room-id) neoment-call-url-format))`. Plain substitution, not `format`, keeps a literal `%` (such as `%23`) in the format working. The room id is taken from `neoment--room-id`, which thread buffers also set. `url-hexify-string` encodes `!` and `:`. Element Web decodes the hash route, so `#/room/%21abc%3As` opens the room.

## Risks / Trade-offs

- [A member that drops off without sending `{}` keeps the marker until it expires (up to 4 hours by default)] → Element Call uses delayed leave events (MSC4140), so the server usually sends `{}`. The expiry caps the rest.
- [The marker stays on screen after expiry until the next render] → The header line updates at each redisplay. The rooms list updates at its next render, which any sync of any room triggers. No timer was added, to keep the change small.
- [History paginated backwards can show a hangup as `<sender> ended the call` when its invite is on an older page] → This only affects old history. The live flow and single pages are correct.
- [`Z` is not mnemonic] → It is listed in `?`, in the room command menu with its label, and in the rooms list. The binding is a plain keymap entry, so users can rebind it.
- [An encrypted room's call events arrive as `m.room.encrypted`] → Neoment does not decrypt, so those calls show nothing, as other encrypted events do today. Call member state is never encrypted, so the group call marker still works.

## Migration Plan

None. An older cache has no `call_members` and loads with no call members. The next sync or state refresh fills them.

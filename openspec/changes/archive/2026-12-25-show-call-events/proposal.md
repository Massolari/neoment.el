# Proposal

## Why

Neoment drops every call event without a trace (issue #318). A voice or video call in a direct chat, even a missed one, leaves nothing in the room buffer, and nothing shows that a group call is running in a room. Neoment cannot place calls, since Emacs has no WebRTC. It can still make calls visible and pass the user to a client that can join them.

## What Changes

- 1:1 VoIP events (`m.call.invite`, `m.call.hangup`, `m.call.reject`) add one-line state messages to the timeline: `<sender> started a voice call` / `… a video call`, `Call ended, <duration>`, `Missed call from <caller>`, `<sender> ended the call`, `<sender> declined the call`. `m.call.answer` adds no line. It only records the answer time, which the hangup line uses. Signalling-only types (`m.call.candidates`, `m.call.select_answer`, `m.call.negotiate`, `m.call.sdp_stream_metadata_changed`) still add nothing. These lines follow the existing state-message rules: they render from history pages, they are never desktop notification candidates, and an untracked room keeps none of them. Call events that arrive redacted, or are redacted later, show the redacted text.
- MatrixRTC / Element Call member state (`org.matrix.msc3401.call.member`, plus `m.rtc.member` used as a state type) is tracked per room as a set of member devices with expiry times. It adds no timeline line. History pages do not change it. It is saved in the room cache, so a call that is running survives a restart.
- The rooms list shows a new `call` icon on the line of every room with an ongoing group call. The room and thread header lines show ` [call in progress]` after the room name.
- A new user option, `neoment-call-url-format`, holds the URL a call opens at. The default is `https://app.element.io/#/room/%s`, where `%s` is the URL-encoded room id.
- A new command, `neoment-room-open-call`, opens that URL with `browse-url` for the current room. It works from anywhere in the buffer, needs no mouse, and is available even when no call is running. It is bound to `Z` in room and thread buffers and in the room command menu ("Room" group). A rooms-list command, `neoment-rooms-open-call`, does the same for the room on the current line and is also bound to `Z`. The issue suggested `C`, but in the room command menu `C` is already "Set avatar from clipboard". See design.md.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `matrix-events`: new requirements for 1:1 call event timeline text (texts, duration, missed-call rules, the per-room call table, ignored signalling events, redaction) and for call member state (session and legacy formats, expiry, leaving, history and state blocks).
- `room-timeline`: the room and thread header line shows the call marker while a group call is active.
- `rooms-list`: the room line shows the call icon while a group call is active, and `Z` opens the call of the room on the line.
- `message-actions`: `Z` in the room keymap and the room command menu opens the room's call in a browser, with the URL format option.
- `session-management`: the cached joined room gains a `call_members` field. Expired entries are dropped when the cache loads.

## Impact

- `neoment-events.el`: new `m.call.*` and call member branches in `neoment-events-handle`, call text builder, the call types added to the redactable state types.
- `neoment-client.el`: new in-memory `calls` slot and saved `call-members` slot on `neoment-room`, `neoment-room-call-active-p`, and clearing the call table when a room is untracked.
- `neoment-room.el`: header line marker, `neoment-room-open-call`, keymap and menu entry.
- `neoment-rooms.el`: call icon on room lines, `neoment-rooms-open-call` and its key.
- `neoment-config.el`: `call` entry in `neoment-default-icons` and `neoment-plain-icons`, new option `neoment-call-url-format`. `neoment-faces.el`: new face `neoment-room-call`.
- `neoment-storage.el`: save and load `call_members`.
- Tests in `test/neoment-events-test.el`, `test/neoment-room-test.el`, `test/neoment-rooms-test.el`, `test/neoment-actions-test.el` and `test/neoment-foundation-test.el` (or wherever the cache field tests live).
- No new dependencies and no new HTTP requests. Neoment sends no call events.

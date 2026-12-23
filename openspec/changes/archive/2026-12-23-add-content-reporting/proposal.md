# Proposal

## Why

Reporting a message, a room or a user to the homeserver admins is the one moderation step every member can take, and the usual way to flag spam, abuse or illegal content. neoment can kick, ban and redact, which only moderators can do, but cannot report, so a neoment user has to switch to another client. Issue #255 left reporting out of scope; this change (issue #310) adds it, from the keyboard and from point.

## What Changes

- New API wrappers for the three Matrix report endpoints: `POST /rooms/{roomId}/report/{eventId}` (event), `POST /rooms/{roomId}/report` (room, spec v1.13) and `POST /users/{userId}/report` (user, spec v1.14). An empty reason is left out of an event report.
- `!` in room and thread buffers reports the message under the cursor (its original event id), after a confirmation that previews the message and an optional reason. The user's own messages are refused; a local echo is refused as every message command already does.
- New commands to report the current room and to report a user (the sender at point, or a member read with `completing-read` with a prefix argument or off a message). Both require a non-blank reason and a joined room, and refuse the user's own account.
- One result handler: success says the report was *sent* (the server may ignore it); `M_UNRECOGNIZED` or a bare 404/405 from the room or user endpoint says the homeserver does not support that report; `M_NOT_FOUND` on an event report says the server could not find the message; other errors show the server message.
- Room command menu: `!` `Report message` in the *Message* group, and a new `&` `Report` entry in the *Moderation* group that opens a small report menu (`m` message, `r` room, `u` user). Report entries are never inapt.
- **BREAKING (menu key)**: in the room command menu, *Toggle read-only* moves from `!` to `%`, because the menu lists every room-buffer key under that same key and `!` now reports a message. The `!` key of the room info buffer keeps toggling read-only.
- Room info: `RET` on another user's member, invited or banned line also offers `Report`; it is not offered on the user's own line.
- README documents the new key, menu entries and room info action.

## Capabilities

### New Capabilities
<!-- None: reporting fits the existing message and moderation capabilities. -->

### Modified Capabilities
- `message-actions`: new "Report a message" requirement; `!` added to the room mode message keys; the room command menu gains the report entries and moves toggle read-only to `%`; local echo refusal covers `!`.
- `room-moderation`: new requirements for reporting a room, reporting a user, the report requests, the report result (including unsupported endpoints), and that reporting needs no power level but a joined room.
- `room-info`: the member actions offered by `RET` include `Report` for other users.

## Impact

- `neoment-http.el`: `neoment-api-report-event`, `neoment-api-report-room`, `neoment-api-report-user`.
- `neoment-moderation.el`: reason prompt, result handler, `neoment-moderation-report-room`, `neoment-moderation-report-user`.
- `neoment-room.el`: `neoment-room-report`, `neoment-room-report-room`, `neoment-room-report-user`, `neoment-room-report-menu`, the `!` binding and the room command menu.
- `neoment-room-info.el`: `neoment-room-info--member-actions`.
- Tests in `test/neoment-moderation-test.el`, `test/neoment-actions-test.el` (including the existing menu test that expects `!` to toggle read-only) and the room info member action tests.
- `README.md`. No new user options, no new dependencies, no `/versions` fetch.

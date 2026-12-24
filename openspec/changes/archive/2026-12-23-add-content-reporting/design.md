# Design

## Context

See proposal.md for motivation. Relevant current code:

- `neoment-http.el`: `neoment-api-request` and `neoment-api-room-path` (which percent-encodes every segment with `neoment-api-encode`). `neoment-http-request` already sends `{}` for a POST whose `:json` is nil, so "leave out an empty reason" is just `:json (and non-empty `((reason . ,reason)))`, the pattern `neoment-api--membership` and `neoment-api-knock` use. Error plists carry `:status`, `:errcode` and `:error`; `neoment-http-error-message` reads them.
- `neoment-moderation.el`: `neoment-moderation-kick`/`-ban` are the model: `neoment-moderation--ensure-joined`, a target from `neoment-moderation--target` (which falls back to `neoment-moderation--read-member`), a label from `neoment-moderation--member-label`, `y-or-n-p`, `read-string`, then the request with a callback that shows success or calls `neoment-moderation--report-error`. All prompts run synchronously in the command, before the request, so the "prompt later" machinery is not needed.
- `neoment-room.el`: `neoment-room-message-at-point` already refuses a local echo with `This message is not in the room yet` (echoes are not room messages, so a room message always has a server event id) and shows `No message under the cursor` elsewhere. `neoment-room--moderation-target` returns the sender at point or nil (prefix argument / no message). `neoment-room--ensure-room-buffer` rejects preview buffers; thread buffers use `neoment-room-mode` with `neoment--room-id` set, so a room command works there unchanged. After an edit, `neoment-message-id` is the latest edit's id and `neoment-message-effective-id` (the `:id` of `edit-data`) is the original event id (used by redact and replies); see `neoment-events--apply-edit`.
- `neoment-room-mode-map` does not bind `!`. **But** `neoment-room-menu` already uses `!` for *Toggle read-only* in its *Room settings* group, and the spec (and the test `neoment-room-menu-covers-room-keys`) require every room-buffer key to appear in the menu under the same key. The room info buffer also binds `!` to toggle read-only.
- `neoment-room-info--member-actions` returns an alist of (LABEL . FUNCTION (room-id user)).

## Goals / Non-Goals

**Goals:**
- Report from point with one key, in room and thread buffers; room and user reports reachable from the menu and the room info buffer, all keyboard-only.
- One shared reason prompt and one result handler for the three reports.

**Non-Goals:**
- Probing `/_matrix/client/versions`; ignoring the reported user; any admin-side handling.
- Reporting from preview buffers (the user is not joined; the server checks membership).

## Decisions

### `!` reports a message; menu read-only moves to `%`
The issue's key `!` is free in the room map and reads as "flag this". Because the menu mirrors map keys, `M !` must also report, so the menu-only *Toggle read-only* entry moves to `%`, which is Emacs' toggle-read-only key in Buffer Menu and Ibuffer. The room info buffer keeps `!` for read-only: it is a different buffer whose keys already differ from the room buffer (`d`, `k`, `a`), and changing it would break a documented binding for no gain.
*Alternatives:* a different report key (`$`, `&`, `Z`) — none is as mnemonic and the issue asked for `!`; keeping both on `!` — impossible in one transient group set and would break the menu/key invariant.

### Room and user reports in a small report menu
`neoment-room-report-menu` (transient) with `m` message, `r` room, `u` user, reached from the *Moderation* group under `&`. This keeps the main menu to one new key and groups all reporting in one place, as the issue suggested. No direct room-buffer keys for room/user reports. The menu entries have no `:inapt-if` predicate.
*Alternative:* two entries straight in the *Moderation* group — costs two of the few remaining free menu keys.

### Where the code lives
- `neoment-http.el`: `neoment-api-report-event (room-id event-id reason callback)`, `neoment-api-report-room (room-id reason callback)`, `neoment-api-report-user (user-id reason callback)`, next to `neoment-api-redact`. A shared `neoment-api--reason-body (reason)` returns `((reason . R))` or nil for a nil/empty reason. Room and user reports always have a reason, but the helper keeps the three identical.
- `neoment-moderation.el`:
  - `neoment-moderation--read-report-reason (target &optional required)`: `read-string` with `Reason for reporting TARGET: ` (or `Reason for reporting this message (optional): ` for the event case, passed as TARGET by the caller); with REQUIRED, loop while `string-blank-p`, re-prompting with `A reason is required. ` prepended. `C-g` propagates `quit`, which aborts the command as usual.
  - `neoment-moderation--report-result (result kind what)`: KIND is `event`, `room` or `user`; WHAT is the label. Success → `neoment-notify--message` `Reported WHAT to your homeserver admins`. Errors: for `room`/`user`, `M_UNRECOGNIZED`, or status 404/405 with nil errcode → `Your homeserver does not support reporting rooms|users`; for `event`, `M_NOT_FOUND` → `The server could not find this message`; else `Failed to report WHAT: <neoment-http-error-message>`. All via `neoment-notify--error`. Not reusing `neoment-moderation--report-error`, whose `M_FORBIDDEN` wording ("Not allowed to … in ROOM") does not fit reports.
  - `neoment-moderation-report-room (room-id)`: ensure joined → `y-or-n-p` → required reason → request.
  - `neoment-moderation-report-user (room-id &optional user-id)`: ensure joined → target via `neoment-moderation--target` with prompt `Report member: ` → refuse own id (`You cannot report yourself`) → `y-or-n-p` with the member label → required reason → request. Usable from room info as a (room-id user) action.
- `neoment-room.el`:
  - `neoment-room-report`: ensure room buffer → `neoment-room-message-at-point` (handles echo / no message) → refuse own (`neoment-message-sender` = `neoment-user-id`) → `y-or-n-p` with preview and sender label → optional reason → `neoment-api-report-event` with `neoment-message-effective-id` (the original event id) → `neoment-moderation--report-result` with kind `event`, label `the message`. No `ensure-joined` check: a room buffer is always a joined room (or the message lookup fails), and the server checks membership anyway.
  - `neoment-room--report-preview (message)`: first non-blank line of `neoment-room--body-text`, trimmed, `truncate-string-to-width` 40 with `…` (shared with the pinned label through `neoment-room--first-line`); empty → `neoment-message-attachment-label`; still empty → nil (question drops the quoted part). A redacted message (`neoment-message-was-redacted`) has nil too: its body is the redaction notice, not what was sent, so it gets the short question.
  - `neoment-room-report-room` and `neoment-room-report-user` (the latter passing `neoment-room--moderation-target`).
  - `!` in `neoment-room-mode-map`; menu changes above.
- `neoment-room-info.el`: add `(cons "Report" #'neoment-moderation-report-user)` before `Copy user id` for joined, invited and banned lines; not on the own line. Banned users are offered too: a ban does not stop the abuse from being worth reporting to the server.

### Dependencies between files
`neoment-room.el` and `neoment-room-info.el` already `(require 'neoment-moderation)`, and `neoment-moderation.el` requires `neoment-http`, so no new `require` or `declare-function` is needed. `neoment-room--body-text` lives in `neoment-room.el`, so the preview helper stays there rather than in `neoment-moderation.el`.

## Risks / Trade-offs

- [`M !` muscle memory for read-only now reports a message] → the report asks `y-or-n-p` before anything is sent, so a mistaken `M !` is harmless; README and the menu label show the new `%`.
- [A 404 without errcode from the event endpoint is ambiguous] → only the room/user endpoints map a bare 404/405 to "not supported"; on the event endpoint it falls to the generic message.
- [A server that accepts and ignores a report] → success text says only that the report was sent to the admins.
- [Synapse answers an unknown room/user with `M_NOT_FOUND`] → not treated as "unsupported"; the server's message is shown.

## Migration Plan

None beyond the menu key move, documented in README. Rollback is reverting the change.

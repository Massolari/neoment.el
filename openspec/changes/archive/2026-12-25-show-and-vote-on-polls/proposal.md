# Proposal

## Why

Neoment drops every poll event (issue #313). `m.poll.start` has no branch in `neoment-events-handle` and has no `body`, so a poll posted from Element or FluffyChat leaves nothing in the room buffer, and the user cannot even see that a question was asked. Reading a poll, seeing its results and voting from point is the useful part. Creating polls can come later.

## What Changes

- Poll start events (`m.poll.start` and the unstable `org.matrix.msc3381.poll.start`) add a timeline message. Its content is the question, so room list previews, reply quotes and desktop notifications show the question text. The message has a new `poll` slot: kind, `max_selections`, answers, the responses seen and the ends seen. A start event that cannot be parsed as a poll shows its text fallback as a plain message. A start event with a thread or reply relation follows the usual message rules. Edits of polls are ignored, both an `m.replace` on a poll start and an `m.room.message` edit that targets a poll.
- Poll responses and ends (`m.poll.response` / `m.poll.end` and their unstable names) are recorded on the poll they reference. They add no timeline line. A response or end whose poll is not loaded becomes pending in a tracked room and is dropped in an untracked room, as reactions are. Re-delivered events are counted once.
- A pure tally function applies the spec rules. Only each user's latest response counts. Responses after the first valid end are ignored. Selections are cut to `max_selections`, and unknown answer ids are ignored. An empty or invalid selection is a spoiled vote. An end counts only when it comes from the poll's sender or from a user allowed to redact the poll. Undisclosed results stay hidden until the poll ends.
- Redacting a response removes that vote, so the user's previous kept response counts again if there is one. Redacting an end removes it. Redacting the poll start turns it into the usual redaction text.
- When a poll is first rendered in a tracked room buffer, all its responses and ends are fetched with `GET /_matrix/client/v1/rooms/{roomId}/relations/{eventId}/m.reference`. The fetch follows `next_batch` up to a page cap and keeps only poll events. Until it finishes, the poll says its results may be incomplete. A failed fetch keeps the partial tally and says so.
- Rendering: the question line has a poll icon. Then comes one line per answer with a radio (`( )`/`(•)`) or checkbox (`[ ]`/`[x]`) marker for the user's choice, a bar, the count and the percentage while results are visible. A status line follows (vote count, undisclosed notice, ended state, incomplete notice). Winning answers of an ended poll are highlighted. Answer lines carry `neoment-poll-answer` and the keymap `neoment-room-poll-answer-map`, so `RET` on an answer votes from point. Read-only renders (preview, search) get no keymap.
- New command `neoment-room-poll-vote`. On an answer line it toggles that answer. Elsewhere on a poll it reads the choice with completion. It sends a full `m.poll.response` and records it at once. It is bound to **`Q`** in the room keymap and in the room command menu (Message group). The issue asked for `v`, but `v` is now `neoment-room-list-pinned`. See design.md.
- New command `neoment-room-poll-end` ends the poll at point after confirmation. Only the poll's sender or a user who may redact it can end it. It sends `m.poll.end` with a text fallback naming the top answer. It is in the room command menu only, as `M-q` "End poll" (the issue's `x` is now "Pin or unpin"). The entry is inapt unless point is on an open poll the user may end.
- `neoment-room-edit` refuses polls ("Polls cannot be edited") and `neoment-room-forward` refuses polls ("Polls cannot be forwarded"). Either action would otherwise send the question as plain text.
- The cached last message keeps its `poll` data.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `matrix-events`: poll start parsing (stable and unstable keys, defaults, fallback), poll responses and ends with pending and dedup rules, the tally rules, redaction of poll events, ignored poll edits, and loading relations through `/relations`.
- `room-timeline`: poll rendering (question, answer lines, markers, bars, status line, undisclosed and incomplete notices, winners) and the answer keymap.
- `message-actions`: voting from point and with completion (`Q`, `RET` on an answer), ending a poll from the menu, permissions, and edit and forward refusing polls.
- `session-management`: the cached message keeps its poll.

## Impact

- `neoment-client.el`: `poll` slot on `neoment-message`. New `neoment-room-member-may-redact-p (room user sender)`, which checks another user's power to redact. The existing `neoment-room-can-redact-p` only checks the logged-in user.
- `neoment-events.el`: poll content parser, `m.poll.*` branches, response and end recording, `neoment-events-poll-tally`, redaction branches, poll start handled through `neoment-events--handle-message`, and `neoment-events--apply-redaction` clearing the poll.
- `neoment-http.el`: `neoment-api-relations`.
- `neoment-room.el`: poll lines in `neoment-room--message-lines`, relation loading, `neoment-room-poll-answer-map`, the two commands, `Q` binding, menu entries, `neoment-room--may-end-poll-p`, and the edit and forward guards.
- `neoment-faces.el`: `neoment-poll-selected`, `neoment-poll-winner`, `neoment-poll-bar`, `neoment-poll-status`. `neoment-config.el`: `poll` icon in both icon alists.
- `neoment-storage.el`: save and load `poll`.
- `README.md`: polls section, `Q` key, `M-q` menu entry.
- Tests: new `test/neoment-polls-test.el`, plus the menu coverage test in `test/neoment-actions-test.el`.
- Out of scope: creating polls, editing polls, poll history views, per-answer voter lists, and polls in encrypted rooms.

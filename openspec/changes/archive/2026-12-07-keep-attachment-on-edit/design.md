# Design

## Context

- `neoment-compose-message-content` already supports an edit with an attachment. With `:replace` and `:attachment` it puts msgtype, `filename`, `url` and `info {mimetype, size}` in `m.new_content`, keeps the outer content an `m.text` `"* "` fallback, and for a blank caption uses the filename (or `attachment`) as body with no `format`/`formatted_body`. Only the entry point is missing: `neoment-room-edit` calls `neoment-compose-open` without `:attachment`.
- A timeline message's attachment (`neoment-message-attachment`, built by `neoment-events--attachment`) is not in compose shape. `:url` is the HTTP download URL and the mxc is in `:mxc-url`. It also holds `:size` (for images too, after this change: the parser used to drop it for images), `:width`, `:height`, `:duration` and a `:thumbnail` plist (`:mxc-url`, `:width`, `:height`, `:mimetype`). Messages restored from the cache may hold values saved before attachment info was validated.
- `neoment-room-forward` already converts that plist into compose shape inline (mxc check, string filename/mimetype, natnum size).
- For an edited message, the slot holds the attachment of the version shown, which is the outer one when an earlier broken edit had no usable attachment. `neoment-message-content` is the plain `body` of that version.
- The timeline (`neoment-room--attachment-bubble`) treats `body` as "no caption" when it equals `:filename`, or, with no filename, when `neoment-room-filename-p` says it looks like a file name for the mimetype.
- Location attachments have a `geo:` `:url`, no `:mxc-url`, and compose cannot send `geo_uri`.

## Goals / Non-Goals

**Goals:**
- One conversion from a timeline attachment to a compose attachment, used by edit and forward.
- The edit prefill matches what the timeline shows as caption.

**Non-Goals:**
- Replacing the attachment of an edit with a new upload.
- Editing stickers. An `m.sticker` cannot be validly replaced by an `m.room.message` edit. This is not fixed here (see Risks).
- Changing how received edits are displayed (the fallback to the outer attachment in `neoment-events.el` stays).
- Prefilling the caption from `formatted_body` (edits keep prefilling the plain `body`, as for text messages).

## Decisions

1. **Pass the attachment from `neoment-room-edit`; keep `neoment-compose-message-content`'s edit logic.** The compose layer already produces the right event. Only the entry point and the prefill change. *Alternative:* have `neoment-compose-send-and-close` read the attachment from the relation's message. Rejected because the compose buffer name and the "empty buffer with an attachment can be sent" rule both key off `neoment-compose--attachment`, so it must be set when the buffer opens.

2. **New helper `neoment-room--compose-attachment (attachment &optional body)` in `neoment-room.el`, used by edit and forward.** It returns nil unless `:mxc-url` passes `neoment-events-mxc-p`. Otherwise it returns `(:type :url <mxc> :filename :mimetype :size :width :height :duration :thumbnail)`, keeping each value only when it is valid: string filename/mimetype, natnum size/duration, positive-integer width/height, a thumbnail only with an mxc url. When `:filename` is not a non-empty string and BODY satisfies `neoment-room-filename-p` for the mimetype, BODY becomes `:filename`. Forward passes no BODY, so its filename rule ("only when the original has a non-empty string filename") is unchanged. *Alternative:* copy the raw `info` from the stored event (`neoment-room-events`). Rejected because raw events are not persisted, so messages restored from the cache would lose it, and the parsed plist is always there.

3. **Use the old body as filename only for edits.** Without a `filename` field, a Matrix body is the file name. Carrying it as `filename` means a cleared caption falls back to the real name, not `attachment`. Adding a `filename` equal to the body does not change how any client shows the message. The same `neoment-room-filename-p` heuristic as the timeline is used, so a real caption on an old-style message is not mistaken for a name.

4. **Prefill rule lives in `neoment-compose-open`.** In edit mode with an attachment whose `:filename` equals the message content, insert nothing. Combined with decision 3, this covers both the "body = filename" and the "no filename, body looks like a file name" cases without compose needing the heuristic.

5. **Optional `info` keys in `neoment-compose-message-content`.** `w`, `h`, `duration`, `thumbnail_url` and `thumbnail_info` (with only the present `w`/`h`/`mimetype`) are appended only when the plist has them. `mimetype` and `size` keep their always-present/null behavior. Uploads carry none of the extra keys, so new messages are unchanged.

6. **Refuse location edits in `neoment-room-edit`** with `neoment-notify--error "Location messages cannot be edited"`, checked after the ownership check and before `neoment-room--ensure-can-post`. *Alternative:* teach compose to send `geo_uri`. Rejected as out of scope for a small fix, and neoment never sends locations itself.

## Risks / Trade-offs

- [Sticker edits stay broken: `e` on an own sticker sends an `m.room.message` `m.replace`, which servers and clients ignore because the event types differ.] → Not changed here. The message struct does not record the event type. Noted for a separate issue.
- [The filename heuristic may treat a one-word caption like `notes.txt` on a `text/plain` file as the name.] → It matches what the timeline already shows. Sending it back as `filename` keeps the display identical.
- [Forward now also sends `w`/`h`/`duration`/thumbnail.] → These are values from the original event, validated the same way. Other clients get better layout. Covered by the Forward scenario.
- [A location whose `geo_uri` does not parse has a nil attachment, so `e` does not refuse it and the edit turns it into a text message.] → Accepted edge case: such a location shows no usable map link anyway.
- [Image messages cached before this change have no `:size`, so editing or forwarding them sends `"size": null` until the cache is refreshed from the server.] → Harmless: `size` is optional for clients, and null is already sent for attachments without a size.

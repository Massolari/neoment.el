# Design

## Context

See proposal.md (Why). The relevant code today:

- `neoment-room-forward` (`neoment-room.el`, around line 1524) builds the attachment plist `(:filename :url :mimetype :size)` from the message attachment. It cleans up `:mimetype` and `:size` (issue #67) but passes `:filename` as it is and drops `:type`.
- `neoment-compose-message-content` (`neoment-compose.el`, around lines 120-129) sets `msgtype` from `(neoment-compose-msgtype mimetype)` and always appends `(filename . ,(plist-get attachment :filename))`. Elsewhere in this file nil means JSON null only when written as `:null`, so a nil value reaches `json-serialize` as an empty object, `{}`.
- `neoment-events--attachment` (`neoment-events.el`, around line 507) sets `:type` to `image`, `file`, `audio`, `video` or `location`. A sticker is mapped to `image` (line 615). `:filename` is read as it is from `content.filename`.
- Uploads (`neoment-media.el`, around line 685) give `(:filename :url :mimetype :size)`, which always has a filename and has no `:type`.

## Goals / Non-Goals

**Goals:**
- Never write `"filename":{}`, whoever builds the attachment plist.
- Let any caller state the attachment kind with `:type`, and have forwarding use it.

**Non-Goals:**
- Forwarding stickers as `m.sticker` events. Forwarding stays `m.room.message`, and a sticker becomes `m.image`.
- Forwarding `info.w`/`h`, `duration` or thumbnails. Only `mimetype` and `size` are forwarded today.
- Changing how a missing mimetype or size is sent. They stay `null` in `info`, as the current spec says.
- Forwarding location messages. They have no mxc url, so forwarding sends text only, as it does now.

## Decisions

1. **Leave out `filename` in the compose layer, not only in forward.** `neoment-compose-message-content` appends `filename` only when `(plist-get attachment :filename)` is a non-empty string. This one place covers forward, edits with an attachment and any future caller. Alternative: filter only in `neoment-room-forward`. Rejected, because another caller that passes a nil filename would bring the bug back. Forward also checks the filename with `stringp`, like the mimetype check from issue #67, so its plist only ever holds clean values.

2. **`neoment-compose-msgtype` gets an optional second argument, TYPE.** The signature becomes `(neoment-compose-msgtype MIMETYPE &optional TYPE)`. When TYPE is one of the symbols `image`, `video`, `audio` or `file`, it returns the matching msgtype. Otherwise it falls back to the current mimetype logic. Callers that pass only a mimetype, and the existing tests, behave the same. The mapping is a `cond` that checks TYPE with `eq` against the four symbols, ahead of the mimetype clauses, inside `neoment-compose-msgtype`. Alternative: a reverse lookup in `neoment-events-attachment-types`. Rejected, because `neoment-compose.el` does not require `neoment-events`, and that alist also holds `location`, which must not map to a msgtype here. Adding the require only for a four-entry mapping is not worth the extra coupling.

3. **TYPE is a symbol, not a msgtype string.** It uses the same values as the parsed attachment `:type`, so forward passes `(plist-get attachment :type)` without converting it. An unknown value, such as a string or `location`, falls back to the mimetype, so a malformed saved value cannot signal an error.

4. **Forward passes `:type` always.** For a sticker the parser already gives `image`, so no special case is needed.

## Risks / Trade-offs

- [A saved message whose `:type` disagrees with its mimetype, such as type `file` with mimetype `image/png`, now forwards with the type's msgtype.] → This is what the issue asks for. The type comes from the original `msgtype`, which is what the sender chose.
- [`m.image`/`m.video` without `info.mimetype` may render worse in some clients than `m.file`.] → The Matrix spec allows it, and showing an image as an image is the better result.

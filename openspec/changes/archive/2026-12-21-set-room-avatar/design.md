# Design

## Context

#255 put the room settings in `neoment-moderation.el`: `neoment-moderation--set-state-text` drives name and topic (joined-room check, `neoment-moderation--state-check` against `neoment-room-can-send-state-p`, prompt, `neoment-api-send-state`, `neoment-moderation--report-error`). The room info buffer (`neoment-room-info.el`) and the room menu (`neoment-room-menu` in `neoment-room.el`, *Room settings* group with `:inapt-if-not` predicates) call thin wrappers around these functions.

Media pieces already exist in `neoment-media.el`: `neoment-media-upload` (upload, mimetype from the file name), `neoment-media--image-mimetype` (content sniffing for PNG/JPEG/GIF/WebP, then `file`), and `neoment-media-clipboard-png` (clipboard to a PNG file, returns nil or an error message).

Avatar caching was fixed by #150/#151/#75: downloaded images are stored under a name derived from the mxc hash, so a new `mxc://` URL never hits a stale file. The room info buffer re-renders on sync through `neoment--after-sync`, and when the sync delivers `m.room.avatar` the room's `avatar-url` is updated by `neoment-events`.

## Goals / Non-Goals

**Goals:**
- Set (file or clipboard) and remove the room avatar from the room info buffer and the room menu, with the same permission check and error wording as name and topic.
- The new avatar or `No image` appears right after the server accepts the change.

**Non-Goals:**
- Cropping, resizing or converting the image before upload.
- Checking the server's `m.upload.size` limit up front; the server's upload error is shown instead.
- Binding avatar keys in the room buffer's own keymap (name and topic are not bound there either; the menu covers them).
- Space avatars from the space buffer.

## Decisions

**Commands live in `neoment-moderation.el`.** `neoment-moderation-set-avatar`, `neoment-moderation-set-avatar-from-clipboard` and `neoment-moderation-remove-avatar` take a room id, next to `neoment-moderation-set-name`/`-set-topic`. A shared `neoment-moderation--upload-avatar (room-id file &optional cleanup)` does validation, upload, the state event and the local update; the clipboard command only produces the temp file and passes a cleanup that deletes it. `neoment-media` requires `neoment-room`, which requires `neoment-moderation`, so a top-level `(require 'neoment-media)` would be a cycle: `neoment-moderation.el` instead declares the `neoment-media` functions it uses with `declare-function` and loads `neoment-media` at runtime with `(require 'neoment-media)` inside the upload and clipboard functions. Alternative: put the commands in `neoment-media.el` — rejected, the permission and error helpers are in moderation.

**Permission check reuses `neoment-moderation--state-check`** with event type `m.room.avatar` and action `change the avatar` for set and remove alike, so the refusal is `You need power level <n> to change the avatar in <room>` (power level vs `events["m.room.avatar"]`, else `state_default`, from `neoment-power-levels-from-content`). It runs after `neoment-moderation--ensure-joined` and before `read-file-name`, the clipboard read or `y-or-n-p`. Request errors go through `neoment-moderation--report-error` with action `change the avatar` (so `M_FORBIDDEN` still gets the `Not allowed to ...` wording if the cached levels were stale).

**Validation by content, not extension.** `neoment-media--image-mimetype` gives the mimetype; nil means `Not an image: <file name>`. That mimetype is used in `info` and as the upload `Content-Type`: `neoment-media-upload` gets an optional third argument `mimetype` overriding `neoment-media-mimetype`, so a `.jpeg` without a known extension or a misnamed file is still sent with the right type. Existing callers are unchanged.

**Dimensions are optional.** `w`/`h` come from `(image-size (create-image file) t)` inside `ignore-errors`, only when `display-graphic-p`; otherwise they are omitted (the spec makes them optional in `info`). `size` is the file size from `file-attributes`.

**Prompts.** The file is read with `read-file-name` (`Avatar image: `, must match) — completion is file-name completion, the issue's choice; there is no "current value" default to offer for a file. Removal asks `y-or-n-p`, as kick/ban do. Removing when `neoment-room-avatar-url` is not an mxc gives `<room> has no avatar` (no request).

**Cache and refresh.** No cache invalidation is needed: a new upload has a new mxc, and image files are keyed by the mxc hash. To avoid waiting for the sync, on a successful `PUT` the callback sets `(neoment-room-avatar-url room)` to the sent URL (nil on removal), calls `neoment-client-mark-room-changed` (room buffers, room list), and `neoment-room-info-refresh` (declared with `declare-function` and guarded by `fboundp`, since `neoment-room-info` requires `neoment-moderation`). The sync event later sets the same value. The room info render already downloads the avatar for the current URL and shows `No image` when it is nil.

**Keys.**
- Room info: `O` set from file, `C` set from clipboard, `D` remove. All three are free there (`o`, `d`, `z` are taken in lowercase only). They work from anywhere in the buffer; the avatar line advertises them: joined rooms get `Room avatar [o] open [O] set [C] paste [D] remove` or `No image [O] set [C] paste`; invites keep the current text.
- Room menu *Room settings*: `c` set, `C` clipboard, `D` remove. `O` is already the menu's "Open with" (it mirrors the room buffer key), so set uses `c` ("change"); `c`, `C` and `D` are unused in the menu and the room keymap. The three entries share `neoment-room--may-set-avatar-p` (`neoment-room-can-send-state-p` on `m.room.avatar`). Wrappers `neoment-room-set-avatar`, `neoment-room-set-avatar-from-clipboard`, `neoment-room-remove-avatar` call `neoment-room--ensure-room-buffer` then the moderation function, like `neoment-room-set-name`.

**Clipboard option included.** It is a few lines on top of `neoment-media-clipboard-png` and useful for keyboard-only use (screenshot to clipboard, then `C`).

## Risks / Trade-offs

- [Local avatar update races with a newer sync event] → The callback only sets the value the server just accepted; a later sync event overwrites it with the latest state, as for any state event.
- [Large images uploaded without warning] → The server's error (`M_TOO_LARGE`) is shown as `Failed to upload the avatar: <message>`; no state event is sent.
- [Upload succeeded but the state event failed] → The uploaded media is orphaned on the server; acceptable, same as an abandoned compose attachment.
- [`image-size` unavailable in terminal Emacs] → `w`/`h` are left out, which the Matrix spec allows.

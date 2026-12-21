# Design

## Context

`neoment-rooms--preview-lines` (`neoment-rooms.el`) picks the preview content in a `cond`: the message text when non-empty, else `<icon> <:filename>` when `:filename` is non-nil, else nil (no preview). `neoment-events--attachment` sets `:filename` only from `content.filename`, so a bridged sticker or file with `body: ""` and no `filename` gives nil. A stored `:filename` of `""` is non-nil and gives `<icon> ` with nothing after it.

`m.sticker` events become attachments of `:type image` with the message's `is-sticker` slot set (`neoment-events.el`, also persisted by `neoment-storage.el`). The timeline bubble (`neoment-room--attachment-bubble`, `neoment-room.el`) already labels attachments `Image`, `File`, `Audio`, `Video`, `Location`, with `File` for an unknown type, and treats an empty `:filename` as none.

## Goals / Non-Goals

**Goals:**
- Every room whose last message is an attachment gets a preview line, even with no text and no file name.

**Non-Goals:**
- Changing the timeline bubble (stickers keep showing `Image` there) or reply quotes; both already render a label.
- Desktop notifications, which use only the message text (see Risks).
- Inferring a file name from a body that looks like one; a non-empty body already wins as text.

## Decisions

1. **Label = type word, `Sticker` for stickers.** Add a small helper in `neoment-rooms.el`, e.g. `neoment-rooms--attachment-label (message attachment)`, returning `"Sticker"` when `neoment-message-is-sticker`, else by `:type`: `image` → `Image`, `file` → `File`, `audio` → `Audio`, `video` → `Video`, `location` → `Location`, anything else → `File`. The words match the timeline bubble, so the two views agree. `Sticker` is used because the information is available and the issue asks for it; the icon stays the image icon (`:type image`).
   - *Alternative: `image.webp` from the mimetype* (as `neoment-media-attachment-file-name` does with `attachment.<ext>`). Rejected: it invents a file name that does not exist and reads worse than a word; the existing `<icon> <filename>` form is kept for real file names only.
   - *Alternative: share one helper with the timeline bubble.* Rejected for this fix: the bubble's `pcase` also builds size/duration parts per type, and moving the words out would touch `neoment-room.el` for no behaviour change. The words are five literals; a later refactor can unify them.

2. **Empty `:filename` counts as none.** The `cond` branch tests for a non-empty string (as the bubble does), so `""` falls through to the label.

3. **Shape of the change.** Replace the `:filename` branch with an `attachment` branch: `(concat (neoment-icon (or type 'file)) " " (or <non-empty filename> (neoment-rooms--attachment-label message attachment)))`. Truncation, newline replacement, faces and the three display styles are unchanged.

## Risks / Trade-offs

- [The timeline shows `Image` for a sticker while the room list shows `Sticker`] → Acceptable: both are correct; the room list is a summary where the more specific word helps.
- [Desktop notifications still show an empty body for the same events (`neoment-notify.el` sends `(or (neoment-message-content msg) "")`)] → Out of scope here; reported separately as issue #277 so it can reuse this helper if fixed later.

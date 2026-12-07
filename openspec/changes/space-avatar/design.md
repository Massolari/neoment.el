# Design

## Context

- `neoment-space-reload` fetches `/hierarchy`, stores the rooms in `neoment-space--hierarchy`, and replaces the buffer text with the string from `neoment-space-render`, a pure function covered by exact-line tests.
- `neoment-room-info` already shows an avatar: it renders text, then calls `neoment-media-image-file` (an `mxc://`-only download cached on disk) and inserts `(propertize " " 'display image)` plus a newline at a marked position, using `create-image` with `:max-width (* 16 (frame-char-width))` and `:max-height (* 8 (frame-char-height))`. It does this only when the buffer has a window on a graphical frame.
- `neoment-media-download` calls its callback synchronously when the file is already cached, and asynchronously otherwise.

## Goals / Non-Goals

**Goals:**
- Show the space avatar after the title by following the room info approach, without changing `neoment-space-render`'s output.
- Handle late download callbacks safely, including those that arrive after another reload.

**Non-Goals:**
- Sharing an avatar helper with `neoment-room-info.el`. The overlap is a few lines, and the two buffers place and resize the image differently (room info has zoom).
- Avatars for child rooms, and open/zoom commands.

## Decisions

1. **Insert the image after rendering instead of from the renderer.** `neoment-space-render` keeps returning plain text, so the existing layout tests and terminal behaviour stay the same. After `neoment-space--insert`, the reload callback starts the avatar download, and the download callback inserts the image line at the start of buffer line 2, right after the title. *Alternative:* render a placeholder line and swap it out later. Rejected because the spec says no placeholder is shown when there is no image.

2. **Choose the avatar URL in a small pure helper**, `neoment-space--avatar-url (space-id rooms)`. It returns the root entry's `avatar_url` (the root is found the same way `neoment-space--tree` finds it) when that value is a non-empty string, and otherwise `(neoment-room-avatar-url (neoment-has-room space-id))`. The download happens only when `neoment-events-mxc-p` accepts the result. This keeps URL choice unit-testable without images.

3. **Guard against duplicates and stale images.** The inserted string carries the text property `neoment-space-avatar`. A buffer-local `neoment-space--avatar` holds the mxc URL chosen by the latest render. The download callback inserts only if the buffer is live, its mxc still equals `neoment-space--avatar`, and no text in the buffer has `neoment-space-avatar`. Every reload erases the buffer, so a fresh render never contains an old image, and a callback from an older reload with a different URL is dropped.

4. **Gate on a graphical window, as room info does.** The download starts only when `(get-buffer-window buffer)` exists and `display-graphic-p` holds for its frame. `create-image` is wrapped in `ignore-errors`, so an unsupported format shows nothing.

5. **Keep point on the same line across reloads.** `neoment-space--insert` restores point by line number. When the old text has an avatar line before point, that line number is one higher than the item's line in the new text, which has no image yet. Without a fix, each reload would move point one item down. So `neoment-space--insert` subtracts 1 from the saved line when text with `neoment-space-avatar` comes before point. The later image insertion runs inside `save-excursion` with `inhibit-read-only`, and because it happens before point, point moves with the text and stays on the same item.

## Risks / Trade-offs

- [Hierarchy arrives while the buffer is not shown in any window] → no avatar for that render. `g` brings it back. This matches room info.
- [Point on the title line (line 1) during a reload] → the image is inserted after line 1, so point does not move. This is acceptable.
- [Point drifting on reload] → handled by decision 5. A test reloads twice with a cached avatar and checks that point stays on the same item.

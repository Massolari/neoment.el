# Design

## Context

See proposal.md (Why). The fix for the room and room info buffers left three shared functions in `neoment-faces.el`:

- `neoment-faces-measure-window`: the first window showing the current buffer, in any frame.
- `neoment-faces-measured-bubble (content &optional active extra)`: measures CONTENT, followed by EXTRA, with `neoment-faces-row-metrics` in that window and the bubble content face, then calls `neoment-faces-bubble` with the metrics and the window. In a terminal frame, without SVG, or when no window shows the buffer, the metrics are nil or the GUI check fails, so the result is the plain glyph bubble.
- `neoment-faces-buffer-bubble-edges`: the edge characters for the frame of that window.

The room info buffer (`neoment-room-info.el`) shows how a buffer keeps its caps right:

- `neoment-room-info-render-buffer` takes its window from `neoment-faces-measure-window` and binds `neoment--bubble-edges` to `(neoment-faces-buffer-bubble-edges)`. When no window shows the buffer, it calls `(neoment-ui-schedule (current-buffer) #'neoment-room-info--render-in-window)`. `neoment-ui-schedule` keeps a hidden buffer dirty, and the global `neoment-ui--on-window-buffer-change` hook renders it when a window shows it.
- `neoment-room-info--render-in-window` renders inside `with-selected-window` on that window, so the window point stays on its line.
- `neoment-room-info--text-scaled`, on the buffer-local `text-scale-mode-hook`, schedules that render when the window is in a graphical frame.

Current state of the two buffers:

- Rooms list: `neoment-rooms-refresh` renders the whole buffer with the rooms buffer current. It uses `get-buffer-window`, which looks in the selected frame only, for the width, the window point and start, and the frame of the bubble edges. The list is re-rendered on every window size change (buffer-local `window-size-change-functions`) and by `neoment-rooms--show` after the side window is shown. There is no text-scale hook.
- Space buffer: `neoment-space--room-line` builds the bubbles while `neoment-space-render` runs inside `with-current-buffer buffer` in the `neoment-space--fetch-page` callback. That callback binds `neoment--bubble-edges` to `(neoment-faces-bubble-edges)`, which uses the selected frame. `neoment-space--insert` binds it again, but the text is already built, so that binding has no effect. The only way to render is a full reload (`neoment-space-reload`), which requests the hierarchy again. The hierarchy is kept in `neoment-space--hierarchy`. `neoment-space--insert` replaces the whole text, avatar line included, and the avatar is put back by `neoment-space--fetch-avatar`. `neoment-media-download` reuses a file it has already downloaded. A buffer-local `window-buffer-change-functions` hook (`neoment-space--window-shown`) fetches the avatar when the buffer is first shown.

## Goals / Non-Goals

**Goals:**
- Use the existing measured-bubble helper and the existing schedule, render-in-window and text-scale patterns in both buffers. Add no new mechanism to `neoment-faces.el` or `neoment-ui`.
- Keep the buffer text, faces, keymaps and point behaviour as they are.

**Non-Goals:**
- Making the rooms list title line, or the room line widths, follow text scaling.
- Changing how the space hierarchy is fetched or paged.
- Any mouse interaction. Nothing here depends on the mouse, and every trigger (`C-x C-+`, showing a buffer with `C-x b` or the rooms list toggle) is a keyboard action.

## Decisions

### D1. Rooms list user line: measure the bubble with the sync status as EXTRA

`neoment-rooms--user-line` calls `(neoment-faces-measured-bubble content nil sync-text)`, where SYNC-TEXT is the `"  <icon> <status>"` text that follows the bubble on the same row. The sync icons (`●`, `○`, `◇`) can come from a fallback font taller than the default font, and they share the bubble's glyph row, as the `[x] toggle` hint does in room info. The returned bubble is still concatenated with the propertized sync text as today.

The function runs while `neoment-rooms-refresh` has the rooms buffer current, so `neoment-faces-measure-window` finds the list's window. With no window, or in a terminal, the result is the old glyph bubble, so the existing `neoment-rooms-user-line-variants` test stays valid.

*Alternative*: pass the window into `neoment-rooms-render` and on down to the line function. Rejected: the shared helper already finds the window from the current buffer, and the room and room info buffers rely on that.

### D2. Rooms list: one window for width, point and caps; re-render once shown

In `neoment-rooms-refresh`, take the window from `neoment-faces-measure-window` instead of `get-buffer-window`, and bind `neoment--bubble-edges` to `(neoment-faces-buffer-bubble-edges)`. When the list is shown in the selected frame, this returns the same window as before, because `get-buffer-window-list` starts from the selected window. When it is shown only in another frame, the width, point, start and caps now all follow that window, so the measurement and the edges agree.

When no window shows the list, `neoment-rooms-refresh` calls `(neoment-ui-schedule buffer #'neoment-rooms-refresh)` after rendering. This is the room info pattern. It is cheap: the render then happens once a window shows the list. `neoment-rooms--show` already refreshes after showing the list, and `neoment-ui-schedule` collapses requests, so this adds at most one render.

The refresh does not need `with-selected-window`: it already sets the window point and start itself.

### D3. Rooms list text scale

Add `neoment-rooms--text-scaled` to the buffer-local `text-scale-mode-hook` in `neoment-rooms-mode`. When `neoment-faces-measure-window` returns a window in a graphical frame, it calls `(neoment-ui-schedule (current-buffer) #'neoment-rooms-refresh)`. Repeated scale steps cause one render, and point is kept by the refresh's own line-key logic.

### D4. Space badges: measure each with the rest of its line as EXTRA

In `neoment-space--room-line`, build the head, title and topic strings first. Then build each of `Joined`, `Suggested` and `Preview` with `(neoment-faces-measured-bubble "<word>" nil rest)`, where REST is the head, title and topic text of that line. When a long line wraps in a narrow window, measuring the whole line can only make the caps taller than the first screen row needs if a taller glyph is on a later row. That is a rare, harmless overestimate, and room info accepts the same trade-off for its hint. Room names and topics can hold emoji or other glyphs that are taller than the default font, and the space icon comes from the icon font. All the bubbles on one line get the same EXTRA, and their contents are plain ASCII words, so they measure to the same height. `neoment-faces-row-metrics` appends the bubble content face, so text that already has a face, such as the section title face on space lines, is measured in its own face first.

`neoment-space-render` already runs with the space buffer current, in the hierarchy callback and in the new re-render (D5), so `neoment-faces-measure-window` finds its window.

*Alternative*: measure the line once and pass the metrics to `neoment-faces-bubble` directly. Rejected: it needs the window and face logic that the shared helper already has.

### D5. Space buffer: re-render from the cached hierarchy

Add two functions:

- `neoment-space--render-buffer`: when `neoment-space--hierarchy` is non-nil, bind `neoment--bubble-edges` to `(neoment-faces-buffer-bubble-edges)`, call `neoment-space--insert` with `(neoment-space-render neoment-space--id neoment-space--hierarchy)`, then call `neoment-space--fetch-avatar` on the buffer. When no window shows the buffer, it schedules `neoment-space--render-in-window` with `neoment-ui-schedule`. With no hierarchy yet (`Loading space...`), it does nothing.
- `neoment-space--render-in-window`: run `neoment-space--render-buffer` inside `with-selected-window` on `neoment-faces-measure-window`, or plainly when there is none, as `neoment-room-info--render-in-window` does. The insert erases the buffer, which moves the window start to the top, so it saves the window start line before the render and restores it with `set-window-start` after, as `neoment-rooms-refresh` does. The line does not count the avatar line when it is above the start, since the render removes it and `neoment-space--fetch-avatar` may show it again before or after the restore; the restored line is clamped to the buffer.

The `neoment-space--fetch-page` callback uses the same steps: bind the edges with `neoment-faces-buffer-bubble-edges`, insert, rename, set the avatar, fetch it. When no window shows the buffer, it also schedules `neoment-space--render-in-window`. The useless `neoment--bubble-edges` binding in `neoment-space--insert` is removed, because the binding must be around the render, not the insert.

The avatar after a re-render: `neoment-space--insert` removes the avatar line, and `neoment-space--fetch-avatar` puts it back. The download is reused from disk, and `neoment-space--show-avatar` keeps the zoom state and refuses to show a second avatar. When the buffer is first shown, the buffer-local `neoment-space--window-shown` and the global flush can both start an avatar fetch. Both callbacks go through `neoment-space--show-avatar`, which shows at most one.

*Alternative*: re-render with `neoment-space-reload`. Rejected: every text-scale step and every first display would send a hierarchy request (several pages for big spaces), and the result is async, so the caps would stay wrong until it arrived.

### D6. Space text scale

Add `neoment-space--text-scaled` to the buffer-local `text-scale-mode-hook` in `neoment-space-mode`. When `neoment-faces-measure-window` is in a graphical frame, it calls `(neoment-ui-schedule (current-buffer) #'neoment-space--render-in-window)`.

## Risks / Trade-offs

- [The rooms list is refreshed often (sync, window size changes), and each refresh now measures the user line with `font-at`.] → It is one short line, the font extents are cached in `neoment-faces--font-extents`, and the room buffer already measures every reaction line on each render.
- [Switching `neoment-rooms-refresh` to a window in any frame changes which window is used when the list is shown only in another frame.] → In the usual single-frame case the window is the same. The old behaviour (width from the frame default, caps measured in nothing) was inconsistent anyway.
- [A space re-render removes the avatar line until `neoment-space--fetch-avatar` calls back.] → The file is already on disk, so the callback is immediate in practice. The Space avatar requirements (one avatar at most, point not moved by the avatar line) still hold through `neoment-space--show-avatar` and `insert-before-markers`.
- [Both window-shown paths can fetch the space avatar.] → `neoment-space--show-avatar` refuses a second avatar, and the download is shared through the file on disk.

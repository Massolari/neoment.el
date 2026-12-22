# Design

## Context

See proposal.md (Why). The pieces that exist today:

- `neoment-faces-row-metrics (string &optional window face)` (`neoment-faces.el`) returns the `(ASCENT . DESCENT)` of a row showing STRING in a GUI frame, or nil. It always includes WINDOW's default font. When WINDOW is nil it measures in the selected window, with the current buffer's face remapping.
- `neoment-faces-bubble (content &optional active metrics window)` draws one-column SVG cap images on the edge characters when METRICS is non-nil, the frame is graphic and SVG is available.
- #283 added two private helpers to `neoment-room.el`:
  - `neoment-room--measure-window`, which is `(car (get-buffer-window-list (current-buffer) nil t))`, the first window showing the buffer in any frame;
  - `neoment-room--bubble (content &optional active extra)`, which measures CONTENT plus EXTRA in the bubble's content face in that window, and returns `neoment-faces-bubble` with those metrics.
  `neoment-room--bubble-edges` picks the edges for the frame of that window. `neoment-room--text-scaled`, on `text-scale-mode-hook`, schedules a re-render with `neoment-ui-schedule` when a GUI window shows bubbles.

The room info buffer (`neoment-room-info.el`) differs from the room buffer in four ways:

1. `neoment-room-info--status` calls `(neoment-faces-bubble (format " %s %s " icon label) t)`, with no metrics, so its caps are glyphs. The icon (`favorite`, `low_priority`, `people`) is a private-use character drawn in the icon font, and the label is drawn in the default font. Measured as in the #283 design (Iosevka 14/4, Symbols Nerd Font Mono 11/3), the row is 18 px tall and the caps cover about 14 px of it.
2. `neoment-room-info-render-buffer` looks up its window with `(get-buffer-window (current-buffer))`, which only searches the selected frame. It binds `neoment--bubble-edges` to `(neoment-faces-bubble-edges)`, which uses the selected frame.
3. It has no `text-scale-mode-hook`.
4. `neoment-room-info-open` shows the buffer before it renders it, so the window is known there. But `neoment-room-info-refresh` (called after member, join-rule, address and tag fetches, and from `neoment-rooms` state refreshes) renders the buffer whether it is shown or not. A buffer refreshed while buried keeps bubbles measured in the wrong window (or not measured at all) until the next render.

`neoment-ui-schedule` (`neoment-rooms.el`) already handles "render once this buffer is shown": `neoment-ui-flush` renders only dirty buffers that a window shows (in any frame), and the global `window-buffer-change-functions` hook `neoment-ui--on-window-buffer-change` flushes as soon as a dirty buffer becomes visible. The flush calls the function with `with-current-buffer`, not in the buffer's window.

## Goals / Non-Goals

**Goals:**
- The active Status bubbles in the room info buffer get line-spanning caps through the mechanism the room buffer uses.
- One shared implementation of "find the measure window, measure the row, wrap in caps", used by both buffers.
- The caps are measured in the window that shows the buffer, also when the buffer was rendered while hidden and after a text-scale change.

**Non-Goals:**
- Bubbles in the rooms list and space buffers (`neoment-rooms.el` line ~251, `neoment-space.el` "Joined"/"Suggested"/"Preview"). They have the same root cause and can adopt the shared helper later.
- Terminal frames and frames without SVG: behaviour is unchanged.
- Changing `neoment-faces-row-metrics`, `neoment-faces-bubble` or the cap images.
- Re-rendering when a shown buffer moves to another GUI frame with a different font.

## Decisions

### D1. Move the measured bubble helpers to `neoment-faces.el`

Move the two #283 helpers and the edge picker out of `neoment-room.el`, unchanged in behaviour, as public functions:

- `neoment-faces-measure-window ()`: the first window showing the current buffer, in any frame, or nil. It replaces `neoment-room--measure-window`.
- `neoment-faces-measured-bubble (content &optional active extra)`: it replaces `neoment-room--bubble`, with the same body and docstring.
- `neoment-faces-buffer-bubble-edges ()`: `(neoment-faces-bubble-edges (and window (window-frame window)))` for the measure window. It replaces `neoment-room--bubble-edges`.

The callers in `neoment-room.el` (`neoment-room--attachment-bubble`, `neoment-room--thread-bubble`, `neoment-room--reaction-line`, `neoment-room--text-scaled`, `neoment-room-render-buffer`) and in `neoment-preview.el` (`neoment-room--bubble-edges`) switch to the new names, and the private functions are removed. The room buffer's behaviour does not change. `neoment-faces.el` needs no new `require`: it already defines everything the helpers call. `get-buffer-window-list` and `window-frame` are built in.

*Alternatives rejected:*
- `neoment-room-info.el` requires `neoment-room` and calls `neoment-room--bubble`. That makes the info module depend on the large room module only for a private helper, and it calls a private function across modules.
- Copying the helper into `neoment-room-info.el`. That duplicates code that #283 just consolidated.
- Keeping `neoment-room--bubble` as an obsolete alias. It is private, and every caller is in this repository, so an alias only adds dead code.

### D2. The status bubble measures its content and its hint

`neoment-room-info--status` builds the active bubble with `(neoment-faces-measured-bubble (format " %s %s " icon label) t hint)`, where HINT is the `  [x] toggle` string in `neoment-comment` that follows the bubble on the same row. The content is measured in `neoment-bubble-active-content`, so the icon's font counts (the issue asks for this). The hint is measured as EXTRA, as the room buffer measures the margin anchor. Its own face wins over the appended bubble face during measurement, so a theme that gives `neoment-comment` another family or height is covered. The text and faces of the returned string do not change. The inactive branch draws no bubble and is unchanged.

`neoment-room-info-render` takes no window argument. The helper finds the window from the current buffer, and `neoment-room-info-render-buffer` calls the renderer with the info buffer current. When the renderer is called directly with another buffer current (the tests do this), the bubble is measured in that buffer's window. In batch that means no metrics, and the bubble stays as it is today.

### D3. The render uses the measure window everywhere

`neoment-room-info-render-buffer` takes its window from `neoment-faces-measure-window` instead of `get-buffer-window`, and binds `neoment--bubble-edges` to `(neoment-faces-buffer-bubble-edges)`. The width passed to the renderer and the GUI check for the avatar download use that same window. `neoment-room-info--show-avatar` also sizes the downloaded avatar for `neoment-faces-measure-window`, so the avatar appears when the info buffer is shown in another frame. So the bubble edges, the cap metrics and the layout width all come from one window, in any frame.

### D4. Render again once the buffer is shown

When `neoment-room-info-render-buffer` finds no window showing the buffer, it calls `(neoment-ui-schedule (current-buffer) #'neoment-room-info--render-in-window)` after it renders. The flush skips the buffer while it is hidden. The global window-buffer-change hook renders it as soon as a window shows it, and then the measure window exists, so nothing more is scheduled. Several hidden refreshes coalesce into one entry, and a buffer killed while hidden is dropped by the flush.

`neoment-room-info--render-in-window` renders the current buffer inside its measure window with `with-selected-window`, and renders it plainly when there is no window. This is the body of `neoment-room-info-refresh`, which now calls it. The callback of the asynchronous tag toggle (`a`, `l`) calls it too, for the same reason. Rendering in the window matters because the flush uses `with-current-buffer`. When the info window is not the selected one, `erase-buffer` would otherwise move its window point to the top. Inside the window, point is restored by the existing member, address and line logic, which is the window point.

As a side effect, a buffer rendered while hidden in a GUI session now downloads its avatar when it is shown. Today the avatar download is skipped when there is no window, and nothing retries it.

*Alternative rejected:* a buffer-local `window-buffer-change-functions` hook with a "not measured" flag, as `neoment-space--window-shown` does. It does the same work as the existing dirty-buffer mechanism with more state.

### D5. Re-render on a text-scale change

`neoment-room-info-mode` adds `neoment-room-info--text-scaled` to the buffer-local `text-scale-mode-hook`. When the measure window is in a graphic frame, it calls `(neoment-ui-schedule (current-buffer) #'neoment-room-info--render-in-window)`. It does not check whether an active bubble is present. The buffer is small, a render on idle is cheap, and a run of `C-x C-+` steps causes one render. In a terminal frame nothing is scheduled.

### D6. Performance

A GUI render now makes one `font-at` call per distinct character of each active status bubble and its hint, about 25 calls in all. That is about 0.5 µs per call, as measured in #283, and font extents are cached. In terminal frames `neoment-faces-row-metrics` returns nil before probing any font.

## Risks / Trade-offs

- [Re-render from the idle flush while the user is in the minibuffer, for example on the `P` power-level prompt] → the render happens in the info window through `with-selected-window`, and point is restored as on any refresh. This matches the existing `neoment-room-info-refresh` callers, which already render from async callbacks.
- [Tests that render a hidden info buffer now leave an entry in `neoment-ui--dirty` and may start the idle timer] → the tests that touch this path check or clear the entry, as other `neoment-ui-schedule` users' tests do.
- [Renaming the room helpers] → only internal callers and `test/neoment-room-test.el` use them. Compile and lint catch a missed caller.
- [No pixel check in batch] → ERT tests stub `neoment-faces-row-metrics`, `display-graphic-p` and `image-type-available-p`, as the #283 tests do. A manual GUI check is a task.

## Migration Plan

No data or configuration changes. To roll back, revert the commit.

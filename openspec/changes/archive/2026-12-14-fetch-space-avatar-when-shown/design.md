# Design

## Context

See proposal.md for the motivation. The current code works like this:

- `neoment-space--fetch-page` renders the tree, sets `neoment-space--avatar` and then calls `neoment-space--fetch-avatar`. That function returns early unless `(get-buffer-window buffer)`, which only checks the selected frame, is a window on a graphical frame.
- `neoment-space--show-avatar` already ignores a stale mxc and does nothing when an avatar line is already present (`neoment-space--avatar-pos`). Calling it twice is therefore safe.
- `neoment-space--avatar-image` sizes the image with `neoment-media-avatar-size`. It passes `(get-buffer-window (current-buffer))`, and with no window it falls back to 16×8.
- `neoment-media-download` reuses a file that is already on disk and merges concurrent requests for the same file. A repeated fetch of the same avatar costs no network traffic.
- Other code already has these patterns. `neoment-room-mode` adds a buffer-local `window-buffer-change-functions` hook (`neoment-room--window-shown`) to fix up state the buffer missed while hidden. `neoment-ui-flush` uses the global `window-buffer-change-functions` to render buffers deferred while hidden. Inline room images pick their window with `neoment-media--image-window`, which looks at any frame and prefers a graphical one.
- `neoment-room-info` uses the same "skip if no window" pattern (see Non-Goals).

## Goals / Non-Goals

**Goals:**
- A space avatar skipped because the buffer was hidden at render time is fetched the next time the buffer is shown in a graphical window.
- Terminal-only display still downloads nothing.

**Non-Goals:**
- Re-sizing a zoomed avatar when the window changes size. The spec says the zoom size does not follow later resizes.
- The same latent gap in `neoment-room-info-render-buffer` when `neoment-room-info-refresh` renders a hidden room info buffer. That buffer is re-rendered on every refresh and when opened, so the gap closes sooner. It is left for a separate issue.

## Decisions

1. **Retry when the buffer is shown, using a buffer-local `window-buffer-change-functions` hook.** `neoment-space-mode` adds `neoment-space--window-shown` with `(add-hook 'window-buffer-change-functions #'neoment-space--window-shown nil t)`. Emacs calls the buffer-local hook with each window that starts showing the buffer. The handler runs in `(window-buffer window)`, and when no avatar line is present (`neoment-space--avatar-pos` is nil) it calls `neoment-space--fetch-avatar`. That function still checks for an `mxc://` avatar and a graphical window.
   - *Alternative: download regardless of window and size at display time.* Rejected for two reasons. It downloads in terminal-only sessions, which the "Terminal frame" scenario forbids. And with no window, the zoom size cannot be computed, so a zoomed buffer would get a 16×8 image while `neoment-space--avatar-zoomed` is t.
   - *Alternative: global hook that scans space buffers.* Rejected because the buffer-local form scopes the work to space buffers and matches `neoment-room--window-shown`.

2. **No in-flight flag.** `neoment-media-download` merges concurrent downloads and reuses cached files, and `neoment-space--show-avatar` will not insert a second avatar. If the buffer is shown again while a download is pending, the request is only merged into that download. A failed download is retried on the next show, which is the useful behavior.

3. **Find the window with `neoment-media--image-window`.** It is used both in `neoment-space--fetch-avatar` (the graphical check) and in `neoment-space--avatar-image` (the zoom size). This way a space buffer shown only in another frame counts as shown, and a graphical window is preferred over a terminal one. It matches inline room images. `neoment-space--avatar-image` keeps the 16×8 fallback when no window exists. Because that window may be on a frame other than the selected one, `neoment-media-avatar-size` takes the character size for the 16×8 size from the frame of the window it is given (the selected frame only when it is given no window). Otherwise a selected terminal frame would give a 16×8-pixel avatar in a graphical frame.

## Risks / Trade-offs

- [The hook runs during redisplay. If the avatar file is already cached, the callback runs at once and inserts text there.] → Changing buffers in `window-buffer-change-functions` is allowed, and `neoment-ui-flush` already re-renders buffers from the same hook. The insertion uses `insert-before-markers`, so window point stays on its line.
- [The hook fires on every show of the buffer.] → It does nothing when an avatar is shown or there is no `mxc://` avatar. Otherwise it only does a cached-file check or a merged request.

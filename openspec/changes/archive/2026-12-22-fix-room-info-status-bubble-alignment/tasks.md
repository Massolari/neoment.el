# Tasks

## 1. Shared helpers (neoment-faces.el, neoment-room.el, neoment-preview.el)

- [x] 1.1 Add `neoment-faces-measure-window`, `neoment-faces-measured-bubble (content &optional active extra)` and `neoment-faces-buffer-bubble-edges` to `neoment-faces.el`, with the bodies and docstrings of `neoment-room--measure-window`, `neoment-room--bubble` and `neoment-room--bubble-edges` (design D1). Remove the three private functions from `neoment-room.el`, and switch every caller to the new names: `neoment-room--attachment-bubble`, `neoment-room--thread-bubble`, `neoment-room--reaction-line`, `neoment-room--text-scaled`, `neoment-room-render-buffer`, and `neoment-preview.el` line ~139. Verify that `grep -n "neoment-room--bubble\b\|neoment-room--measure-window\|neoment-room--bubble-edges" *.el test/*.el` finds nothing.
- [x] 1.2 Update `neoment-room-bubble-cap-images` and the other tests in `test/neoment-room-test.el` that call `neoment-room--bubble` so they call `neoment-faces-measured-bubble`, with the same assertions. Verify that all room, preview and actions tests pass unchanged otherwise.

## 2. Status bubble (neoment-room-info.el)

- [x] 2.1 In `neoment-room-info--status`, build the active bubble with `(neoment-faces-measured-bubble (format " %s %s " icon label) t hint)`, where HINT is the existing `  [x] toggle` string (design D2). Verify with an ERT test in `test/neoment-space-info-test.el`, using a stub like `neoment-room-test-with-caps` (metrics `(14 . 4)`, graphic and SVG stubbed). The Favorite bubble has SVG cap images 18 px tall on both edge characters and nowhere else, and the measured string is the bubble content followed by the hint, measured in `neoment-bubble-active-content`. The line's `substring-no-properties` is the same as without metrics. With metrics nil there is no `display` property. An inactive status has no bubble.
- [x] 2.2 Verify that `neoment-room-info-layout` and the other room info tests still pass unchanged.

## 3. Window lookup and re-render once shown (neoment-room-info.el)

- [x] 3.1 Add `neoment-room-info--render-in-window`: render the current buffer inside `neoment-faces-measure-window` with `with-selected-window`, or plainly when there is none. Make `neoment-room-info-refresh` call it in the buffer (design D4). Verify that `neoment-rooms-refresh-state-room-info-keeps-window-line` in `test/neoment-rooms-test.el` still passes.
- [x] 3.2 In `neoment-room-info-render-buffer`, take the window from `neoment-faces-measure-window`, bind `neoment--bubble-edges` to `(neoment-faces-buffer-bubble-edges)`, and use that window for the width and the avatar GUI check (design D3). When there is no window, call `(neoment-ui-schedule (current-buffer) #'neoment-room-info--render-in-window)` after rendering (design D4). Verify with an ERT test, binding `neoment-ui--dirty` to a fresh table and stubbing `run-with-idle-timer`. Rendering a hidden info buffer leaves exactly one dirty entry, with `neoment-room-info--render-in-window`. Rendering it while a window shows it leaves none. After `neoment-ui-flush` with the buffer shown, the entry is gone and the buffer was rendered.
- [x] 3.3 Make `neoment-room-info--show-avatar` size the avatar for `neoment-faces-measure-window`, and make the tag toggle callback (`a`, `l`) re-render with `neoment-room-info--render-in-window` (design D3, D4).

## 4. Text scale (neoment-room-info.el)

- [x] 4.1 Add `neoment-room-info--text-scaled`, which schedules `neoment-room-info--render-in-window` with `neoment-ui-schedule` when `neoment-faces-measure-window` is in a graphic frame. Add it to the buffer-local `text-scale-mode-hook` in `neoment-room-info-mode` (design D5). Verify with an ERT test: the hook is installed buffer-locally, a graphic frame (`display-graphic-p` stubbed) schedules one render, a terminal frame or no window schedules nothing. Also verify that a real `text-scale-increase` in the shown buffer runs the hook and schedules one render.

## 5. Integration checks

- [x] 5.1 Run `make test`, `make compile` and `make lint` and verify all pass with no new warnings.
- [x] 5.2 Run `openspec validate fix-room-info-status-bubble-alignment --strict` and verify it passes.
- [ ] 5.3 Manual GUI check, which cannot be automated: in a GUI Emacs whose default font is taller than Symbols Nerd Font Mono (for example Iosevka at 14 px), open the room info buffer of a favourite room, a low-priority room and a DM. Verify that each active status bubble's caps share the content's top and bottom. Toggle with `a` / `l` / `d` and check the newly active bubble. Use `C-x C-+` / `C-x C--` and verify that the caps follow and point stays on its line. Bury the buffer, trigger a refresh (for example `M-: (neoment-room-info-refresh "<room id>")`), show it again and verify the caps. Record the result in the PR description, and say so if it was not done.

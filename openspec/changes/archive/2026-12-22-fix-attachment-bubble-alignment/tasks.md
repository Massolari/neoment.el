# Tasks

## 1. Room bubble helper (neoment-room.el)

- [x] 1.1 Add `neoment-room--measure-window`, which returns `(car (get-buffer-window-list (current-buffer) nil t))`, and use it in `neoment-room--reaction-line` in place of the inline lookup. Verify that the existing reaction-line tests in `test/neoment-room-test.el` and `test/neoment-actions-test.el` still pass unchanged.
- [x] 1.2 Add `neoment-room--bubble (content &optional active)`, which measures CONTENT with `(neoment-faces-row-metrics content window face)` and returns `(neoment-faces-bubble content active metrics window)` (design D1/D2). Verify with an ERT test: with `neoment-faces-row-metrics` stubbed to `(14 . 4)` and graphic/SVG stubbed, the first and last characters carry `display` SVG images 18 px tall, the measured string is CONTENT without edges, and `substring-no-properties` equals that of `(neoment-faces-bubble content)`. With the metrics stubbed to nil, no `display` property is present.

## 2. Attachment and thread bubbles (neoment-room.el)

- [x] 2.1 Make `neoment-room--attachment-bubble` wrap its text with `neoment-room--bubble`, keeping `neoment-decoration` and `neoment-attachment`. Verify with ERT tests in `test/neoment-room-test.el`. First, with the metrics and graphic/SVG stubbed, an `m.audio` bubble, and one image, file, video and location bubble, have cap images on both edge characters and the same text as before. Second, the quoted bubble line built by `neoment-room--message-lines` for a reply to an audio message also has cap images. Third, with the metrics nil (terminal), no `display` property is present. The existing attachment and reply-quote tests still pass.
- [x] 2.2 Make `neoment-room--thread-bubble` wrap its text with `neoment-room--bubble`, keeping `neoment-decoration` and `neoment-thread-indicator`. Verify with an ERT test: with stubbed metrics and graphic/SVG, `↳ 3 replies` has cap images on both edges and unchanged text; without metrics it has none.

## 3. Review follow-ups (neoment-room.el)

- [x] 3.1 Give `neoment-room--bubble` and `neoment-room--attachment-bubble` an optional EXTRA argument, measured with the content but not returned, and have `neoment-room--message-lines` pass `neoment-room--margin-string` as EXTRA when the attachment bubble is the message's first line (no quote above it, not a state event) (design D2). Verify with an ERT test: for a sender named `Alice 🌸`, the measured string is the bubble text followed by the margin text; under a reply quote only the bubble text is measured.
- [x] 3.2 Measure the content in the face it is drawn in: pass `neoment-bubble-active-content` with ACTIVE, else `neoment-bubble-content`, as FACE to `neoment-faces-row-metrics`. Verify in `neoment-room-bubble-cap-images`.
- [x] 3.3 Factor the name and caption logic of `neoment-room--attachment-bubble` into `neoment-room--attachment-parts` and add `neoment-room--attachment-caption`, used by `neoment-room--quote-text-lines`, so no bubble is measured for a caption. Verify that `neoment-room-quoted-attachment-bubble-cap-images` measures the quoted bubble once.
- [x] 3.4 Use `neoment-room--measure-window` in `neoment-room--text-scaled` and `neoment-room--bubble-edges`.
- [x] 3.5 Verify in `neoment-room-bubble-cap-images` that with metrics but without SVG support (`image-type-available-p` returns nil) the bubble has no `display` property.

## 4. Text scale (neoment-room.el)

- [x] 4.1 Widen the condition in `neoment-room--text-scaled` to schedule a re-render when the buffer has a `neoment-reaction`, `neoment-attachment` or `neoment-thread-indicator` property (design D3), and update its docstring. Verify by extending `neoment-room-text-scale-rerenders-reactions` in `test/neoment-room-test.el`: plain text schedules nothing, a `neoment-attachment` or `neoment-thread-indicator` character schedules one render in a graphic frame, and a terminal frame schedules nothing.

## 5. Integration checks

- [x] 5.1 Run `make test`, `make compile` and `make lint` and verify all pass with no new warnings.
- [x] 5.2 Run `openspec validate fix-attachment-bubble-alignment --strict` and verify it passes.
- [ ] 5.3 Manual GUI check, which cannot be automated: in a GUI Emacs whose default font is taller than Symbols Nerd Font Mono (for example Iosevka at 14 px), open a room with an audio message, an image message, a reply quoting an audio message and a message with thread replies. Verify that both caps share the content's top and bottom and that those lines are no taller than a text line. Scale the text with `C-x C-+` and verify that the caps follow and point stays put. Record the result in the PR description, and say so if it was not done.

# Tasks

## 1. Cut the quote

- [x] 1.1 Check that `neoment-room--message-lines` puts the `neoment-reply-quote` property on quote lines (from PR #223; merge `origin/main` into the branch first if it does not) and verify `grep -n neoment-reply-quote neoment-room.el` finds it and `make test` passes.
- [x] 1.2 Add the option `neoment-reply-quote-max-lines` (nil or integer, default 3) to `neoment-config.el`, with a docstring covering the 80-column rows, `nil`, values below 1 and "takes effect on the next render", and a row in the README options table; verify `make compile lint` passes.
- [x] 1.3 Add `neoment-room--truncate-quote` and the 80-column constant to `neoment-room.el` as described in design.md; verify with ERT tests in `test/neoment-room-test.el` for five lines, exactly three lines, one 1000-column line, a short line then a 500-column line, wide (CJK) characters, a long hidden URL with markup hidden and shown, and limits nil and 0.
- [x] 1.4 Add the buffer-local `neoment-room--expanded-quotes` and use both in the quote block of `neoment-room--message-lines`, keeping the sender line, placeholder and emote prefix outside the limit; verify with ERT tests for the "Reply quote limit" and "Styling of a cut reply quote" scenarios (HTML body, bold and link across the cut, mention kept, emote prefix, placeholder, `…` not copied and in the comment face), in a room and in a thread buffer, and that the existing quote tests still pass unchanged.

## 2. Toggle it from point

- [x] 2.1 Add `neoment-room-toggle-reply-quote` to `neoment-room.el`, storing `neoment-message-effective-id` and showing the three messages of "Toggle without a cut quote"; verify with ERT tests that it works from the quote, body, reaction and receipt lines, changes only that message, and leaves the state alone when nothing is cut.
- [x] 2.2 Keep point as described in design.md; verify with ERT tests for body text (expand and cut), the header line, a quote line still shown, a quote line that gets hidden, and an inline image line.
- [x] 2.3 Verify persistence with ERT tests: the quote stays expanded after a new message and a re-render, after the reply is edited (its `neoment-message-id` changes), and is independent between the room and thread buffers.
- [x] 2.4 Bind it to `TAB` in `neoment-room-mode-map`, add `("TAB" "Toggle reply quote" neoment-room-toggle-reply-quote)` to the Message column of `neoment-room-menu`, and add `TAB` to the key list test in `test/neoment-actions-test.el`; verify that test and `neoment-room-menu-covers-room-keys` pass.
- [x] 2.5 Add a `TAB` row to the README room and thread key table, saying it works from any line of the message and lasts while the buffer lives; verify the row matches the keymap.

## 3. Integration

- [x] 3.1 Run `make compile lint test` and `openspec validate truncate-reply-quotes --strict`; verify all pass.

## 4. Review findings

- [x] 4.1 Keep point when the toggle also draws pending changes; verify with ERT tests for a reaction added, a reaction and thread bubble removed, and an edit, expanding and cutting.
- [x] 4.2 Leave lines without visible text out of the limit; verify with ERT tests for code fences (hidden and shown), whitespace-only and no-break space lines.
- [x] 4.3 Merge `origin/main` with the attachment bubble of #224 and limit only the caption; verify with ERT tests for a long caption (cut, then expanded with `TAB`) and no caption.

## Workflow follow-up

- In a live GUI and terminal session, press `TAB` and `M TAB` on a long reply and check the display.
- Sync the delta specs into `openspec/specs/` and archive the change after review.

# Tasks

## 1. Show from the hook, no timer

- [x] 1.1 In `neoment-media.el`, remove `neoment-media-popup-delay` and `neoment-media--popup-timer` and every use (`neoment-media--show-popup`, `neoment-media--post-command`, `neoment-media-shutdown`); rewrite `neoment-media--post-command` per design decision 1 (unchanged-point return, hide on move, property check for `neoment-reaction` / `neoment-emoticon` / `neoment-link`, skip on `input-pending-p` or `executing-kbd-macro`, call `neoment-media--show-popup` inside `condition-case` reporting `neoment: popup failed: %s`); verify `grep -n "popup-timer\|popup-delay\|run-with-idle-timer" neoment-media.el` finds nothing and `make lint` passes
- [x] 1.2 Make `neoment-media--show-popup` set the popup state (`neoment-media--popup-pos`, now `neoment-media--popup`) for a link echo too; verify with a new ERT test in `test/neoment-media-test.el` that a second `neoment-media--post-command` at the same point on a link does not call `message` again
- [x] 1.3 Add ERT tests in `test/neoment-media-test.el` that drive `neoment-media--post-command` with `run-with-idle-timer` and `run-at-time` stubbed to signal: on a reaction in "GUI" (stub `display-graphic-p`, provide `posframe`, stub `posframe-show` / `posframe-hide`) the posframe is shown during the call; in a terminal frame the reaction text is echoed during the call; on a link the URL is echoed during the call and `*Messages*` does not grow; moving to plain text calls `posframe-hide` once; on plain text with nothing shown neither `posframe-show`, `posframe-hide` nor `message` is called; `input-pending-p` stubbed to t shows nothing and a later call with it nil shows; an error from `posframe-show` does not escape the hook function; verify with `make test`
- [x] 1.4 Update `neoment-media-shutdown-removes-mpv` in `test/neoment-quit-test.el` to stop binding and checking `neoment-media--popup-timer` (keep the mpv process, `*neoment-mpv*` and posframe buffer checks); leave the `run-with-idle-timer` stub in `neoment-room-coalesced-rendering` (`test/neoment-room-test.el`), which serves the UI render timer; verify with `make test`

## 2. Keep the command's echo-area message

- [x] 2.1 Add `neoment-media--last-echo` and route every echo-area output of the popup (link URL and terminal reaction/emoticon text) through one helper that echoes with `message-log-max` nil only when the minibuffer is not active and `(current-message)` is nil or equal to `neoment-media--last-echo`, then records the text; posframe display is not gated; verify with ERT tests that a pre-set message (stub `current-message` to return `Mark set`) is kept for a link and for a terminal reaction, that a posframe is still shown in that case, and that the existing `neoment-media-link-at-point-echo` minibuffer case still passes (`make test`)
- [x] 2.2 Clear `neoment-media--last-echo` in `neoment-media-shutdown`; verify in the updated `neoment-media-shutdown-removes-mpv` test (`make test`)

## 3. Fast movement and image downloads

- [x] 3.1 In `neoment-media--show-popup`, do not call `neoment-media-image-file` for keys present in `neoment-media--failed-reaction-images` (the text popup is shown alone); verify with an ERT test that stubs `neoment-media-image-file` and asserts it is not called for a failed key while `posframe-show` still shows the text (`make test`)
- [x] 3.2 In the image callback also require that the popup state still names POS (now `neoment-media--popup`, task 4.1); verify with an ERT test that a callback arriving after the popup was hidden by a move does not call `posframe-show`, and that `neoment-media-popup-animates-custom-reaction` still passes (`make test`)
- [x] 3.3 Make both `posframe-show` calls in `neoment-media--show-popup` share their common arguments (`:position`, `:border-width 1`, `:internal-border-width 1`) per design decision 4, so the image re-show keeps the border; verify with an ERT test that stubs `neoment-media-image-file` to call back with an image file and `posframe-show` to record its arguments, and asserts the callback's `posframe-show` call receives `:border-width 1` and `:internal-border-width 1` (`make test`)

## 4. Review fixes

- [x] 4.1 Replace the buffer-local `neoment-media--popup-pos` with the global `neoment-media--popup` `(BUFFER POS OBJECT)` per design decisions 1 and 6: a popup of another buffer counts as moved, staying on the same property object does nothing, `neoment-media--hide-popup` and `neoment-media-shutdown` clear it; verify with ERT tests for a multi-character reaction and link, and for switching to another room buffer (`make test`)
- [x] 4.2 Pass `:hidehandler #'neoment-media--popup-hidehandler` to `posframe-show`, hiding the popup and clearing its state when the current buffer is not the popup's buffer; verify with an ERT test that calls the recorded hidehandler in the room (keeps it) and in another buffer (hides it, and the popup shows again on return) (`make test`)
- [x] 4.3 Make the image callback check that BUFFER is live, shown in the selected window with its point on the popup's object, and that `neoment-media--popup` still names BUFFER and POS, then show inside `with-current-buffer`; verify with ERT tests that call the callback inside `with-temp-buffer` (image shown) and after point moved or the window shows another buffer (not shown) (`make test`)
- [x] 4.4 Use `condition-case-unless-debug` in `neoment-media--post-command`; verify `neoment-media-post-command-reports-errors` still passes (`make test`)

## 5. Docs and integration

- [x] 5.1 Update the README paragraph that starts "Resting the cursor for half a second" to say the popup and URL appear as soon as the cursor lands on a reaction, emoticon or link, and that the URL does not replace a message the command showed; verify by reading the paragraph
- [ ] 5.2 In a real GUI Emacs session, open a room with reactions and links and check by keyboard: popup appears at once on landing, disappears at once on leaving, holding `n`/`C-n` across reactions leaves no posframe up, a link URL shows at once, and a motion command that prints a message keeps its message; also check `emacs -nw` echoes reaction text and URLs
- [x] 5.3 Run `make test` and `make lint` with no failures, and `openspec validate show-popups-immediately --strict` passes

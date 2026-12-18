# Design

## Context

See proposal.md - Why. Current code, all in the "Hover popups" section of `neoment-media.el`:

- `neoment-media--setup-room-buffer` adds `neoment-media--post-command` to the buffer-local `post-command-hook` of every room (and thread) buffer.
- `neoment-media--post-command` does nothing while point equals `neoment-media--popup-pos`. Otherwise it hides a shown popup and schedules `neoment-media--show-popup (current-buffer) (point)` with `run-with-idle-timer neoment-media-popup-delay` (0.5 s), stored in the global `neoment-media--popup-timer`.
- `neoment-media--show-popup` checks buffer and `(= (point) pos)`, computes the popup text (`neoment-media-popup-text`) or the link URL (`neoment-media-link-echo-text`), echoes the URL with `message-log-max` nil unless the minibuffer is active, and for a popup sets `neoment-media--popup-pos` and calls `posframe-show` (GUI with posframe) or `message` (otherwise). For an mxc reaction key or emoticon it calls `neoment-media-image-file`, whose callback re-shows the posframe with the image if point is still at `pos`.
- Only popups set `neoment-media--popup-pos`; a link echo does not, so every command on a link reschedules the timer.
- `neoment-media-download` already merges concurrent downloads of the same file and calls back synchronously when the file is cached. Requests cannot be cancelled once sent.
- The first `posframe-show` in `neoment-media--show-popup` passes `:border-width 1 :internal-border-width 1`; the second one, in the image callback, does not, so the popup loses its border when the image arrives.
- `neoment-media-shutdown` (called by `neoment-quit`) cancels the popup timer, stops the popup animation and kills the posframe buffer.

- `neoment-media--popup-pos` is buffer-local, but the posframe is global: with a room and its thread side by side, switching windows leaves the other buffer's popup up. Switching to a non-room buffer, where the hook does not run, leaves it up too.
- The image callback checks `(current-buffer)` and `(point)`, but the HTTP backend runs it in its own buffer (plz in the curl process buffer, url.el in the response buffer), so for a real (uncached) download the image never appears.

Constraint: functions on `post-command-hook` that signal are removed from the hook by Emacs (`safe_run_hooks`). Today the show runs from a timer, so an error only prints; once it runs from the hook, an error would silently disable popups in that buffer.

## Goals / Non-Goals

**Goals:**
- Show at the end of the command that moved point, keep the existing hide behavior, cheap no-op on plain text.
- Never overwrite the command's own echo-area message.
- Bounded work during key repeat: no per-key posframe redraw or image download while input is queued.
- The image popup keeps the same border as the text popup.

**Non-Goals:**
- No user option to bring a delay back (the old variable was a plain `defvar`, not a `defcustom`).
- No change to the popup content, mouse tooltips or the link/spoiler rules. The posframe look changes only by restoring the border on the image popup (decision 4).
- No explicit clearing of the echo area when point leaves a link: Emacs clears the echo area on the next key anyway, and clearing it ourselves could wipe a command's message.

## Decisions

### 1. Show directly from `post-command-hook`

The buffer-local `neoment-media--popup-pos` is replaced by one global `neoment-media--popup`, `(BUFFER POS OBJECT)`, where OBJECT is the `neoment-reaction`, `neoment-emoticon` or `neoment-link` property value the popup or URL was shown for (decision 6). `neoment-media--post-command` becomes:

1. Read the property object at point (`neoment-reaction`, then `neoment-emoticon`, then `neoment-link`, with `get-text-property`). This is the only work on plain text.
2. If there is one, `neoment-media--popup` names the current buffer, and its OBJECT is `eq` to it, return: point is still on the reaction or link shown (a multi-character `👍 2` or a long link does not redraw, restart animations or refetch on every `C-f`).
3. If a popup was shown, call `neoment-media--hide-popup`, which also clears `neoment-media--popup`. A popup of another buffer counts as moved, so it is hidden.
4. If there is no object, or `(input-pending-p)` or `executing-kbd-macro`, return without showing, so the next command's hook will try again. When the key is released, the last command sees no pending input and shows.
5. Call `neoment-media--show-popup (current-buffer) (point)` inside `condition-case-unless-debug`, reporting an error with `message` (prefixed `neoment: popup failed: %s`) instead of letting it propagate; with `debug-on-error` the debugger still opens.

`neoment-media--show-popup` keeps its `(buffer pos)` signature so existing tests that call it directly still work, and keeps the buffer / `(= (point) pos)` guard. It sets `neoment-media--popup` for a link echo too, so a command that does not move point (for example `w` copying the link) does not echo the URL again over its own message.

Alternative considered: keep the idle timer with a delay of 0. An idle timer of 0 still only fires once Emacs is idle, adds a global timer to cancel at quit and keeps the race between the timer and the next command; calling directly is simpler and deterministic in tests. Removed: `neoment-media-popup-delay`, `neoment-media--popup-timer`, and their uses in `neoment-media--show-popup` and `neoment-media-shutdown`.

### 2. Echo-area clobbering: check `current-message`, do not defer

The hook runs after the command, so the command's message (or the error message of a failed command, which Emacs shows before running `post-command-hook` on the next loop) is already in the echo area, and messages from earlier commands have been cleared by the key press that started this one. Rule: echo (URL, or reaction text in a terminal frame) only when `(current-message)` is nil or equals the text Neoment last echoed (kept in `neoment-media--last-echo`), and the minibuffer is not active. The same check now guards the terminal reaction echo, which today has no minibuffer check. The posframe is not in the echo area, so it is always shown. Nothing is shown at all while `executing-kbd-macro` is non-nil (as `eldoc-display-message-no-interference-p` does), so replaying a macro over reactions stays fast and quiet.

The claim that an earlier command's message is gone when the hook runs (Emacs clears the echo area when the next key is read) must be confirmed by hand in a real session during implementation (task 5.2); if it does not hold, `neoment-media--last-echo` still makes our own previous URL count as "ours", and only foreign leftover messages would block the echo.

Alternative considered: defer the echo with `run-at-time 0`. A zero-delay timer runs before the next input read, after the command's message, so it would overwrite the message just as a direct call would; it only adds a timer to manage. Rejected.

The echo still binds `message-log-max` to nil, so nothing reaches `*Messages*`.

### 3. Fast movement and async image fetches

- Posframe: step 4 (`input-pending-p`) skips showing while keys are queued, and step 2 hides any shown popup on every move, so no stale posframe stays up. The HTTP backend runs the image callback in its own buffer, so the callback does not look at `(current-buffer)` or `(point)`. It re-shows only when BUFFER is live and shown in the selected window, `neoment-media--popup` still names BUFFER and POS, and the property object at the selected window's point is still the popup's OBJECT; it then runs inside `with-current-buffer` BUFFER, so `posframe-show` positions against the right buffer. A callback for a popup that was hidden (point moved away and back without a show, or another buffer selected) does not resurrect it.
- Downloads: the popup calls `neoment-media-image-file` directly, as today. The step 4 skip (`input-pending-p` / `executing-kbd-macro`) means no fetch starts while a key is held; `neoment-media-download` merges concurrent downloads of the same file and calls back synchronously for cached files, so cached images still show at once; and the `neoment-media--popup` guard above drops late images. Keys in `neoment-media--failed-reaction-images` are not fetched for the popup (the text popup is shown alone), matching the inline rule.

Alternatives considered: delay only the image fetch with a short idle timer (brings back a timer and a delay); a single-slot fetch queue keeping at most one popup download in flight (rejected: the pending-input skip, download merging and the popup guard already bound the work, so the queue only adds state).

### 4. Posframe border on the image popup

Both `posframe-show` calls in `neoment-media--show-popup` take their common arguments (`:position pos :border-width 1 :internal-border-width 1 :hidehandler`) from one shared list (a local `let`-bound plist applied with `apply`, or a small helper), so the image re-show cannot drift from the text show again.

### 5. Shutdown

`neoment-media-shutdown` drops the timer code and also clears `neoment-media--last-echo` and `neoment-media--popup`. It still stops the animation and kills the posframe buffer.

### 6. One global popup state, hidden on buffer switch

The posframe is global, so its state is too: `neoment-media--popup` is a global `(BUFFER POS OBJECT)`. In a room or thread buffer, the hook treats a popup of another buffer as moved (decision 1, step 3). The hook does not run in non-room buffers, so `posframe-show` also gets `:hidehandler #'neoment-media--popup-hidehandler`. posframe calls it from its idle daemon; it returns non-nil (posframe hides the frame) when the current buffer is not BUFFER, and then also clears `neoment-media--popup` and stops the animation, so coming back to the room shows the popup again. It plays the role of `posframe-hidehandler-when-buffer-switch` (present in posframe 1.5.2) but also resets our state. Alternative considered: a marker for the position (rejected: buffer and position are enough, and a marker needs cleanup).

### 7. Tests

- `test/neoment-media-test.el`: new tests that run `neoment-media--post-command` in a temp buffer with a reaction / link at point, with `run-with-idle-timer` and `run-at-time` stubbed to fail, and check that the popup (stubbed `posframe-show` in "GUI", `message` in terminal) or URL is shown during the call; that moving to plain text hides it (stubbed `posframe-hide`); that plain text calls neither show nor hide when nothing was shown; that `input-pending-p` true skips the show; that a pre-existing `current-message` is kept; that an error in showing does not propagate; that an image callback arriving after the popup was hidden does not call `posframe-show`; that the image callback's `posframe-show` receives `:border-width 1 :internal-border-width 1`; that an image callback run from another buffer (inside `with-temp-buffer`) shows the image, but not after point moved or the selected window shows another buffer; that moving within one multi-character reaction or link neither hides nor shows again, while moving to another reaction does both at once; and that another room buffer hides and replaces the popup, and the hidehandler hides it in a non-room buffer and lets it show again on return. The popup tests display their buffer in the selected window.
- `test/neoment-quit-test.el`: `neoment-media-shutdown-removes-mpv` no longer binds or checks `neoment-media--popup-timer`; it checks the popup state variables (`neoment-media--last-echo`, `neoment-media--popup`) are cleared.
- `test/neoment-room-test.el`: the `run-with-idle-timer` stub in `neoment-room-coalesced-rendering` serves the UI render timer in `neoment-rooms.el`, unrelated to popups; leave it.

## Risks / Trade-offs

- [`posframe-show` on every landing is slower than a deferred show] → Skipped while input is pending; plain text costs three property lookups.
- [`current-message` may hold a message from a timer or process filter that arrived during the command, so the URL is not echoed] → Acceptable: the next landing echoes it; the posframe path is unaffected.
- [Several popup image downloads may run at once if the user stops briefly on several custom reactions] → Bounded by how fast the user lands (no fetch while input is pending); same-file downloads are merged and late images are dropped by the popup guard.
- [Tests run in batch, where `input-pending-p` is nil and `display-graphic-p` is stubbed] → Stub both explicitly in the new tests.

## Migration Plan

Internal only. The removed `neoment-media-popup-delay` was a `defvar` without documentation in the README; a user who set it gets no effect (no error). Rollback is reverting the change.

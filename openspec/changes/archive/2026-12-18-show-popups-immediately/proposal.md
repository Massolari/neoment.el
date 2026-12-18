# Proposal

## Why

When point moves onto a reaction, an emoticon or a link in a room buffer, its popup (posframe in GUI frames, echo area in a terminal) or its URL in the echo area only appears after Emacs has been idle for `neoment-media-popup-delay` (0.5 s). The user navigates by keyboard only, so every landing on a reaction or link means waiting before seeing who reacted or where the link points (issue #246).

## What Changes

- Show the reaction/emoticon popup and the link URL as soon as a command leaves point on them, from `post-command-hook`, with no idle timer.
- Hide the popup as soon as a command moves point off it (unchanged behavior, now with no pending timer to cancel).
- Do nothing but a cheap text-property check when point is on text that has no reaction, emoticon or link property.
- Never let the echo-area text replace a message the command just showed (for example `Mark set` or an error), and keep the URL out of `*Messages*`.
- Skip showing while more input is already pending (a held key) or a keyboard macro is running, so fast movement does not redraw a posframe or start an image download per keystroke. A late image download SHALL NOT bring back a popup that was hidden.
- Keep the popup's border when its image is added: the image re-show in `neoment-media--show-popup` omits `:border-width 1 :internal-border-width 1`, so the image popup loses its border today.
- An error while showing a popup is reported, not raised, so `post-command-hook` never drops the popup function from the buffer.
- **BREAKING** (internal): remove `neoment-media-popup-delay` and `neoment-media--popup-timer`. `neoment-media-shutdown` no longer cancels a popup timer.
- Update the README sentence "Resting the cursor for half a second...".

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `room-timeline`: "Hover popups" and "Link URL at point" no longer wait 0.5 s idle; they show at once when point lands on the text, without hiding a command's own message. The reaction popup keeps its border once its image is shown.
- `session-management`: "Quit stops helper processes and timers" no longer mentions a media popup timer, since none exists.

## Impact

- `neoment-media.el`: the "Hover popups" section (`neoment-media--post-command`, `neoment-media--show-popup`, `neoment-media-shutdown`, popup variables).
- `test/neoment-media-test.el`: new tests that drive `neoment-media--post-command` directly and check the popup shows with no timer, and that the image re-show keeps the posframe border.
- `test/neoment-quit-test.el`: `neoment-media-shutdown-removes-mpv` binds and checks `neoment-media--popup-timer`; it must drop that part.
- `test/neoment-room-test.el`: the `run-with-idle-timer` stub in `neoment-room-coalesced-rendering` is for the UI render timer (`neoment-rooms.el`), not the popup; it stays.
- `README.md`: hover popup paragraph.
- No new dependencies.

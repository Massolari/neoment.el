# Design

## Context

See proposal.md for the motivation and the specs for the behavior. Current state of the code:

- `neoment-events-handle` stores `user_ids` of `m.typing` as is in the `typing` slot, and `neoment-room-render-room` (`neoment-room.el`) names every id in it, for joined rooms only (not for previews). That render is the only reader of the slot.
- `neoment-compose-open` creates the buffer, turns on `neoment-compose-mode`, sets the buffer-local state and inserts the prefill of an edit. Sending and cancelling both end in `neoment-compose--close`, which calls `kill-buffer`.
- `neoment-quit` calls `neoment-http-shutdown` first and kills the compose buffers later. Requests sent after the shutdown work normally, so a kill hook that sends `typing: false` would contact the server during quit, which the `session-management` spec forbids. `neoment-http-shutdown-hook` lets modules drop their state.
- Compose buffers survive a logout or an expired session. `neoment-client-reset-hook` runs when the client is replaced.
- `neoment-has-room` returns joined rooms only. `neoment-room-can-send-p` returns non-nil for a nil room, so both are needed.
- `neoment-api-room-path` percent-encodes each segment.

## Goals / Non-Goals

**Goals:**
- One small piece of state that covers pauses, several compose buffers, several rooms, quit and logout.

**Non-Goals:**
- Guaranteeing that a notice is withdrawn. The 30-second server timeout is the fallback for every lost request.
- Options for the intervals.

## Decisions

### API helper
`neoment-api-set-typing (room-id typing)` in `neoment-http.el`, next to `neoment-api-send-receipt`, sends the `PUT` through `neoment-api-request` with `((typing . t) (timeout . 30000))` or `((typing . :false))` and `ignore` as callback, inside `ignore-errors`, since starting the request can signal (e.g. curl missing) and would break the compose hooks. The issue's optional `timeout` and `callback` arguments are left out: there is one caller, and it needs neither.

### One global notice instead of state per buffer
`neoment-compose--typing` is nil or a plist `(:room-id :buffer :sent)`: the room of the active notice, the compose buffer changed last, and when `typing: true` was last sent. `neoment-compose--typing-timer` is the one idle timer. Three functions use them:

- `neoment-compose--typing-forget`: cancel the timer and clear the state. Sends nothing.
- `neoment-compose--typing-stop (&optional buffer)`: when a notice is active, and BUFFER is nil or its buffer, forget it and send `typing: false` for its room.
- `neoment-compose--typing-after-change (&rest _)`, for the current buffer:
  1. Blank text: stop with the current buffer, and return.
  2. Option off, room not joined, or posting not allowed: return. An active notice then ends by its timer or when its buffer closes.
  3. Active notice in another room: stop it.
  4. No active notice, or at least 20 seconds since `:sent`: send `typing: true` and record the time.
  5. Record the current buffer and restart the timer, which calls `neoment-compose--typing-stop` after 10 seconds.

A user types in one buffer at a time, so one notice is enough. *Alternative (the issue's):* state and a timer in each buffer, sending `false` only when no other compose buffer of the room sent `true` recently. Rejected: it needs a scan of the buffers on each stop, and closing the buffer being typed in would leave the notice on for a buffer the user already left. The difference shows only there: with text in A and then B, closing B ends the notice at once, and typing in A starts it again.

The timer is a plain one restarted on each change (`run-at-time`), not `run-with-idle-timer`: moving around another buffer is not typing.

### Hooks
`neoment-compose-open` adds `neoment-compose--typing-after-change` to the local `after-change-functions` and a function that stops the current buffer's notice to the local `kill-buffer-hook`, after inserting the prefill, so the prefill does not count. The after-change function saves the match data and the current buffer, since it runs inside the commands and completion functions that edit the text.

The kill hook covers `C-c C-c`, `C-c C-k`, `C-x k` and any other kill, so the send and cancel commands do not change. *Alternative (the issue's):* also send `false` in `neoment-compose-send-and-close` before the message. Rejected: requests run concurrently, so the order of two sent together is not guaranteed anyway, and one place that stops is simpler. `C-c C-c` refused for lack of permission keeps the buffer, and its notice ends by the timer.

### Quit and logout
`neoment-compose--typing-forget` is added to `neoment-http-shutdown-hook` and `neoment-client-reset-hook`. On quit it runs before the compose buffers are killed, so their kill hooks find no notice, and no timer is left. After a reset the timer cannot send the old notice with the new client. Leaving Emacs does not run `kill-buffer-hook`, so nothing blocks it.

### Option
`neoment-send-typing-notifications` (boolean, default `t`) in `neoment-config.el`, next to `neoment-read-receipt-type`. The idle time stays a constant: the issue marks an option for it as optional, and nothing needs it. The option is specified in `message-compose`, as the read receipt options are in `room-timeline`; the "User options" requirement of `client-configuration` covers the options of the original plugin and does not list later ones.

### Display
`neoment-room-render-room` removes `(neoment-user-id)` from the ids before testing whether there is a line to show. The slot keeps what the server sent, as `matrix-events` specifies.

### Tests
Many tests count or index the requests recorded while they edit compose buffers. `test/test-helper.el` sets the option to nil for all tests, and the typing tests bind it to `t`.

## Risks / Trade-offs

- [A `false` can overtake a `true` still in flight, leaving the notice on] → The server drops it after 30 seconds.
- [Repeatedly typing and clearing text sends a request each time and could hit the rate limit] → Errors are ignored, and clearing the text is rare enough not to need more state.
- [Starting a request inside `after-change-functions` runs on a key press] → It happens at most once in 20 seconds of continuous typing, and requests are asynchronous.
- [The server echoes our own `m.typing`, which re-renders the room] → Same cost as anyone else typing, and re-renders keep the cursor.

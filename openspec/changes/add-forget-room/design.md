# Design

## Context

See proposal.md for the motivation and the specs for the behavior. Current state of the code:

- `neoment-api-leave` (`neoment-http.el`) maps `M_FORBIDDEN` to success, removes the room (which kills its buffers through `neoment-client-room-removed-functions`) and then calls its callback. It has two callers: `neoment-room-leave` and `neoment-rooms--handle-invite`.
- `neoment-api-request` drops the callback when the client was replaced meanwhile, sends `{}` for a POST without `:json`, and does not retry `M_LIMIT_EXCEEDED`.
- `neoment-sync--process-left` builds the removal text while the room still holds its names, removes the room, and defers `neoment-sync-acknowledge-function` with that text. The default function shows a `message-box` in GUI frames and a `read-char-choice` in terminals.
- `read-multiple-choice` returns nil when the user presses `RET` on Emacs versions that read it from the minibuffer, and allows a recursive minibuffer there.
- Forgetting a room the user is in is refused by the server and changes nothing.

## Goals / Non-Goals

**Goals:**
- One question per action; no new key or command.
- Without forgetting, leave and reject send the same requests and show the same messages as today.

**Non-Goals:**
- A command that forgets a room by id.
- Retrying a forget, or remembering that one failed.

## Decisions

### API helper
`neoment-api-forget (room-id callback)`, next to `neoment-api-leave`, sends the POST and passes the result on. It touches no local state, as the room is already removed. *Alternative:* a `forget` argument on `neoment-api-leave`. Rejected: the notice forgets without leaving, and the callback could not tell which of the two requests failed.

### Leave and reject
`neoment-rooms-forget-left (room-id name)` in `neoment-rooms.el` calls `neoment-api-forget` and shows `Left and forgot room <name>` or the partial-failure error. Both leave callbacks call it in their success branch in place of their own message; everything else in the callbacks stays, including the immediate room list refresh. `neoment-room.el` already requires `neoment-rooms`.

`neoment-room-leave` takes an optional `forget` argument, the prefix argument (`interactive "P"`). It works out one of `leave`, `forget` or nil before sending: from `read-multiple-choice` when `forget` is nil and the option is `ask`, else from `y-or-n-p`, forgetting when `forget` is non-nil or the option is `t` (a mistyped value never forgets). A nil answer of `read-multiple-choice` cancels. Transient passes `C-u` on, so `M C-u L` works too.

In `neoment-rooms--handle-invite` the `f` choice is added only with `ask`. With `t`, `r` keeps its label and forgets, so the key the user knows still rejects.

### Removal notice
`neoment-sync-acknowledge-function` is called with `(TEXT ROOM-ID)`. ROOM-ID is the room to offer to forget, or nil to offer nothing, so the option is read in one place, `neoment-sync--notify-removal`, called by `neoment-sync--process-left`:

- `ask`: defer the function with the text and the room id;
- `nil`: defer it with the text and nil;
- `t`: call `neoment-api-forget`, and in its callback defer the function with the text plus the result line, and nil.

With `t` the notice waits for the answer, so there is one truthful notice instead of a notice and a later message that could hide each other. The issue asks to always pass the room id. Rejected: every function would then have to check the option again.

`neoment-sync--acknowledge` uses `read-multiple-choice` in every frame, with `use-dialog-box` bound to nil: the prompts would otherwise open a dialog box when the last input was a mouse event. *Alternative:* keep `message-box` for the OK-only notice. Rejected: two ways to show the same notice, one of them a dialog that is awkward without a mouse.

The function keeps the client it started with and forgets only if it is still the current one, since the prompt can stay open across a logout, and the request would otherwise go out with another account.

### Confirming `f` in the notice
The notice interrupts whatever the user is typing, so a stray `f` could forget a room, which cannot be undone. `f` therefore asks `y-or-n-p` first. The issue sends the request at once. The leave and invite questions follow the user's own key press and need no second question.

### Option
`neoment-forget-on-leave` in `neoment-config.el`, a `choice` of `ask`, `t` and `nil`, with a row in `neoment-config--choices` so that `neoment-reload-config` warns about a mistyped value.

### Tests
The leave tests are in `test/neoment-actions-test.el`, not in `neoment-room-test.el` as the issue says. The existing ones answer `y-or-n-p`; they bind the option to nil, which also checks that today's behavior is kept. In `test/neoment-sync-test.el` the acknowledge stubs take the second argument.

## Risks / Trade-offs

- [`L` now asks another question by default: `y` no longer leaves] → The question lists its keys, and `nil` or `t` brings the old question back.
- [A user function in `neoment-sync-acknowledge-function` that takes one argument fails] → It is an internal variable, not an option and not in the README; the proposal states the change.
- [Several removals in one sync nest their notices in the minibuffer] → Each is asked in turn, the last one first, and none is lost.
- [With `t`, the notice is late when the server is slow, and not shown if the user logs out or quits meanwhile] → The room itself is removed at once; after a logout or quit the notice has no use.

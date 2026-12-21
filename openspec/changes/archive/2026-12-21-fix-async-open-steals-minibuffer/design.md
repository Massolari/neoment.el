# Design

## Context

`neoment-rooms-open-room` (`neoment-rooms.el`) selects `neoment-rooms-target-window` and then calls `neoment-space-open` or `neoment-room-open`, which `switch-to-buffer`. When the minibuffer is active, `neoment-rooms-target-window` returns the selected window, which is the minibuffer window: focus leaves the user's input, or `switch-to-buffer` signals an error because the minibuffer window cannot show another buffer.

The project already treats a busy minibuffer as "don't interrupt": `neoment-media.el` checks `(active-minibuffer-window)` before asking (`Open link cancelled: minibuffer is busy`) and before echoing. HTTP callbacks run from process filters, so `(active-minibuffer-window)` at callback time tells whether the user is in a prompt.

Asynchronous call sites of `neoment-rooms-open-room` (found by reading every caller):

| File | Function | Reply |
|---|---|---|
| `neoment-space.el` | `neoment-create-space` | `createRoom` |
| `neoment-space.el` | `neoment-space-create-subspace` | `m.space.child` (success and failure paths, one call after the `if`) |
| `neoment-space.el` | `neoment-space-create-room` `:on-created` | `m.space.child` (success and failure paths) |
| `neoment-create.el` | `neoment-create--send` (no `on-created`, i.e. `neoment-create-room`) | `createRoom` |
| `neoment-room.el` | `neoment-join`, `@user` branch | `createRoom` (DM) |
| `neoment-room.el` | `neoment-join`, room/alias branch | `join` |
| `neoment-rooms.el` | `neoment-rooms--join` | `join` (used by `neoment-rooms-join-or-open`, `neoment-rooms-join-or-knock`: space buffer RET, room directory RET, preview `j`, preview offer-join) |
| `neoment-rooms.el` | `neoment-rooms--handle-invite`, `?j` | `join` |
| `neoment-preview.el` | `neoment-preview--load-room` summary callback | room summary: space (`room_type` `m.space`) and already-joined branches |
| `neoment-preview.el` | `neoment-preview--load-room` already-member branch before the request | alias resolution (`neoment-preview-room` calls it from the `resolve-alias` reply) |

Synchronous call sites stay on `neoment-rooms-open-room`: `neoment-rooms-enter`, the pickers (`neoment-pick-room`, `neoment-pick-open-room`), `neoment-rooms-join-or-open` when already a member, the "existing DM"/"already joined" branches of `neoment-join`, `neoment-knock` and `neoment-preview-room`, `neoment-space-preview`, `neoment-space-enter`, `neoment-room-directory-preview`.

## Goals / Non-Goals

**Goals:**
- One helper decides between opening and messaging; every asynchronous call site uses it.
- No change for synchronous callers, nor when the minibuffer is free.

**Non-Goals:**
- Deferring the open until the minibuffer closes (the user opens it from the room list).
- Preview buffers shown from the history reply (`neoment-preview--show`) and the deferred `neoment-preview-offer-join` prompt: both are separate focus issues, not "open a room", and are left for a follow-up.
- Changing the success messages callers already show (`Created space <name>`, `Created DM with <u>`, ...).

## Decisions

**Helper `neoment-rooms-open-room-when-free (room-id &optional is-space name)` in `neoment-rooms.el`.** When `(active-minibuffer-window)` is non-nil it calls `neoment-notify--message` with `(format "%s not opened: minibuffer is busy; open it from the room list" (or name (neoment-room-display-name room-id)))` and returns nil; otherwise it calls `(neoment-rooms-open-room room-id is-space)` and returns non-nil. `neoment-room-display-name` already falls back to the room id for a room sync has not delivered.
- Alternative: an optional argument on `neoment-rooms-open-room`. Rejected: it already has `is-space`, and a separate name makes each asynchronous call site visibly distinct from synchronous ones, which is what review needs to check.
- Alternative: a check inside `neoment-rooms-open-room` for every caller. Rejected: synchronous callers run from the command loop, so the minibuffer is never active for them except via recursive minibuffers, where today's behaviour is kept explicitly by the issue.
- Wording follows the existing `... cancelled: minibuffer is busy` messages, and says where to find the room.

**Names passed by each call site.** Space creation passes the space name (`name` from the options); room creation passes the room name; DM creation passes the target user id (`@bob:s`), since the DM has no name yet; `neoment-join` room branch passes the target (alias or id). `neoment-rooms--join` takes an optional `name` (threaded through `neoment-rooms-join-or-open`; `neoment-rooms-join-or-knock` passes the alias, `neoment-space-enter` the item's alias) and falls back to `(neoment-room-display-name joined)`, so a room sync has not delivered is named by its alias rather than its id; the invite accept uses the invite's display name. Both compute the name *before* calling `on-joined`, because the preview's `on-joined` kills the preview buffers and drops the preview room that gives the name; the preview summary callback and the already-member branch of `neoment-preview--load-room` pass the alias when known, else the target. Their `Room <target> already joined. Opening...` message is shown only when the helper opened the room, so it never contradicts the not-opened message.

**`on-joined` still runs when the open is skipped.** It records the join (killing preview buffers); killing a buffer does not move focus, so it is safe while the minibuffer is active.

**Space-room callbacks follow the subspace callback's order.** The success path of `neoment-space-create-room` previously opened the room before reloading the space; it now matches `neoment-space-create-subspace`: the success message and `neoment-space--reload-buffer` run first (reload uses `with-current-buffer`, no window change), then the helper, so the helper's message is the last one shown.

**Tests stub `active-minibuffer-window`** with `cl-letf`, as `test/neoment-media-test.el` does. Existing tests that stub `neoment-rooms-open-room` keep passing because the helper calls it when the minibuffer is free (batch Emacs has no active minibuffer).

## Risks / Trade-offs

- [The helper's message replaces the caller's success message in the echo area] → Both go to `*Messages*`, and the helper's message names the room, which is what the user needs to act on.
- [A recursive-minibuffer user who wanted the room to open anyway] → They open it from the room list; the message says so.
- [A future asynchronous opener forgets the helper] → The helper's docstring and the `neoment-rooms-open-room` docstring both say which one to use from server replies.

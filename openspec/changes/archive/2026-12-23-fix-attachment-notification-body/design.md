# Design

## Context

`neoment-rooms--preview-lines` (`neoment-rooms.el`) builds the attachment fallback inline: `<icon> <filename>` when `:filename` is a non-empty string, else `<icon> <label>` from `neoment-rooms--attachment-label (message attachment)`. `neoment-notify-room-counts-changed` (`neoment-notify.el`) sends `(or (neoment-message-content msg) "")`.

Require graph: `neoment-rooms` requires `neoment-notify`, and `neoment-notify` requires only `cl-lib`, `neoment-config` and `neoment-client`. So `neoment-notify` cannot require `neoment-rooms` (cycle), and a `declare-function` to a rooms internal would make notifications depend on a file that is not loaded when only `neoment-notify` is (e.g. `test/neoment-notifications-test.el` loads `neoment-notification-settings`, `neoment-notify`, `neoment-events`). Both files already require `neoment-client`, which defines the `neoment-message` struct (`attachment`, `is-sticker`) and has a "Messages" section with message helpers (`neoment-message<`, `neoment-message-effective-id`).

## Goals / Non-Goals

**Goals:**
- One definition of "what names an attachment" shared by the room list preview and desktop notifications.

**Non-Goals:**
- Unifying the timeline bubble's labels (`neoment-room--attachment-bubble`), which build per-type size/duration parts; left as decided in the #274 change.
- Icons in notifications (see Decision 3).
- Changing truncation or newline handling of notification bodies.

## Decisions

1. **Shared helper lives in `neoment-client.el`, "Messages" section.** Add `neoment-message-attachment-label (message)`: returns nil when the message has no attachment; else the attachment's `:filename` when it is a non-empty string; else `"Sticker"` when `neoment-message-is-sticker`, else by `:type` `image`/`audio`/`video`/`location` → `Image`/`Audio`/`Video`/`Location`, anything else → `File`. It depends only on the struct defined in the same file, so it adds no require edges and both callers already load it.
   - *Alternative: keep it in `neoment-rooms.el` and `require` it from `neoment-notify.el`.* Rejected: `neoment-rooms` already requires `neoment-notify`, a cycle.
   - *Alternative: `declare-function` + call into `neoment-rooms`.* Rejected: fails at runtime when rooms is not loaded, and makes a low-level module depend on a UI module.
   - *Alternative: `neoment-events.el`.* Rejected: `neoment-notify` does not require it (events requires notify, another cycle), and the helper is a pure read of the struct, which is what `neoment-client.el` holds.
   - *Alternative: duplicate the five literals in `neoment-notify.el`.* Rejected: the issue asks for the same fallback; two copies drift.
   The helper takes only the message (it reads the attachment itself) and includes the file-name choice, since both callers want exactly that; the public `neoment-message-` prefix follows `neoment-message-effective-id`.

2. **Room list uses the helper; `neoment-rooms--attachment-label` is removed.** The attachment branch of `neoment-rooms--preview-lines` becomes `(concat (neoment-icon (or type 'file)) " " (neoment-message-attachment-label message))`. Output is identical, guarded by the existing `neoment-rooms-preview-attachment-label` test. The removed function is internal (`--`) and has no other callers.

3. **Notification body: label without icon.** In `neoment-notify-room-counts-changed`, the body is the content when it is a non-empty string, else `(neoment-message-attachment-label msg)`, else `""`. No icon: `neoment-icon` may return Nerd Font private-use glyphs that OS notification daemons do not render (boxes), and the label alone is clear. Emptiness uses `string-empty-p` on `(or content "")`, as the room list does, so both views agree on when the fallback applies.

## Risks / Trade-offs

- [A body that is only whitespace still shows as blank] → Same rule as the room list preview; out of scope here.
- [Notifications from the stored-message fallback path (`neoment-notify--fallback-message`) also get the label] → Intended: both paths go through the same body computation.

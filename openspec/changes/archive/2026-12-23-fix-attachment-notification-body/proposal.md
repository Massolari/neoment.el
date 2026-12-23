# Proposal

## Why

A desktop notification for a message that is only an attachment with an empty `body` (common for stickers and media sent through bridges, e.g. WhatsApp) shows only its title (issue #277). `neoment-notify-room-counts-changed` sends `(or (neoment-message-content msg) "")` as the body and ignores the attachment, while the room list preview already falls back to the attachment's file name or a type label (#274 / PR #276).

## What Changes

- When the notified message's text is empty and it has an attachment, the notification body is the attachment's file name when it is a non-empty string, otherwise a label: `Sticker` for a sticker, else `Image`, `File`, `Audio`, `Video` or `Location` by attachment type (`File` for any other type). This matches the room list preview, without its icon.
- The file-name-or-label choice moves to one shared helper used by both the room list preview and desktop notifications, so the two cannot drift apart.
- Notifications for messages with text, and the `New notification` body when no message is known, are unchanged.

## Capabilities

### New Capabilities

_None._

### Modified Capabilities

- `desktop-notifications`: "Notification text" gains the attachment fallback for an empty body.

## Impact

- `neoment-client.el`: new shared helper in the "Messages" section.
- `neoment-rooms.el`: `neoment-rooms--preview-lines` uses the shared helper; `neoment-rooms--attachment-label` is removed. No visible change.
- `neoment-notify.el`: `neoment-notify-room-counts-changed` computes the body with the helper.
- `test/neoment-notifications-test.el` (the notification tests live here; there is no `test/neoment-notify-test.el`): new test. `test/neoment-rooms-test.el`: the existing `neoment-rooms-preview-attachment-label` must keep passing.
- No API, dependency, configuration or storage change.

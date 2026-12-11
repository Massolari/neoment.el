# Design

## Context

- `neoment-compose-message-content` (`neoment-compose.el`) always starts the text content as `msgtype` `m.text`. With an attachment it overwrites `m.new_content`'s msgtype from the attachment; the outer edit fallback is always `m.text`.
- The `#126` fix (`keep-attachment-on-edit`) kept media in edits by carrying the attachment from `neoment-room-edit` to compose. Nothing similar exists for msgtype: `neoment-message` (`neoment-client.el`) has no field for it. `neoment-events-event-to-message` reads `msgtype` only to derive the attachment type.
- The `refuse-sticker-edit` change added a boolean `is-sticker` slot, persisted as `is_sticker`. Unlike that mark, a msgtype belongs to the shown version: an `m.new_content` can change it, and a redacted edit reverts it. The fields that follow versions are set in `neoment-events--apply-new-content`, saved by `neoment-events--save-original` into the `original` plist and restored by `neoment-events--restore-original`.
- `neoment-compose-send-and-close` already has the edited message (`(plist-get relation :message)`) and passes per-edit values such as `:replaced-mentions` from it to `neoment-compose-send`, which forwards them to `neoment-compose-message-content`.
- The cache (`neoment-storage.el`) keeps only each room's last message, via `neoment-storage--message-to-json` / `--message-from-json`.

## Goals / Non-Goals

**Goals:**
- An edit of an emote or notice keeps its msgtype in `m.new_content` and in the outer fallback.
- The recorded msgtype matches the version shown, after edits, reverts and a cache reload.

**Non-Goals:**
- Showing emotes (`* sender text`) or notices differently in the timeline.
- Sending new emotes or notices (a `/me` command).
- Changing edits of attachment messages.
- Honoring other msgtypes (custom ones, `m.server_notice`, `m.key.verification.request`) in edits: they stay `m.text`.

## Decisions

1. **New `msgtype` slot on `neoment-message`**, a string or nil. `neoment-events-event-to-message` sets it from `source` (the `m.new_content` when the event is a valid edit, else the content), keeping it only when it is a string (`neoment-events--string`). *Alternative:* a boolean `is-emote`/`is-notice` pair, like `is-sticker`. Rejected: two slots for one value, and the raw string costs nothing. *Alternative:* look the raw event up in `neoment-room-events` when editing. Rejected for the same reason as for stickers: untracked rooms and cached messages keep no raw events, and that lookup would also need to resolve the newest edit.

2. **The slot follows versions like the content.** `neoment-events--apply-new-content` sets it from the `m.new_content` (string or nil), `neoment-events--save-original` adds `:msgtype` to the `original` plist, and `neoment-events--restore-original` restores it. Quotes share these functions, so a quote's slot follows too, though nothing reads it; `neoment-events--fill-message` copies it with the other displayed fields, so a filled quote records the msgtype of the version it shows, consistent with the `original` plist it copies. `neoment-events--apply-redaction` clears it with the attachment and mentions, so a message redacted live records none, like one that arrives redacted.

3. **Persist as `msgtype`** in the room cache: written as the string or `:null`, read back only when it is a string. A cache written before this change has no key and loads as nil, which edits as `m.text`, as today. No migration.

4. **Compose takes a `:msgtype` key.** `neoment-compose-message-content` and `neoment-compose-send` get a `msgtype` keyword. When there is no attachment and it is `"m.emote"` or `"m.notice"`, it replaces `"m.text"` in the content and, with `:replace`, in the outer fallback. With an attachment it is ignored, so attachment edits are byte-identical to today. `neoment-compose-send-and-close` passes `(and editing (neoment-message-msgtype message))`. *Alternative:* pass it from `neoment-room-edit` through `neoment-compose-open` and store it buffer-locally, like the attachment. Rejected: the message is already in the relation, so no new buffer state is needed. *Alternative:* send any recorded msgtype. Rejected: a custom or unknown msgtype could require fields compose does not send; the issue only needs emote and notice.

5. **Outer fallback uses the same msgtype.** Clients that do not understand edits show the outer content; an emote fallback `* waves` then still renders as an emote, which is what Element sends. Attachments keep an `m.text` fallback because their outer content has no `url`.

## Risks / Trade-offs

- [A message whose broken earlier edit (sent by older neoment) turned it into `m.text` records `m.text`, so editing it again does not bring the emote back.] → Correct per the spec: the shown version is a text message for every client. The user can't fix it from neoment, but neither could any client without a msgtype picker.
- [Struct gains a slot] → Constructors use keywords; existing calls and tests default it to nil, which edits as `m.text`.
- [A message with an attachment records the `m.new_content` msgtype even when the attachment came from the outer content] → Compose ignores the msgtype when an attachment is present, so nothing changes for it.

# Design

## Context

`neoment-events-event-to-message` turns both `m.room.message` and `m.sticker` events into a `neoment-message`. A sticker gets an `image` attachment (the `type` falls back to `image` when the event type is `m.sticker`), and nothing else in the struct says where the message came from. `neoment-room-edit` already refuses location messages by checking the attachment type; it cannot tell a sticker from an `m.image` message.

The attachment plist is not a safe place for a sticker flag: `neoment-events--apply-new-content` replaces the attachment when an edit's `m.new_content` carries a usable one, `neoment-events--restore-original` swaps it back on revert, and redaction clears it. The `neoment-message` struct already has a boolean slot of the same kind, `is-state`, which is set at creation, never touched by edits, and saved as `is_state` by `neoment-storage--message-to-json` / `--message-from-json`.

## Goals / Non-Goals

**Goals:**
- `e` on the user's own sticker refuses, with a message, and sends nothing.
- The sticker mark is reliable after edits, reverts and a cache reload.

**Non-Goals:**
- Editing a sticker by sending an `m.sticker` replacement. Stickers have no caption, and other clients do not render sticker edits, so there is nothing useful to send.
- Changing how incoming edits whose event type differs from their target are handled (see Risks).
- Changing forward, reply, react, redact or open on stickers.

## Decisions

1. **New `is-sticker` slot on `neoment-message`** (in `neoment-client.el`, next to `is-state`). Set it to `t` in `neoment-events-event-to-message` when `(alist-get 'type event)` is `"m.sticker"`. Edits mutate fields with `setf` and never rebuild the struct, so the slot survives `neoment-events--apply-edit`, `--apply-new-content` and `--restore-original` with no extra code.
   - Alternative: an `:event-type` slot holding the string. More general, but nothing else needs it today, and a boolean matches `is-state`.
   - Alternative: a `:sticker t` key in the attachment plist. Rejected: edits and reverts replace the attachment, and redaction clears it.
   - Alternative: detect stickers in `neoment-room-edit` by looking up the raw event in `neoment-room-events`. Rejected: untracked rooms and cached messages keep no raw events.

2. **Persist it as `is_sticker`** in `neoment-storage--message-to-json` with `neoment-storage--bool`, and read it with `neoment-storage--parse-bool`. A cache written before this change has no `is_sticker` key, which parses as nil (not a sticker); no migration is needed.

3. **Refuse in `neoment-room-edit`** with a new `cond` branch after the own-message check and next to the location branch: `((neoment-message-is-sticker message) (neoment-notify--error "Stickers cannot be edited"))`. This follows the existing location refusal (same notification function, same "open nothing" behavior) rather than `user-error`, so the two refusals look the same to the user. Checking ownership first keeps `You can only edit your own messages` for other people's stickers.

4. **Quotes**: `neoment-events--fill-message` copies displayed fields into a reply quote. `e` acts on the room message at point, never on a quote, so the quote does not need the slot. It is left unchanged.

## Risks / Trade-offs

- [Struct gains a slot] → Constructors use keyword arguments, so existing `neoment-message--create` calls and tests keep working; the slot defaults to nil.
- [Incoming mismatched-type edits are still applied] → `neoment-events--handle-message` applies any `m.room.message` `m.replace` to a sticker target (and `neoment-events--remaining-edit` only accepts `m.room.message` edits), although the spec says such edits must be ignored. Another client's bad edit would still change a sticker's text in neoment. This is a separate receive-side bug, left out of this change to keep it small.

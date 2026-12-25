# Design

## Context

See proposal.md for motivation and specs/ for the required behavior. Relevant current state:

- `neoment-sync--process-account-data` (`neoment-sync.el`) handles `m.direct`, `m.push_rules` and `m.ignored_user_list`. The ignored list follows a "known / unknown" pattern: slot default `unknown`, set to empty after an initial sync without the event, saved in `cache.json` only when known, and fetched once after a restore by `neoment-auth--fetch-ignored-users` with `neoment-api-get-account-data` (404 `M_NOT_FOUND` gives `(:ok nil)`).
- A restored session resumes with its sync token, so incremental syncs never resend unchanged account data or room state. Anything not cached is lost until it changes.
- `neoment-events--set-room-state` rejects state keys other than `""`. `neoment-events-handle` dispatches state by type; `neoment-events--state-block` is bound while a sync `state` block is applied; `is-history` marks paginated history. `neoment-events--handle-redaction` resolves a redaction target from `neoment-room-events` or `neoment-room-state-ids`.
- `neoment-compose-send` builds `m.room.message` content and always goes through a local echo (`neoment-echo`); `neoment-compose-send-echo` hard-codes `m.room.message`, `neoment-events-echo-message` builds an `m.room.message` event, and `neoment-room-send-again` / `neoment-room-discard-unsent` assume message content. `neoment-compose--sent` moves the fully read marker and clears the read hold.
- `neoment-events--attachment` already validates `w`, `h`, `size` and `mimetype` with `neoment-events--positive-int`, `neoment-events--natnum` and `neoment-events--string`.
- `neoment-room--ensure-can-post` checks only `m.room.message` and shows `neoment-no-post-permission-message`.

## Goals / Non-Goals

**Goals:**
- Pack data survives restarts without extra requests in the normal case.
- Pack parsing is a pure function of stored data, reusable later for custom emoji and reactions.
- The whole flow works from the keyboard: one key, a completing-read, optional confirmation.

**Non-Goals:**
- Showing sticker images inside the completion list.
- A local echo for stickers.
- Any write to pack data.

## Decisions

### 1. Cache the packs (not refetch on start)

Both the user pack data and room packs are saved in `cache.json`. Refetching on start would cost one state request per joined room (packs live in room state with arbitrary state keys, and there is no per-type bulk endpoint), and would still race the first sync. Caching follows how power levels, pins and the ignored list already work and costs a few kilobytes per pack.

- Client slot `user-image-packs`: the symbol `unknown`, or a plist `(:user-emotes CONTENT :emote-rooms CONTENT)` where each CONTENT is the raw account data alist or nil. Default `unknown`; set known by sync events, by an initial sync without them (like `m.ignored_user_list`), by the cache, or by the restore fetch. Saved as `image_packs` (`{"user_emotes": ..., "emote_rooms": ...}`, `null` for none) only when known.
- Room slot `image-packs`: the symbol `unknown`, or an alist `(STATE-KEY . (:event-id ID :content CONTENT))`. Default nil (known, none): a new room struct is only ever filled from a full state block (initial sync or a new join), so nil is correct. Only a cache from an older version, which has no `image_packs` room key, loads as `unknown`. Saved as `image_packs`, an object from state key to `{"event_id": ..., "content": ...}` (`{}` for none). An `unknown` room is saved without the key, so it stays unknown after the next load.

Alternative considered: refetch on start. Rejected for the request cost above.

### 2. Migration from an older cache

- User pack data: `neoment-auth--fetch-image-packs`, next to `neoment-auth--fetch-ignored-users` and called at the same point in `neoment-login`, GETs both account data types once, each applied only while still unknown. A failure leaves it unknown; the sticker command then treats unknown as empty (no candidates from that source).
- Room packs: fetched lazily by the sticker command (see decision 6), not on room open, so opening rooms costs nothing extra and only rooms that matter for stickers are fetched.

### 3. New `image-packs` capability and `neoment-image-packs.el`

`media-attachments` is about downloading, showing and opening media; packs are a separate data source that later issues (custom emoji, custom reactions) will reuse. A new capability and file keep that boundary. `neoment-image-packs.el` holds pack parsing (`neoment-image-packs-stickers (room-id)` returning `(LABEL . PLIST)` with `:url :body :info :shortcode :pack-name`), the usage filter, labels, the annotation function, and the on-demand room fetch. It requires only `neoment-client`/`neoment-events` helpers so tests can call it without buffers.

### 4. Room pack state handling in `neoment-events.el`

A new `"im.ponies.room_emotes"` branch in `neoment-events-handle` calls a new helper `neoment-events--set-room-pack` (`neoment-events--set-room-state` stays unchanged: it is for `""` keys). The helper ignores history, requires a string state key, removes the entry when the content is empty/not an object or the event arrived redacted (`neoment-events--redacted-p`), else stores `:event-id` and `:content`. An `unknown` slot becomes an alist on the first live event. No timeline message is added (same as power levels). `neoment-events--handle-redaction` additionally drops a room pack whose `:event-id` equals the redaction target, before its existing logic; this runs whatever the rest of the handler decides, since a pack state event is never a timeline message.

### 5. Sending without a local echo

Stickers are sent with `neoment-api-send-event` directly (as edits are), not through `neoment-echo`. The echo path hard-codes `m.room.message` in sending, in the echo message builder, and in the send-again/discard/copy commands; giving echoes an event type would touch all of them for a short-lived placeholder. The sticker shows once sync delivers it, normally within a second. On success `neoment-compose--sent` is called (clear-hold only outside a thread), matching `neoment-compose-send`; on failure `Sticker not sent: <error>` is shown.

`neoment-compose-sticker-content (sticker &key thread-root-id reply-to)` builds the content. It reuses the relation shape of `neoment-compose-message-content` (factor the `m.relates_to` block into a small helper shared by both, rather than copying it). `info` validation reuses the `neoment-events--positive-int` / `--natnum` / `--string` helpers; `neoment-json-encode` writes nil as `{}`, so the builder always includes the `(info . ALIST)` pair, with ALIST possibly nil, instead of leaving the key out as `neoment-compose-message-content` does for attachments; `info` is required by the spec. `m.mentions` is always included: `{"user_ids": [REPLY-SENDER]}` for a reply, unless the sender is the current user (as in `neoment-compose-message-content`), and `{}` otherwise. The reply relation alone notifies nobody: the default push rules that notify on replies and mentions are written for `m.room.message`, and an event without `m.mentions` makes servers fall back to legacy keyword matching on `body`, which for a sticker is its shortcode. With `m.mentions` present the `.m.rule.is_user_mention` rule (which matches any event type) notifies the replied user, and `{}` stops a shortcode that happens to equal a display name from pinging anyone. The command passes the replied message's sender as `:reply-sender`.

### 6. The command `neoment-room-send-sticker`

Flow, all from point:
1. `neoment-room--ensure-room-buffer`.
2. `(neoment-room--ensure-can-post neoment--room-id "m.sticker")`: the function gains an optional EVENT-TYPE (default `"m.room.message"`, so existing callers are unchanged). Its error comes from a small alist `neoment-room--no-permission-messages` (event type to the variable holding the message): `m.sticker` gives `You do not have permission to send stickers in this room`, any unlisted type `neoment-no-post-permission-message`.
3. With a prefix argument, take `neoment-room-message-at-point`; nil (it already reports `No message under the cursor`) stops.
4. Collect the rooms whose packs are `unknown` (the current room, plus joined and loaded rooms named in `emote_rooms`), fetch each with `GET /rooms/<r>/state` in parallel, and apply their `im.ponies.room_emotes` events through the same helper as sync, so the room becomes known (nil when it has none). A room whose fetch fails stays `unknown` and gives no candidates this time. Continue once every request answered. In the common case nothing is unknown and this step finishes synchronously.
   - **Live events during the fetch.** While a room's packs are `unknown`, a single live pack event cannot be applied (it does not tell the other packs), but the fetched state may be older than it. `neoment-events.el` keeps a weak `eq` hash table from room struct to the pack changes seen while a fetch is in flight: `neoment-image-packs-ensure-rooms` calls `neoment-events-room-pack-fetch-start` before the request, and `neoment-events--set-room-pack` / `neoment-events--remove-redacted-pack` push a replay closure for that room instead of dropping the change. When the response lands, `neoment-events-room-pack-fetch-end` returns the kept changes, oldest first, and they are replayed after the fetched state is installed. A failed fetch drops them; the room stays `unknown` and the next fetch reads current state. The table lives in `neoment-events.el` because `neoment-image-packs.el` requires that file, not the other way round.
   - **Prompting.** The continuation (steps 5 to 8) may run in an HTTP callback, which must not prompt. It goes through `neoment-moderation--prompt-later`, the repo's existing helper (a `neoment--defer` wrapper that cancels silently on quit and shows other errors), so the prompt runs from the command loop and a quit or error cannot disrupt other callbacks. The helper is generic but stays in `neoment-moderation.el`, which `neoment-room.el` and `neoment-room-info.el` already require; moving it would only rename some fifteen call sites. A small `neoment-room--prompt-in` wraps it to re-check, inside the deferred function, that the buffer is live and the client unchanged, and to run in that buffer.
5. Build candidates; none → `No stickers in your image packs`.
6. `completing-read "Sticker: "` with `require-match`, a completion table whose metadata gives `annotation-function` (pack name) and `category` `neoment-sticker`.
7. If `neoment-sticker-preview`, download with `neoment-media-image-file` and ask `y-or-n-p` with the image inserted in the prompt (falls back to a text prompt when the download fails or images are unsupported). The download callback defers the confirmation through `neoment-room--prompt-in`, like step 4.
8. Send (decision 5).

The prefix-argument reply was chosen over a separate "reply with sticker" command to keep one key.

**Key `S`.** `S` is free in `neoment-room-mode-map`, but the issue's claim that it is free in `neoment-room-menu` is not quite right: the menu's "Room settings" group already has `("S" "Permissions" neoment-room-set-required-level)`, a menu-only entry (no room key). A transient prefix cannot give one key to two suffixes. Decision: `S` in the menu becomes "Send sticker" in the "Attachments" group, because the menu promises every room command "under its usual key" and the room key is `S`. "Permissions" moves to `=` in the menu (free in the menu and the mode map). The room info buffer keeps `S` for `neoment-room-info-set-required-level`, which is its own keymap. The README's menu description is updated accordingly. This is a visible key change for an existing menu entry; if the user prefers to keep `S` for Permissions, the alternative is to give "Send sticker" a different menu-only key and accept that the menu key differs from the room key.

### 7. Labels and annotation

Candidates are first collected as `(shortcode pack-name plist)` in source order; a shortcode seen more than once gets `shortcode (pack-name)` for every occurrence. If the suffixed labels still collide (same shortcode, same pack name in two rooms), a numeric suffix ` <2>` is appended so no candidate is lost. Labels have newlines and control characters replaced by spaces, as mention candidates do. An image whose shortcode is empty or blank after that cleaning is skipped: its label would be blank, and an empty answer to the `require-match` prompt would choose it.

## Risks / Trade-offs

- [Room pack set by an event that the cache stores but the server later redacts while the client is offline] → The redaction arrives in the next sync's timeline (or the state block shows the redacted event), which removes the pack.
- [Limited sync gaps] → The sync state block carries current state for gaps, so a pack change inside a gap still applies.
- [No local echo] → A slow server leaves no immediate feedback; mitigated by a `Sending sticker...` message in the echo area that the success or error message replaces.
- [Large packs in the cache] → Packs hold only URLs and metadata; size grows linearly and is acceptable.
- [Unknown packs from an older cache whose account data fetch failed] → The sticker command simply has fewer candidates; the next change to the account data fixes it.
- [Menu users used to `M S` for Permissions] → it moves to `M =`, documented in the README; see decision 6.

## Migration Plan

Additive. An older cache loads with pack data unknown; it fills in through the restore fetch and on-demand room fetches. Rolling back to an older version ignores the new cache keys.

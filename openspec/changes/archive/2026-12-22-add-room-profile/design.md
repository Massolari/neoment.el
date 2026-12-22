# Design

## Context

See proposal.md for the motivation. Relevant current state:

- `neoment-profile.el` owns the global profile: `neoment-profile--fetch` (GET `/profile/<user>`, fills `neoment-profile--state`), `neoment-profile--put-field`, the avatar upload flow (`neoment-media-upload`, then PUT), the image file predicate `neoment-profile--image-candidate-p`, and the client-reset guard pattern (`(eq client neoment--client)`).
- Room names live in `neoment-room-member-names` (user → `(NAME . TS)`), set by `neoment-events--store-member-name`. Member avatars are not stored anywhere, so the current per-room avatar is only known from the server.
- `neoment-events--store-member-name` currently calls `neoment-set-display-name` for the user's own live member events, so a room nickname becomes the cached global name (documented in the user-profile spec as "the cached global name is a room nickname"). The room-list header and rooms without a room name then show the nickname.
- `neoment-json-decode` turns JSON `null` and `[]` into nil, and `neoment-json-encode` turns nil into `{}`. Re-sending a decoded member event verbatim could therefore change `null` fields into `{}`.
- Room info buffers set `neoment--room-id`, as room buffers do. They re-render after sync (`neoment--after-sync`) and from explicit `neoment-room-info-refresh` calls, but not on `neoment-client-mark-room-changed nil` (a fetched global name).
- `neoment-room-info-mode-map` already binds `A` (add address); `n` and `M` are free. The room command menu has a `#` sub-menu pattern (`neoment-room-address-menu`); `@` is free.

## Goals / Non-Goals

**Goals:**
- Set or reset your own name and avatar in one room from the room buffer (M-x, menu) or the room info buffer (keys), from any line.
- Never drop the other member fields when changing one.
- Keep the cached global name a profile name, not a room nickname.

**Non-Goals:**
- Showing per-member avatars in the timeline or member list (they are not stored today).
- Setting a room avatar from the clipboard (the room avatar has `C`; can be added later).
- Preventing the server from overwriting room names on a global profile change.
- Slash commands in the compose buffer (`/myroomnick`).

## Decisions

1. **Code lives in `neoment-profile.el`** under a new `;;;; Room profile` section, reusing its fetch, upload and image-predicate helpers. `neoment-room-info.el` and `neoment-room.el` bind autoloaded commands (`declare-function` where needed) instead of requiring `neoment-profile`, avoiding new load-order coupling. Alternative: `neoment-moderation.el` (room state setters), rejected because these commands concern the user's own profile and need the profile helpers.

2. **Target room** comes from `neoment--room-id` of the current buffer when its major mode is `neoment-room-mode` or `neoment-room-info-mode`; otherwise `user-error "Not in a room buffer"`. The room must be joined (`neoment-moderation--ensure-joined`, giving `Only available in joined rooms`). Alternative: prompting for a room outside a room buffer; rejected to keep the scope small (can be added later).

3. **Prompt first, fetch at send time.** The name prompt is pre-filled from local data (`neoment--room-member-name`, else the cached global name), so it appears at once. Only after the answer does the code `GET .../state/m.room.member/<user>` and `PUT` the merged content. This keeps the content as fresh as possible and avoids an asynchronous prompt. Alternative: fetch first then prompt (as `neoment-profile--with-profile` does); rejected as slower and unnecessary since the prefill is only a convenience.

4. **Merging content, joined only.** A helper takes the fetched content alist, drops keys whose value is nil (decoded `null`/`[]`, which would encode as `{}`), then sets or removes `displayname` / `avatar_url`; every other key, `membership` included, is kept as fetched. Removal (reset to an empty profile value) deletes the key rather than sending `""`. The PUT is only sent when the fetched `membership` is `"join"`: local state can be stale (the user left or was kicked from another client while the prompt was open), and a PUT with `membership` `join` would then join the room again. Another membership, or a GET failing with `M_NOT_FOUND` (no member event), shows `Error setting display name in <room>: you are not joined` (or the avatar prefix) and sends nothing. Alternative: Element's fallback of sending `{"membership":"join"}` plus the new field on `M_NOT_FOUND`; rejected for the same re-join risk. Other GET errors abort with the room profile error message.

5. **Reset** fetches the global profile with `neoment-profile--fetch` (so `neoment-profile--state` is refreshed too) and uses its `:displayname` / `:avatar-url`. The avatar reset compares with the fetched member `avatar_url` to short-circuit with `Already using your profile avatar`. `neoment-set-room-avatar` with a prefix argument calls the reset command.

6. **Local name update** after a successful name PUT: a new helper in `neoment-client.el` (`neoment-apply-own-room-display-name ROOM-ID NAME`) stores NAME in that room's `member-names`, keeping the existing timestamp (0 when none), so the sync echo (newer `origin_server_ts`) still wins, mirroring `neoment-apply-own-display-name`. Then `neoment-client-mark-room-changed ROOM-ID` and `neoment-room-info-refresh ROOM-ID`. Avatar changes need no local update (avatars are not stored); the room info buffer is refreshed anyway.

7. **Own member events refetch instead of set.** In `neoment-events--store-member-name`, the event's name is never stored as the user's own global name. The own cached entry is never forgotten either, since the rooms list header shows it: forgetting it on every differing event (a nickname echo, an avatar-only change in a room with a nickname, resent state) would show the raw user id, and with a transient fetch failure plus the 60 s retry cooldown it would stay the id. Instead, when a cached entry exists, differs from the event's name, and the event actually changed the name (no `prev_content`, or its `displayname` differs from the new one), `neoment-client-fetch-display-name-function` is called; the existing request dedup and cooldown apply, and the result overwrites the entry when it lands, the old value being shown meanwhile. Other users keep the forget behaviour. Alternative: keep setting it but skip when a room nickname is detected; rejected, a client cannot tell a nickname from a global rename from one event. The cost is one deduplicated profile request per own rename or nickname event.

8. **Room info line** `My name here: …` rendered for joined rooms after the `Guests:` line. Room name from `neoment--room-member-name`, global from the cached global entry (`neoment-client-display-names`); when no global entry is cached, call `neoment-display-name` for the user to start the fetch and omit the suffix. To re-render when that fetch lands, `neoment--room-changed` in `neoment.el` also schedules a refresh of every open room info buffer for a nil ROOM-ID (the profile fetch case). A single room's changes need nothing more: sync re-renders its room info buffer (`neoment--after-sync`), and the room profile commands call `neoment-room-info-refresh ROOM-ID` after a successful change.

9. **Keys and menu.** Room info: `n` → `neoment-set-room-display-name`, `M` → `neoment-set-room-avatar` (prefix argument passes through). Room menu: `("@" "My profile here" neoment-room-my-profile-menu)` in the *Room* group, a transient with `n`, `a`, `A`. No inapt predicates: changing your own member event needs only the default state level that rooms grant to members for their own event, and the server error is shown otherwise.

## Risks / Trade-offs

- [Re-sending other fields such as `reason` or `join_authorised_via_users_server`] → Same behaviour as Element (keep all content); auth rules only check the latter on a transition into `join`, so it is harmless on a join→join update.
- [After an own global rename from another client, the rooms list header shows the old name until the profile fetch returns, or until the cooldown retry after a transient failure] → Showing the previous name briefly is better than showing the user id or a nickname.
- [A membership change between the member GET and the PUT can still race] → The window is one round trip, much shorter than the prompt; accepted.
- [A global rename from Neoment (#263) or another client overwrites room nicknames server-side] → Documented in the command docstrings and README; not prevented.
- [Room info buffers re-rendering on every `mark-room-changed nil`] → These are rare (profile fetches); render is cheap and keeps point (existing behaviour of `neoment-room-info-refresh`).
- [Existing tests asserting that own member events set the global name] → Update them to the new matrix-events requirement.

## Open Questions

- Should a clipboard variant (`neoment-set-room-avatar-from-clipboard`) be added later for parity with room avatar `C`? Deferred; does not affect this design.

# Design

## Context

See proposal.md for motivation. Relevant current state:

- `neoment-room-info.el` already renders a `─`-framed buffer with an avatar line, `o` (open with attachment handler via `neoment-media-open-image`) and `z` (zoom via `neoment-media-avatar-size`), and quits with `quit-window t`. The profile buffer follows the same patterns.
- `neoment-media-upload` uploads a file and returns `(:ok (:url MXC ...))` or `(:error ERR)`; `neoment-media-mimetype` gives a file's mime type.
- Display names live in two tables: the client-wide global table (`neoment-client-display-names`, `user -> (NAME . TS)`) and each room's `member-names` table. `neoment-display-name` prefers the room name over the global one. Both tables use "newer timestamp wins" (`neoment--set-name-if-newer`, `>=`). The rooms list header uses the global name; room buffers and mentions use the room name.
- `neoment-set-display-name` already exists in `neoment-client.el` as the internal global-cache setter, so the issue's suggested command names cannot be used as-is.
- `neoment-events-fetch-display-name` guards its callback with `(eq client neoment--client)` so a response from before a reset has no effect.
- `neoment-rooms-target-window` picks the window next to the rooms list; `neoment-rooms-show-room-info` uses it.

## Goals / Non-Goals

**Goals:**
- A self-contained `neoment-profile.el` with the mode, rendering, commands and requests.
- Commands that act on the logged-in user and never depend on point, so they work from any line and from `M-x`.
- An immediate local name update that a later sync event can always override.

**Non-Goals:**
- No global avatar cache: the own avatar is only needed in the profile buffer, which fetches it.
- No throttling or merging of the burst of `m.room.member` events the server sends to every joined room after a rename (see Risks).
- No per-room nickname or avatar.

## Decisions

### Command names under `neoment-profile-`
Commands are `neoment-profile`, `neoment-profile-set-display-name`, `neoment-profile-set-avatar`, `neoment-profile-remove-avatar`; the buffer-only commands are `neoment-profile-open-avatar`, `neoment-profile-toggle-avatar-zoom`, `neoment-profile-quit`. Alternative: rename the existing internal `neoment-set-display-name` to free the name; rejected because it touches unrelated callers and tests and gains nothing for the user.

### State held in buffer-independent variables
The last fetched profile (`displayname`, `avatar_url`, a `loaded` flag, a `failed` flag) is kept in a module variable tied to the client (cleared from `neoment-client-reset-hook`, which also re-renders an open profile buffer to `Not logged in`), not buffer-locally. The standalone commands then know the current name to pre-fill the prompt and whether there is an avatar to remove, even with no buffer open. When nothing is loaded, the standalone commands fetch the profile first and continue in the callback, deferred to the command loop and skipped when the client was reset meanwhile. Each new fetch (open or `g`) clears `failed` first, so the buffer shows `Loading profile…` again; `g` with no session shows `Not logged in` instead of fetching. The profile buffer only renders that state; after a successful change the state is updated and the buffer (if open) re-rendered.

### Requests
Use `neoment-api-request` directly: `get /_matrix/client/v3/profile/<enc user>`, `put .../displayname :json ((displayname . NAME))`, `put .../avatar_url :json ((avatar_url . MXC))`. Each callback captures `neoment--client` and returns early when it differs (same guard as `neoment-events-fetch-display-name`). Errors go through `neoment-http-error-message`, which already prefers the server's `error` text over `errcode`. Clearing uses `""` for both fields, as the issue suggests and Synapse treats as unset.

### Avatar file selection
`read-file-name` with `MUSTMATCH` and a predicate that accepts directories and files matching `image-file-name-regexp`, so completion only offers images; after reading, the file is still checked with `file-regular-p` and `neoment-media-mimetype` (`image/` prefix), since the user can type any path. Alternative: filter only after reading; rejected because completion candidates would be cluttered with non-images.

### Local name update keeps the old timestamp
A new helper in `neoment-client.el`, `neoment-apply-own-display-name NEW OLD`, reads the global entry `(G . TS)`, stores `(NEW . TS)` in the global table, and for every joined room whose own entry is `(OLD . RTS)` stores `(NEW . RTS)`, then calls `neoment-client-mark-room-changed nil`. Reusing the existing timestamps (instead of the local clock) means the server's propagated member events, which carry a later `origin_server_ts`, always replace the local values, and local clock skew can never make a stale local value win over a later real event. Rooms with no own entry already fall back to the global name. OLD is the profile display name loaded from the server before the PUT, not the cached global name `G`: sync stores the user's newest live room member name globally (`neoment-events--store-member-name`), which may be a room nickname, so comparing against `G` would rename the nickname room and miss rooms showing the real profile name. Only when OLD is nil does the helper fall back to `G`. Rooms whose name differs from OLD are room-specific nicknames and are left alone, matching what servers do when propagating.

Alternative: update only the global table and wait for sync for room names; rejected because room buffers and mentions read the room name first, so the rename would not be visible until sync, which is what the issue asks to avoid.

### Opening from the rooms list
`neoment-profile` itself selects `neoment-rooms-target-window` before `switch-to-buffer`, the same pattern as `neoment-room-directory`, so it opens next to the rooms list from `M-x`, `neoment-command` and the menu too, not only from `P`; elsewhere that is the selected window. `P` runs `neoment-rooms-show-profile`, which just calls `neoment-profile`. `neoment-profile.el` requires `neoment-rooms` (no cycle: `neoment-rooms` only declares `neoment-profile`).

### Wiring
`neoment.el` requires `neoment-profile`, adds `neoment-profile-mode` to `neoment--buffer-modes` (so `neoment-quit` kills it), adds `("profile" . neoment-profile)` to `neoment-subcommands`, and `("P" "Profile" neoment-profile)` to the Settings column of `neoment-menu`. `neoment-profile-mode` derives from `special-mode` and binds `?` to `describe-mode`; it is added to the `neoment-help-key-in-every-mode` test.

## Risks / Trade-offs

- [Burst of membership events after a rename] The server sends one `m.room.member` event per joined room. These already render as one `changed display name` line per room and are skipped by desktop notifications (own sender, state events), so no flood beyond one line per room. → Covered by a test that a sync with such events for the own user produces no notification; no code change expected.
- [Pre-filled name from a stale cache] If the profile was loaded long ago, the prompt may show an outdated name. → The standalone commands and the buffer refresh the state on `g` and on each open; staleness only affects the pre-filled text, not correctness.
- [Upload succeeds but avatar PUT fails] The uploaded file stays in the media repository unused. → Acceptable; Matrix has no client-side delete for media. The error is shown and the old avatar kept.
- [Server ignores `""` for avatar removal] Some servers might reject it. → The server's error message is shown; no fallback to `null` unless reported.

## Open Questions

- Whether the profile buffer should also be openable from the room info buffer of a DM or from a room buffer key. Deferrable: it only adds bindings.

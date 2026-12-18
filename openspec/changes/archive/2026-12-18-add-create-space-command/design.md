# Design

## Context

- The only `createRoom` call is `neoment-api-create-dm` (`neoment-http.el`), which hardcodes its body.
- Space management lives in `neoment-space.el`: `neoment-space--ensure-buffer`, `neoment-space--may-manage-p`, `neoment-space--no-permission`, `neoment-space--name`, `neoment-space--reload-buffer`, and `neoment-space-add-room`, which sends `m.space.child` with `via` set to `(neoment-api-server-name)`.
- `neoment-space.el` already requires `neoment-rooms`, so `neoment-rooms.el` cannot require `neoment-space` back. It uses `declare-function` for `neoment-space-open`.
- `neoment-rooms-open-room ROOM-ID t` opens a space buffer next to the room list even before sync knows the room. `neoment-space-reload` fetches power levels only for known rooms, and the hierarchy endpoint works for a new joined space.
- A new space shows up in the room list after the next sync (`neoment-room-room-type` from `m.room.create`).

## Goals / Non-Goals

**Goals:**
- One general `createRoom` helper that DMs, spaces and a later `neoment-create-room` share.
- One prompt and validation path shared by the top-level and subspace commands.

**Non-Goals:**
- Inviting users, setting an avatar, or `history_visibility` / `guest_access` in `initial_state` for public spaces. The server preset defaults apply.
- Retrying or undoing a creation whose child link failed.

A restricted ("space members") join rule for subspaces was first a non-goal; it was added in review: the subspace visibility prompt offers `?s` "space members" first, and that choice adds a restricted `m.room.join_rules` event allowing members of the parent to `initial_state` (see `openspec/specs/spaces/spec.md`, "Subspace join rule").

## Decisions

### `neoment-api-create-room (body callback)` in `neoment-http.el`
BODY is an alist encoded as the JSON body, passed through unchanged. CALLBACK receives `(:ok ROOM-ID)` or `(:error ERR)`, as `neoment-api-create-dm` does today. `neoment-api-create-dm` becomes a call to it with the same body (`invite`, `is_direct`, `preset trusted_private_chat`), so the request it sends does not change.
Alternative: keyword arguments (`:name :topic :preset ...`). Rejected: `createRoom` has many optional fields, and an alist maps one-to-one onto the spec without the helper learning each one.

### Prompt helper `neoment-space--read-new-space`
It returns a plist `(:name :topic :public :alias)` or signals a `user-error` for invalid input. Each check runs right after its own prompt, so an empty name stops before the topic prompt. The checks are an empty or whitespace-only name, and an address that is empty or contains `#`, `:` or whitespace. Inputs use `read-string` and `read-multiple-choice` (`?i` "invite only", `?p` "public"). Keyboard only, no completion needed. `C-g` quits as usual. The spec messages ("The space name cannot be empty", the address message) are the `user-error` texts. A `user-error` is shown in the echo area, as the existing `Not in a space buffer` error is.
Alternative: re-prompt on invalid input. Rejected to keep the flow simple; the user reruns the command with the same key.

### Body builder `neoment-space--create-body (options &optional parent)`
It builds the alist from the plist: `name`, `topic` (only when non-empty), `preset`, `visibility`, `room_alias_name` (public only), `creation_content ((type . "m.space"))`, and `power_level_content_override ((events_default . 100))`. With PARENT it adds `initial_state` holding a single `m.space.parent` event with content `((via . (SERVER)) (canonical . t))`. A pure function, so tests check the body directly as well as through the HTTP stub.

### Shared runner `neoment-space--create (options parent callback-on-created)`
It shows `Creating space <name>...`, calls `neoment-api-create-room`, and shows `Error creating space: <e>` on error. On success it calls the given continuation with the new room id. `neoment-create-space` passes a continuation that shows `Created space <name>` and calls `(neoment-rooms-open-room id t)`. `neoment-space-create-subspace` captures the parent buffer, parent id and parent name before prompting. Its continuation sends `neoment-api-send-state parent "m.space.child" id ((via . (SERVER)))` and then:
- On success: `neoment-room-add-space-child` on the parent, if known locally, plus `neoment-rooms-schedule-refresh`, so the room list nests it once sync delivers the room, as `neoment-space-remove-room` does for removals. Then `Created space <name> in <parent>`, `neoment-space--reload-buffer` on the parent buffer, and opening the new space.
- On failure: `Created space <name>, but could not add it to <parent>: <e>` through `neoment-notify--error`, then opening the new space. The space exists, so the user should still reach it.

### Subspace preconditions
`neoment-space--ensure-buffer` comes first. A non-member gets `Join this space to create a subspace in it`: a space buffer can show an unjoined space (preview), and its power levels are unknown, so `neoment-space--may-manage-p` would allow it and create an orphan space with a dangling parent link. The check is `neoment-space--member-p`: `neoment-room-is-member-p`, or, for a room not known locally, a `(USER-ID . ID)` pair in `neoment-space--created`. `neoment-space--create` records that pair on every successful creation (top level or subspace), because the new space's buffer opens before sync delivers the room, and the creator would otherwise be refused in a space they just made. A previewed unjoined space is also unknown locally but was not created by the user, so it is still refused; once sync knows the room, its member list decides. Then `neoment-space--may-manage-p`, failing with `neoment-space--no-permission`. Both checks run before any prompt, like `neoment-space-add-room`.

### Login check
`neoment-create-space` checks `neoment-logged-in-p` first and shows `Not logged in`, like `neoment-join` and `neoment-room-directory`.

### Keys: `C` in both buffers
`C` is free in `neoment-rooms-mode-map` and `neoment-space-mode-map`. Using the same key for "create space" in both places is easy to remember. It keeps the README's single-letter convention ("Every buffer is read-only and uses single letters"). It also leaves `c` free in both maps for a later "create room". The issue's alternatives were a `c s` prefix, which would be the first multi-key prefix in these maps, and `c` in the space buffer, which would take the key a later "create room in this space" would want. `neoment-rooms.el` adds `(declare-function neoment-create-space "neoment-space")`, and `neoment-create-space` is `;;;###autoload`ed, so the binding works whether or not `neoment-space` is loaded yet. `neoment-menu` gets `("C" "Create a space" neoment-create-space)` under "Rooms" (`c` there is "Clear cache").

## Risks / Trade-offs

- [Creation succeeds but the child link fails, leaving a space with an `m.space.parent` the parent does not confirm] → The message says so explicitly, and the space buffer opens so the user can act. The parent's admin can add it later with `a`.
- [Space buffer opens before sync knows the room] → Buffer is named by the hierarchy after the first load (existing rename logic). The power levels of the new space are not fetched until a later reload, so `may-manage` is permissive until then. The server still decides.
- [`events_default 100` stops non-admins from posting in the space room] → This is intended (spaces are not chat rooms) and matches other clients.

## Migration Plan

None: additive commands and keys. `neoment-api-create-dm` keeps its signature and request body.

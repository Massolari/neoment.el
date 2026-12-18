# Design

## Context

See proposal.md for motivation and specs/room-creation for the behaviour. What the code does today:

- **One hard-coded `createRoom`.** `neoment-api-create-dm` (neoment-http.el) posts `{invite, is_direct, preset: trusted_private_chat}` and answers `(:ok ROOM-ID)`; when the answer has no `room_id` it answers `(:ok nil)`, and `neoment-join` then calls `neoment-rooms-open-room nil`. Endpoint helpers in neoment-http.el all follow the shape `(neoment-api-request METHOD PATH :json ALIST :callback ...)`, and JSON bodies are alists encoded by `neoment-json-encode` (`:false`, vectors for arrays).
- **Space management.** `neoment-space-add-room` checks `neoment-space--may-manage-p` before anything, shows `neoment-space--no-permission` otherwise, sends `m.space.child` with `{"via": [<server>]}` via `neoment-api-send-state`, and reloads the space buffer with `neoment-space--reload-buffer`. It does **not** set `m.space.parent` on the child (the issue says it does; it does not). `neoment-space-remove-room` updates the local space children (`neoment-room-remove-space-child`) before the sync echo and schedules a rooms list refresh; add does not. Every interactive space command starts with `neoment-space--ensure-buffer` (user error `Not in a space buffer`).
- **Opening a room the client does not know yet** already works: `neoment-join`'s DM path opens the new id right after `createRoom`, and `neoment-room-open` creates the room struct with `neoment-get-room`, loads history and fetches members/power levels. The name shows as the id until sync delivers state.
- **Keymaps.** `neoment-rooms-mode-map` and `neoment-space-mode-map` are `defvar-keymap`s; `c` is unbound in both. `neoment-rooms.el` references commands from files it cannot require with `declare-function` (e.g. `neoment-room-directory`). `neoment-space.el` requires `neoment-rooms`, `neoment-room`, `neoment-preview`. `neoment.el` requires every module and holds `neoment-subcommands` and `neoment-menu`, where `c` is already "Clear cache".
- **Prompts.** Existing commands use `read-string`, `read-multiple-choice` (one key, e.g. remove/cancel) and `y-or-n-p`; tests stub them with `cl-letf` and capture requests with `neoment-test-with-http`.
- **Room versions.** Restricted join rules exist from room version 8. Synapse defaults to 10 today, but older or other servers may default lower.

## Goals / Non-Goals

**Goals:**
- One `createRoom` helper shared by DMs, rooms and spaces (#254), with a uniform `(:ok ROOM-ID)` / `(:error ERR)` answer.
- One prompt flow shared by the plain command and the in-space command, so they cannot drift.
- Everything from the keyboard and from point: no mouse, no buffer to fill in, the target space is the buffer's space regardless of the line.

**Non-Goals:**
- Avatar, room version picker, history visibility, guest access, `m.federate`, power level overrides, encryption.
- Creating a room inside the space at point in the rooms list (see Open Questions).
- Changing `neoment-space-add-room` (it keeps sending only `m.space.child`).
- A `C` key in the room buffer or `neoment-room-menu`: that menu lists the room buffer's own keys ("under their usual keys"), and creating a room is not a room buffer action. The global `neoment-menu` gets it instead.

## Decisions

### 1. `neoment-api-create-room (options callback)` takes the raw body alist

The helper posts OPTIONS unchanged as the JSON body and normalises the answer: a string `room_id` → `(:ok ID)`, a missing one → `(:error (:error "No room id in the answer"))` (same wording as `neoment-api-resolve-alias`), errors passed through. `neoment-api-create-dm` becomes `(neoment-api-create-room `((invite . [,user-id]) (is_direct . t) (preset . "trusted_private_chat")) callback)`.

Why an alist rather than keyword arguments: the `createRoom` body has many optional keys (#254 uses `creation_content` and `power_level_content_override`, this change uses `initial_state` and `room_version`), and the issue explicitly asks for an alist. Callers build only the keys they need, and nothing has to change in the helper for a new key.

### 2. Body builder separate from the prompts

A pure function `neoment-create--room-body (answers space-id room-version)` turns the collected answers (a plist: `:name :topic :join :alias :publish :invite`) into the body alist, leaving out empty keys. Keeping it pure makes every body scenario in the spec a direct unit test without stubbing the minibuffer. Spaces (#254) have their own pure builder, `neoment-space--create-body` in `neoment-space.el`, and share only `neoment-api-create-room`.

`initial_state` is built only when non-empty: the `m.space.parent` event (state key = space, `{"via": [server], "canonical": true}`) for a room in a space, plus the `m.room.join_rules` restricted event for the `s` choice. `canonical: true` follows Element and the spec's recommendation that a room created in a space names it as its main parent.

### 3. Prompt flow: sequential minibuffer reads, re-ask on invalid input

`neoment-create--read-answers (space-p)` asks, in order: name, topic, join choice (`read-multiple-choice` with `?i` invite only, `?p` public, and `?s` space members only when SPACE-P), then for public: address and directory publication (`y-or-n-p`), then invitees (`completing-read-multiple`). Invalid input re-asks with a corrected prompt rather than aborting, so a keyboard user does not have to start over; `C-g` cancels at any point before a request is sent.

- Choice keys: `i`/`p`/`s` are mnemonic and distinct; `p` for public matches the word on screen.
- Address: a leading `#` is stripped (users often type the full alias), `:` or whitespace re-asks. Other character rules are left to the server, whose `M_INVALID_PARAM`/`M_ROOM_IN_USE` message is shown verbatim.
- Invitees: candidates are the member ids of the joined rooms (`neoment-room-members-list` over `neoment-rooms`), deduplicated, without the user. An entry not matching `\`@[^:[:space:]]+:[^[:space:]]+\'` shows `Not a user id: <x>` and re-asks. The user's own id is dropped silently (inviting yourself is a server error).

Alternative considered: a transient with toggles for each option. Rejected for now: the issue asks for minibuffer prompts, a transient needs extra state for free-text fields, and the questions are few.

### 4. Where the code lives: a new `neoment-create.el`

`neoment-create.el` requires `neoment-client`, `neoment-http`, `neoment-notify` and `neoment-rooms`, and holds the answers reader, the body builder, the room-version choice, `neoment-create-room` (autoloaded) and the shared runner `neoment-create--run (&key space-id on-created)`. It does not require `neoment-space`; the in-space command `neoment-space-create-room` lives in `neoment-space.el` (which requires `neoment-create`) and does what is space specific: `neoment-space--ensure-buffer`, the membership check (`neoment-space--member-p`, shared with #254's subspace creation, so a previewed space whose power levels are unknown is refused before a room is created that could not be added to it), the permission check, the space name, and an ON-CREATED callback that sends `m.space.child`, updates the local children and reloads the space buffer. `neoment-rooms.el` binds `c r` through `declare-function` plus the autoload cookie, as it does for `neoment-room-directory`. #254's space creation commands (`neoment-create-space`, `neoment-space-create-subspace`) live in `neoment-space.el` and call `neoment-api-create-room` directly.

Alternative: put everything in `neoment-room.el` next to `neoment-join`. Rejected: that file is already ~2600 lines and the flow has nothing to do with the timeline.

### 5. In-space ordering: create with the parent, then add the child

The room is created with `m.space.parent` in `initial_state` (one request, no window where the room exists without its parent claim), then `PUT m.space.child` on the space. If the child request fails, the room still exists, so the message says so (`Created <name>, but could not add it to <space>: <e>`) and the room opens; the user can retry with `a` in the space buffer. On success the client calls `neoment-room-add-space-child` on the known space and `neoment-rooms-schedule-refresh` before the sync echo (mirroring remove), opens the room and reloads the space buffer if it is still live.

Alternative: sending the child first is impossible (no room id yet). Rolling back (leaving the room) on child failure was rejected: it destroys a room the user asked for over a permission race.

### 6. Room version for restricted rooms: read capabilities only when needed

Only the `s` choice fetches `GET /_matrix/client/v3/capabilities` (new `neoment-api-capabilities`), so plain room creation stays one request. A pure `neoment-create--restricted-version (capabilities)` returns `:default` when the default version is numeric and ≥ 8, a version string (highest numeric `stable` ≥ 8 in `available`) otherwise, or nil when none. Non-numeric versions (`org.matrix.msc…`) are ignored. A capabilities error aborts with `Failed to create room: <e>`: sending a restricted join rule in a room version that does not support it would create a room whose join rule silently does not work.

Alternative: always set `room_version` to a fixed value like `"10"`. Rejected: it overrides the server's default even when that default is newer, and fails on servers that do not offer 10.

### 7. Keys: `c` prefix maps

`neoment-rooms-create-map` (`r` → `neoment-create-room`) bound to `c` in `neoment-rooms-mode-map`, and `neoment-space-create-map` (`r` → `neoment-space-create-room`) bound to `c` in `neoment-space-mode-map`. Named prefix maps make `c C-h` list the options. Each map also binds `s` to space creation (`neoment-create-space` in the rooms list, `neoment-space-create-subspace` in the space buffer), so `c` lists every creation command; #254's `C` bindings stay as they are. `neoment-menu` gains `("R" "Create a room" neoment-create-room)` in the Rooms group (`C` there is "Create a space" and `c` is Clear cache) and `neoment-subcommands` gains `("create_room" . neoment-create-room)`.

## Risks / Trade-offs

- [The new room shows its id as name until the next sync] → Same as DM creation today; sync usually arrives within a second. Seeding the name locally is a possible follow-up, not required by the spec.
- [Invite completion over all joined rooms' members can be large] → Candidates are a deduplicated list of strings; `completing-read-multiple` handles thousands fine. Members are only as complete as the lazily loaded member lists.
- [`initial_state` join rule overrides the preset's] → Matrix applies `initial_state` after the preset, which is the documented way to set a non-preset join rule; covered by a body unit test.
- [Space child failure leaves a room outside the space] → Clear message naming the space; `a` in the space buffer adds it.
- [Changing `neoment-api-create-dm`'s missing-id behaviour] → Previously opened a nil room (an error at best); now a readable error. Covered by a new scenario; existing DM tests are unchanged.

## Migration Plan

None: new commands and keys only; no stored data changes. Rollback is reverting the change.

## Open Questions

- Should `c r` in the rooms list, with point on a space line, offer to create the room inside that space? Deferred: it would be an extra choice after the existing flow and does not change the in-space flow designed here.
- Should the invite prompt also complete display names (`Bob (@bob:s)`)? Deferred nice-to-have; the spec only requires user id completion.

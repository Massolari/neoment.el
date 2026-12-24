# Proposal

## Why

Inviting someone to a room, inviting people while creating a room, and starting a direct message all need a full Matrix user id unless the person is a member of a direct chat or a small room (at most 50 joined members) the user is in. The bound comes from the fix for #275, whose design already named server-side user directory search as the follow-up. Anyone known only from a large room has to be typed as `@localpart:server`, which the user rarely knows by heart (issue #316).

## What Changes

- Add a client call for the homeserver user directory: `POST /_matrix/client/v3/user_directory/search` with `search_term` and `limit` (20).
- A shared two-step "find a user" flow: what the user types at an existing prompt, when it is not a user id, becomes a directory search term (a leading `@` of a partial id such as `@carol` is dropped). The results are offered in a second `completing-read` prompt (server order, names annotated, no profile fetch), which still accepts any typed id. No results, errors, a `limited` answer and `C-g` each have a defined outcome. Names from the results are remembered for later prompts and the timeline when no name is known yet.
- **Invite** (`neoment-moderation-invite`): non-id text searches the directory instead of showing `Not a user id: <text>`. Results that are already joined to the room, and the user, are not offered. The pick then goes through the existing checks and invite request.
- **Create room** invite prompt: a non-id entry is searched; the pick replaces it and the prompt is asked again with the resolved entries filled in. Nothing is sent until every entry is a valid id. The prompt's completion candidates become the bounded set the invite command uses (members of direct chats and rooms with at most 50 joined members) instead of every member of every joined room.
- **New command `neoment-direct-message`**: reads `Direct message (user id or name): `, searches the directory for a name, then opens the existing DM with the chosen user or creates one, exactly as `neoment-join` does for a user id. Reachable as `m` "Direct message" in the Rooms column of `neoment-menu` and as the `direct_message` subcommand of `neoment-command`. `neoment-join` is unchanged.
- No new user option.

## Capabilities

### New Capabilities
<!-- none -->

### Modified Capabilities
- `room-moderation`: "Invite a user" searches the directory for non-id text instead of refusing it; new requirement "Find a user in the user directory" (request, result filtering, naming, prompt, `limited`, no results, errors, blank answer and `C-g`).
- `room-creation`: "Invite prompt" (bounded completion candidates) and "Invalid invitees asked again" (non-id entries are searched and resolved, then the prompt is asked again); new requirements for unresolved entries and for leaving the results prompt (a blank answer re-asks the invite prompt with the entries unchanged; only `C-g` cancels).
- `room-membership`: new requirement "Start a direct message by name" (`neoment-direct-message`, menu key `m`, `direct_message` subcommand), built on "Join a direct message".

## Impact

- `neoment-http.el`: new `neoment-api-search-users`.
- `neoment-moderation.el`: directory result parsing and the shared search-and-pick helper; `neoment-moderation-invite` and `neoment-moderation--read-user`.
- `neoment-create.el`: `neoment-create--read-invite` and `neoment-create--read-answers` become continuation-passing (the search answer is asynchronous); `neoment-create--run` adapts; requires `neoment-moderation`. `neoment-space-create-room` goes through `neoment-create--run` and is unaffected at its interface.
- `neoment-room.el`: `neoment--open-or-create-dm` split out of `neoment-join`; new `neoment-direct-message`.
- `neoment.el`: `neoment-menu` key `m`, `neoment-subcommands` entry.
- `README.md`: command table entries for `neoment-direct-message`, `neoment-moderation-invite`/room invite and `neoment-create-room`.
- Tests: `test/neoment-moderation-test.el`, `test/neoment-create-test.el` (existing `read-answers` tests adapt to the callback), `test/neoment-actions-test.el` (where the `neoment-join` DM tests live).
- Homeservers: the endpoint is in every supported server (Synapse, Conduit family, Dendrite); results depend on server configuration, so typed ids stay accepted everywhere.

# Design

## Context

See proposal.md (Why) and the specs for behavior. Relevant code as it is today:

- `neoment-moderation.el`: `neoment-moderation--read-from` (trimmed `completing-read` over `((ID . NAME) ...)` through `neoment-moderation--user-table`, category `neoment-user`, name annotation), `neoment-moderation--invite-candidates (room-id)` bounded by `neoment-moderation--invite-source-p`, `neoment-moderation--user-id-p`, `neoment-moderation--prompt-later` (runs a prompt from the command loop via `neoment--defer`, silent on `quit`, shows other errors). `neoment-moderation-invite` refuses non-ids with `Not a user id: <text>`.
- `neoment-create.el`: `neoment-create--read-answers (space-p)` is synchronous and returns a plist; `neoment-create--read-invite` loops on `completing-read-multiple` over `neoment-create--invite-candidates` (every member of every joined room, the #275 shape) and re-asks on `Not a user id`. `neoment-create--run` consumes the plist; `neoment-space-create-room` calls `neoment-create--run`. `neoment-create.el` does not require `neoment-moderation` today; `neoment-moderation` requires only client, events, http and notify, so adding the require creates no cycle.
- `neoment-room.el`: `neoment-join` handles `@...` targets inline (`neoment--existing-dm`, `neoment-api-create-dm`). It requires `neoment-moderation` already.
- `neoment-http.el`: `neoment-api-public-rooms` is the model for a POST with a search term; `neoment-api-request` already answers `Not logged in` without a client and drops callbacks of a stale client.
- `neoment-client.el`: the global name table `neoment-client-display-names` maps id -> `(NAME . TS)`. It is written only by profile fetches (`neoment-events-fetch-display-name`, always timestamp 0, also caching "no name" as `(nil . 0)`) and by own-name changes. `neoment-set-display-name` exists but has no caller; it uses `neoment--set-name-if-newer`, whose `>=` lets a timestamp-0 write replace a timestamp-0 entry.
- `neoment.el`: `neoment-subcommands`, `neoment-menu` ("Rooms" column; `m` is free).

## Goals / Non-Goals

**Goals:**
- One search-and-pick helper used by invite, create room and the new DM command.
- No search-as-you-type: a request is sent only after RET, so it behaves the same in default completion, Vertico, Ivy, etc., and needs no debounce or cancellation.
- No profile request while building or annotating any prompt, including the results prompt.

**Non-Goals:**
- Changing `neoment-join` (it keeps accepting raw ids/aliases and does not search).
- Using the directory for the ignore prompt (`neoment-moderation-ignore-user` still says `Not a user id`), for kick/ban/power levels (members only), or for mentions.
- Avatars in results, identity-server (3PID) lookup, other servers' directories.

## Decisions

### 1. API: `neoment-api-search-users`

`(cl-defun neoment-api-search-users (&key term (limit 20) callback))` in `neoment-http.el`: `neoment-api-request 'post "/_matrix/client/v3/user_directory/search" :json `((search_term . ,term) (limit . ,limit)) :callback callback`. Callback gets `(:ok RESPONSE)` or `(:error ERR)`. Default `limit` 20 as in the issue; no `defcustom` (the issue allows one only if needed; 20 ranked results plus the `limited` hint is enough).

### 2. Result parsing: `neoment-moderation--directory-candidates (response &optional exclude)`

Returns `((ID . NAME) ...)` in server order (relevance-ranked; not re-sorted with `neoment-moderation--named`). Drops non-string or non-id `user_id` (`neoment-moderation--user-id-p`), the user's own id, duplicates, and ids for which EXCLUDE returns non-nil. NAME is `display_name` when it is a non-empty string, else nil (the table then shows the bare id). `results` that is not a list/vector yields nil.

**Deviation: EXCLUDE is a predicate, not a list.** For invite it is `(lambda (id) (neoment-room-is-member-p room-id id))`; building a list of a 17k-member room's ids to `member` against would be wasteful. Create passes a predicate over its other entries; DM passes nil.

### 3. Recording names: only when unknown

**Deviation from the issue** (which said `neoment-set-display-name` at timestamp 0): because profile fetches also store at timestamp 0 and `neoment--set-name-if-newer` uses `>=`, that call *would* replace a fetched profile name. Instead record a non-empty directory name only when the global table has no entry for the id (`(unless (gethash id table) (puthash id (cons name 0) table))`), via a small helper in `neoment-client.el` (e.g. `neoment-remember-display-name`) next to `neoment-set-display-name`. A recorded entry also stops `neoment-display-name` from fetching that profile later, which is the point. Call `neoment-client-mark-room-changed nil` when at least one name was stored so open buffers can re-render names (mirrors the profile-fetch path).

### 4. Shared flow: `neoment-moderation-search-user (term label exclude on-pick &optional on-miss on-blank)`

- `neoment-moderation--search-term (text)`: trim, drop one leading `@`, trim again; nil when empty. Callers treat nil like "not searchable" (for a lone `@`: show `Not a user id: @`).
- Shows `Searching users for "<term>"...`, calls `neoment-api-search-users`.
- On error: message `Failed to search users: <neoment-http-error-message>`. On no candidates after filtering: `No users found for "<term>"`. With ON-MISS non-nil, ON-MISS is called (through `neoment-moderation--prompt-later`) with that message string instead of showing it — create room uses this to re-ask its prompt with the message as a prompt prefix, because an echo-area message is hidden as soon as a minibuffer opens.
- Otherwise records names (decision 3) and, through `neoment-moderation--prompt-later`, runs `neoment-moderation--read-from` with prompt `LABEL: ` or `LABEL (more matches, refine the search): ` when `limited` is t, require-match nil. A non-nil answer calls ON-PICK with it. A nil (blank) answer calls ON-BLANK with no arguments when it is non-nil (directly: the code is already running from the command loop inside `prompt-later`), else does nothing. `C-g` is swallowed by `prompt-later` and calls neither.

**Decision: a separate ON-BLANK rather than reusing ON-MISS with nil.** ON-MISS keeps a single meaning ("show this message"), and callers that only care about misses are not forced to handle a nil case. Invite and DM pass no ON-BLANK, so blank still does nothing for them.

**Deviation: LABEL instead of a full PROMPT**, so the helper owns the `limited` wording consistently.

**Decision: always prompt, even for a single result.** Auto-picking one result could invite or DM the wrong person when the directory knows only a namesake.

### 5. Invite

`neoment-moderation-invite`: when `user` (read or passed) is non-nil, not an id and has a search term, call `neoment-moderation-search-user` with label `Invite user`, the room-member predicate, and ON-PICK `(lambda (id) (neoment-moderation-invite room-id id))`. Re-entering the command with USER-ID re-runs `ensure-joined`, the permission check, the id check and the "already in room" check — the room may have changed while the request was out. A non-id typed at the results prompt therefore gets `Not a user id: <text>` (USER-ID given skips the search, so there is no loop). This replaces the issue's "move the body into a helper": no new helper is needed.

### 6. Create room becomes continuation-passing

The search answer is asynchronous, so `neoment-create--read-invite` cannot return the ids. New shape:

- `neoment-create--read-invite (callback &optional initial prefix)`: reads with `completing-read-multiple` (prompt = PREFIX + the existing prompt, INITIAL as initial input). Normalises entries as today. If every entry is an id, calls CALLBACK with the list synchronously. Otherwise takes the first non-id entry, and calls `neoment-moderation-search-user` with label `Invite`, an exclude predicate over the other entries, ON-PICK that replaces the entry in place and re-calls `read-invite` with INITIAL = `(concat (string-join entries ", ") ", ")`, ON-MISS that re-calls it with the unchanged entries and PREFIX = `MESSAGE. `, and ON-BLANK that re-calls it with the unchanged entries (the unresolved entry still in place) and no PREFIX, so the user can fix or remove that entry. An entry with no search term (a lone `@`) is reported via PREFIX `Not a user id: @. ` and re-asked without a request.
- `neoment-create--read-answers (space-p callback)`: asks the synchronous questions, then calls `read-invite` and CALLBACK with the full plist. When no search is needed the callback runs before `read-answers` returns, so tests can still capture the plist synchronously.
- `neoment-create--run`: passes a lambda containing today's body. Its `&key` interface is unchanged, so `neoment-space-create-room` is untouched.
- A blank answer at the results prompt does not cancel: ON-BLANK re-asks the invite prompt with the entries unchanged, so the earlier answers are kept. Only `C-g` at the results prompt ends the flow, silently, with nothing sent — consistent with `C-g` at any create-room question.
- Completion candidates: `(mapcar #'car (neoment-moderation--invite-candidates nil))`, sorted with `string<` as today. With a nil target room, `neoment-has-room` returns nil, so nothing is excluded besides the user. **Decision: keep a plain list of ids** rather than the annotated `neoment-moderation--user-table`, because `completing-read-multiple` does not reliably pass a function table's metadata (annotations) through on all supported Emacs versions; the bounded set is the fix that matters.

### 7. Direct message

- Split `neoment--open-or-create-dm (user-id)` out of the `@` branch of `neoment-join` verbatim (messages unchanged); `neoment-join` calls it.
- `neoment-direct-message (&optional target)`: interactive form checks `neoment-logged-in-p` first (shows `Not logged in`, returns nil, asks nothing), then reads with `neoment-moderation--read-from "Direct message (user id or name): " (neoment-moderation--invite-candidates nil)`. **Small addition over the issue** (which said "reads"): offering the known users as completion costs nothing and saves typing for people already in small rooms. Then: id -> `neoment--open-or-create-dm`; other text -> search with label `Direct message`, ON-PICK validates the id (`Not a user id: <text>` otherwise) and calls `neoment--open-or-create-dm`.
- `neoment.el`: `("m" "Direct message" neoment-direct-message)` in the Rooms column after `j`; `("direct_message" . neoment-direct-message)` in `neoment-subcommands`; autoload cookie on the command.

## Risks / Trade-offs

- [Directory visibility is server-configured; the person may not be found] → typed ids stay accepted at every prompt; the message names the term.
- [Rate limiting on repeated searches] → one request per RET; `M_LIMIT_EXCEEDED` gets the generic failure message.
- [Answer arrives while another minibuffer is active] → `neoment-moderation--prompt-later` shows the error and sends nothing.
- [Account switch or quit while the request is out] → `neoment-api-request` drops the callback.
- [Create room: changing `read-answers` to a callback breaks its tests] → tests updated in the same change; behavior for id-only answers is unchanged and still synchronous.
- [`C-g` at the results prompt in create room loses earlier answers] → accepted for consistency with `C-g` at any create-room question; a blank answer is the non-destructive way back to the invite prompt (it re-asks with the entries unchanged).

## Open Questions

- Whether to also bind `neoment-direct-message` in the room list keymap (e.g. under the `c` prefix next to `c r`). Not needed for the issue; can be added later without spec changes elsewhere.

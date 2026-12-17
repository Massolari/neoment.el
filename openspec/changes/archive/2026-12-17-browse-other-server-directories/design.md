# Design

## Context

See proposal.md for motivation and specs/room-directory/spec.md for the behavior. The room directory from #213 (`neoment-room-directory.el`, design in `openspec/changes/archive/2026-12-17-add-room-directory/design.md`) was built with this change in mind:

- The buffer-local `neoment-room-directory--server` already exists (nil = the user's server) and is passed as `:server` to `neoment-api-public-rooms`, which already turns it into the `?server=` query parameter (test `neoment-room-directory-api-server-query`).
- `neoment-room-directory-buffer-name` and the header line already use `(or server (neoment-api-server-name))`.
- `neoment-room-directory` finds its buffer by `major-mode` and `--server` being nil; every other piece of state (`--search`, `--rooms`, `--next-batch`, `--loading`, `--failed`, `--load`) is already buffer-local, and responses are routed to the buffer that sent them via `neoment-ui-load-current-p`.
- `neoment-api-join`, `neoment-api-knock` and `neoment-api-room-summary` take VIA; `neoment-api--via` prepends the user's server and `matrix.org` and removes duplicates. `neoment-rooms-join-or-open` takes VIA. `neoment-room--knock (target reason)` and `neoment-room--offer-knock (target err)` pass nil.
- `neoment--buffer-modes` already lists `neoment-room-directory-mode`, so `neoment-quit` kills every directory buffer, of any server.
- `neoment--defer` runs a function from the command loop, used to ask questions from HTTP callbacks (`neoment-room--offer-knock`).

## Goals / Non-Goals

**Goals:**
- Reuse the existing per-buffer state: a server's buffer is just a directory buffer whose `--server` is a string.
- Keep all new logic in `neoment-room-directory.el`, plus an optional VIA argument on the two knock helpers.

**Non-Goals:**
- Normalizing server names (case folding, default ports): `Matrix.org` and `matrix.org` are different names, and so are different buffers. Recorded as a trade-off.
- Persisting the session list across Emacs restarts (that is what the save offer is for), or clearing it on `neoment-quit`.
- A server picker in the room list or the menu; `S` is reached from a directory buffer, which `/` opens.
- Checking that a typed server exists before requesting it; the request's error says so.

## Decisions

### Option and session state
- `(defcustom neoment-room-directory-servers '("matrix.org") … :type '(repeat string) :group 'neoment)` in `neoment-room-directory.el` (it is only read there; `neoment-config.el` would also work, but keeping it next to its only user matches how the directory file is self-contained).
- `neoment-room-directory--session-servers` (global `defvar`, list in insertion order) and `neoment-room-directory--save-offered` (global list of servers already asked about). Both live for the Emacs session; neither is cleared by `neoment-quit`, like `neoment-room-directory--search-history`.
- `neoment-room-directory--server-history` gives `S` its own minibuffer history.

### Candidates and reading (`S`)
`neoment-room-directory--server-candidates` returns `(delete-dups (append (list (neoment-api-server-name)) neoment-room-directory-servers neoment-room-directory--session-servers))` (copying first, since `delete-dups` is destructive). `neoment-room-directory-select-server` (bound to `S`) reads with `completing-read (format-prompt "Room directory server" default) candidates nil nil nil 'neoment-room-directory--server-history default`, where DEFAULT is the first candidate not `equal` to the current buffer's server name (`--server`, or the user's server name when it is nil), so an empty RET switches server (`format-prompt` exists since Emacs 28; the package needs 29.1); REQUIRE-MATCH nil allows any name, and the completion table keeps candidate order because it is a plain list with `display-sort-function` set to `identity` via a completion table wrapper (`(lambda (string pred action) (if (eq action 'metadata) '(metadata (display-sort-function . identity)) (complete-with-action action candidates string pred)))`), so the order the issue asks for is visible in completion UIs. It is an interactive command that calls `neoment-room-directory--ensure-buffer` first, like `neoment-room-directory-search`.

### Validation
`neoment-room-directory--validate-server (name)` returns the trimmed name or signals `user-error`:
- empty after `string-trim` → `Enter a server name, such as matrix.org`
- contains `://` → `Enter the server name without a scheme, such as matrix.org`
- contains `/` → `Enter the server name without a path, such as matrix.org`
- contains whitespace → `Enter the server name without spaces, such as matrix.org`
- starts with `#` → `Enter a server name, not a room alias, such as matrix.org`
- starts with `@` → `Enter a server name, not a user id, such as matrix.org`

Anything else is accepted, which covers `host` and `host:port`. `user-error` shows the message in the echo area without a backtrace, the usual way commands refuse input. Alternative: a full host/port grammar check — rejected, these cheap checks catch the likely typos and a stricter parser could refuse valid IPv6 literals (`[::1]:8448`).

### Opening a server's directory
`neoment-room-directory` gains an optional SERVER argument (not read interactively, so `/` and `neoment-command` keep opening the user's own directory). SERVER equal to `(neoment-api-server-name)` is normalized to nil, so the own directory has one buffer whether opened by `/` or by `S`. The buffer lookup compares `--server` with `equal` instead of `null`; the new buffer gets `(setq neoment-room-directory--server server)` right after `neoment-room-directory-mode` (the mode is `special-mode`-derived and kills local variables, so it is set after). Window handling is unchanged: `S` runs inside the directory window, `neoment-rooms-target-window` returns it, and `switch-to-buffer` replaces the shown buffer there; the previous buffer is left untouched.

`neoment-room-directory-select-server` then: validates; when the name is not a candidate, appends it to `--session-servers`; calls `(neoment-room-directory name)`.

### Hidden directory
`--failed` changes from a boolean to "nil, t, or the line to show"; `neoment-room-directory-render` shows FAILED itself when it is a string, else the existing `Could not load rooms; press g to try again` (so existing callers and the `render-states` test keep working). In `neoment-room-directory--handle`, for a first page (not PAGE) of a buffer whose `--server` is non-nil:
- error with `:errcode` `M_FORBIDDEN` or `:status` 401/403/404 while `--search` is nil, except a 401 with `:errcode` `M_UNKNOWN_TOKEN` or `M_MISSING_TOKEN` (the user's session expired, not a hidden directory), or
- success with an empty `chunk` while `--search` is nil

sets `--rooms` nil, `--next-batch` nil, `--failed` to `<server> does not share its room directory with other servers`, renders, and calls `neoment-notify--error` with the same text. A helper `neoment-room-directory--hidden-message (server)` builds the text; a predicate `neoment-room-directory--hidden-error-p (err)` checks the error. Other errors (including connection errors and timeouts, which have no status or errcode) keep the existing path, so the buffer shows the retry line and `g` retries. Page errors are unchanged. Alternative: separate `--hidden` flag — rejected, it would be a second "why the rooms are missing" field the render function must reconcile with `--failed`.

### Save offer
In `--handle`, after a successful first page that was not hidden, `neoment-room-directory--maybe-offer-save (server)` runs when SERVER is a member of `--session-servers`, not of `neoment-room-directory-servers`, and not of `--save-offered`. It pushes SERVER onto `--save-offered` immediately (so a second response cannot ask again) and defers the question with `neoment--defer`, because the handler runs in a process callback. The deferred function asks `(y-or-n-p (format "Save %s to `neoment-room-directory-servers'? " server))` inside `condition-case` for `quit`/`error` (treated as no) and on yes calls `(customize-save-variable 'neoment-room-directory-servers (append neoment-room-directory-servers (list server)))` inside `condition-case`; an error is shown with `neoment-notify--error` as `Could not save <server>: <error>`. A failed or hidden load does not push the server, so the offer comes after a later successful load. Alternative: ask right when the server is typed — rejected by the issue (only after a successful load, so typos are not saved).

### `via` for joins and knocks
`neoment-room-directory--via` returns `(list server)` for a non-nil `--server`, else nil (`neoment-api--via` already adds the user's server and `matrix.org`). `neoment-room-directory-enter` passes it to both `neoment-rooms-join-or-open` calls, to `neoment-room-directory--knock`, and to `neoment-room--offer-knock` in the `knock_restricted` error handler. `neoment-room--knock` and `neoment-room--offer-knock` gain `&optional via`, forwarded to `neoment-api-knock` and `neoment-api-room-summary` (and from `--offer-knock` through `neoment-room--knock-prompt` to the knock). Existing callers pass nothing, so their requests are unchanged. The invite path needs no VIA (the invite already carries the servers). Knocks are included although the issue only names joins: a knock by room id on a room the user's server has never seen fails without a server to go through, for the same reason as the join.

### Key and docs
`"S" #'neoment-room-directory-select-server` in `neoment-room-directory-mode-map`; the README directory section and key table gain `S`, the option and the hidden-directory message; the README command table entry for `neoment-room-directory` mentions other servers. The file commentary changes from "the user's homeserver" to "the user's homeserver or another server".

## Risks / Trade-offs

- [An empty popular-rooms page from a server that really has no public rooms is reported as hidden] → The issue asks for this; the message is still accurate from the user's point of view (nothing is shared), and a search shows `No rooms found` normally.
- [No case or port normalization] → `S` candidates come from what the user typed or configured, so in practice the same spelling is reused; a mismatch only costs a second buffer.
- [The save question is deferred and may appear while the user is typing elsewhere] → Same pattern as the knock offer after a forbidden join; quitting it counts as no and it is not asked again.
- [Some servers answer 404 for reasons other than hiding their directory, e.g. an unknown server name through federation] → The message is still the best hint the client can give; `g` retries.
- [`customize-save-variable` writes the custom file] → Only on an explicit yes, as the issue specifies.

## Migration Plan

None: new option with a default, new key; existing buffers and specs of the user's own directory keep their behavior.

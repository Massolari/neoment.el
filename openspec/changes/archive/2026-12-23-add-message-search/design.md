# Design

## Context

See proposal.md for motivation and `specs/message-search/spec.md` for behavior. What shapes the approach:

- `neoment-room-directory.el` is a paged list buffer with the same life cycle: buffer-local state, a pure renderer, a load counter checked with `neoment-ui-load-current-p`, and `neoment-ui-replace-text` to keep point.
- `neoment-room--goto-pinned (room-id id message)` in `neoment-room.el` already jumps to any message given as a struct: room buffer or thread buffer, waiting for the first page of a new buffer, one question, then `neoment-room--load-and-find` with a target timestamp. Only its texts say "pinned message".
- `neoment-events--event-message-fields` builds a `neoment-message` from a raw event without adding it to the room, with redaction text and bundled edits.
- A room without a buffer is *untracked* and stores only its newest message. Opening a room buffer clears the stored messages, tracks the room and loads a page.
- The entry point #321 is to add (jumping through `/context`) does not exist yet, so nothing here refers to it.
- Synapse (read from its `handlers/search.py`): a search in one room also covers its predecessors; `rank` order never gives a `next_batch`, so it is limited to one page; search disabled is a 400 with `M_UNKNOWN`.

## Goals / Non-Goals

**Goals:**
- One jump path for pinned messages and search results, so #321 replaces one thing.
- No automatic requests besides the one a key press asks for.

**Non-Goals:**
- A shared framework for the directory and search buffers. They share only the two `neoment-ui-` helpers that exist.
- Live updates of the results by sync; `g` searches again.

## Decisions

### One command
`neoment-search (term &optional all)` serves `/`, the menus and the subcommand. The issue names a second command, `neoment-room-search`, for `/`, but its behavior (this room, `C-u` for all rooms) is what the global command does in a room buffer. The interactive form checks the session before reading the term. "In a room buffer" is `neoment-room-mode` with a joined `neoment--room-id`; a preview is not one.

Keys checked as free: `/` in `neoment-room-mode-map`, in the parent `special-mode-map`, in the link, image, reaction, upgrade and pin-notice maps, and in `neoment-room-menu`; `g` in `neoment-menu` (it is "Refresh" in `neoment-room-menu`, another menu). The new mode map binds `RET n p s a o + g V q f F l ?`, each once; of these only `g`, `q` and `?` shadow the parent map, with the usual meaning.

### API wrapper
`neoment-api-search (&key term room-id order next-batch (limit 20) callback)` in `neoment-http.el`, next to `neoment-api-public-rooms`. ORDER is `rank` or `recent`. LIMIT is an argument, so `neoment-http.el` does not depend on the option.

### State
Buffer-local in `neoment-search-mode`: term, room id (nil: all rooms), origin (the room `a` returns to), order, results, next batch, count, highlights, loading, failed (nil or the line to show) and the load counter. The buffer does not set `neoment--room-id`: that would make it count as the room being read (notifications, `neoment--current-room`).

A result is a plist `:event` (raw, for `V`), `:message` (from `neoment-events--event-message-fields`), `:room-id`, `:sender-name` and `:context` (up to two `(ARROW . TEXT)` lines). Conversion happens once, on arrival, in `neoment-search--result`, which returns nil for a result to leave out and runs in a `condition-case`, so one malformed event costs only itself, as in the timeline. The required fields are checked first (strings for ids and sender, a number for the timestamp), since the jump code trusts them. The event's own `room_id` is used, never the searched room, because of the predecessor rooms.

Names come from `context.profile_info` (keyed by symbols after decoding), else `neoment-known-display-name`, which, unlike `neoment-display-name`, sends no request per unknown sender.

### Rendering
`neoment-search-render` is pure over the state it is given, as in the directory, but needs no width: result lines are not cut, since the match may be anywhere in a long message, and wrap at the window edge (`visual-line-mode`). `n`/`p` move by result, so long ones cost no extra keys. Context lines are cut at 80 columns, like the pinned candidates, but counting only what shows, with the width function of the reply quotes, since a link or a mention can hide more than 80 columns of URL. *Alternative:* a cut excerpt around the match; rejected, it needs code to pick the match and hides text.

The body is `neoment-room--style-body` of `neoment-room--body-text`, then newlines and runs of blanks become one space (styling first, since fences and headings need the lines). That reuse keeps spoilers hidden and drops the reply fallback; the mode calls `neoment-room--sync-invisibility`. Highlighting then adds a new `neoment-search-match` face (inherits `match`) with a regexp of the term and the non-empty string highlights, the longest first. They are not put in lower case, since `İ` becomes two characters; `regexp-opt` would need that to prefer `lunches` over `Lunch`.

Redacted results show the timeline's `[Redacted…]` text, not the issue's `(message deleted)`: it is what the jump lands on, and the converter already returns it.

One text property, `neoment-search-item`, covers all lines of a result (its plist) and the `Load more…` line (`more`). It drives `RET`, `V`, `n`, `p` and point keeping.

The header line doubles `%`, since a string returned by `:eval` in a header line is scanned for `%` constructs.

### Loads
`neoment-search--load-first` and `neoment-search-load-more` follow the directory. For a page, and for the `Loading…` render, `neoment-ui-replace-text` is called with a nil key and the current line number: text above point does not change, and a key would move point from a context line to the result's first line. For a first page the key is the event id at point, else line 1.

Pages are never followed automatically. Edits can use up a page, and servers may give a token with an empty page forever; asking again without a key press would need a limit, and `Load more…` is one key away. So the token alone decides whether more can be loaded, and texts tell an empty page from an empty search.

### Scopes
`neoment-search--start (term room-id origin order)` finds the buffer by mode and room id (names can repeat or change), creates it when needed, sets the state, shows it in `neoment-rooms-target-window` and loads. `neoment-search`, and `a` with the scopes swapped, call it. `a` passes the current room as origin. *Alternative:* `a` changes the scope of the same buffer; rejected, the buffer name would be wrong or clash with the other scope's buffer.

### Jump
`neoment-search-goto` (`RET`) checks `neoment-has-room`, then:

    (neoment-room--show-room-buffer
     room-id
     (lambda (_buffer) (neoment-room--goto-pinned room-id id message "message"))
     "message")

The room buffer is opened first even for a thread reply. Otherwise, in an untracked room whose one stored message is the thread's root, the thread buffer would open over a room without its messages and never find the reply. With the room buffer current, the rest is exactly the pinned path, and the inner call to `neoment-room--show-room-buffer` returns at once. `id` is the result's own event id; `neoment-room--goto-message` matches original and edit ids.

`neoment-room--goto-pinned`, `--goto-pinned-reply`, `--offer-load-to-pinned`, `--goto-thread-reply` and `--show-room-buffer` get an optional last argument WHAT, default `"pinned message"`, used in all their texts, following `neoment-room--goto-message` and `neoment-room--load-and-find`. They keep their names. *Alternative:* rename them to something neutral; rejected, #321 will replace this path in both callers, and the rename would only touch pinned code and its tests for the meantime.

`neoment-room--first-load`, local to the room buffer, is set while its first messages are loading; `neoment-room--show-room-buffer` then shows `Already loading` instead of searching an empty room. `neoment-room--fetch-history` sets and clears it, so it covers every way to open a room and the retry after a failed page, and being local it goes away with a killed buffer. A nil `prev-batch` can't tell a load from a failed one. *Alternative:* queue the second jump; rejected, it needs a rule for which jump wins.

A page can arrive while another window is selected, so `neoment-room--goto-message` also sets the point of the windows showing the buffer. `neoment-room--goto-thread-reply` selects the thread window, except when the minibuffer is selected.

When #321 lands, the jump for a message that is not loaded goes through it, and the question and `neoment-room--load-and-find` leave this path. The specs' "Load history to reach a result" is the requirement to change then.

### Show event
The part of `neoment-room-show-event` after it has the event becomes `neoment-room--show-event-json (id event)`, called by both `V` commands.

### End of session
`neoment-search-mode` joins `neoment--buffer-modes`. A function on `neoment-client-reset-hook` kills the results buffers: `neoment-api-request` drops callbacks of a replaced client, so a buffer left open would say `Loading…` forever and hold another account's messages.

### Options
`neoment-search-order` and `neoment-search-page-size` are defined in `neoment-search.el`, as the directory's option is in its file. A value of the order other than `rank` means `recent`.

## Risks / Trade-offs

- [A message matching only through its edited text is not listed: servers index the edit event, which is left out] → Asked for by the issue. Listing the original instead needs a fetch per edit.
- [Reaching an old message loads every page up to it] → Same as pinned messages; the question names the date so the user can decline. #321 removes it.
- [The question for a room that had to be opened comes from a response, when the user may be typing elsewhere] → Existing behavior of the pinned path, kept until #321.
- [A thread opened by a late page takes the focus from another window, though not from the minibuffer] → A thread opens selected everywhere else too.
- [400 with `M_UNKNOWN` could be another bad request] → The body is fixed, so on a first page a disabled search is the likely cause; further pages show the server's error.
- [`o` to relevance shows at most one page on Synapse] → Raising `neoment-search-page-size` shows more; noted in the README.

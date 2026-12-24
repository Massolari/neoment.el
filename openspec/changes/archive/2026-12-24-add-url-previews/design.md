# Design

## Context

See proposal.md for the motivation. What exists today and shapes the approach:

- Links in rendered bodies carry a `neoment-link` text property (markdown links and bare URLs; code is never linked). `neoment-media--message-links` reads the links of the message at point from the buffer and drops spoilers, `mxc://` emoticons, mention pills and reply-quote links. It does **not** drop other `matrix.to` links (room aliases, permalinks) or non-HTTP schemes, so it is not enough as the preview filter. `neoment-media--choose-link` hardcodes the prompt `Open link: ` and the busy message `Open link cancelled: ...`.
- `neoment-media.el` requires `neoment-room.el`, not the reverse. The renderer reaches media code through function variables (`neoment-room-image-function`).
- The posframe/echo popup (`neoment-media--show-popup`, `neoment-media--post-command`) is keyed on the reaction, emoticon or link object at point; `neoment-media--post-command` hides the popup as soon as the object at point differs from the one recorded in `neoment-media--popup`. `neoment-media--echo` refuses to replace a foreign echo message.
- `neoment-media--forget-downloads` runs only from `neoment-http-shutdown-hook`, i.e. on `neoment-quit`, not on logout or account switch. Per-account state is cleared from `neoment-client-reset-hook`.
- `neoment-api-request` drops the callback when the client changed, so an in-flight table must be cleared on reset or merged waiters hang forever.
- Re-render (`neoment-room--rerender`) replaces the whole buffer and restores point and window starts through message anchors `(KEY OFFSET ...)`, where OFFSET is counted by `neoment-room--text-length` and lines by `neoment-room--text-line-number`, both of which skip inline image text/lines only.
- The room has no encryption field. `m.room.encryption` is ignored by `neoment-events-handle`. Rooms restored from a cache written before this change will not see the event again on an incremental sync. The room-list state refresh (`neoment-rooms-refresh-room-state`) fetches full state but filters by `neoment-rooms--refreshed-state-types`.
- `v` is already bound to `neoment-room-list-pinned` (room map and menu), and the issue's follow-up comment reserves it for polls; `b` is free in `neoment-room-mode-map`, `special-mode-map` and `neoment-room-menu`.

## Goals / Non-Goals

**Goals:**
- One preview cache and one fetch path shared by the command and the automatic mode.
- Fail closed on privacy: unknown encryption counts as encrypted until known.
- Automatic blocks that never move point or the window start, and that cost no request on re-render.

**Non-Goals:**
- Images from `og:image` (parsed into the result plist for later use, never displayed or downloaded).
- Fallback to the deprecated unauthenticated `/_matrix/media/v3/preview_url`: media downloads already require v1.11 authenticated media.
- Preview support in `neoment-preview-mode` (room preview buffers): those rooms have no encryption tracking and no `b` binding.

## Decisions

### Encryption as a tri-state slot
Add `encryption` to `neoment-room`: `nil` (unknown), `encrypted`, `unencrypted`. Saved as JSON `encrypted`: `true` / `false` / `null`.
- Any `m.room.encryption` with state key `""` sets `encrypted`, including from history pages and state blocks (unlike other state, since it can never be undone). It adds no timeline message and returns nil (no re-render needed) unless it changed the value.
- `unencrypted` is only set from evidence: a 404 from `GET /rooms/{id}/state/m.room.encryption/`, or a successful room-list state refresh with no such event. Neither may overwrite `encrypted` (a late 404 racing a sync must not downgrade).
- A helper `neoment-media--with-room-encryption (room callback)` calls CALLBACK with the known value, or fetches it once (merged per room id, dropped on client reset) and then calls it. A failed fetch leaves it unknown and the caller treats that as encrypted; the command says `Could not check whether the room is encrypted` rather than claiming the room is encrypted. The failure is remembered per room id (`neoment-media--encryption-failures`, cleared on client reset) so automatic mode does not resend it on every render or scroll; the command still fetches, and a success forgets the failure. A fetch that changes the value calls `neoment-room-refresh`, so previews already in the cache show without waiting for an unrelated render.
- Alternative considered: a boolean `encrypted` slot set on sighting (the issue's proposal). Rejected because a room cached before this change would read as unencrypted forever and previews would leak. Alternative: force an initial sync on upgrade. Rejected as far heavier than one state GET per room, done only when a preview is actually wanted.

### Fetch and cache in `neoment-media.el`
- `neoment-media-url-preview (url ts callback &optional force)`: CALLBACK gets `(:ok PLIST)` with `:title :description :site :image` (strings or nil, whitespace collapsed, HTML entities decoded), or `(:error ERR)`, or `(:unsupported)`.
- `neoment-media--url-previews`: hash URL -> `(:ok PLIST)` | `(:error ERR :permanent BOOL)`. `neoment-media--url-preview-requests`: URL -> callbacks (merged, as `neoment-media-download` does). `neoment-media--url-previews-unsupported`: flag.
- Permanent failures reuse `neoment-media--permanent-failure-p`. Transient failures are cached too, but FORCE (the command) bypasses a cached transient failure; automatic mode never passes FORCE. No automatic retry, `retry_after_ms` is ignored.
- Unsupported: errcode `M_UNRECOGNIZED`, or status 404/405 with no errcode (a proxy that does not route the path). A 404 with `M_NOT_FOUND` is a per-URL failure.
- `neoment-media-url-previewable-p (url)`: `http(s)://` with a host, not `matrix.to`. Applied inside `neoment-media-url-preview` too, so no caller can leak a filtered URL.
- Entity decoding: a small table for `&amp; &lt; &gt; &quot; &apos; &#39; &nbsp;` plus numeric `&#N;` / `&#xH;`, avoiding a dependency on libxml.
- Cleared by `neoment-media--forget-url-previews` on both `neoment-client-reset-hook` and `neoment-http-shutdown-hook`. A generation counter bumped there makes late callbacks (the shutdown path can still deliver) drop their result instead of writing into the new cache.

### Link candidates shared with `o`
Move the per-position candidate predicate out of `neoment-media--message-links` into `neoment-room.el` (`neoment-room--candidate-link-p`, working on a string or buffer position), so the renderer can use it on the message's styled lines without requiring media. `neoment-media--message-links` keeps its behaviour. Preview callers then also filter with `neoment-media-url-previewable-p`. `neoment-media--choose-link` and `neoment-media--with-message-link` gain optional PROMPT and NO-LINK-MESSAGE arguments so `o`/`O` keep their exact texts and `b` uses `Preview link: ` / `No link on this message`.

### On-demand command `neoment-room-preview-link` on `b`
1. Find the URL: link at point if it is previewable and not a spoiler; a link at point that is filtered out (a `matrix.to` link, mention pill, reply-quote link, other scheme) is refused with `This link cannot be previewed` rather than silently previewing another link; off any link, the message's previewable links via the chooser. The message key and `origin_server_ts` come from `neoment-room-message-at-point`.
2. Gate: unsupported flag -> message; encryption via the helper (unless `neoment-url-previews-in-encrypted-rooms`) -> message if encrypted or unknown after the fetch.
3. Show `Fetching preview...` only when a request is actually sent (cached results show at once), and only while point is still on the message and the minibuffer is inactive, since it can follow the asynchronous encryption fetch.
4. On result, show only if the same buffer is in the selected window and point is still on the same message key (`neoment-media--preview-current-p`). The popup is recorded in `neoment-media--popup` with the object `(:url-preview KEY AT)`, AT being the reaction, emoticon or link object at point when it was shown; `neoment-media--post-command` treats it as current while the message key at point is KEY and point is on no object or on AT, so the popup survives motion within the message, closes on leaving it, and is replaced by the popup or URL of another reaction, emoticon or link of the message. Echo-area output in terminal frames uses a plain `message` (it was explicitly asked for), never while the minibuffer is active.
5. Errors go through `neoment-notify--error` only if still current; otherwise they are dropped silently.

Alternative: put the command on `v` as the issue says. Rejected: `v` is `neoment-room-list-pinned` today, and the issue's own comment moves this to `b`.

### Automatic blocks rendered from the cache
Rather than inserting text after a render (the issue's outline), the renderer itself adds the block lines:
- `neoment-room-url-preview-lookup-function` (set by `neoment-media`) maps a URL to its cached preview plist or nil, with no side effects. In `neoment-room--message-lines`, when `neoment-url-previews` is on, the room may show previews (encryption rule), and the message is not state/redacted/an unsent echo, the first `neoment-url-preview-max-per-message` previewable candidate links of the body lines (not the quote lines) are looked up, and each hit with a title or description adds lines after the body (before reactions): `▎ ` bar + bold title, then the description wrapped/cut to `neoment-url-preview-description-lines` lines with `…`, face `neoment-url-preview`. Properties: the message's `props` (so `neoment-message` is set), plus `neoment-decoration t` and `neoment-url-preview t`; no `neoment-link`, not an image anchor.
- Fetching: `neoment-media-add-url-previews`, run after each render (from the same place as `neoment-room-image-function`) and from a buffer-local `window-scroll-functions` hook, both debounced on one idle timer (0.3 s). It scans message keys in `[window-start - one window height, window-end + one window height]` for every window showing the buffer, collects uncached URLs (skipping cached transient failures), and requests them with at most 4 in flight per buffer. Each successful result with content schedules `neoment-room-refresh` for the room's buffers; `neoment-ui-schedule` merges many arrivals into one render.
- Anchors: `neoment-room--text-length` and `neoment-room--uncounted-line-p` skip `neoment-url-preview` text/lines exactly like inline images, so a block appearing above point inside the same message does not shift the restored offset or line. Unlike image text, which sits before its line's newline, block lines come after the body's newline, so an offset that runs out lands at the block's start; the restore then skips forward over block text, keeping positions after the block (reaction, thread, receipt lines) after it. A position on a block line is anchored with the flag `(url-preview . BLOCK-OFFSET)` in place of IMAGE-P and restored at the same offset in the message's block when one is still shown; otherwise its counted offset is used (the line after the body). A window start anchored on a block line is put at a line start.
- Why: it makes Stable re-render, edits removing the link, redactions, thread buffers and copy exclusion fall out of the normal render path, with no separate tick bookkeeping for inserted text.

### Options and face
In `neoment-config.el`: `neoment-url-previews` (boolean, nil), `neoment-url-previews-in-encrypted-rooms` (boolean, nil), `neoment-url-preview-max-per-message` (natnum, 1), `neoment-url-preview-description-lines` (natnum, 2). Face `neoment-url-preview` (inherit `shadow`) in `neoment-faces.el`. Changing `neoment-url-previews` takes effect at the next render; a `:set` that calls `neoment-room-refresh-all` when Neoment is loaded keeps it immediate.

## Risks / Trade-offs

- [A re-render per arriving preview is costly in big rooms] -> arrivals are merged by `neoment-ui-schedule`, requests are capped at 4 in flight and only near the windows, and results are cached for the session.
- [The homeserver learns which URLs were in view with automatic mode] -> off by default, never in encrypted or unknown-encryption rooms unless opted in, documented in the option's docstring.
- [Popup on a message without a link object is a new kind of popup state] -> the `(:url-preview KEY)` object is handled in one place (`neoment-media--popup-object`/`--post-command`), with tests for staying and leaving.
- [Rooms with unknown encryption cost one state GET on the first preview] -> merged per room, cached in `cache.json` afterwards.
- [Synapse returns error bodies that differ by version for disabled previews] -> unsupported detection is conservative (`M_UNRECOGNIZED` or bare 404/405); anything else is a per-URL failure, so the worst case is one failed request per URL per session.

## Migration Plan

No migration step: caches without `encrypted` load as unknown, and the value is learned on first need, by a state refresh, or by a later `m.room.encryption` event. Rolling back leaves an extra `encrypted` key in `cache.json`, which older versions ignore.

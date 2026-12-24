# Tasks

## 1. Room encryption state

- [x] 1.1 Add the `encryption` slot (`nil` unknown, `encrypted`, `unencrypted`) to `neoment-room` in `neoment-client.el`, with a comment that it is cached; verify `make compile` is clean.
- [x] 1.2 Handle `m.room.encryption` with state key `""` in `neoment-events-handle` (state block, timeline and history; never downgrades; no timeline message; returns non-nil only when the value changed); add `neoment-events-test.el` tests for the matrix-events "Room encryption state" scenarios (state block, history, live upgrade from `unencrypted`, non-empty state key ignored) and verify they pass with `make test`.
- [x] 1.3 Add `m.room.encryption` to `neoment-rooms--refreshed-state-types` and the state snapshot, and after a successful refresh with no such event set `unencrypted` unless already `encrypted`; add `neoment-rooms-test.el` tests for the three "Room encryption from a state refresh" scenarios and verify they pass.
- [x] 1.4 Save `encrypted` (`true`/`false`/`null`) in `neoment-storage--room-to-json` and load it in `neoment-storage--room-from-json` (missing or non-boolean = unknown); update the saved-fields test to the new exact field list and add round-trip tests for encrypted, unencrypted and an older cache; verify they pass.
- [x] 1.5 Add the encryption fetch helper (`GET /rooms/{id}/state/m.room.encryption/`: 200 -> `encrypted`, 404 -> `unencrypted` unless already `encrypted`, other errors leave it unknown; merged per room; forgotten on client reset and quit) and test found, not found, failure, merge and the late-404-after-sync race with a stubbed `neoment-api-request`.

## 2. Preview fetch and cache

- [x] 2.1 Add `neoment-media-url-previewable-p` (http/https with a host, not `matrix.to`) and test accepted and refused URLs (`ftp://`, `mxc://`, `https://matrix.to/#/#dev:s`, permalinks, mention pills).
- [x] 2.2 Add the preview result parser (`og:title`, `og:description`, `og:site_name`, `og:image`; whitespace collapsed; HTML entities decoded, named and numeric) and test empty `{}`, entities and multi-line values.
- [x] 2.3 Add `neoment-media-url-preview (url ts callback &optional force)` with the session cache, merged in-flight requests, permanent vs transient failures (FORCE bypasses a cached transient failure), the unsupported-server flag (`M_UNRECOGNIZED`, bare 404/405), and a generation counter; test the request path and query (`url`, `ts`), single fetch for a cached URL, merged concurrent callers, cached 403, transient failure retried only with FORCE, `M_UNRECOGNIZED` stopping all requests, and that a refused URL is never sent.
- [x] 2.4 Clear the preview cache, in-flight table and unsupported flag from both `neoment-client-reset-hook` and `neoment-http-shutdown-hook`; test that a cached URL is requested again after a reset and that a late response after a reset does not enter the cache.

## 3. Shared link candidates

- [x] 3.1 Move the candidate-link predicate from `neoment-media--message-links` into `neoment-room.el` (usable on strings and buffer positions) and make `neoment-media--message-links` use it; verify the existing "Open a link of the message", "Choose a link of the message" and "Links that are not candidates" tests still pass unchanged.
- [x] 3.2 Give `neoment-media--choose-link` and `neoment-media--with-message-link` optional prompt, busy-message and no-link-message arguments, keeping `o`/`O` texts identical; verify existing `o`/`O` tests pass and add a test for a custom prompt.

## 4. Preview link command

- [x] 4.1 Add the user options `neoment-url-previews`, `neoment-url-previews-in-encrypted-rooms`, `neoment-url-preview-max-per-message`, `neoment-url-preview-description-lines` to `neoment-config.el` and the face `neoment-url-preview` to `neoment-faces.el`; test the defaults.
- [x] 4.2 Add the popup object `(:url-preview KEY)` support to `neoment-media--popup-object`/`neoment-media--post-command` (stays while point is on message KEY, hides on leaving it or the buffer) and a display function that shows title/description/site+URL in the posframe in GUI frames and in the echo area otherwise, only when the buffer is selected and point is still on KEY; test staying, leaving, late result after `n`, and the terminal echo output.
- [x] 4.3 Add `neoment-room-preview-link`: link at point or chosen message link (prompt `Preview link: `, `No link on this message`), unsupported message, encryption gate with fetch-when-unknown (`URL previews are disabled in encrypted rooms`), `No preview available for URL`, errors shown only while current; test on a link, one link elsewhere, several links (completion asked with the right candidates), no link, busy minibuffer, encrypted/allowed/unknown-then-404/unknown-then-500 rooms, and empty preview.
- [x] 4.4 Bind `b` in `neoment-room-mode-map` and add `("b" "Preview link" neoment-room-preview-link)` to the Message group of `neoment-room-menu`; test the binding and the menu entry, and document `b` and the four options in `README.md` (key table, menu paragraph, a short privacy note).

## 5. Automatic preview blocks

- [x] 5.1 Add `neoment-room-url-preview-lookup-function` and render block lines in `neoment-room--message-lines` from the cache only (first N previewable body links, not quote links; not for state, redacted or unsent messages; respecting the encryption rule; title bold, description cut to N lines with `…`; `neoment-decoration`, `neoment-url-preview` and the message props; no `neoment-link`); test the block text, copy exclusion, `r` from the block targeting the message, no block for empty previews, quotes and redactions, and no block when the option is nil.
- [x] 5.2 Make `neoment-room--text-length` and `neoment-room--uncounted-line-p` skip `neoment-url-preview` text and lines like inline images; test that a block appearing above point within the same message keeps point on the same reaction line and column, and that the window start is kept.
- [x] 5.3 Add `neoment-media-add-url-previews`: run after each render and from a buffer-local `window-scroll-functions` hook through one debounced idle timer, request uncached links of messages within one window height of every window showing the buffer (max 4 in flight per buffer, skipping cached transient failures), and schedule `neoment-room-refresh` when a result with content arrives; test that the option off sends nothing, a visible message requests only its first link, far messages are not requested, an encrypted room requests nothing, a re-render reuses the cache with no request, and an edit removing the link removes the block.
- [x] 5.4 Make customising `neoment-url-previews` re-render open room buffers; verify by toggling it in a test buffer and checking that blocks appear and disappear.

## 6. Integration

- [x] 6.1 Run `make all` (compile, lint, test) and verify it is clean, then run `openspec validate add-url-previews --strict` and verify it passes.
- [ ] 6.2 Manually check against a homeserver with previews enabled and one without (or stubbed responses): `b` on a link and off it in GUI and `emacs -nw`, the encrypted-room refusal, and automatic blocks while scrolling with `n`/`p`/`C-v`, confirming point never jumps.
- [x] 6.3 Review fixes: keep positions after a preview block after it and positions on a block line on it (point and window starts); re-render a room when an encryption fetch changes its value; guard `Fetching preview...` after the encryption fetch; say `Could not check whether the room is encrypted` when the fetch fails and remember the failure per room for automatic mode until reset; let another reaction, emoticon or link of the message replace a preview popup; refuse `b` on a link that cannot be previewed; test each, and the scan through the buffer-local `window-scroll-functions` hook. Verify with `make all` and `openspec validate add-url-previews --strict`.

# Design

## Context

See proposal.md for why. The current pipeline:

- `neoment-room--body-text` picks the body. With a `formatted_body`, `neoment-markdown-from-html` turns it into markdown: `<a href="u">t</a>` becomes `[t](u)`, so a client-linkified URL arrives as `[https://x](https://x)`. Without one, the plain `body` is used as is. Both are then styled as markdown, so a bare URL can reach the styler from either path.
- `neoment-room--style-body` (cached per `(user-id . body)`) runs, in order: fences, spoiler links, inline code, links, headings, emphasis. Passes claim ranges with the temporary `neoment--protected` property, which is removed at the end.
- `neoment-room--style-links` puts `neoment-link`, `keymap neoment-room-link-map` and `help-echo` on the whole `[text](url)` match, and `neoment--protected` only on the markup (`[`, `](url)`) through `neoment-room--markup`. The link text itself is not protected, so emphasis can style it (an existing tested behavior).
- `neoment-room-open-attachment` (`o`) and `neoment-room-open-attachment-with` (`O`) in `neoment-media.el` read `(get-text-property (point) 'neoment-link)`. `o` calls `browse-url` on a non-`mxc://` link; `O` shows `No file to open here` for it. The echo-at-point timer uses `neoment-media-link-echo-text`, which also reads `neoment-link`. So anything with the `neoment-link` property opens from point and echoes its URL with no change outside `neoment-room.el`.
- Room buffers, thread buffers and reply quotes all go through `neoment-room--style-body` (`neoment-room--message-lines`), so one styling pass covers all three.

## Goals / Non-Goals

**Goals:**
- One new pass in the styling pipeline; no change to `o`, `O`, the echo code or the HTML converter.
- The styled string for a bare URL carries the same properties as a markdown link's text, so every consumer of `neoment-link` treats them alike.

**Non-Goals:**
- Linkifying in the compose buffer, room topics or the room list.
- Changing what is sent: outgoing messages are not touched.
- `mailto:`, `matrix:`, scheme-less `www.` and bare `matrix.to` mentions (see Decisions).

## Decisions

### A dedicated pass after markdown links, not `goto-address`

Add `neoment-room--style-bare-urls (string)` and call it in `neoment-room--style-body` right after `(neoment-room--style-links cached)` and before headings and emphasis.

- After links: markdown links have already claimed their markup (protected) and their text (has `neoment-link`), so the bare pass can skip both by looking at properties instead of re-parsing.
- Before emphasis: the pass protects each URL with `neoment--protected`, so emphasis markers inside a URL (`_`, `*`, `~`) are ignored by `neoment-room--style-emphasis`, which only accepts unprotected markers. Emphasis around the URL still applies, since its markers are outside the protected range.
- Alternatives: `goto-address-mode` works on buffers with overlays, and is re-run on render; it would not survive the cached string pipeline and wouldn't set `neoment-link`. `thing-at-point-url-path-regexp` and `goto-address-url-regexp` are reusable in principle, but they accept many schemes, don't exclude backticks consistently and don't do the parenthesis balancing we need; a small local regexp plus a trimming function is clearer and testable.

### Matching and trimming

- Candidates: search for the scheme `https?://`, then match the rest once with `[^<ws><>\"`]*` (brackets and parentheses allowed in the run). `<ws>` is an explicit whitespace set (space, tab, newline, CR, FF, VT, U+00A0, U+1680, U+2000–U+200A, U+2028, U+2029, U+202F, U+205F, U+3000) rather than `[:space:]`, which follows the current buffer's syntax table (in `emacs-lisp-mode` a newline is not whitespace). Check the preceding character in Lisp: the match start must be 0 or follow a non-alphanumeric character. Matching is case-sensitive on the scheme (`case-fold-search` bound to nil), which matches how clients send URLs; `HTTPS://` is rare and staying strict avoids false positives.
- Trimming, repeated until stable: drop a trailing character in `.,;:!?'*_~` or in the short list of closing quotes and full-width punctuation `” ’ » › … 。 、 ， ． ！ ？ ： ；`; drop a trailing `)`, `]` or `}` when the candidate has more of it than of its opener. This is GFM's extended-autolink rule, extended to `]` and `}` for `[see https://x]` and to common Unicode closers for `“https://x”`, `«https://x»` and CJK text. Trimming moves an end index and counts brackets once, so it is linear in the URL.
- Claimed text: cut the candidate at the first position that is `neoment--protected` or has `neoment-link`, found with `next-single-property-change`. If the start itself is claimed, resume the search at the end of the claimed text. If a letter or digit precedes the scheme, resume one character later; since only the scheme is searched, this doesn't rescan the run. Then trim. If nothing is left after `://`, skip.
- This handles: inline code and fences (protected), a markdown link's destination and brackets (protected markup), its text (has `neoment-link`), and spoiler content (inside a protected destination).

### Properties put on a bare URL

On `[b, e)`: `neoment-link` = the URL text (no properties), `keymap` = `neoment-room-link-map`, `help-echo` = the URL, `mouse-face` = `highlight`, face `neoment-link` via `add-face-text-property` (so a later emphasis face stacks, and a notice face stays underneath), and `neoment--protected` = t. No `invisible` markup: the visible text is the URL.

### `matrix.to` user links stay plain links

A bare `https://matrix.to/#/@user:server` gets `neoment-link`, not `neoment-mention`. The mention face in `neoment-room--style-links` exists to style a pill whose visible text is a name; here the visible text is a raw URL, and clients that mention someone send a markdown/HTML pill, not a bare URL. Rendering a bare URL as a pill would need a display-name lookup and a decision about hiding the URL, which is beyond this issue. `o` still opens it with `browse-url`, like the markdown form.

### Only `http` and `https`

They cover what users paste and what `browse-url` handles everywhere. `mailto:` without `//` has no reliable end (it collides with ordinary `word:word` text), and `matrix:` URIs have no handler in neoment today, so linking them would make `o` call `browse-url` on something it may not open. Both can be added later in the same pass.

## Risks / Trade-offs

- [A URL that legitimately ends in `.`, `)` or `_`] → It loses that character, as in GitHub and most clients; the user can still copy the text. Balanced parentheses are kept, which covers Wikipedia-style URLs.
- [Markdown escapes in plain bodies, e.g. `https://x.com/a\_b`] → The backslash stays part of the URL as the body has it; neoment doesn't unescape bodies elsewhere either, so behavior is consistent with what is displayed.
- [Performance] → Bodies come from any room member and can be 64 KB, so the pass must stay linear on crafted runs without whitespace (many `xhttp://`, many schemes in code, long punctuation tails); searching only the scheme, skipping claimed text by property changes and trimming by index keep it so. One extra scan per uncached body; the result is cached with the rest of the styling, so a re-render costs nothing new.
- [Style cache] → The cache is in memory and keyed by body, so it is rebuilt after restart or reload; no invalidation work is needed when deploying. The `neoment-room-test` macro already clears it, so tests see fresh styling.

# Proposal

## Why

A bare URL in a message, like `https://example.com`, renders as plain text in room and thread buffers (issue #214). Only markdown `[text](url)` links get the `neoment-link` face and the `neoment-link` property, so a keyboard user can't open a bare URL with `o`. Most clients send bare URLs in `body` with no markup and often with no `formatted_body`, so this affects ordinary messages.

## What Changes

- Message bodies (room buffers, thread buffers and reply quotes) detect bare `http://` and `https://` URLs and render them like markdown links: `neoment-link` face, the URL as `help-echo` and in the echo area at point, the `neoment-link` property and `neoment-room-link-map`. `o` opens them with `browse-url`; `O` treats them as it treats any web link (it shows `No file to open here`).
- The whole URL stays visible: the visible text is the URL itself, and no part of it is hidden markup.
- Trailing punctuation (`.`, `,`, `;`, `:`, `!`, `?`, quotes, `*`, `_`, `~`) and an unbalanced closing `)`, `]` or `}` are not part of the link, so `see https://example.com.` and `(https://example.com)` link only the URL, while `https://en.wikipedia.org/wiki/Foo_(bar)` keeps its parentheses.
- URLs inside inline code, code blocks, or a markdown link (text or destination) are not linked again.
- Emphasis markers inside a bare URL (for example the underscores of `https://x.com/a_b_c`) no longer italicize parts of it.
- Out of scope: other schemes (`mailto:`, `matrix:`, `www.` without a scheme), and showing a bare `https://matrix.to/#/@user:server` as a mention. Such a URL is linked as an ordinary `https` link.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `room-timeline`: adds a "Bare URLs in message bodies" requirement (detection, boundaries, exclusions, face, tooltip and echo at point, and no emphasis inside the URL).
- `media-attachments`: "Open link at point" gains a scenario stating that `o` opens a bare URL like a markdown link.

## Impact

- `neoment-room.el`: a new bare-URL regexp and styling pass in the markdown styling section, called from `neoment-room--style-body` after markdown links are styled and before headings and emphasis.
- `neoment-media.el`: no code change; `neoment-room-open-attachment`, `neoment-room-open-attachment-with` and the echo-at-point code already read the `neoment-link` property.
- `test/neoment-room-test.el`, `test/neoment-media-test.el`: new tests.
- `README.md`: one line noting that bare URLs are links.
- No API, dependency or storage changes. Cached styled bodies are rebuilt on restart; the style cache is in memory only.

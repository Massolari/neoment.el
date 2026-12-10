# Proposal

## Why

A mention followed by punctuation, as in `hi @bob:s, there`, is not linked and not added to `m.mentions` (issue #120). The mention regexp `@[a-zA-Z0-9_-]+:[^[:space:]]+` takes everything up to the next whitespace, so it matches `@bob:s,`, which is not a room member. The same happens with a trailing `.`, `!`, `?`, `)`, `:` or `;`, which is how people write mentions in sentences. Bob is not notified.

## What Changes

- The mention regexp ends at the end of the server name, following the Matrix user id grammar. The server name is a hostname made of dot-separated labels (`matrix.org`) or a bracketed IPv6 literal (`[::1]`), with an optional `:port` of digits (`host:8448`). Trailing punctuation, including a final `.` or a `:` without digits, is no longer part of the id.
- The localpart follows the Matrix user id grammar too: `a-z`, `A-Z`, `0-9` and `.`, `_`, `=`, `-`, `/`, `+`. Today it allows only `a-zA-Z0-9_-`, so `@first.last:matrix.org` and `@a=b+c:s` are not mentions at all.
- The regexp no longer depends on the buffer's syntax table. Today `[:space:]` is whitespace or not depending on the current buffer, so in a buffer where newline is not whitespace, a mention at the end of a line takes in the first word of the next line.
- Mentions are linked while the markdown is converted, not by a second search over the finished HTML. The second search also matched mentions inside inline code and fenced code, and matched HTML around the mention (`@bob:s<br` for a mention at the end of a line, `@bob:s&lt;` for one followed by `<`).
- Markdown links are converted before mentions are set aside, so a user id inside a link's text or URL (`[x](https://matrix.to/#/@bob:s)`) is not turned into a nested mention link. Such a link is now converted at all: today the mention match takes the closing `)`, so the link is left as plain text.

Out of scope: user ids inside bare URLs. They work as before.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `message-compose`: "Text message event" drops the old regexp and points to a new requirement, "Mention extent": a mention's localpart follows the user id grammar and the mention ends at the server name (with optional port), without trailing punctuation, and ids in code or in markdown links are not mentions.
- `markdown-conversion`: new requirement "Mention extent when sending": punctuation after a mention is ordinary text, and a user id in a markdown link does not stop the link from being converted.

## Impact

- `neoment-markdown.el`: `neoment-markdown-mention-regexp`, and `neoment-markdown-to-html`, which gets an optional function to render each mention and converts links before setting mentions aside.
- `neoment-compose.el`: `neoment-compose--html-with-mentions` passes that function and stops searching the HTML. The other users of the regexp, the compose buffer highlighting (`neoment-compose-font-lock-keywords`) and `neoment-compose--unnamed-mentions`, get the new matches with no code change.
- Not affected: mention completion (`neoment-compose-mention-capf` has its own pattern) and the rendering of received messages (the HTML-to-markdown direction and `neoment-room.el` do not use the regexp).
- `test/neoment-markdown-test.el`, `test/neoment-compose-test.el`: new cases.
- No API, cache format or dependency changes.

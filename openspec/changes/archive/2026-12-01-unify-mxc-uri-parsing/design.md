## Context

`neoment-events.el:48-58` holds the two mxc helpers:

- `neoment-events-mxc-p`: `\`mxc://[^/]+/.` — prefix match, any character after the slash.
- `neoment-events-mxc-to-url`: `\`mxc://\([^/]+\)/\([^/?#]+\)` — prefix match, media id stops at `/?#`, no end anchor.

A repo-wide search for `mxc` shows no other parsing sites: `neoment-media.el` (download, image cache, emoticon/reaction lookup), `neoment-room.el` (emoticon face at :482, forwarding at :1438), `neoment-room-info.el` (avatar at :91, :201, :280, :293) and `neoment-events.el` itself (thumbnail :268, attachment :294, edits :321) all call these two helpers. `neoment-markdown.el` copies `img src` through without checking the scheme, and the room view later filters it with `mxc-p`. So fixing the helpers fixes every site.

## Goals / Non-Goals

**Goals:**
- One regexp, used by both helpers, so `mxc-p` is true exactly when `mxc-to-url` returns a URL (given a homeserver).

- Only spec-conforming server names and media ids reach the authenticated download URL, so an mxc URI from an event can never alter the request (header injection, path traversal).

**Non-Goals:**
- Encrypted media (`file.url`) support.

## Decisions

1. **Shared regexp constant plus parse function.** Add `neoment-events--mxc-regexp` (see decision 4 for its grammar) and have `neoment-events-mxc-p` use `string-match-p` on it while `neoment-events-mxc-to-url` uses `string-match` and the groups.
   - Rejected: defining `mxc-p` as `(and (neoment-events-mxc-to-url url) t)` (suggested in the issue). `mxc-to-url` reads `(neoment-client-homeserver neoment--client)` when no homeserver is given, so `mxc-p` would depend on a live client and could error in contexts without one (tests, rendering before login). Passing a dummy homeserver works but is obscure.

2. **Anchor at both ends (`\'`) and exclude `/?#` from the server too.** `mxc://s/abc?x` and `mxc://s/a/b` are rejected rather than truncated to `abc`/`a`. Truncation downloads a different object than the one named; rejecting is safer, and real Matrix content URIs never carry a query, fragment or extra segment.
   - Rejected: keep prefix matching (only tighten `mxc-p`). This fixes the nil-url symptom but keeps silently downloading the wrong id.

3. **No changes to callers.** `neoment-media-download` already calls both helpers; it becomes redundant-but-harmless and is left as is.

4. **Enforce the Matrix spec grammar (reverses an earlier decision).** A first draft accepted any non-empty segment without `/?#`, to avoid rejecting media from non-conforming servers. Review showed that is unsafe: the mxc URI comes from other users' events, and `mxc-to-url` places its parts into a URL fetched with the access token. A loose segment lets newlines/CR (header injection or request splitting through url.el), spaces, control chars, non-ASCII or `%` into the request, and dot segments (`mxc://../..`) normalise to `<hs>/_matrix/client/v1/media/..`, i.e. another endpoint fetched with auth. So the regexp now follows the spec appendix "Server Name" and the media id rule:
   - server: `[.]*[A-Za-z0-9-][A-Za-z0-9.-]*` (DNS name or IPv4, with at least one non-dot char so `.`/`..` are rejected) or `\[[0-9A-Fa-f:.]+]` (IPv6 literal), then optional `:[0-9]{1,5}`;
   - media id: `[A-Za-z0-9_-]+`.
   Both parts are also passed through `neoment-api-encode`: the media id is unchanged by it, and the server's `:`, `[` and `]` become `%3A`, `%5B`, `%5D`, which homeservers decode as path parameters.
   - Rejected: keep the loose grammar and percent-encode the parts. Encoding blocks injection, but `..` is unreserved and survives encoding, so dot segments would still need a special case; the spec grammar handles both in one place.

5. **`mxc-to-url` returns nil without a homeserver.** With no HOMESERVER and no `neoment--client`, it returns nil instead of signalling `wrong-type-argument`, so "`mxc-p` is true exactly when `mxc-to-url` returns a URL (given a homeserver)" holds and callers never crash on a missing client.

## Risks / Trade-offs

- [A server or bridge emits mxc URIs with a trailing query/fragment that used to work] → They now show no attachment / are not fetched. Matrix spec forbids these; accepted. Easy to relax the regexp if a real case appears.
- [A non-conforming server emits media ids outside `[A-Za-z0-9_-]` (e.g. with `.`) that used to display] → They are no longer shown or fetched. Accepted for security: such ids would otherwise reach an authenticated URL unvalidated.

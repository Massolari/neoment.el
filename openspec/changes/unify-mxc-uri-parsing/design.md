## Context

`neoment-events.el:48-58` holds the two mxc helpers:

- `neoment-events-mxc-p`: `\`mxc://[^/]+/.` — prefix match, any character after the slash.
- `neoment-events-mxc-to-url`: `\`mxc://\([^/]+\)/\([^/?#]+\)` — prefix match, media id stops at `/?#`, no end anchor.

A repo-wide search for `mxc` shows no other parsing sites: `neoment-media.el` (download, image cache, emoticon/reaction lookup), `neoment-room.el` (emoticon face at :482, forwarding at :1438), `neoment-room-info.el` (avatar at :91, :201, :280, :293) and `neoment-events.el` itself (thumbnail :268, attachment :294, edits :321) all call these two helpers. `neoment-markdown.el` copies `img src` through without checking the scheme, and the room view later filters it with `mxc-p`. So fixing the helpers fixes every site.

## Goals / Non-Goals

**Goals:**
- One regexp, used by both helpers, so `mxc-p` is true exactly when `mxc-to-url` returns a URL (given a homeserver).

**Non-Goals:**
- Enforcing the Matrix grammar for server names or media ids (`[A-Za-z0-9_-]` ids, ports, IPv6 literals). Any non-empty segment without `/?#` is accepted.
- Encrypted media (`file.url`) support.

## Decisions

1. **Shared regexp constant plus parse function.** Add `neoment-events--mxc-regexp` = `\`mxc://\([^/?#]+\)/\([^/?#]+\)\'` and have `neoment-events-mxc-p` use `string-match-p` on it while `neoment-events-mxc-to-url` uses `string-match` and the groups.
   - Rejected: defining `mxc-p` as `(and (neoment-events-mxc-to-url url) t)` (suggested in the issue). `mxc-to-url` reads `(neoment-client-homeserver neoment--client)` when no homeserver is given, so `mxc-p` would depend on a live client and could error in contexts without one (tests, rendering before login). Passing a dummy homeserver works but is obscure.

2. **Anchor at both ends (`\'`) and exclude `/?#` from the server too.** `mxc://s/abc?x` and `mxc://s/a/b` are rejected rather than truncated to `abc`/`a`. Truncation downloads a different object than the one named; rejecting is safer, and real Matrix content URIs never carry a query, fragment or extra segment.
   - Rejected: keep prefix matching (only tighten `mxc-p`). This fixes the nil-url symptom but keeps silently downloading the wrong id.
   - Rejected: full Matrix grammar for ids. Stricter than needed and risks rejecting media from non-conforming servers that currently works.

3. **No changes to callers.** `neoment-media-download` already calls both helpers; it becomes redundant-but-harmless and is left as is.

## Risks / Trade-offs

- [A server or bridge emits mxc URIs with a trailing query/fragment that used to work] → They now show no attachment / are not fetched. Matrix spec forbids these; accepted. Easy to relax the regexp if a real case appears.
- [Whitespace inside a segment is still accepted] → Same as today; out of scope.

# Design

## Context

`neoment-markdown-mention-regexp` (`neoment-markdown.el`) is `@[a-zA-Z0-9_-]+:[^[:space:]]+`. It has four users:

1. `neoment-markdown-to-html` sets each match aside as a `{{MENTIONn}}` placeholder, so emphasis patterns do not touch it, and puts it back at the end. This runs after code is set aside and before markdown links are converted.
2. `neoment-compose--html-with-mentions` runs the regexp a second time over the finished HTML and replaces each match whose display name is known with a `matrix.to` link, collecting `m.mentions`.
3. `neoment-compose-font-lock-keywords` highlights matches in the compose buffer with `neoment-mention`.
4. `neoment-compose--unnamed-mentions` collects the ids the raw body names, to tell which stored mentions an edit keeps.

Mention completion (`neoment-compose-mention-capf`), received-message rendering and `neoment-room.el` do not use it.

`[:space:]` follows the current buffer's syntax table. In `text-mode` (the compose buffer) newline is whitespace. In the standard syntax table it is not, so outside the compose buffer `@bob:s\nok` is one match.

Because (2) searches HTML, the match also takes in markup: a mention at the end of a line gives `@bob:s<br`, a mention before `<` gives `@bob:s&lt;`, a mention at the end of inline code gives `@bob:s</code>`. A mention inside code followed by a space is linked, inside the `<code>`.

## Goals / Non-Goals

**Goals:**
- One regexp, used by all four callers, that matches exactly the user id, with the full user id localpart grammar.
- Linking mentions without searching HTML.

**Non-Goals:**
- Not matching ids inside bare URLs (`https://matrix.to/#/@bob:s` written as plain text). That works as today.

## Decisions

### 1. Match the user id grammar, not "anything up to whitespace"

New regexp (localpart widened to the Matrix user id localpart grammar, `a-z A-Z 0-9 . _ = - / +`):

```
@[a-zA-Z0-9._=/+-]+:\(?:[a-zA-Z0-9-]+\(?:\.[a-zA-Z0-9-]+\)*\|\[[0-9a-fA-F:.]+\]\)\(?::[0-9]+\)?
```

The server name is dot-separated labels (a dot is only taken when a label follows, so a final `.` is left out) or a bracketed IPv6 literal, then an optional port of digits (a `:` without digits is left out). It does not use `[:space:]` or any syntax class, so it gives the same result in every buffer. Checked in batch Emacs: `hi @bob:s, there` → `@bob:s`; `@bob:matrix.org.` → `@bob:matrix.org`; `@bob:host:8448.` → `@bob:host:8448`; `@bob:s:` → `@bob:s`; `(@bob:s)` → `@bob:s`; `@bob:[::1]:8448)` → `@bob:[::1]:8448`; `@bob:s<br />` → `@bob:s`; `@foo_bar_baz:s` unchanged; `hi @first.last:s, x` → `@first.last:s`; `@first.last:matrix.org.` → `@first.last:matrix.org`; `@a=b+c:s` → `@a=b+c:s`.

The localpart may contain `/`, but a match still starts at `@`, so a user id inside a bare URL (`https://matrix.to/#/@bob:s`) matches `@bob:s` as before: the `/` before the `@` is not taken in.

The whole match is still the id (group 0), so caller 3 needs no change. Caller 4 collects the named ids by running `neoment-markdown-to-html` with a function that records each id, so ids only inside code or links, which compose never links, do not count as named and their stored mentions are kept.

Alternative considered: keep the regexp and, in compose, take the longest prefix of the match that is a known room member. Rejected: it only fixes linking (2). Highlighting (3) would still color the punctuation, markdown (1) would still hide it from formatting, and (4) would still record `@bob:s,` as the named id, so an edit of a reply saying `@bob:s,` would wrongly keep Bob as an unnamed mention. It also needs member lookups per candidate length. A stricter regexp fixes every caller in one place.

Alternative considered: strip trailing punctuation from the match (`[.,!?):;]+$`). Rejected: it needs a list of punctuation, still depends on `[:space:]`, and still takes in HTML markup in (2).

### 2. Link mentions while converting markdown

`neoment-markdown-to-html` gets an optional argument, a function called with each mention's text, in text order, when it is set aside; its result replaces the placeholder. Mention placeholders are put back last, after code placeholders, list wrapping and `\n` → `<br />`, so no later step rewrites the result (e.g. a display name holding `\n` or `{{INLINECODE1}}`). Without it the text goes back as today. `neoment-compose--html-with-mentions` passes a function that returns the link (and records the mention) or the plain id, and no longer runs the regexp over the HTML.

Mentions are only set aside outside code (code is set aside first), and the text set aside is the raw id, already HTML-escaped (only `& < >` are escaped, and the id has none of them). So mentions in code are never linked and markup never joins a match.

Alternative considered: keep the second search and rely on Decision 1 alone. Decision 1 already stops `<br` and `&lt;` from joining a match, but the second search would then link `` `@bob:s` `` inside `<code>`, a new regression (today `@bob:s</code>` happens not to match a member).

### 3. Convert markdown links before setting mentions aside

Today mentions are set aside before links are converted. With Decision 1, `[x](https://matrix.to/#/@bob:s)` becomes a real link whose URL holds a mention placeholder, and with Decision 2 the placeholder would be replaced by an `<a>` inside the `href`. Moving the link step (which replaces each link by a `{{LINKn}}` placeholder; its braces are outside the user id grammar, so a mention right before a link, `@bob:s[x](u)`, does not take it in) before the mention step means mentions are only set aside in text outside links. The link's text still gets the inline patterns, as today.

Alternative considered: require the character before `@` not to be alphanumeric or `/`. It handles the URL but not `[@bob:s](url)` (nested anchors), and changes the regexp's group layout for every caller.

## Risks / Trade-offs

- [A server name with characters outside the grammar, such as `_`, is cut short] → Matrix server names are hostnames, IPv4 or bracketed IPv6, all covered. A cut-short id is not a known member, so it stays plain text, as today for any unknown id.
- [Link text is no longer protected from emphasis when it contains a mention, e.g. `[@a_b_c:s](u)`] → Link text is not a mention; the existing test `[@r_neovim](...)` has no colon and is unaffected.
- [Callers relying on the regexp matching `@x:y` followed by more text, e.g. `@bob:s/path`] → No caller does; the match now stops at `/`.

## Migration Plan

None: no stored data or API changes.

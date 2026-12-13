# Design

## Context

`neoment-compose-mention-capf` decides whether to complete by calling `(looking-back "@\\([^[:space:]@]*\\)" (line-beginning-position))`, which never checks the character before the `@`. The emoji capf in the same file already anchors its trigger with `\(?:^\|[[:space:]]\):`, so `10:30` and URLs do not start emoji completion. The completion region (from the start of group 1 to the end of the mention after point), the table and the exit function stay as they are.

## Goals / Non-Goals

**Goals:**
- Start mention completion only for an `@` that begins a mention-like token.
- Return nil otherwise, so other capfs (emoji, spell checking) run.

**Non-Goals:**
- Changing which text counts as a mention when the message is sent ("Mention extent" stays the same).
- Changing candidates, styles, exclusivity or the exit function.

## Decisions

### Allowed characters before `@`
The `@` must be at the start of the line or follow whitespace or one of the opening punctuation characters `(`, `[`, `{`, `"`, `'`. The trigger regexp becomes `\(?:^\|[[:space:]([{"']\)@\([^[:space:]@]*\)`. In the Lisp string, the `"` is escaped. The `(line-beginning-position)` limit stays, and group 1 still marks where completion starts.

- Why an allow-list instead of "any non-word character": a rule that only rejects word characters would still trigger on `https://host/@user` (Mastodon-style URLs), `a.@b`, `x:@y` or `@@`, and none of these start a mention. The allow-list follows the emoji trigger and adds only the openers a user plausibly types before a mention: a parenthetical `(@jane)`, a bracketed aside `[@jane]` (a user id inside real markdown link text is not a mention when sent, per the "Mention extent" requirement, but completion there is harmless), and quotes `"@jane"`.
- `looking-back` without GREEDY still works. The leading alternation is anchored by its own character class, and `[^[:space:]@]*` cannot cross another `@`, so the match ends at point and starts at the nearest `@`.

### Exit function unchanged
The exit function's own `looking-back (concat "@" (regexp-quote candidate))` only replaces an `@candidate` that the capf already accepted. It does not touch the character before the `@`, so it needs no change.

## Risks / Trade-offs

- [Some users may type mentions right after other punctuation, as in `*@jane*` for emphasis or `>@jane`] → They can add a space first. The list can be extended later without changing the approach. `_` and `*` are left out because they also appear inside identifiers.

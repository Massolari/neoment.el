# Design

## Context

`neoment-emoji.el` builds `neoment-emoji--table`, a cached list of `(LABEL . EMOJI)`, by filtering `ucs-names` through the hand-picked `neoment-emoji-ranges`, dropping glyphs a graphic frame cannot display, and sorting by code point. Two callers read it: `neoment-room-react-emoji` (via `neoment-emoji-list`) and the reaction popup in `neoment-media.el` (via `neoment-emoji-label`). The compose buffer already has one completion function, `neoment-compose-mention-capf`, which filters candidates itself and passes them to `complete-with-action` with an empty string so any completion style shows them.

Emacs 29.1, the package minimum, ships `emoji.el`. `emoji--init` loads `emoji-labels.el` and fills `emoji--all-bases`, a hash table from CLDR name to the fully qualified emoji string (1,701 entries on Emacs 32, 517 of them multi-code-point), in CLDR group order. `emoji--derived` maps a base emoji to its skin-tone variants. Both are private (`--`) names.

## Goals / Non-Goals

**Goals:**
- One table, one label format, for the picker, the popup and completion.
- No regression when `emoji.el` changes: the table is never empty.
- Completion that costs nothing until the user types `:` plus two characters.

**Non-Goals:**
- Skin-tone variants (`emoji--derived`) as separate entries.
- Ranking by recently used emoji (`emoji--recent`).
- GitHub/Slack shortcode aliases such as `:+1:` or `:joy:` as exact names; substring matching covers the common cases.
- Changing the reaction picker's prompt, keys or toggle behavior.

## Decisions

### Read `emoji--all-bases` directly, guarded
`neoment-emoji-list` calls `(require 'emoji nil t)`, then `emoji--init` inside `condition-case`, and uses `emoji--all-bases` only when it is a non-empty hash table. `maphash` keeps insertion order, which is CLDR group order, so no sort is needed.
- Alternative: copy the CLDR data into the package. Rejected: it duplicates data Emacs already ships and must be regenerated for each Unicode release.
- Alternative: drive `emoji-search` / `emoji--read-emoji`. Rejected: they are interactive minibuffer commands and cannot feed `completion-at-point` or return a table.

### Fallback through `char-script-table`, not hand ranges
When `emoji.el` data is unavailable, the table is built from `ucs-names`, keeping characters whose `char-script-table` entry is `emoji` (1,229 single code points, including 👍). This removes `neoment-emoji-ranges` and `neoment-emoji--in-ranges-p`. Fallback keys have no variation selector; that is the known limitation of the fallback path only.

### Displayability check on the first character
In a graphic frame an entry is kept when `char-displayable-p` holds for its first character. Checking every code point of a ZWJ sequence would drop sequences that fonts render as composed glyphs; the first character is a cheap, good-enough proxy.

### Keep the table shape `(LABEL . EMOJI)`
Callers and the label helper keep working unchanged. `neoment-emoji-label-for` gains a string (not a char) argument for the emoji, so multi-code-point keys format correctly; its name-normalizing regexp stays. Duplicate labels (if two names normalize the same) keep the first entry.

### Emoji completion as a second capf in the compose buffer
`neoment-compose-emoji-capf` is added to `completion-at-point-functions` next to the mention function, with `:exclusive 'no`. It matches `\(?:^\|[[:space:]]\):\([a-zA-Z0-9][a-zA-Z0-9_+-]+\)` before point, so `10:30`, `https://`, `:D`, `:)` and `:-D` return nil and fall through. The completion region is the name after the `:` (extended over name characters after point), and the table is a plain prefix table of every emoji name, so it obeys the completion protocol under every style and narrows when a UI re-queries it. The `neoment-emoji` category defaults to the `substring` style (via `completion-category-defaults`), so `joy` offers `face_with_tears_of_joy`; the compose buffer sets `completion-ignore-case`. `:affixation-function` shows each name as `:<name>:` with the emoji (`:annotation-function` gives the emoji for UIs without affixation); `:exit-function` on status `finished` (and `exact`/`sole`) deletes the `:` and the name and inserts the emoji key, looking it up in the whole table.
- Alternative: a table that returns names containing its string. Rejected: `partial-completion` assumes prefix matches and signals an error, and other styles get candidates they cannot match.
- Alternative: candidates that are the emoji glyphs themselves. Rejected: completion UIs match candidates against typed text, so glyph candidates never match `:joy`.
- Alternative: depend on `cape-emoji`. Rejected: adds a dependency for about 30 lines, and users who already have cape can still add it themselves.

## Risks / Trade-offs

- [`emoji--init` or `emoji--all-bases` renamed or changed in a future Emacs] → guarded load plus `char-script-table` fallback; a test forces the fallback path.
- [First `:` completion or `a` press pays for `emoji--init`] → happens once per session and the table is cached; `C-x 8 e` pays the same cost.
- [Labels in the popup and picker change wording] → user-visible but not behavioral; existing specs only say "label from the emoji table".
- [Existing reactions sent earlier by neoment with a bare ❤ stay separate from ❤️ bubbles] → historical events cannot be changed; new reactions use the standard form.
- [`custom-emoji-reactions` is still open and touches `neoment-media.el` popup code] → this change only edits `neoment-emoji.el` and `neoment-compose.el`; the popup keeps calling `neoment-emoji-label`.

## Migration Plan

No data migration. `neoment-emoji--table` is an in-memory cache rebuilt on first use. Rollback is reverting the commit.

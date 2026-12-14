# Design

## Context

`neoment-room--message-lines` builds each message's lines: optional reply-quote lines (`┃ <name>:` then `┃ <line>`), then either an attachment bubble plus caption or the styled body lines (`neoment-room--style-body`, cached by body text), then the per-line header anchor, comment face for state/redacted messages, ` (edited)`, reactions and the thread bubble. Every non-state message has its own margin with time and sender: there is no grouping of consecutive messages by sender, so no grouping logic has to learn about emotes. Thread buffers use the same function.

`neoment-message-msgtype` already holds the msgtype of the shown version: it follows live, pending and bundled edits, reverts, quotes (`neoment-events--fill-message`) and the room cache, and is nil for redacted messages, state messages and placeholders. An edit that keeps no usable attachment keeps the old one, so a message can show an attachment while its msgtype is `m.emote` or `m.notice`.

Copying removes any text carrying `neoment-decoration`, at any position in a line (`neoment-room--filter-substring`).

## Goals / Non-Goals

**Goals:**
- Distinguish emotes and notices in room and thread buffers using only `neoment-message-msgtype`.
- Keep copy-as-markdown, markdown styling, mentions, links and message navigation working unchanged.

**Non-Goals:**
- Any change to event parsing, storage or the cache.
- Rooms-list last-message preview and desktop notifications (possible follow-up).
- Composing emotes.

## Decisions

1. **Add the emote prefix after styling, as decoration.** The prefix `* <name> ` is concatenated onto the first already-styled body line instead of being put into the markdown before `neoment-room--style-body`. Alternatives: prepending to the body text would make a leading `*` parse as an emphasis or list marker, would pollute the style cache keyed by body, and would be copied. As decoration it is left out of copies, like the margin name, so copying gives the original body (the spec's "copy keeps markdown" holds).
   - The name uses `neoment-display-name` and `neoment-room--sender-face`, so it matches the margin. It is not truncated (unlike the 19-column margin), as in Element.
   - Body lines are kept in a separate list from quote lines while building, so "first body line" is known without scanning for the bar icon.
   - The header anchor still goes on the first content line (quote or body), so with no quote the line reads anchor + `* Alice ` + body. `n`/`p` leave point on `*`, past the anchor; that is the first visible character, so `C-f` still moves.

2. **Notice face added with `add-face-text-property … APPEND`.** Appending puts `neoment-notice` beneath existing faces, so bold, code, links, mentions and emoticons keep their look while plain runs get the notice face. It is applied to body lines only, before ` (edited)`, reactions and the thread bubble are added, and never to quote lines (they already use `neoment-comment` via `neoment-room--style-line`). Alternative: overriding with a non-appended face would wash out mentions of the current user, which must stay visible.

3. **New face `neoment-notice` in `neoment-faces.el`, inheriting `shadow`.** It must be distinct from `neoment-comment` (used for redacted, state, quotes and ` (edited)`) so a notice does not look redacted, and muted so bot output recedes. `shadow` is grey in default and most themes and is already used for muted UI. Users can customize it.

4. **Attachments win.** The emote/notice treatment is applied only when the message shows no attachment; with an attachment the bubble and caption render as today. This avoids putting a prefix before a bubble, and the case (an attachment kept across an edit to an emote) is rare.

5. **Quotes.** For a replied message with msgtype `m.emote` and no attachment, the first quoted line becomes `┃ ` + decoration `* <name> ` + line. The `┃ <name>:` line is kept so all quotes look the same. Notice quotes are unchanged, since all quote text is already muted. Placeholder quotes (`┃ …`) have no msgtype and are unaffected.

6. **Redacted, state and placeholder messages need no special case**: their msgtype is nil.

## Risks / Trade-offs

- [The emote prefix repeats the name already in the margin] → This is the Element convention the issue asks for; it reads as a sentence.
- [`shadow` may be too close to `neoment-comment` in some themes] → The face is customizable; the spec only requires that it differ from `neoment-comment` and the default face.
- [Emote with an empty body renders as `* Alice ` and nothing after] → Acceptable; it is still clearly an emote.
- [Edit that turns an attachment message into an emote keeps the attachment and shows no prefix] → Documented in the spec as "no attachment"; rare.

## Migration Plan

None: render-only change, no stored data changes. Rollback is reverting the commit.

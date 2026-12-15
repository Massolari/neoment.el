# Design

## Context

See proposal.md for motivation and specs/media-attachments/spec.md for the behavior.

How the buffer marks the things this change reads (`neoment-room.el`):

- `neoment-room--style-links` matches `[TEXT](DEST)` in the markdown body and puts `neoment-link` (the URL) on the whole match, `[` to `)`. The brackets and the destination are markup: face `neoment-markup`, `invisible neoment-markup`, `neoment--protected`. Only TEXT is visible when markup is hidden. Each match gets its own URL string, so two adjacent links are two property runs, not one. Code spans and blocks are protected first, so a link inside code has no `neoment-link`.
- Mentions: a URL matching `\`https://matrix\.to/#/@[^[:space:]]+:[^[:space:]]+\'` gets the `neoment-mention(-user)` face, nothing else. The regexp is inline in `neoment-room--style-links`.
- Emoticons: TEXT `img:…` with an `mxc://` URL also gets `neoment-emoticon` `(:title … :url …)`.
- Spoilers: TEXT matching `neoment-room--spoiler-text-regexp` gets `neoment-spoiler t` (and no `help-echo`). Its `neoment-link` value is the spoiler's hidden content, not a URL.
- `neoment-room--message-lines` gives every line of a message (header line, reply quote, body or attachment bubble and caption, reactions, thread bubble, receipt line) the same `neoment-message` KEY. `neoment-room-message-at-point` reads the key at `line-beginning-position`. Reply quote lines are styled with `neoment-room--style-body` too, so they carry the replied message's `neoment-link` runs, and nothing in the buffer tells them apart from a blockquote in the body except their position.
- `neoment-room-open-attachment` (`neoment-media.el`) tries, in order: spoiler at point, non-`mxc://` link at point, emoticon/reaction at point, message attachment. `neoment-room-open-attachment-with` refuses links and spoilers with `No file to open here`. `neoment-media--open-with` guards the minibuffer, asks with `dired-guess-shell-command` and runs `dired-do-async-shell-command` in the media directory.
- Thread buffers use the same mode, `neoment--room-id` and rendering (with a thread root id), so whatever works off the buffer text works in both.

## Goals / Non-Goals

**Goals:**
- Link collection from the rendered message that matches what the user sees, so it also picks up bare URLs once #214 propertizes them with `neoment-link`.
- No change to anything that happens when point is on a link, emoticon, reaction or when the message has an attachment (`o`).

**Non-Goals:**
- A command to move between links (`TAB`-style navigation).
- Detecting bare URLs (#214).
- Offering the links of a caption when the message has an attachment.
- Room links (`https://matrix.to/#/#room…` or `!room…`) get no special treatment: they are candidates and open with `browse-url`, as they do today at point.

## Decisions

### Collect from the buffer, not from the message body
A helper in `neoment-media.el`, `neoment-media--message-links`, returns a list of `(URL . TEXT)` for the message at point:
1. Read the key at `line-beginning-position`. Extend to the contiguous block of lines whose `neoment-message` is `equal` to it (scan backwards and forwards line by line; the block is contiguous because each message's lines are joined in a row).
2. Walk the block with `next-single-property-change` on `neoment-link`. For each run with a non-nil value, skip it when the run has `neoment-spoiler`, `neoment-emoticon` or `neoment-reply-quote`, when the URL is `mxc://` (`neoment-events-mxc-p`), or when it matches the mention regexp.
3. TEXT is the run's characters whose `invisible` property is not `neoment-markup` (independent of whether markup is currently shown), without text properties, trimmed.
4. Drop a URL already seen (`equal`), keeping the first.

Alternative: restyle `neoment-room--body-text` of the message into a string and scan that. It avoids the quote problem without a new property, but it duplicates the body/caption/emote/notice choices of `neoment-room--message-lines` and could drift from what is on screen. The issue also asks for the buffer approach.

### Mark reply quote lines
`neoment-room--message-lines` adds `neoment-reply-quote t` to the text of each reply quote line (on the string, not the line's PROPERTIES list, so the existing line plist shape stays the same). The links of the quoted message belong to another message, which the user can reach with the reply jump. No other renderer change.

### Share the mention regexp
Move the inline mention regexp of `neoment-room--style-links` to a `defconst` `neoment-room--mention-url-regexp` and use it in both places, so a mention is always recognized the same way.

### Spoilers never leak
Spoiler runs are dropped in step 2 by property, before any text or URL is read, so their content can't reach a candidate or a message.

### Choosing
`neoment-media--choose-link (links)` returns a URL or nil:
- nil links → nil; one link → its URL, no prompt.
- several → `completing-read` `Open link: ` with require-match, over candidates built as `URL` or `TEXT — URL` (TEXT shown when non-empty and not `equal` to the URL). The collection is a function that answers `metadata` with `display-sort-function` and `cycle-sort-function` set to `identity`, so vertico/ivy-style UIs keep message order. The chosen string is mapped back to its URL through an alist (candidates are unique because URLs are).
- If a minibuffer is already active, show `Open link cancelled: minibuffer is busy` and return nil, as `neoment-media--open-with` does, instead of erroring.
- `C-g` quits as usual; nothing is opened.

### Command flow
`o`, in the `t` branch (no link/emoticon/reaction at point): no message → as today; attachment → as today; else links → `browse-url` of the chosen URL; no links → `No link or attachment on this message`.

`O`: spoiler at point → `No file to open here`; non-`mxc://` link at point → run the program on that URL; emoticon/reaction → as today; attachment (location → `No file to open here`; file → as today); else choose among the links and run the program on it; none → `No link or attachment on this message`.

### Open with on a URL
Generalize `neoment-media--open-with` so the thing named in the prompt and the "Opening …" message can be a URL: add `neoment-media--open-url-with (url)` that shares its body (minibuffer guard, `dired-guess-shell-command` with prompt `Open <URL> with: ` and `(list url)`, empty command runs nothing, `Opening URL...`, `dired-do-async-shell-command` with `(list url)` and `default-directory` the media directory). Dired quotes the URL with `shell-quote-argument`, so `&`, `?` and `;` in query strings are safe; a standalone `*`/`?` in the command is replaced by the URL. The existing open with design ruled URLs out because guessing works on file names; the guess is still made from the URL's name (an `.mp4` URL may suggest a player), and an empty guess just leaves the prompt empty.

This is the one place the issue was ambiguous (`O` on a link used to refuse). The decision follows the issue's "`O` should choose the link the same way": it treats a link like a file target.

## Risks / Trade-offs

- [The message block scan relies on a message's lines being contiguous] → They are by construction in `neoment-room-render`; separators and the unread marker have no `neoment-message` key, so they end the block.
- [A link in a reply quote can't be offered] → Point on the quoted link still opens it (link at point wins); quote links are only left out of the fallback.
- [`O` on a link changes behavior] → It was a refusal; tests and README are updated; spoilers and locations still refuse.
- [Some completion UIs ignore `display-sort-function`] → Default completion and vertico/icomplete honour it; order is a convenience, not correctness.
- [Archive order] → The `Open with on targets without a file` requirement exists only in the unarchived `open-attachment-with` change; archive that change before this one or `openspec archive` refuses the MODIFIED delta.

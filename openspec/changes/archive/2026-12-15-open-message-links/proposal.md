# Proposal

## Why

`o` (`neoment-room-open-attachment`) opens a link only when point is exactly on the link text. Anywhere else on a text message it falls back to the attachment and says `No attachment on this message`. A keyboard-only user has to move point onto each link by hand, and there is no command that jumps between links (issue #218).

## What Changes

- `o` with point on a message, but not on a link, emoticon or reaction, and the message has no attachment, uses the links of that message:
  - one link: it is opened with `browse-url`;
  - several links: `completing-read` asks which one. Each candidate is the URL, or `TEXT — URL` when the link text differs from the URL. Candidates keep message order and each URL appears once;
  - no link: `No link or attachment on this message` (was `No attachment on this message`).
- The links are read from the rendered message lines (the `neoment-link` text property runs of the lines that share the message's `neoment-message` key). Mention pills (`https://matrix.to/#/@…`), `mxc://` emoticons, spoilers and the links of the reply quote are not candidates. A spoiler's hidden content never shows up in the prompt.
- The order of targets stays: link at point, then emoticon or reaction at point, then the message attachment, and only then the message links.
- `O` (`neoment-room-open-attachment-with`) picks a link the same way, and also takes the link at point. It asks for a program (same dired-style prompt) and runs it on the URL. **BREAKING** for `O` on a link: it used to show `No file to open here`. Spoilers and location attachments still show `No file to open here`.
- Reply quote lines get a text property so the link collector can skip them (rendering is otherwise unchanged).
- Works the same in room and thread buffers.

## Capabilities

### New Capabilities
<!-- none -->

### Modified Capabilities
- `media-attachments`: `o` falls back to the links of the message when there is no attachment, with a new "no link or attachment" message; `O` runs a program on a link (at point or chosen from the message) instead of refusing links.

## Impact

- `neoment-media.el`: `neoment-room-open-attachment`, `neoment-room-open-attachment-with`, new link collection and choice helpers, a URL variant of the open with step.
- `neoment-room.el`: reply quote lines get a `neoment-reply-quote` property; the mention URL regexp becomes a shared constant.
- `test/neoment-media-test.el`: new tests; the tests that expect `No attachment on this message` from `o`/`O` and `No file to open here` from `O` on a link change.
- `README.md`: the `o` and `O` rows of the room key table.
- Depends on the unarchived change `open-attachment-with`, whose `O` requirements this change modifies; that change should be archived first.

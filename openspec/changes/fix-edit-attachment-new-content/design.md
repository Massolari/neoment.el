# Design

## Context

`neoment-compose-message-content` (neoment-compose.el:80-139) builds the text content (`msgtype` `m.text`, `body`, `format`, `formatted_body`, `m.mentions`). With `:replace` it then wraps that content: the outer content gets `msgtype` `m.text`, `body` `"* "`+body, `m.new_content` (the text content), the top-level `m.mentions` and the `m.replace` relation. Only after that does the `(when attachment ...)` block run, so it sets `msgtype` and appends `filename`, `url` and `info` on whichever content is current, which for an edit is the outer wrapper. See proposal.md for why that is wrong.

On the receiving side, `neoment-events-event-to-message` (neoment-events.el:549-595) already takes an edit's attachment from `m.new_content`, falling back to the outer content's attachment only when `m.new_content` has none usable. No receiving change is needed.

## Goals / Non-Goals

**Goals:**
- An edit that carries an attachment has the attachment fields inside `m.new_content`, and a plain text `"* "` fallback outside it.
- Content for non-edit messages and for edits without an attachment stays byte-for-byte the same, so the existing tests pass unchanged.

**Non-Goals:**
- Letting the compose buffer attach a file while editing, or editing a media message's caption from the UI. This change only makes the content builder correct for when that exists.
- Changing what an attachment's `body` is when the caption is empty (see Risks).

## Decisions

**Apply the attachment to the inner content, before the edit wrapper.** Move the attachment block so it runs on the text content right after it is built (and after `m.mentions` is added), before the `(if replace ...)` branch. For a plain message, that content is the event content, as today; for an edit, it becomes `m.new_content`. The wrapper's outer `msgtype`/`body` are then built independently of the attachment.
- Alternative: keep the block at the end and, when `replace`, apply it to `(alist-get 'm.new_content content)`. Rejected: two code paths for one transformation, and more `copy-alist` care on a nested alist.
- Alternative: reject `:attachment` together with `:replace` (signal an error). Rejected: the issue prefers supporting it, the fix is just as small, and it unblocks future media caption editing.

**Keep the outer fallback `msgtype` as `m.text`.** The Matrix spec says the content outside `m.new_content` is a fallback for clients without edit support, with `"* "` prefixed to the body. A media `msgtype` (`m.image`, `m.file`, ...) without `url` would be a malformed media event for those clients, so the outer content stays a valid text message: `msgtype` `m.text`, `body` `"* "`+caption. This also keeps the existing "Edit event" requirement (`msgtype:"m.text"` outside) true for every edit.
- Alternative: copy the media `msgtype` to the outer content, as some clients do. Rejected for the malformed-fallback reason above; neoment itself ignores the outer content of an edit it can apply.
- Alternative: copy `url`/`filename`/`info` to the outer content too, so legacy clients show the new media. Rejected: the issue asks for the attachment only in `m.new_content`, and a duplicated media payload in the fallback would render as a second, separate media message on legacy clients.

**Copying stays explicit.** The existing `copy-alist` before `setf` on `msgtype` stays, because the text content's pairs may come from a backquote template; moving the block does not change that need.

## Risks / Trade-offs

- [Reordering changes key order in some plain-attachment content] → A plain message without a relation keeps the same order, since `m.mentions` is added before the attachment either way. A message with both a relation (reply or thread) and an attachment now has `m.relates_to` before `filename`/`url`/`info` instead of after. JSON object key order carries no meaning, so receivers are unaffected; the attachment, attachment-with-relation and "Every payload serialises" tests guard the content.
- [Empty caption] → With an attachment and a blank caption, `body` (and `m.new_content.body` for an edit) is `""`, and the edit fallback becomes `"* "`. This is pre-existing behavior for plain attachments and out of scope here; noted as a separate issue.

# Tasks

The work for every capability is the same. Replace each removed requirement in `openspec/specs/<capability>/spec.md` with the ADDED requirements from this change's delta for that capability. Put them where the original was, in the delta's order, with their text and scenarios copied exactly. Replace each MODIFIED requirement in place with its delta block. Do not edit Elisp code or tests.

## 1. Small specs

- [x] 1.1 audio-player: replace "Key forwarding" with "Forwarded player keys", "Player keys kept by Emacs" and "Player keys without forwarding". Verify that `openspec validate audio-player --type spec --strict` passes.
- [x] 1.2 markdown-conversion: replace "HTML to markdown inline and special elements" with "HTML to markdown inline elements" and "HTML to markdown forwarded notices and spoilers". Verify that `openspec validate markdown-conversion --type spec --strict` passes.
- [x] 1.3 matrix-sync: replace "Single continuous loop" with "Continuous sync loop", "Sync response processing errors" and "Non-local exit while processing a sync response". Verify that `openspec validate matrix-sync --type spec --strict` passes.
- [x] 1.4 media-attachments: replace "Attachment file name" with the three "Attachment file name from filename/from body/fallback" requirements, and "Open attachment" with "Open link at point", "Open emoticon or reaction at point" and "Open message attachment". Verify that `openspec validate media-attachments --type spec --strict` passes.
- [x] 1.5 message-actions: replace "Room mode key bindings" with "Room mode message keys" and "Room mode room keys". Verify that `openspec validate message-actions --type spec --strict` passes.
- [x] 1.6 message-compose: replace "Text message event" with "Text message request" and "Mention links in sent messages", and "Reply and thread relations" with "Reply relation", "Thread relation", "Reply mentions the replied-to sender" and "Edit of a reply mentions the replied-to sender". Apply the MODIFIED "Edit text" reference. Verify that `openspec validate message-compose --type spec --strict` passes.
- [x] 1.7 room-timeline: replace "Room buffer identity" with "Room buffer naming" and "Room buffer reuse and initial content". Verify that `openspec validate room-timeline --type spec --strict` passes.
- [x] 1.8 rooms-list: replace "Rooms list actions" with "Rooms list room actions" and "Rooms list general keys". Verify that `openspec validate rooms-list --type spec --strict` passes.

## 2. matrix-events

- [x] 2.1 Replace "Message content", "Edits", "Replies" and "Attachments" with their ADDED pieces (from "Message body and formatted content" through "Location attachments" in the delta).
- [x] 2.2 Replace "Membership events and text", "Redactions" and "Redaction text" with their ADDED pieces.
- [x] 2.3 Replace "Unread rule", "Display names and effective ids", "Paginated history keeps current state" and "A failing event does not stop its batch" with their ADDED pieces.
- [x] 2.4 Apply the eight MODIFIED reference updates in place: "Untracked rooms redact reactions on the kept message", "Untracked rooms do not resolve replies", "Server-redacted messages", "Replies to redacted messages", "Reply quotes follow edits and redactions", "Space children", "Edits carry attachments" and "Location messages have an attachment". Verify that `openspec validate matrix-events --type spec --strict` passes.

## 3. Verification

- [x] 3.1 Check that no content was lost. Every scenario name in the nine specs before the change appears exactly once after it. Every SHALL/MUST sentence of the 21 removed requirements appears in one ADDED requirement. No old name (for example "see Redaction text" or "defined in Attachments") is still referenced in `openspec/specs/` (`grep -rn` for each removed name).
- [x] 3.2 Run `openspec validate --specs --strict` and verify that all 18 specs pass with zero warnings. Run `openspec validate split-long-spec-requirements --strict` and verify that it passes.
- [x] 3.3 Verify that the change touched only `openspec/` (`git diff --stat` shows no `.el`, test or README changes), and that the active changes still validate as before (`openspec validate <change> --strict` for each).

## Workflow follow-up

- Archive the change after review. Because the main specs are already synced in place, `openspec archive` should report "Specs already in sync". Re-run `openspec validate --specs --strict` after archiving.

# Proposal

## Why

Twenty-one requirements in nine main specs have a description longer than 500 characters, so `openspec validate --specs --strict` fails (issue #68). Strict validation also rejects any delta that touches them, so a later change cannot MODIFY one without first splitting it. Each of these requirements bundles several behaviors, which also makes them hard to read and to change one at a time.

## What Changes

- Split each over-long requirement into shorter requirements that each state one behavior, with every description at 500 characters or fewer.
- Keep all normative content: no SHALL/MUST statement is dropped or weakened, and no behavior is added. Sentences that already stated a rule without SHALL (for example "Unknown tags are dropped") are written with SHALL in the requirement that now owns them, with the same meaning.
- Keep every existing scenario, unchanged, under the new requirement whose behavior it exercises.
- Add a scenario only where a split-off requirement would otherwise have none. Such a scenario restates the existing requirement text; it adds no behavior. There are two: one for the text message request shape (message-compose) and one for the general rooms-list keys (rooms-list).
- Because the split requirements get new names, update the cross-references ("see Redaction text", "as defined in Attachments", ...) in the other requirements that point at them. Only the reference text changes in those requirements.
- No Elisp code, test or user-visible behavior changes. This is a documentation-only change.

Split requirements, by capability:

- `audio-player`: Key forwarding
- `markdown-conversion`: HTML to markdown inline and special elements
- `matrix-events`: Message content, Edits, Replies, Attachments, Membership events and text, Redactions, Redaction text, Unread rule, Display names and effective ids, Paginated history keeps current state, A failing event does not stop its batch
- `matrix-sync`: Single continuous loop
- `media-attachments`: Attachment file name, Open attachment
- `message-actions`: Room mode key bindings
- `message-compose`: Text message event, Reply and thread relations
- `room-timeline`: Room buffer identity
- `rooms-list`: Rooms list actions

## Capabilities

### New Capabilities

None.

### Modified Capabilities

Each split is a requirement restructuring only; the behavior the requirements describe does not change.

- `audio-player`: "Key forwarding" is split into forwarded keys, keys kept by Emacs, and keys without forwarding.
- `markdown-conversion`: "HTML to markdown inline and special elements" is split into inline elements and forwarded notices with spoilers.
- `matrix-events`: eleven requirements are split (message content, edits, replies, attachments, membership, redactions, redaction text, unread rule, display names, paginated history state, failing batch events); the requirements that reference them by name get the new names.
- `matrix-sync`: "Single continuous loop" is split into the loop itself, processing errors and non-local exits.
- `media-attachments`: "Attachment file name" and "Open attachment" are split by name source and by what is at point.
- `message-actions`: "Room mode key bindings" is split into message keys and room keys.
- `message-compose`: "Text message event" and "Reply and thread relations" are split; "Edit text" gets the new reference names.
- `room-timeline`: "Room buffer identity" is split into naming and reuse with initial content.
- `rooms-list`: "Rooms list actions" is split into room actions and general keys.

## Impact

- Affected files: `openspec/specs/{audio-player,markdown-conversion,matrix-events,matrix-sync,media-attachments,message-actions,message-compose,room-timeline,rooms-list}/spec.md`.
- No Elisp code, tests, packaging or CI changes.
- Requirement names change. Nothing outside `openspec/` refers to them. Active changes that add requirements to the same capabilities are unaffected, since none of them modifies, removes or refers to the split requirements (see design.md).
- After this change, `openspec validate --specs --strict` passes on every main spec.

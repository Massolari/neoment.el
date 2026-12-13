# Design

## Context

`openspec validate --specs --strict` (OpenSpec CLI 2.3.0) reports 21 requirements whose description is longer than 500 characters: matrix-events (11), media-attachments (2), message-compose (2), and one each in audio-player, markdown-conversion, matrix-sync, message-actions, room-timeline and rooms-list. Several of them hold up to five separate behaviors, and their scenarios test those behaviors separately.

The CLI checks MODIFIED deltas against the main spec. A MODIFIED block must keep every scenario of the current requirement. When it does not, validation fails with "MODIFIED ... omits scenario(s) the current spec still has ... archive refuses to drop them". The check runs even when the omitted scenarios appear under an ADDED requirement in the same delta.

## Goals / Non-Goals

**Goals:**

- Every main spec passes `openspec validate --specs --strict` with no warnings.
- Each new requirement states one behavior and has a description of 500 characters or fewer.
- No normative content is lost or weakened. Every SHALL/MUST statement is kept, and every scenario is kept, unchanged, under the requirement it exercises.
- Later changes can MODIFY these requirements without first splitting them.

**Non-Goals:**

- No change to behavior, Elisp code or tests.
- No rewording beyond what the split needs. The new texts reuse the original sentences. The only additions are subjects ("When `content.filename` gives no name, ..."), short phrases that tie a piece back to the rule it came from ("inside the brackets", "before any reason", "see Open link at point"), and SHALL in place of a plain present tense, with the same meaning.
- No fix for other spec problems found along the way (listed under Risks).

## Decisions

### 1. Delta format: REMOVED the original and ADDED the pieces under new names

Each split is written as `## REMOVED Requirements` for the long requirement, with a **Reason** and a **Migration** that names its replacements, plus `## ADDED Requirements` for the pieces. Each piece carries the scenarios of the original that exercise it.

The format was tested against the CLI on a copy of the specs:

| Format | Result |
|---|---|
| MODIFIED (shortened, same name, subset of scenarios) + ADDED | Rejected: "MODIFIED omits scenario(s) the current spec still has" |
| RENAMED to a new name + MODIFIED under the new name with a subset of scenarios | Rejected for the same reason |
| REMOVED + ADDED reusing the original name | Rejected: "Requirement present in both ADDED and REMOVED" |
| RENAMED to a temporary name + REMOVED of that name + ADDED reusing the original name | Validates and archives, but is a workaround (see alternatives) |
| **REMOVED + ADDED under new names** | **Validates with `--strict` and archives cleanly; the merged specs pass `--specs --strict`** |

Alternatives considered:

- **MODIFIED keeping every scenario, plus ADDED pieces.** This is what the `openspec instructions specs` text suggests. It validates, but the shortened original keeps scenarios for behaviors that now live in other requirements. Each ADDED piece would then need duplicate or new scenarios. That goes against the goal of attaching each scenario to the behavior it tests.
- **RENAMED to a temporary name, REMOVED of the temporary name, ADDED under the original name.** This keeps the original names, but it is a three-step workaround that reviewers will find hard to follow. It is also not idempotent: if the main specs were already synced, archiving renames and removes the synced requirement, then adds it again at the end of the spec.
- **`skip_specs: true` and direct edits to the main specs.** This passes validation, but the restructuring would not show in a delta, and archive would not apply or check it.

### 2. Cross-references follow the new names

The original names go away, so every requirement that names one of them is updated under `## MODIFIED Requirements`. Only the reference text changes, and every scenario is copied unchanged:

- matrix-events: "Untracked rooms redact reactions on the kept message" (Redactions → Redacting a reaction), "Untracked rooms do not resolve replies" (Replies → Reply relation and fetch), "Server-redacted messages" (Message content → Message body and formatted content; Redaction text → Redactor name in redaction text), "Replies to redacted messages" (Message content → Message body and formatted content), "Reply quotes follow edits and redactions" (Edits → Edit application), "Space children" (Paginated history keeps current state → History pages keep current state), "Edits carry attachments" and "Location messages have an attachment" (Attachments → Location attachments).
- message-compose: "Edit text" ("Text message event" → "Mention links in sent messages").

Inside the split pieces, "see Redaction text" now points to "Redaction text format".

Three of these updated texts would have gone over 500 characters with long reference lists, so the shortest accurate reference was chosen:

- In "Untracked rooms do not resolve replies", "The Replies requirement applies only to tracked rooms" becomes "Replies are resolved only in tracked rooms (see Reply relation and fetch)". The next sentences already list what an untracked room does not do. The rule that a reply's mentions are its own `m.mentions` (now "Reply mentions") was never limited to tracked rooms in practice, and "Message mentions" states it for every message.
- In "Edit text", the reference points to "Mention links in sent messages". That requirement holds the mention-link and display-name rules that shape the HTML being compared. This is also why the "Text message event" split keeps the mention-link rule and its display-name rule together in one requirement.

### 3. Splitting rules

- Sentences move as they are. A sentence that said "is"/"are" where a rule was meant (for example "Unknown tags are dropped", "Locations pass the map URL") gets SHALL in its new requirement, because every requirement must contain SHALL or MUST. This makes nothing stricter than the original sentence already was.
- When a piece depends on an earlier one ("Otherwise ..."), its condition is written out ("When `content.filename` gives no name, ..."; "When not on a link (see Open link at point), ...").
- Key lists are split by subject: message keys and room keys in `neoment-room-mode`, and room-line actions and general keys in `neoment-rooms-mode`. Each list still says that its keys call named interactive commands, where the original did.
- Two pieces have no original scenario that tests them alone, so each gets one new scenario that only restates its text: "Plain text message request" (message-compose, "Text message request") and "Close the rooms list" (rooms-list, "Rooms list general keys"). The first was checked against `neoment-compose.el`, which sends `format` `org.matrix.custom.html` for every message except an attachment with a blank caption.

### 4. Keep spec order when syncing

The CLI archive appends ADDED requirements to the end of a spec. To keep the main specs readable, the apply step writes the pieces into the main spec where the original requirement was, in the delta's order, and updates the referencing requirements in place. A test archive on a copy confirmed that, after such an in-place sync, `openspec archive` reports "Specs already in sync; no files changed" (it treats the REMOVED requirement as already removed and the ADDED ones as present). The later archive is therefore safe.

## Risks / Trade-offs

- **Renamed requirements break name-based links from outside the repository** → Nothing in the Elisp code, the tests or the README names a requirement. The archived changes under `openspec/changes/archive/` keep the old names, which is expected for history.
- **Conflict with active changes** → None of the active changes (custom-emoji-reactions, emoji-completion, quit-ends-http-processes, quit-shows-next-chat, respect-send-permissions, space-avatar) modifies, removes, renames or refers to any requirement that this change removes or modifies. A copy of the specs with this change archived was checked: every active change validates against it exactly as it does against the current specs. Remaining risks:
  - custom-emoji-reactions, emoji-completion and respect-send-permissions ADD requirements to matrix-events, media-attachments, message-actions, message-compose and room-timeline. None of the new names here clashes with theirs. A change written later that targets "Room mode key bindings", "Open attachment", "Text message event" or "Reply and thread relations" must use the new names.
  - Changes that edit the same main spec files and are merged around the same time can produce git text conflicts in `openspec/specs/*/spec.md`, even without a requirement-level conflict. Rebase and re-run `openspec validate --specs --strict` in that case.
- **Interpretation drift while rewording** → The pieces reuse the original sentences. The check behind this design confirmed that each split's SHALL/MUST count does not go down and that every original scenario is used exactly once. Reviewers should still read the "Untracked rooms do not resolve replies" reference change (Decision 2).
- **Pre-existing problems outside this change's scope** (found while testing; not fixed here):
  - `openspec validate respect-send-permissions --strict` already fails: its MODIFIED "Forward" (message-actions) drops four scenarios of the current requirement.
  - `openspec validate space-avatar` reports that archive would refuse its ADDED "Space avatar actions", because that requirement already exists in the main `spaces` spec.

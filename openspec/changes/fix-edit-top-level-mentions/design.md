# Design

## Context

See proposal.md (Why). Current state:

- `neoment-compose-message-content` (`neoment-compose.el`) builds the text content, including `m.mentions` and any thread or reply `m.relates_to`. With REPLACE it wraps that whole alist as `m.new_content`, so the thread relation ends up inside it and the top level never gets `m.mentions`.
- `neoment-compose-send-and-close` knows the edited message (`(plist-get neoment-compose--relation :message)`), which is the room's live `neoment-message`, but it does not pass that message's mentions on.
- `neoment-message-mentions` is set only in `neoment-events-event-to-message`, from the outer `content`, not from `m.new_content`. A live edit (`neoment-events--apply-edit` → `neoment-events--apply-new-content`) never updates it. A bundled edit (`neoment-events--event-message-fields` passes the replacement event itself) takes the replacement's top-level `m.mentions`, which is the delta. Apart from storage and `neoment-events--fill-message`, nothing reads the slot. Changing what it holds therefore affects no display.

## Goals / Non-Goals

**Goals:**
- Edits carry a correct top-level `m.mentions` (new mentions only, always present).
- The "edited version's mentions" used for the subtraction are the mentions of the version the user sees and edits.
- Drop the thread `m.relates_to` from `m.new_content`.

**Non-Goals:**
- `@room` mentions (`m.mentions.room`): Neoment never sends them.
- Changing how body mentions are detected (only users with a known display name), or excluding the current user from body mentions.
- Re-processing messages already in the on-disk cache. Their mentions are refreshed when the room's events are fetched again.
- Edits with attachments: `neoment-compose-open` does not offer one when editing. The existing attachment code path is not touched.

## Decisions

### 1. Compute the delta in `neoment-compose-message-content` from a new `:replaced-mentions` keyword

`neoment-compose-message-content` gains `&key replaced-mentions`, the list of user ids of the version being edited. `neoment-compose-send` passes it through, and `neoment-compose-send-and-close` sets it to `(neoment-message-mentions message)` when the relation type is `replace`. With REPLACE the top-level content becomes:

```
((msgtype . "m.text") (body . "* …")
 (m.new_content . <text content without m.relates_to>)
 (m.mentions . ((user_ids . <vector of mentions not in replaced-mentions>)))
 (m.relates_to . ((rel_type . "m.replace") (event_id . REPLACE))))
```

The difference keeps the order of the new mentions (`seq-remove` / `cl-remove-if` with `member`), so the top-level order follows `m.new_content`. `user_ids` is always a vector, `[]` when empty, which serializes to `[]`.

- *Alternative: pass the whole message and let the content function read it.* Rejected: the function is pure over plain data today, and its tests build content without message structs.
- *Alternative: omit the top-level `m.mentions` when the difference is empty.* Rejected: the spec and the issue want it present, so servers do not fall back to the legacy body-matching push rules and re-notify users.

### 2. Build `m.relates_to` only for non-edits

When REPLACE is set, the thread and reply relation block is skipped, so `m.new_content` never holds `m.relates_to`. `reply-to` is already nil for edits. Only `thread-root-id` changes behavior. Receivers ignore `m.relates_to` in `m.new_content`, so this is a cleanup. A test covers it.

### 3. A message's mentions follow the version it shows

This is needed for decision 1 to be correct beyond the first edit:

- `neoment-events-event-to-message` reads mentions from `source` (the `m.new_content` when valid, else the content) instead of `content`. For a bundled replacement this gives the full new set, not the delta. For a normal event nothing changes.
- `neoment-events--apply-new-content` also sets `neoment-message-mentions` from `m.new_content.m.mentions.user_ids` (nil when absent). This covers live edits, reverts to a remaining edit, and cached reply quotes, which all go through it.
- `neoment-events--apply-edit` adds `:mentions` to the `original` plist it saves before the first edit. `neoment-events--revert-edit` restores it when falling back to the original.

- *Alternative: keep the slot as the original event's mentions, as the issue suggests.* Rejected: after a bundled edit the slot would hold only the delta. Once Neoment sends a top-level `m.mentions` on edits, that is how every Neoment edit would look. The next edit would then re-ping users who were mentioned all along. Element also diffs against the latest version shown, not the original event.
- *Alternative: recompute mentions from the edited text at send time.* Rejected: the text only gives users with a known display name, and the stored formatted body is HTML, not the markdown the user edits.

### 4. Reply-sender handling unchanged

The reply sender is still added to the new mention set before the subtraction, as in #57. It appears at the top level only when the edited version did not already mention it. A Neoment reply always mentions its sender unless the sender is the user, so in practice it lands only in `m.new_content`.

## Risks / Trade-offs

- [Messages cached before this change, or before #57, may hold stale mentions (the original event's, or inherited ones)] → Worst case is a missed or extra ping on one edit, the same as or better than today. The mentions are corrected when the room's events are fetched again. No migration.
- [Edits from other clients that set only a top-level `m.mentions` and none in `m.new_content`] → The message then shows no mentions. That matches the spec: `m.new_content` is the full new content.
- [Changing `neoment-events-event-to-message` affects every message] → Only events with a valid `m.new_content` change. Existing events tests plus the new scenarios guard it.

## Migration Plan

None. No storage format change, and no rollback concerns beyond reverting the commit.

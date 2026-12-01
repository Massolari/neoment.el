# Design

## Context

See proposal.md (Why). Current state:

- `neoment-compose-message-content` (`neoment-compose.el`) builds the text content, including `m.mentions` and any thread or reply `m.relates_to`. With REPLACE it wraps that whole alist as `m.new_content`, so the thread relation ends up inside it and the top level never gets `m.mentions`.
- `neoment-compose-send-and-close` knows the edited message (`(plist-get neoment-compose--relation :message)`), which is the room's live `neoment-message`, but it does not pass that message's mentions on.
- `neoment-message-mentions` today is set only in `neoment-events-event-to-message`, from the outer `content`, and no edit path updates it.

### Dependency on `fix-edit-mentions` (#30)

This change is implemented on top of the `fix-edit-mentions` branch (issue #30), which makes the stored mentions follow the shown version:

- `neoment-events--apply-new-content` sets mentions from `m.new_content.m.mentions.user_ids` (nil when absent), covering live, pending and embedded edits, edits re-applied on revert, and reply quotes.
- `neoment-events--apply-edit` saves `:mentions` in the `original` plist and `neoment-events--revert-edit` restores it.
- `neoment-events-event-to-message` takes mentions from `m.new_content` for a replacement event, so a fetched bundled replacement gives the full set, not the top-level delta.

After #30, `(neoment-message-mentions message)` for the room's live message is the mention set of the version the user sees and edits, which is exactly what decision 1 subtracts. No receive-side gap remains for this change: every path that sets the shown content also sets mentions. Apart from storage and `neoment-events--fill-message`, nothing reads the slot, so it affects no display.

## Goals / Non-Goals

**Goals:**
- Edits carry a correct top-level `m.mentions` (new mentions only, always present).
- The "edited version's mentions" used for the subtraction are the mentions of the version the user sees and edits (provided by #30).
- Drop the thread `m.relates_to` from `m.new_content`.

**Non-Goals:**
- `@room` mentions (`m.mentions.room`): Neoment never sends them.
- Changing how body mentions are detected (only users with a known display name), or excluding the current user from body mentions.
- Re-processing messages already in the on-disk cache. Their mentions are refreshed when the room's events are fetched again.
- Changing how stored mentions are updated on receive: delivered by `fix-edit-mentions` (#30).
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

The difference keeps the order of the new mentions (`seq-difference`, compared with `equal`), so the top-level order follows `m.new_content`. `user_ids` is always a vector, `[]` when empty, which serializes to `[]`. `m.new_content` also always carries `m.mentions`, `[]` when empty, matching the always-present top level: an edit then states explicitly that the new version mentions nobody. A new (non-edit) message without mentions still omits `m.mentions`.

`replaced-mentions` is used only when it is a list. `neoment-events--mentions` (#30) already validates what is stored, so this is a defensive guard against malformed data reaching `seq-difference`.

- *Alternative: pass the whole message and let the content function read it.* Rejected: the function is pure over plain data today, and its tests build content without message structs.
- *Alternative: omit the top-level `m.mentions` when the difference is empty.* Rejected: the spec and the issue want it present, so servers do not fall back to the legacy body-matching push rules and re-notify users.

### 2. Build `m.relates_to` only for non-edits

When REPLACE is set, the thread and reply relation block is skipped, so `m.new_content` never holds `m.relates_to`. `reply-to` is already nil for edits. Only `thread-root-id` changes behavior. Receivers ignore `m.relates_to` in `m.new_content`, so this is a cleanup. A test covers it.

### 3. Subtract the shown version's mentions, not the original event's

The subtraction uses the edited message's current `neoment-message-mentions`, which after #30 are those of the version shown.

- *Alternative: use the original event's mentions, as the issue suggests.* Rejected: after a previous edit added a mention, the next edit would re-ping that user. Element also diffs against the latest version shown, not the original event.
- *Alternative: recompute mentions from the edited text at send time.* Rejected: the text only gives users with a known display name, and the stored formatted body is HTML, not the markdown the user edits.

### 4. Reply-sender handling unchanged

The reply sender is still added to the new mention set before the subtraction, as in #57. It appears at the top level only when the edited version did not already mention it. A Neoment reply always mentions its sender unless the sender is the user, so in practice it lands only in `m.new_content`.

### 5. Update the stored mentions when the server accepts an edit

The stored mentions only change when the edit comes back through sync. Two quick edits (adding `@alice:s`, then fixing a typo before sync returns) would both subtract the old mentions and ping Alice twice. So `neoment-compose-send` passes the sent content to its callback as a second argument, and `neoment-compose-send-and-close`, for an edit, sets the edited message's `neoment-message-mentions` to the `m.new_content.m.mentions.user_ids` of the sent content once the send succeeds. When the edit later arrives through sync, `neoment-events--apply-new-content` sets the same value.

- *Alternative: update the mentions as soon as the edit is sent.* Rejected: a failed send would leave mentions that the shown version does not have, and a retry would not ping the added users.
- Two edits sent before the first send's response returns can still both ping. That window is one HTTP round trip, much shorter than a sync, and is accepted.

## Risks / Trade-offs

- [Messages cached before #30 or #57 may hold stale mentions (the original event's, or inherited ones)] → Worst case is a missed or extra ping on one edit, the same as or better than today. The mentions are corrected when the room's events are fetched again. No migration.
- [Edits from other clients that set only a top-level `m.mentions` and none in `m.new_content`] → The message then shows no mentions. That matches the spec: `m.new_content` is the full new content.
- [#30 is not merged, or changes its plan] → This change must land after #30. Without it the subtraction uses stale mentions and can re-ping users on a second edit. The branch is built on top of #30's branch, and its PR is merged after #30's.

## Migration Plan

None. No storage format change, and no rollback concerns beyond reverting the commit.

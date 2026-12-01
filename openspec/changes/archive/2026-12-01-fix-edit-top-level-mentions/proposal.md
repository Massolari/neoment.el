# Proposal

Fixes GitHub issue #59.

## Dependency

This change depends on the OpenSpec change `fix-edit-mentions` (issue #30, branch `worktree-fix-edit-mentions`) and will be implemented on top of that branch. That change makes a message's stored mentions follow the version it shows: every applied edit (live, pending, embedded, reply quote, fetched bundled replacement) takes them from `m.new_content.m.mentions`, and redacting an edit restores the previous version's mentions. This change's compose side reads the edited message's `neoment-message-mentions`, so it relies on that. Without #30 the slot holds the original event's mentions (or, for a fetched replacement, the delta of its top-level `m.mentions`), and the next edit's top-level list would be wrong.

## Why

An edit sent by Neoment carries `m.mentions` only inside `m.new_content` and never at the top level. The Matrix spec (intentional mentions, editing) says the top-level `m.mentions` of an edit lists the users newly mentioned by it. As a result, editing `hi` into `hi @alice:s` does not notify Alice, while other clients such as Element do. With no top-level `m.mentions` at all, servers may also fall back to the legacy body-matching push rules and notify users who were already mentioned on every edit.

## What Changes

- An edit SHALL always carry a top-level `m.mentions` whose `user_ids` are the users in `m.new_content.m.mentions` that were not mentioned by the version being edited (the edited message's mentions, which after #30 are those of the shown version). It may be empty (`[]`), which keeps servers off the legacy push rules.
- `m.new_content.m.mentions` keeps the full mention set, including the replied-to sender when editing a reply (unchanged since #57). That sender is in the top-level list only when the edited version did not already mention it.
- An edit sent from a thread buffer SHALL NOT copy the thread `m.relates_to` into `m.new_content`. Receivers ignore it there, so this is a cleanup.

The receive side (stored mentions following the shown version) is delivered by `fix-edit-mentions` (#30) and is not part of this change.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `message-compose`: the edit event gains a top-level `m.mentions` with the newly mentioned users, and `m.new_content` no longer carries a thread relation. Updates the "Reply and thread relations" and "Edit event" requirements.

## Impact

- `neoment-compose.el`: `neoment-compose-message-content` (new `:replaced-mentions` keyword, top-level `m.mentions` on edits, no `m.relates_to` in `m.new_content`), `neoment-compose-send` (passes it through), `neoment-compose-send-and-close` (passes the edited message's mentions).
- Tests in `test/neoment-compose-test.el`.
- No change to `neoment-events.el` beyond what #30 delivers. No storage format change.

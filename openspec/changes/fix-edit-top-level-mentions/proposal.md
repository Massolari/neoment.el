# Proposal

Fixes GitHub issue #59.

## Why

An edit sent by Neoment carries `m.mentions` only inside `m.new_content` and never at the top level. The Matrix spec (intentional mentions, editing) says the top-level `m.mentions` of an edit lists the users newly mentioned by it. As a result, editing `hi` into `hi @alice:s` does not notify Alice, while other clients such as Element do. With no top-level `m.mentions` at all, servers may also fall back to the legacy body-matching push rules and notify users who were already mentioned on every edit.

## What Changes

- An edit SHALL always carry a top-level `m.mentions` whose `user_ids` are the users in `m.new_content.m.mentions` that were not mentioned by the version being edited. It may be empty (`[]`), which keeps servers off the legacy push rules.
- `m.new_content.m.mentions` keeps the full mention set, including the replied-to sender when editing a reply (unchanged since #57). That sender is in the top-level list only when the edited version did not already mention it.
- An edit sent from a thread buffer SHALL NOT copy the thread `m.relates_to` into `m.new_content`. Receivers ignore it there, so this is a cleanup.
- A message's mentions SHALL be those of the version it shows. When an edit is applied (live, bundled in `unsigned.m.relations.m.replace`, or to a cached reply quote) they come from `m.new_content.m.mentions`, and a reverted edit restores the previous version's mentions. Today they come from the original event's top-level content, or from the replacement's top-level content for a bundled edit. That is the delta and would make the next edit's top-level list wrong.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `message-compose`: the edit event gains a top-level `m.mentions` with the newly mentioned users, and `m.new_content` no longer carries a thread relation. Updates the "Reply and thread relations" and "Edit event" requirements.
- `matrix-events`: a message's mentions follow the version it shows (`m.new_content.m.mentions` for an applied edit). Adds the "Mentions follow the shown version" requirement.

## Impact

- `neoment-compose.el`: `neoment-compose-message-content` (new `:replaced-mentions` keyword, top-level `m.mentions` on edits, no `m.relates_to` in `m.new_content`), `neoment-compose-send` (passes it through), `neoment-compose-send-and-close` (passes the edited message's mentions).
- `neoment-events.el`: `neoment-events-event-to-message` reads mentions from `m.new_content` when present, `neoment-events--apply-new-content` updates mentions, `neoment-events--apply-edit` and `neoment-events--revert-edit` save and restore them through the `original` plist.
- Tests in `test/neoment-compose-test.el` and `test/neoment-events-test.el`.
- No storage format change: `mentions` is already persisted.

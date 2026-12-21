# Proposal

## Why

Pressing `I` (`neoment-room-invite`) freezes Emacs and then offers more than 17,000 users (issue #275). The invite prompt offers every member of every joined room plus every user in the global profile-name cache, and sorts and annotates them with `neoment-display-name`, which starts one profile request (one `curl` process with `plz`) for each user without a known name. Thousands of requests start synchronously before the prompt appears. The kick, ban, power-level and unban prompts use the same sort and annotation, so they can also start fetches in large rooms.

## What Changes

- Moderation user prompts (invite, kick, ban, power level, unban) build, sort and annotate their candidates with a name lookup that never starts a network request: the name in the room the id was found in, then the global profile name when already known, then the bare id. Each name is computed once per prompt, not once per comparison.
- The invite prompt offers a bounded set: the joined members of direct chats and of joined rooms with at most 50 joined members, except the joined members of the target room. Members of larger rooms and users known only from the global profile-name cache are no longer offered. **BREAKING** (behavior): a user known only from a large room must be typed; any typed id is still accepted.
- Building the invite or member prompt sends no request.
- Tests assert that `neoment-client-fetch-display-name-function` is never called by the candidate builders and prompts.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `room-moderation`: the "Invite a user" requirement changes which users are offered; a new requirement states that moderation user prompts name candidates without fetching profiles.

## Impact

- `neoment-moderation.el`: `neoment-moderation--invite-candidates`, `neoment-moderation--member-candidates`, `neoment-moderation--sort`, `neoment-moderation--user-table`, `neoment-moderation--read-from`, `neoment-moderation--read-banned`.
- `neoment-client.el`: a new non-fetching lookup next to `neoment-display-name` / `neoment-has-display-name`.
- `test/neoment-moderation-test.el`: the invite candidate test changes (global-cache users no longer offered); new no-fetch and room-size tests.
- No API, storage or dependency changes. Confirmation prompts and messages after a pick still use `neoment-member-label` (at most one fetch, for the picked user).

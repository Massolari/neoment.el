# Proposal

## Why

Editing a reply while the replied-to message is still a placeholder (not loaded yet) sends `m.new_content.m.mentions` without the replied-to sender, because `neoment-compose-send-and-close` only knows that sender from the loaded message. The edited message's stored mentions then lose that sender, so a later edit, sent once the replied message has loaded, lists the sender as newly mentioned in the top-level `m.mentions` and pings them about a reply that did not change (issue #88, found while reviewing PR #86 for #59).

## What Changes

- When the user edits a reply whose replied-to message is a placeholder, the edit keeps, in `m.new_content.m.mentions`, the edited version's mentions that its body does not name (the mentions that came from outside the text, which for a reply composed in neoment is the replied-to sender). They go after the new body mentions, without duplicates and never the current user.
- Kept mentions are, by construction, in the edited version's mentions, so they never appear in the top-level `m.mentions`: the edit pings nobody new because of them.
- A later edit, once the replied message has loaded, adds the sender as before; since the stored mentions still have it, the top-level `m.mentions` stays empty for it.
- No change when the replied-to message is loaded (the sender is used as today), or when the edited message is not a reply.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `message-compose`: a new requirement "Edit of a reply whose replied message is not loaded", with scenarios for the issue's two-edit sequence; the existing "Reply and thread relations" requirement is unchanged.

## Impact

- `neoment-compose.el`: `neoment-compose-send-and-close` computes the mentions to keep for an edit of a reply with a placeholder quote; `neoment-compose-message-content` / `neoment-compose-send` take them through a new keyword argument.
- `test/neoment-compose-test.el`: new ERT tests for the placeholder case and the issue's scenario.
- No API, dependency or keybinding changes; nothing the user does from the keyboard changes.

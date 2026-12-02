## Why

Issue #74 reports that a reply quote filled from the room's own (edited) message loses its edit data, while a quote updated by a live edit of an unloaded message gets it, so the two paths disagree. Since the issue was filed, the #46 work (commit 7d95c31) made `neoment-events--fill-message` copy the source's edit data into the quote (with `:edit-id`), so the code already follows the issue's preferred option. Nothing pins this in a spec or a direct test, though, and the edit data on a quote matters: it is the "newer than the applied edit" check for later live edits once the room no longer holds the message, and its `:edit-id` lets redacting that edit revert the quote. A regression back to dropping it would go unnoticed.

## What Changes

- Record in the `matrix-events` spec that a quote filled from the room's message carries that message's edit state (the edit it shows and its timestamp), exactly like a quote changed by a live edit, so both paths agree.
- Add regression ERT tests: a quote filled from the room's edited message has edit data matching the message (with the edit's id as `:edit-id`), and once the room no longer holds the message, an older live edit does not change the quote while a newer one does.
- No change to rendering: quotes do not show "(edited)" (only a message's own last line does, in `neoment-room.el`), and this change keeps that.
- No production code change is expected; `neoment-events--fill-message` already copies the edit data. If the tests reveal a gap, fix it there.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `matrix-events`: adds the requirement "Reply quotes take the room's message edit state", with scenarios for an edited and an unedited source and for edit ordering after the room drops the message.

## Impact

- `test/neoment-events-test.el`: new tests.
- `openspec/specs/matrix-events/spec.md` (through the delta).
- `neoment-events.el` (`neoment-events--fill-message`): unchanged unless a test fails.

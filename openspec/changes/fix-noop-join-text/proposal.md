# Proposal

## Why

Issue #36: an `m.room.member` `join` whose previous membership is also `join`, with the same display name and avatar, falls through to the last branch of the `join` case and shows `Membership: <target> joined the room`. Such events are sent when other profile fields change (or when a client re-sends its member state), so the timeline wrongly says the user joined again. The bug is still present in `neoment-events-member-message` (`neoment-events.el:412-427`, branch `(t "joined the room")`).

## What Changes

- A `join` whose previous membership is `join` and whose display name and avatar are both unchanged produces no timeline state message.
- The display name in such an event is still stored, following the display name rule, so the event is not ignored for name tracking.
- Member bookkeeping is unchanged: a live `join` still marks the target as a member.
- Every other membership transition keeps its current text.

## Capabilities

### New Capabilities

### Modified Capabilities
- `matrix-events`: "Membership events and text" now excepts an unchanged join from "every membership event generates a message"; a new "Unchanged join" requirement says it produces no message but still records the display name.

## Impact

- `neoment-events.el`: `neoment-events-member-message` (the `join` branch, and the display-name update that is currently gated on a non-nil action).
- `test/neoment-events-test.el`: `neoment-events-membership-table` and a new handler-level test.
- No API, dependency, storage or UI change other than the missing line.

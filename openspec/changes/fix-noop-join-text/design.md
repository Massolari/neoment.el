# Design

## Context

`neoment-events-member-message` (`neoment-events.el:399`) computes an `action` string with a `pcase` on the membership. In the `join` branch, a prev `join` with an unchanged display name and avatar reaches `(t "joined the room")`. The function then stores the display name and builds the state message only `(when action ...)`. Callers already handle a nil result: `neoment-events-handle` (`m.room.member`) updates members regardless and only adds a message (and returns non-nil) when one exists; `neoment-sync.el:195` only calls it for `leave`/`ban` removal events.

## Goals / Non-Goals

**Goals:**
- No timeline line for a `join` → `join` with unchanged display name and avatar.
- Keep storing the display name carried by such an event.

**Non-Goals:**
- Describing which other profile fields changed (the event does not tell us in a reliable way).
- Changing any other membership text, or the member set logic.

## Decisions

1. **Produce no message (return nil) rather than a neutral text such as "updated their profile".** The issue allows either. A no-op join is not user-visible information; Element and other clients hide these by default, and servers/clients can emit them repeatedly (e.g. per-room profile re-sends), so a neutral line would add noise. Alternative rejected: "updated their profile" — it claims a change the client cannot see and would still clutter the timeline.

2. **Make the `join` → `join` no-op branch yield nil, and move the display-name update out of the `(when action ...)` gate** so it runs for every event whose membership is handled (any non-nil action, plus the no-op join). Simplest form: compute a flag `noop-join` for the join→join unchanged case, store the display name when `(or action noop-join)`, and build the message only when `action`. Alternative rejected: keep the gate and accept that the name is dropped — harmless when the cache already has it, but a history or first-seen event would lose a name it carries. Unknown memberships (e.g. `"weird"`) still store nothing, as today.

3. **Detection uses only `displayname` and `avatar_url`**, exactly the fields the existing branches compare, with `equal` (so nil == nil counts as unchanged). A missing `prev_content` gives prev membership nil and keeps "joined the room".

4. **Return value of the handler stays as is**: no message → `neoment-events-handle` returns nil (no re-render). A newly learned display name from a no-op join does not force a re-render; the next render picks it up. This matches how other name-only updates behave.

## Risks / Trade-offs

- [A reply or reaction targeting a hidden no-op join stays pending / has no target in the timeline] → The event is still stored in the room's event table by `neoment-events-handle`; this is the same situation as other events that produce no message (e.g. `m.space.child`), and such relations to member events are very rare.
- [Spec text "Every membership event … SHALL generate a state message" becomes conditional] → The delta adds an explicit exception and a separate "Unchanged join" requirement. The "Membership events and text" description was already over the 500-character strict-validation limit before this change; it is kept whole rather than split here.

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

2. **Make the `join` → `join` no-op branch yield nil, and move the display-name update out of the `(when action ...)` gate** so it runs for every event whose membership is handled (any non-nil action, plus the no-op join). The join `cond` compares membership, display name and avatar explicitly and yields nil when none differ; the display name is stored when `(or action (equal membership "join"))` (a `join` with no action is exactly the unchanged join), and the message is built only when `action`. Alternative rejected: keep the gate and accept that the name is dropped — harmless when the cache already has it, but a history or first-seen event would lose a name it carries. Unknown memberships (e.g. `"weird"`) still store nothing, as today.

3. **Detection uses only `displayname` and `avatar_url`**, exactly the fields the existing branches compare, with `equal` (so nil == nil counts as unchanged). A missing `prev_content` gives prev membership nil and keeps "joined the room".

4. **The handler reports a change when the stored display name changed.** The `m.room.member` branch of `neoment-events-handle` reads the target's stored name before and after `neoment-events-member-message` and returns non-nil when a message was added or the name differs. Without this, a hidden join that teaches an unknown name would leave the raw user id on screen until some unrelated re-render. A hidden join whose name is already known returns nil, so repeated profile re-sends cause no re-render.

## Risks / Trade-offs

- [A reply or reaction targeting a hidden no-op join stays pending / has no target in the timeline] → The event is still stored in the room's event table by `neoment-events-handle`; this is the same situation as other events that produce no message (e.g. `m.space.child`), and such relations to member events are very rare.
- [Spec text "Every membership event … SHALL generate a state message" becomes conditional] → The delta adds an explicit exception and a separate "Unchanged join" requirement. The "Membership events and text" description was already over the 500-character strict-validation limit before this change; it is kept whole rather than split here.
- [A hidden join leaves no timeline message, so an `m.fully_read` marker or a relation pointing at it has nothing to attach to] → Accepted. The read-marker separator then has no line to sit under; this is the general case of `m.fully_read` pointing at a non-rendered event (also true of `m.space.child` and other message-less events) and is tracked as a separate issue for the separator fallback, not fixed here.

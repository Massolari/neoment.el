# Design

## Context

See proposal.md - Why. Relevant current state:

- A message's `reactions` slot is an alist `KEY -> list of (EVENT-ID . SENDER)` (`neoment-client.el:100`). An untracked room keeps a single non-state message in `neoment-room-messages`, keyed by its original id (`neoment-room-add-message`, `neoment-room-set-tracked`), and reactions to it are attached live (`m.reaction` branch of `neoment-events-handle`).
- An untracked room keeps no raw events, so in `neoment-events--handle-redaction` the target lookup `(gethash redacts (neoment-room-events room))` is always nil and the untracked `(null target)` branch runs. It calls `neoment-room-find-message`, which matches only a message's key or original id, so a reaction id is never found and the `(null message)` case only tries `neoment-events--revert-reply-edit` and returns nil.
- The tracked `m.reaction` branch knows the reaction's key and target from the raw event, then removes the `(EVENT-ID . SENDER)` entry under that key and drops the key when its list is empty. That logic is inline.
- The saved cache (`neoment-storage--message-to-json`) serialises the kept message's reactions, so fixing the in-memory message fixes the cache on the next save. Reply quotes (`neoment-events--fill-message`) do not copy reactions, so the reply cache needs no change.

## Goals / Non-Goals

**Goals:**
- Redacting a reaction on an untracked room's kept message removes it and reports the room as changed.
- One shared implementation of "remove a reaction by event id" for both branches.

**Non-Goals:**
- Keeping raw reaction events in untracked rooms.
- Changing how reactions to messages the untracked room does not keep are handled (still dropped).

## Decisions

1. **New helper `neoment-events--remove-reaction (message reaction-id &optional key)`.** It removes the entry whose car is REACTION-ID from MESSAGE's reactions, searching only under KEY when given and under every key otherwise, deletes any key whose list becomes empty, keeps the order of the other keys, and returns non-nil only when an entry was removed. The tracked `m.reaction` branch calls it with the key from the raw event (behaviour unchanged except that it returns t only when something changed: today it returns t whenever the key exists, even if the id is not listed; the helper returning nil in that case is a harmless tightening, since nothing changed). Alternative: duplicate the inline code in the untracked branch - rejected, two copies drift.

2. **Lookup in the untracked branch.** In the `(null target)` untracked branch, when `neoment-room-find-message` returns nil, look over the room's kept messages (`neoment-room-messages`, at most one non-state message) for one whose reactions list REDACTS, and call the helper on it without a key (the redaction event does not carry the key). If one is removed, the branch returns t and skips `neoment-events--revert-reply-edit` (a reaction id is never an edit id). Otherwise behaviour is as today. Alternative: index reactions by id - rejected, unneeded for one message.

3. **Reply refresh.** The trailing `neoment-events--refresh-reply` call is still made with REDACTS when no message matched; no quote is keyed by a reaction id, so it is a no-op. Keep it unchanged for simplicity.

4. **Redacted kept message.** A reaction listed on a kept message that is itself redacted is still removed; reactions are independent of the message's content.

## Risks / Trade-offs

- [A redaction id that equals both a reaction id and something else] → Event ids are unique; not a real risk.
- [Tracked branch return value changes from t to nil when the key exists but the id is absent] → That case changed nothing, so not re-rendering is correct; covered by `neoment-events-redactions`, which asserts that redacting a listed reaction returns non-nil, and by `neoment-events-redacts-unlisted-reaction`, which asserts that redacting a reaction not listed under its existing key returns nil.

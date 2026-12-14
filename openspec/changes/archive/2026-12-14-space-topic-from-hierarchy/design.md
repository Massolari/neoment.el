# Design

## Context

`neoment-space-render` computes the topic as `(and (neoment-has-room space-id) (neoment-room-topic space))`, so an unjoined space never has one. On `origin/main`, #152 (PR #205) added `neoment-space--display-name (room-id rooms)`, which finds the space's own hierarchy entry with `(seq-find (lambda (r) (equal (alist-get 'room_id r) room-id)) rooms)` and deliberately never falls back to another entry. This worktree branch was created before that merge, so the implementation starts by bringing in `origin/main`.

## Goals / Non-Goals

**Goals:**
- Show the hierarchy topic for unjoined spaces with the smallest change, reusing the #152 entry lookup.

**Non-Goals:**
- Changing the topic of a joined space, even when its local topic is empty (local state is authoritative).
- Using the topic of invites (`neoment-invited-room-topic`); an invited space is not a joined room, so it takes the hierarchy fallback like any unjoined space.
- Changing tree lines, which already show each entry's own `topic`.

## Decisions

1. **Extract the entry lookup.** Add `neoment-space--entry (room-id rooms)` returning the entry of ROOMS whose `room_id` is ROOM-ID, or nil, and make `neoment-space--display-name` use it. Alternative: duplicate the `seq-find` inline in the render function. Rejected because the issue asks for the same lookup, and one helper keeps the "only the space's own entry" rule in one place.
2. **Fallback condition is "not a joined room".** Keep `(neoment-has-room space-id)` as the switch: joined → `neoment-room-topic`; otherwise → `(alist-get 'topic (neoment-space--entry space-id rooms))`. Alternative: fall back whenever the local topic is empty. Rejected: it would override a joined space's intentionally cleared topic with possibly stale server data and widen the change beyond the issue.
3. **Reuse the existing blank-line filtering.** The hierarchy topic goes through the same `split-string`/non-blank filter as the local topic, so an empty or whitespace topic still yields `No topic`. A non-string `topic` value is ignored (guard with `stringp`), since `/hierarchy` JSON is untrusted.
4. **No `(car rooms)` fallback.** Unlike `neoment-space--tree` and `neoment-space--avatar-url`, the topic uses only the exact entry, matching the #152 name rule, so another room's topic never labels the space.

## Risks / Trade-offs

- [The hierarchy topic may be slightly stale vs. room state] → It is only used when no local state exists, and it is refreshed on every reload.
- [Branch predates #152] → Task 1.1 brings in `origin/main` before any code change.

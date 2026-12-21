# Design

## Context

See proposal.md for the problem. Current code paths (`neoment-moderation.el`):

- `neoment-moderation--invite-candidates` unions the members of every room in `(neoment-rooms)` with the keys of `neoment-client-display-names`, drops the target room's joined members, and sorts with `neoment-moderation--sort`.
- `neoment-moderation--sort` calls `neoment-display-name` (with the *target* room id) on both items of every comparison, i.e. O(n log n) lookups, each of which may call `neoment-client-fetch-display-name-function` for an unnamed user.
- `neoment-moderation--user-table` annotates with `neoment-display-name` too, so the completion UI can start more fetches.
- `neoment-moderation--member-candidates` (kick, ban, power level) and `neoment-moderation--read-banned` (unban) use the same sort and table.

`neoment-client.el` already has the pieces of a non-fetching lookup: `neoment--room-member-name` (joined, invited, preview room names) and the global table `neoment-client-display-names` (user -> (NAME . TS)). `neoment-has-display-name` combines them as a predicate; `neoment-room-info--named` already uses that predicate to avoid fetches.

Rooms carry `is-direct` and `joined-member-count` (from the sync summary); the `members` hash may be partial under lazy loading.

## Goals / Non-Goals

**Goals:**
- No call to `neoment-client-fetch-display-name-function` while building, sorting or annotating any moderation user prompt.
- Names come only from non-fetching hash lookups, and are never looked up inside the sort predicate or at annotation time: each candidate's display name is computed once.
- A candidate set for invite that stays small in accounts that sit in huge public rooms.

**Non-Goals:**
- Changing `neoment-display-name` itself: other callers (timeline rendering) rely on its background fetch.
- Changing `neoment-member-label` in confirmations and result messages: it names only the picked user, so it starts at most one fetch, which is the existing behavior.
- Server-side user directory search (`/user_directory/search`) as the invite source; possible follow-up.

## Decisions

### 1. A non-fetching lookup in `neoment-client.el`

Add `neoment-known-display-name (user-id &optional room-id)`: return `(neoment--room-member-name user-id room-id)`, else `(car (gethash user-id (neoment-client-display-names neoment--client)))`, else `user-id`. Nil-safe when `neoment--client` is nil. It never calls the fetch function. It sits next to `neoment-has-display-name` so the "known name" rule lives in one place.

Alternative: dynamically bind `neoment-client-fetch-display-name-function` to nil around the prompts. Rejected: it hides the intent, and the annotation function runs later inside `completing-read`, where a `let` binding around table construction no longer applies unless it wraps the whole read; an explicit function is clearer and testable.

### 2. Candidates carry their own name, computed once before sorting

Candidates become an alist `((ID . NAME) ...)` sorted by `(downcase NAME)`, then by id for ties. Replace `neoment-moderation--sort (room-id ids)` with a helper that takes `(ID . SOURCE-ROOM-ID)` pairs, computes the display name `NAME = (neoment-known-display-name ID SOURCE-ROOM-ID)` once per id, and sorts on the precomputed key (no lookups inside the predicate). Invite may also look up an id's room name in each further room it is found in while choosing its source room (decision 3); like every lookup here, these are non-fetching hash lookups. An empty name counts as no name and falls back to the next source, then to the id.

`neoment-moderation--user-table` takes this alist: completion candidates are the ids (`mapcar #'car`), and the annotation function reads the name from a hash built from the alist (no lookup at annotation time); it shows `"  NAME"` only when NAME differs from the id, as today. `neoment-moderation--read-from` passes the alist through.

- Member prompts (`--member-candidates`) and unban (`--read-banned`) use the target room as the source room for every id.
- Invite uses the room the id was found in (decision 3).

### 3. Bounded invite candidate set

Sources: every joined room other than the target that is a direct chat (`neoment-room-is-direct`) or has at most `neoment-moderation--invite-room-limit` (defconst, 50) joined members. Room size is `(max (or (neoment-room-joined-member-count room) 0) (hash-table-count (neoment-room-members room)))`, so a lazily loaded large room is not mistaken for a small one.

From those rooms take the joined members, excluding the user's own id and the target room's joined members. When an id is found in several rooms, its source room is the first one in which it has a room display name, else the first room it was found in.

The global profile-name cache is no longer a source of candidates, only a fallback for names: it grows with every profile ever fetched (17k+ in the report) and says nothing about whom the user knows.

Any typed id is still accepted (`require-match` stays nil for invite), and the existing id validation and "already in room" checks are unchanged.

Decisions taken without asking (per instructions):
- Limit 50 as a `defconst`, not a `defcustom`: it is an internal heuristic; promote to a defcustom later if users ask.
- No overall cap on the number of candidates: with non-fetching hash lookups and one display-name computation per id, even a few thousand candidates from many small rooms sort and complete instantly; the room-size filter is what removes the 17k case.
- Users known only from the global cache are dropped (behavior change, recorded in the spec delta).

Alternatives considered: a hard cap (e.g. first 500) — rejected as arbitrary about *which* users survive; "users the account has interacted with" (senders in loaded timelines) — rejected as more state for little gain; server user directory search — out of scope.

### 4. Tests

In `test/neoment-moderation-test.el`, bind `neoment-client-fetch-display-name-function` to a lambda that records calls (the test macro currently binds it to nil, which would hide the bug), then:
- `--invite-candidates` / `--read-user`: assert zero recorded calls, including calling the annotation function on every candidate.
- `--read-member` and `--read-banned` paths: same assertion with unnamed members.
- Large room (`joined-member-count` 51) members excluded; direct room members included regardless; target-room members and self excluded.
- Name taken from the source room (named in `Team`, not in `Dev`) for annotation and sort order.
- Update `neoment-moderation-read-user-candidates`: `@d:s` (global cache only) is no longer offered.
- Unit test for `neoment-known-display-name` order: room name, global name, id; never fetches.

## Risks / Trade-offs

- [A user the person wants to invite is only in a large room] → they type the id (accepted as before). The prompt is fast, which matters more than completeness.
- [`joined-member-count` missing for a room never synced with a summary] → the hash count is used; a room with a partial member list may be treated as small and contribute its loaded members, which is still bounded by what was loaded.
- [Unnamed candidates show as bare ids] → acceptable; names appear once they are known through normal timeline rendering.

## Migration Plan

None: no stored data changes. Revert the commit to roll back.

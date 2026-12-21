# Tasks

## 1. Non-fetching name lookup

- [x] 1.1 Add `neoment-known-display-name (user-id &optional room-id)` to `neoment-client.el` next to `neoment-has-display-name`: room member name, else global profile name, else the id; nil-safe without a client; never calls `neoment-client-fetch-display-name-function`. Verify with a new test in `test/neoment-moderation-test.el` (or the client test file) covering the three fallbacks and asserting a recording fetch function is never called.

## 2. Named candidates for moderation prompts

- [x] 2.1 Replace `neoment-moderation--sort` with a helper that takes `(ID . SOURCE-ROOM-ID)` pairs and returns `((ID . NAME) ...)` sorted by downcased name then id, computing each name once with `neoment-known-display-name`. Verify by a test that sorts unnamed and named ids as expected with zero fetch calls.
- [x] 2.2 Change `neoment-moderation--user-table` and `neoment-moderation--read-from` to take that alist: ids as candidates, annotation read from a precomputed hash (`"  NAME"` only when NAME differs from the id). Verify the existing `neoment-moderation-read-member-candidates` test still passes (annotation contains `Bob`).
- [x] 2.3 Port `neoment-moderation--member-candidates` and `neoment-moderation--read-banned` to the helper with the target room as source. Verify with tests binding a recording `neoment-client-fetch-display-name-function`: reading a member (kick prompt) and a banned user with unnamed ids, and calling the annotation on every candidate, records no call.

## 3. Bounded invite candidates

- [x] 3.1 Add `neoment-moderation--invite-room-limit` (defconst 50) and rewrite `neoment-moderation--invite-candidates`: joined members of other joined rooms that are direct or have size `max(joined-member-count, members hash count)` <= limit; exclude self and the target room's joined members; source room = first room naming the id, else first room found; global cache used only for names. Verify with tests: large room (count 51) members excluded, direct room members included, global-cache-only user excluded, name taken from the source room for annotation and order.
- [x] 3.2 Update `neoment-moderation-read-user-candidates` to the new set (`@d:s`, global cache only, no longer offered; typed ` @c:s ` still returned trimmed) and add a test that `neoment-moderation--read-user` plus every annotation records zero fetch calls. Verify with `make test`.

## 4. Integration checks

- [x] 4.1 Run `make test`, `make compile` and `make lint` and verify all pass with no new warnings.
- [x] 4.2 Run `openspec validate fix-invite-candidates-fetch --strict` and verify it passes.

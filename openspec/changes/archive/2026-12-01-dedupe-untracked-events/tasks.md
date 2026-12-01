# Tasks

Closes #37.

## 1. Bounded recent-id set for untracked rooms

- [x] 1.1 In `neoment-client.el`, add a `defconst` for the capacity (256) and a `neoment-room` slot holding the recent ids (hash table plus FIFO order, per design.md decision 1), with helpers to test membership, record an id (evicting the oldest at capacity) and clear the set. Verify with new ERT cases: a recorded id is found; after recording capacity + 1 ids the first one is gone and the count stays at capacity; clearing empties it.
- [x] 1.2 In `neoment-room-set-tracked`, clear the set on open, and on close seed it with the newest ids of `room-events` (by `origin_server_ts`, up to capacity) before clearing `room-events`. Verify with ERT: an id recorded while untracked is not found after `(neoment-room-set-tracked room t)`; the existing test `neoment-events-untracked-dropped-reaction-on-open` still passes; a message handled while tracked and re-delivered after close returns nil and is a notification candidate once; seeding keeps only the newest capacity ids.
- [x] 1.3 In `neoment-events-handle` (`neoment-events.el:809-812`), when the room is untracked, ignore an event whose id is in the set (return nil) and otherwise record it; keep the `room-events` path for tracked rooms unchanged. Verify with a new ERT case using `neoment-events-test-untracked`: the reaction `$r` to `$last` delivered twice is listed once and the second `neoment-events-handle-multiple` returns nil; and a case where an untracked room handles `$e`, is opened, and history delivering `$e` is processed (spec "Opening a buffer does not ignore history").

## 2. Idempotent reactions

- [x] 2.1 In the `m.reaction` branch of `neoment-events-handle`, skip adding the entry and return nil when an entry with the same event id is already under that key. Verify with an ERT case: track the room, apply reaction `$r` to `$last`, close the buffer (`neoment-room-set-tracked room nil`), deliver `$r` again; `reactions` of `$last` lists `$r` once and the call returns nil. Existing reaction tests (two users react, reaction before target, redacting a reaction) still pass.

## 3. Checks

- [x] 3.1 Run `make compile`, `make lint` and `make test`. Verify there are no new warnings and all tests pass.

## Workflow follow-up

- Reference "Closes #37" in the PR description.
- Archive the change and sync the `matrix-events` spec after merge.

# Tasks

## 1. Membership text ignores non-string display names

- [x] 1.1 In `neoment-events.el`, bind `name` and `prev-name` in `neoment-events-member-message` through `neoment-events--string` (Decision 1); leave the rest of the `pcase` unchanged. Update the docstring to say a non-string `displayname` counts as absent. Verify `neoment-events-membership-table` still passes (`make test`).
- [x] 1.2 Add an ERT test `neoment-events-membership-non-string-displayname` to `test/neoment-events-test.el`, in the style of `neoment-events-membership-table` (store the name with `neoment-events--store-member-name`, then build the text), covering the matrix-events delta scenarios: prev `Bob` → `5` reads `Membership: @t:s removed their display name` and the room name of the target is cleared; prev `5` → `T` reads `Membership: T changed display name to T`; prev `5` → `t` (JSON true) with the same avatar gives no message; prev `(("a"))`/vector → none gives no message; and none of these signal. Also feed one such join through `neoment-events-handle` on a room and assert a membership message is added and no error is signaled. Verify with `make test`.

## 2. Invited-room members

- [x] 2.1 In the `m.room.member` branch of `neoment-events-handle-invited`, store `(or (neoment-events--string (alist-get 'displayname content)) id)` and skip the update when `state_key` is not a string, still returning t (Decision 2). Verify `neoment-events-invited-room-member-names` still passes.
- [x] 2.2 Add an ERT test `neoment-events-invited-member-non-string-displayname` to `test/neoment-events-test.el`: an invite `!i:s` with `join` members `@bob:s` (`displayname` `5`) and `@carol:s` (`Carol`) has `neoment-room-display-name` `"@bob:s, Carol"` without error, and `neoment-display-name "@bob:s" "!i:s"` is a string (not `5`); a `join` with `state_key` `5` adds no member and `(neoment-json-encode (neoment-storage-cache-json))` signals no error. Verify with `make test`.

## 3. Stale names in the saved cache

- [x] 3.1 In `neoment-storage.el`, make `neoment-storage--invited-room-from-json` map each member to `(id . (if (stringp name) name id))` (Decision 3). Verify with the test in 3.2.
- [x] 3.2 Add ERT tests next to `neoment-storage-cache-invited-alias-round-trip` in `test/neoment-events-test.el`: (a) `neoment-storage-load-cache-json` with `invited_rooms` holding `!i:s` (no name/alias, members `((@bob:s . 5) (@carol:s . "Carol"))`) gives `neoment-room-display-name "!i:s"` = `"@bob:s, Carol"` with no error; (b) an invited member `@bob:s` named `Bob I` survives `neoment-events-test-cache-round-trip` with display name `Bob I` in `!i:s`. Verify with `make test`.

## 4. Integration checks

- [x] 4.1 Run `make compile`, `make lint` and `make test` and verify all three pass with no new warnings.

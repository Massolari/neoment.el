# Tasks

Run the checks with `make test`, `make compile` (warnings are errors) and `make lint` (checkdoc and package-lint).

## 1. Address state

- [x] 1.1 In `neoment-client.el`, add the `neoment-room` slots `canonical-alias` (nil = unknown, else `(:alias STR-OR-NIL :alt LIST)`), `local-aliases` (default `:unknown`, else a sorted list) and `directory-visibility` (nil = unknown), and `neoment-canonical-alias-from-content` (trimmed, blank entries dropped). Make `neoment-events--aliases` derive from it. Test parsing (main + alt, alt only, blank entries, non-string values) in `test/neoment-events-test.el`. Verify with `make test`.
- [x] 1.2 In `neoment-events.el`, have `neoment-events--handle-canonical-alias` set `canonical-alias` together with `aliases` (not for history) through one setter reused by the fetch. Test `Main and alternative addresses`, `Alternatives without a main address` and `History page`; existing canonical alias tests must still pass. Verify with `make test`.
- [x] 1.3 Add `canonical-alias` to `neoment-rooms--state-snapshot` in `neoment-rooms.el`; test that a state refresh changing only the alternatives reports `State updated`. Verify with `make test`.
- [x] 1.4 In `neoment-storage.el`, save `canonical_alias` (`{alias|null, alt_aliases:[...]}` or `null`) and load it back; a missing key loads unknown; `local-aliases` and `directory-visibility` are not saved. Test `Published addresses survive a restart`, `Cache from an older version`, `Directory visibility not cached` in `test/neoment-sync-test.el` next to the history visibility cache tests. Verify with `make test` and `make compile`.

## 2. API and fetches

- [x] 2.1 In `neoment-http.el`, add `neoment-api-room-aliases`, `neoment-api-create-alias`, `neoment-api-delete-alias` and `neoment-api-room-visibility` (paths encoded with `neoment-api-encode`). Test method, path and body with the request stub used by the `neoment-api-set-room-visibility` test. Verify with `make test`.
- [x] 2.2 In `neoment-moderation.el`, add `neoment-moderation-fetch-local-addresses`, `neoment-moderation-fetch-canonical-alias` (404 → no main, no alternatives; no timeline message) and `neoment-moderation-fetch-directory-visibility`, each dropping an answer when its slot changed in flight (`eq`), leaving the slot on errors, re-rendering the info buffer when it records something, and calling an optional callback. Test `Fetched local addresses`, `Room without canonical alias event`, `Room in the directory`, an error leaving each slot unchanged, and a live canonical alias event winning over an in-flight fetch, in `test/neoment-moderation-test.el`. Verify with `make test`.

## 3. Local addresses

- [x] 3.1 Extract the localpart reader from `neoment-create--read-alias` into a shared function taking the prompt (keep `Address: #` for room creation; `test/neoment-create-test.el` must still pass). Verify with `make test`.
- [x] 3.2 Write `neoment-moderation-add-address (room-id)`: joined check, `New address: #`, `PUT` with `{"room_id"}`, `409` → `<alias> is already taken`, other errors via `neoment-moderation--report-error` (`add the address <alias>`), success updates `local-aliases`, refreshes and shows `Added <alias>`. Test `Add an address` (exact path and JSON), `Leading hash`, `Invalid localpart`, `Address taken`, and add the command to the `neoment-moderation-needs-joined-room` list. Verify with `make test`.
- [x] 3.3 After a successful add, when `neoment-room-can-send-state-p` allows `m.room.canonical_alias`, `neoment-moderation--prompt-later` the `Make <alias> the main address of <room>? ` / `Publish <alias> as an alternative address of <room>? ` question; yes runs the publishing flow of 4.1 for that address. Test `First address becomes main` and `No permission to publish`. Verify with `make test`.
- [x] 3.4 Write `neoment-moderation-remove-address (room-id &optional alias)`: without ALIAS read a local address with `completing-read` (fetch first when `:unknown`, prompt from the command loop; `<room> has no local addresses`); confirm; `DELETE`; success updates `local-aliases`, refreshes, shows `Removed <alias>`, then fetches the canonical alias and resends it without the alias when still listed and allowed. Test `Remove the address at point`, `Declined`, `Someone else's address`, `Removed main address`. Verify with `make test`.

## 4. Published addresses

- [x] 4.1 Write the shared publishing flow: joined check, `neoment-moderation--state-check` on `m.room.canonical_alias` / `change the published addresses`, fetch canonical alias + local addresses (counter; canonical failure other than 404 → `Failed to fetch the addresses of <room>: <error>`), `neoment-moderation--prompt-later`, then a function returning the new plist or nil; content built afresh (`alias` only when set, `alt_aliases` as a vector without duplicates or the main address); success sets the slots, marks the room changed, refreshes the info buffer, shows `Changed the published addresses of <room>`; errors via `report-error`. Test `Regular member`, `Stale published addresses`, `Address of another room`. Verify with `make test`.
- [x] 4.2 Write `neoment-moderation-set-main-address (room-id &optional alias)`: `completing-read` `Main address of <room>: ` over local ∪ published (+ `No main address` when set), require-match nil, default the current main, `Not a room address: <x>` validation, unchanged message; ALIAS skips the prompt. Test `Choose the main address`, `Typed address`, `Not an address`, `Alternative made main` (exact JSON), `Clear the main address` (exact JSON), unchanged. Verify with `make test`.
- [x] 4.3 Write `neoment-moderation-set-alt-addresses (room-id)`: `completing-read-multiple` `Alternative addresses of <room>: ` with the current alternatives as initial input, answers trimmed and validated, empty answer clears, unchanged compared as sets. Test `Add an alternative` (exact JSON) and `Unchanged alternatives`. Verify with `make test`.
- [x] 4.4 Write `neoment-moderation-publish-address` and `neoment-moderation-unpublish-address (room-id alias)` on the shared flow without a prompt. Test `Unpublish the main address` (exact JSON) and publishing a local address as an alternative. Verify with `make test`.

## 5. Room directory

- [x] 5.1 Write `neoment-moderation-toggle-directory (room-id)`: joined check, fetch the visibility (failure → `Failed to fetch the directory visibility of <room>: <error>`), `neoment-moderation--prompt-later` the publish / `is not public ... anyway?` / remove question, `neoment-api-set-room-visibility`, success updates `directory-visibility`, refreshes and messages; errors via `report-error` with the publish or remove action. Make `neoment-moderation--offer-publish` record `"public"` on success. Test `Publish a room`, `Remove a room`, `Invite-only room`, `Server refuses`, `Published state recorded`. Update the Commentary of `neoment-moderation.el`. Verify with `make test`.

## 6. Room info buffer

- [x] 6.1 In `neoment-room-info.el`, render the Links section of joined rooms (`Main address:`, `Alternative addresses:`, `Local addresses: [A] add`, `Room directory: ... [V] toggle`, hint line) with `neoment-address` text properties on address lines; invites keep `Aliases:`. Update whole-buffer expectations in `test/neoment-space-info-test.el` and add `Room with addresses`, `Room without addresses`, `Aliases` (invite), `Hint shown`. Verify with `make test`.
- [x] 6.2 In `neoment-room-info-open`, fetch local addresses and directory visibility always and the canonical alias when unknown, re-rendering on arrival. Test `Directory visibility on open` and `Known published addresses`. Verify with `make test`.
- [x] 6.3 Add `neoment-room-info-add-address` (`A`), `-set-main-address` (`m`), `-set-alt-addresses` (`p`), `-toggle-directory` (`V`), `neoment-room-info-address-actions` with `neoment-room-info--address-actions`, and make `RET` and `D` dispatch on an address line (remove a local address, else unpublish) while keeping their member / avatar behaviour elsewhere. Test `Add from the info buffer`, `Unpublish another server's address`, `Main address line`, `Local address not published`, `Copy the address`, `Remove the avatar from a non-address line`, and that `Not a member line` still holds. Verify with `make test`.
- [x] 6.4 Add the new keys (`A`, `m`, `p`, `V`, and the address behaviour of `RET`/`D`) to the room information key table and Links description in `README.md`, so `neoment-finishing-test` finds the symbols. Verify with `make test`.

## 7. Room menu

- [x] 7.1 In `neoment-room.el`, add the wrappers `neoment-room-add-address`, `neoment-room-remove-address`, `neoment-room-set-main-address`, `neoment-room-set-alt-addresses`, `neoment-room-toggle-directory` (each calling `neoment-room--ensure-room-buffer`), `neoment-room--may-set-addresses-p`, the `neoment-room-address-menu` prefix (`a`, `D`, `m`, `p`, `v`; `m`/`p` inapt without the level) and `("#" "Addresses" neoment-room-address-menu)` in *Room settings*. Test in `test/neoment-actions-test.el`: `M #` opens the menu, its keys map to the wrappers, `Regular member's addresses menu`, and `neoment-room-menu-covers-room-keys` still passes. Update the `M` row of `README.md`. Verify with `make test`.

## 8. Final checks

- [x] 8.1 Run `make test`, `make compile` and `make lint` with no failures or warnings, and `openspec validate manage-room-addresses --strict`.

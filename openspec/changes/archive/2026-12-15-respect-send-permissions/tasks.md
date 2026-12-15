# Tasks

## 1. Power levels model and permission rule

- [x] 1.1 Add `power-levels` (nil = unknown) and `creators` slots to `neoment-room` in `neoment-client.el`; verify `make compile` passes
- [x] 1.2 Add a normalizer from `m.room.power_levels` content to the plist `(:users :users-default :events :events-default)`. String keys, integer or integer-string levels, other values dropped, empty content gives a known plist. Verify with ERT tests in `test/neoment-events-test.el` for integer, string and malformed levels and for empty content
- [x] 1.3 Add a creators extractor for `m.room.create` (sender + `additional_creators` when `room_version` is an integer string ≥ 12, else nil); verify with ERT tests for versions `"12"`, `"10"` and a non-numeric version
- [x] 1.4 Implement `neoment-room-can-send-p (room event-type)` following the "Send permission rule" requirement; verify with one ERT test per scenario of that requirement (below events_default, event-specific level, users_default, unknown, empty, string level, v12 creator)

## 2. Applying state events

- [x] 2.1 Handle `m.room.power_levels` and `m.room.create` in `neoment-events-handle`. Skip them when `is-history`, add no state message, and return non-nil when the slot changed. Verify with ERT tests for: sync state block, timeline event, history page not replacing current levels, and no timeline message added
- [x] 2.2 Add `neoment-room--fetch-power-levels` in `neoment-room.el` and call it from `neoment-room-open` only when `power-levels` is nil. It GETs both state endpoints; on `404` it stores the empty plist; other errors are silent; it fills the slot only while it is still nil, then calls `neoment-room-refresh`. Verify with ERT tests that stub `neoment-api-request` for success, 404, other error, and no request when the levels are known

## 3. Cache persistence

- [x] 3.1 Save `power_levels` (object, `{}` for empty maps, `null` when unknown) and `creators` in `neoment-storage--room-to-json`, and restore them in `neoment-storage--room-from-json` (a missing key or `null` gives unknown). Verify with ERT round-trip tests: `{events_default: 50}` survives, empty-but-known stays known, and an older cache without the key loads as unknown

## 4. Read-only notice in room buffers

- [x] 4.1 Render an empty line plus `You do not have permission to post to this room` (comment face, `neoment-decoration`, column 0) between the tombstone block and the typing line when `m.room.message` is not allowed and the room is not tombstoned. Verify with ERT render tests in `test/neoment-room-test.el` for each "Read-only notice" scenario (read-only, with typing, permission granted after re-render, tombstoned, allowed)

## 5. Refusing actions

- [x] 5.1 Add `neoment-room--ensure-can-post` and guard `neoment-room-compose`, `neoment-room-reply`, `neoment-room-edit` and the start-thread branch of `neoment-room-open-thread`. Verify with ERT tests in `test/neoment-actions-test.el` that no compose buffer opens and the error is shown in a read-only room, that `t` on a thread root still opens the thread buffer, and that compose opens in an allowed room
- [x] 5.2 Guard `neoment-room-upload` and `neoment-room-upload-clipboard-image` before any prompt or clipboard read; verify with ERT tests in `test/neoment-media-test.el` that `read-file-name` and the upload are never called in a read-only room
- [x] 5.3 In `neoment-compose-send-and-close`, refuse to send in a read-only room, show the error and keep the buffer and its text; verify with an ERT test in `test/neoment-compose-test.el` for the "Permission lost while composing" scenario
- [x] 5.4 In `neoment-room-react`, after choosing redact or send, refuse to send a new `m.reaction` when it is not allowed (`You do not have permission to react in this room`) but still redact the user's existing reaction; verify with ERT tests for both scenarios
- [x] 5.5 Filter `neoment-room-forward` candidates with `neoment-room-can-send-p … "m.room.message"`; verify with an ERT test that a read-only room is not offered to `neoment-rooms-pick`
- [x] 5.6 Add a short note to the "Room and thread buffers" section of `README.md` saying that rooms where the user cannot post show a notice and refuse compose/upload/react; verify the README renders and the wording matches the spec messages

## 6. Review follow-ups

- [x] 6.1 Track a `creators-known` flag (set by a current `m.room.create` from sync, state refresh or fetch; saved as `creators_known`, unknown for older caches) and fetch `m.room.create` on open whenever creators are unknown, independently of power levels; verify with ERT tests for levels known but creators unknown, an older room version marking them known, errors, a sync racing the fetch, the cache round-trip and an older cache
- [x] 6.2 Refuse removing an own reaction without `m.room.redaction` permission (`You do not have permission to remove reactions in this room`); verify with an ERT test
- [x] 6.3 Word the redacted power-levels rule as "replaced by its remaining content"; verify with an ERT test where a redacted event keeps `events_default`
- [x] 6.4 Make `a` and `A` refuse before prompting when `m.reaction` is not allowed and the message has no reaction of the user; verify with ERT tests for both cases
- [x] 6.5 Apply `m.room.power_levels` and `m.room.create` in the room list's state refresh and include them in its snapshot; verify with an ERT test that the room buffer refreshes
- [x] 6.6 Trim string power levels before parsing; verify with an ERT test
- [x] 6.7 Add ERT tests for the thread buffer notice, `RET` in a thread buffer of a read-only room, reopening an existing buffer with unknown levels, and a timeline power-levels change through `neoment-sync--process-joined`

## 7. Integration check

- [x] 7.1 Run `make compile lint test` and verify all pass; run `openspec validate respect-send-permissions --strict` and verify it passes

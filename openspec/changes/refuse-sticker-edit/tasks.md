# Tasks

## 1. Mark sticker messages

- [x] 1.1 Add an `is-sticker` slot to `neoment-message` in `neoment-client.el`, next to `is-state`, and verify the files still byte-compile (`make compile`)
- [x] 1.2 In `neoment-events-event-to-message` (`neoment-events.el`), set `:is-sticker` to `t` when the event type is `m.sticker`; add tests in `test/neoment-events-test.el` that an `m.sticker` event gives a message with `neoment-message-is-sticker` set and an `m.image` message does not
- [x] 1.3 Add a test in `test/neoment-events-test.el` that a sticker followed by a same-sender `m.room.message` edit of it is still marked as a sticker
- [x] 1.4 Save the slot as `is_sticker` in `neoment-storage--message-to-json` (`neoment-storage--bool`) and read it in `neoment-storage--message-from-json` (`neoment-storage--parse-bool`); add tests next to the existing `neoment-storage--message-to-json` tests in `test/neoment-events-test.el` for a sticker round trip and for cached data without `is_sticker` loading as not a sticker

## 2. Refuse editing stickers

- [x] 2.1 In `neoment-room-edit` (`neoment-room.el`), add a `cond` branch after the own-message check that shows `Stickers cannot be edited` with `neoment-notify--error` when `neoment-message-is-sticker` is set, and opens nothing
- [x] 2.2 Add tests in `test/neoment-actions-test.el`, modelled on `neoment-actions-edit-location`: `e` on the user's own `m.sticker` event opens no compose buffer and shows `Stickers cannot be edited`; `e` on another user's sticker shows `You can only edit your own messages`; the existing image edit tests still pass

## 3. Integration

- [x] 3.1 Run `make test` and `make lint` and verify both pass

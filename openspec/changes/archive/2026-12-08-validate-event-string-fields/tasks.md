# Tasks

All checks reuse the existing `neoment-events--string` (`neoment-events.el`, next to `neoment-events--non-empty-string`). No new helper is added, and values loaded from the cache are not cleaned.

## 1. Message body and attachment filename

- [x] 1.1 In `neoment-events-event-to-message`, wrap `(alist-get 'body source)` in `neoment-events--string`, so a non-string body gives nil content. Add a test to `test/neoment-events-test.el` that fills a reply quote from a fetched event (see `neoment-events-test-reply-fetch` / `neoment-events-test-capture-api`) whose `body` is `5`, an object and an array. It checks that the quote's content is nil and that rendering the room signals no error. Verify with `make test`.
- [x] 1.2 In `neoment-events--attachment`, wrap `(alist-get 'filename content)` in `neoment-events--string`. Add a test: an `m.file` with url `mxc://s/f` and `filename` `5`, `t` and a vector gets an attachment whose `:mxc-url` is `mxc://s/f` and whose `:filename` is nil, and rendering the room and the room list signals no error. Verify with `make test`.

## 2. Joined room topic, avatar and tombstone

- [x] 2.1 In the `m.room.topic` branch of `neoment-events-handle`, use `(or (neoment-events--string (alist-get 'topic content)) "")`. Add a test: a room with topic `Old` that receives a topic of `5`, an object or an array has topic `""` and the state message `<sender> removed the room topic`, and rendering room info signals no error. Verify with `make test`.
- [x] 2.2 In the `m.room.avatar` branch of `neoment-events-handle`, wrap `(alist-get 'url content)` in `neoment-events--string`. Add a test: a room with avatar `mxc://s/a` that receives a url of `5` or an object has no avatar url and the state message `<sender> removed the room avatar`, and saving the session signals no error. Verify with `make test`.
- [x] 2.3 In the `m.room.tombstone` branch of `neoment-events-handle`, use `(or (neoment-events--string (alist-get 'body content)) "This room has been upgraded")`. Add a test: a room that receives a tombstone with `body` `5` and no `replacement_room` stores the body `This room has been upgraded`, and rendering the room signals no error. Verify with `make test`.

## 3. Invited room fields

- [x] 3.1 In `neoment-events-handle-invited`, use `(or (neoment-events--string (alist-get 'topic content)) "")` for `m.room.topic` and wrap the `m.room.avatar` `url` in `neoment-events--string`. Add a test: an invite with a topic of `5` or an array has topic `""`, and an invite with an avatar url of `5` or an object has no avatar url. Rendering room info for the invite and saving the session signal no error. Verify with `make test`.
- [x] 3.2 Leave the code for the invited `m.room.name` and `m.room.canonical_alias` as it is: `neoment-events--non-empty-string` and `neoment-events--aliases` already reject non-strings. Add a regression test: an invite with `name` `5`, `alias` an object, and a `join` member `@bob:s` named `Bob` keeps its room id as its name (the non-string name counts as absent), has no alias, its display name, taken from its members, is `Bob`, and rendering the room list signals no error. Verify with `make test`.

## 4. Integration

- [x] 4.1 Run `make all` (compile, lint, test). Verify that it passes with no new warnings.

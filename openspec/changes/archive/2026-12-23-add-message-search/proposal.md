# Proposal

## Why

The only way to find an old message today is to page history back with `P` and use `isearch`, which sees loaded messages only (issue #308). Matrix homeservers can search the whole history the user may read, without loading it.

## What Changes

- New command `neoment-search`: reads a term and asks the homeserver for matching messages, in the current room when run in a room or thread buffer, and in all joined rooms elsewhere or with `C-u`.
- It is bound to `/` in room and thread buffers and listed there in the room command menu; it is also `g` "Search messages" in the Rooms column of `neoment-menu`, and the `search` subcommand of `neoment-command`.
- New results buffer, one per scope, usable entirely from the keyboard: `RET` jumps to the message, `n`/`p` move between results, `s` searches again, `a` switches between the room and all rooms, `o` switches between newest first and most relevant first, `+` loads more, `g` runs the search again, `V` shows the event.
- Jumping opens the room and reuses the existing jump of pinned messages: a thread reply opens in its thread, and history is loaded after one question when the message is not loaded.
- New options `neoment-search-order` (default `recent`) and `neoment-search-page-size` (default 20).

## Capabilities

### New Capabilities
- `message-search`: searching messages on the homeserver, the results buffer, its paging and errors, and jumping to a result.

### Modified Capabilities
None. The existing requirement that the room command menu lists every room key already covers `/` there.

## Impact

- New `neoment-search.el` and `test/neoment-search-test.el`.
- `neoment-http.el`: `neoment-api-search` for `POST /_matrix/client/v3/search`.
- `neoment-room.el`: the `/` key and menu entry, the pinned-message jump functions take the name to use in messages, and the event JSON display becomes callable for an event that is not in a room buffer.
- `neoment.el`: menu entry, subcommand and the buffers `neoment-quit` kills. `neoment-faces.el`: one face.
- README.
- Out of scope: loading the context around an event (#321), encrypted messages, local search of the loaded timeline, result groupings, and searching for rooms or users.

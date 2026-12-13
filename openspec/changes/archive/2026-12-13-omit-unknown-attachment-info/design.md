# Design

## Context

Attachment info goes through two layers:

1. **Reading the event**: `neoment-events--attachment` (`neoment-events.el`) turns `content.info` into an attachment plist. Commit ab0f88f added `:size` to the `image` branch, so the bug described in issue #132 no longer happens at this layer. A sticker builds an image attachment through the same function. `test/neoment-actions-test.el` already checks an image forward with `size 10`, but no test in `test/neoment-events-test.el` checks an image's `:size`. The `matrix-events` spec doesn't mention it either.
2. **Sending again**: `neoment-room--compose-attachment` (`neoment-room.el`) keeps only valid values (`natnump` size, string mimetype). `neoment-compose--attachment-info` (`neoment-compose.el`) then builds `info` as `((mimetype . ,(or m :null)) (size . ,(or s :null)) ...)`. It always writes both keys and uses `:null` when a value is missing. `neoment-compose-message-content` always adds `(info . ...)`.

`neoment-json-encode` writes `:null` as JSON `null` and a nil alist as `{}`.

## Goals / Non-Goals

**Goals:**
- Never send `"size":null` or `"mimetype":null` in `info`.
- Never send an empty `info` object. Leave the key out instead.
- Pin image and sticker size handling in tests and specs.

**Non-Goals:**
- Changing how the timeline shows sizes. Images show no size today.
- Validating `w`, `h` and `duration` again in compose. `neoment-room--compose-attachment` and the upload path already provide clean values.
- Migrating stored messages. Their values are checked again each time they are sent.

## Decisions

- **Omit, don't null.** In the Matrix spec, `info.size` is an integer and `info.mimetype` a string, both optional. Leaving a key out is how the protocol says "unknown". *Alternative:* keep `null`, as the specs required until now. Rejected because it is invalid JSON for these fields and is the symptom the issue reports.
- **Validate in `neoment-compose--attachment-info`.** This function adds `mimetype` only when it is a string and `size` only when `natnump`. Compose is the last step before the wire. Checking there protects every caller (upload, edit, forward, and tests that pass plists directly), not only callers that go through `neoment-room--compose-attachment`. The check is cheap and has the same meaning as the existing validators. *Alternative:* rely on upstream validation alone. Rejected because `neoment-compose-message-content` is a public function that can receive any plist.
- **Leave out an empty `info`.** If `neoment-compose--attachment-info` returns nil, `neoment-compose-message-content` doesn't add the `info` pair, because nil would be written as `{}`. This matches how `filename` and `thumbnail_info` are already handled. *Alternative:* send `"info":{}`. That is valid, but it is noise, and the existing tests in this area already assert no `{}` in the JSON.
- **No change to `neoment-events.el`.** Image `:size` is already kept. Only tests and specs are added. The `neoment-events--attachment` docstring already says size is kept when valid.

## Risks / Trade-offs

- [Another client may expect `info.size` to be present] → The Matrix spec makes it optional, and clients must handle a missing key. A missing key is safer than a `null` that a client could read as a number.
- [Existing tests assert `(mimetype . :null) (size . :null)`] → They are updated as part of the tasks. The test list is in tasks.md.

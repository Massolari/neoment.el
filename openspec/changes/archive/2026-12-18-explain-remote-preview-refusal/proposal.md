# Proposal

## Why

Rooms in the directory and in spaces are marked Preview when their room summary says `world_readable` true. But a homeserver serves `/messages` of a room the user is not in only when it already holds that room, that is when one of its users is or was in it. Synapse otherwise answers 403 `M_FORBIDDEN` ("room previews are disabled"), and Matrix has no preview over federation. So on a small homeserver almost every room hosted elsewhere is marked Preview and then answers `This room can't be previewed; join it to read messages`, which does not say why.

## What Changes

- When `/messages` refuses the preview of a room whose summary has `world_readable` true (403, `M_FORBIDDEN`, 404 or `M_NOT_FOUND`), the question becomes `Your homeserver isn't in this room yet, so it can't be previewed; join it to read messages`. The choices are unchanged.
- A summary with `world_readable` false, or one that is unavailable or lacks `world_readable`, keeps `This room can't be previewed; join it to read messages`.
- `neoment-preview-offer-join` takes an optional QUESTION argument; its directory and space callers are unchanged.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `room-preview`: "Rooms that cannot be previewed" asks a different question when `/messages` refuses than when the room is not world readable.

## Impact

- Code: `neoment-preview.el` (`neoment-preview-offer-join`, `neoment-preview--fetch-messages`).
- Tests: `test/neoment-preview-test.el`, the forbidden and not-found cases expect the new question.
- No API, storage, or server changes. Previews of rooms the homeserver does not hold still cannot work; only the message changes.

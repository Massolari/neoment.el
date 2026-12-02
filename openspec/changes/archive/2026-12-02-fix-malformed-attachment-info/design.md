# Design

## Context

`neoment-events--attachment` (neoment-events.el) builds the attachment plist for every msgtype with media. It binds `info` with `(alist-get 'info content)` and then calls `(alist-get 'mimetype info)`, `(alist-get 'w info)`, and so on. When `info` is an atom that is not nil (`"x"`, `5`, `t`), `alist-get` signals `wrong-type-argument`. That error goes up through `neoment-sync-process` into the `condition-case` in `neoment-sync--handle`, which fails the whole batch. Values that are not numbers go through unchanged: `:width`/`:height` reach `neoment-media-image-size`, where `min` signals before `create-image`'s `ignore-errors` comes into play.

Some of this is already in place:
- `neoment-events--get` (wrapping `neoment-json-get`) follows a path and gives nil at any step that is not a list. JSON arrays parse as lists, and `assq` skips elements of an array that are not conses. So reading `info.w` through the helper is already safe for every JSON shape.
- `neoment-events--thumbnail` already applies the per-field type rule we want: `natnump` plus `> 0` for `w`/`h`, and `stringp` for `mimetype`.
- `neoment-room-format-bytes` and `neoment-room-format-duration` already show values that are not numbers as placeholders, so their output does not change.

The same function serves stickers (type `image`), edits (`m.new_content`) and fetched replacements, so fixing it once covers all of them.

## Goals / Non-Goals

**Goals:**
- Attachment parsing never signals, whatever the shape of `info`.
- Every `info` field on the attachment plist is either well-typed or nil.
- `neoment-media-image-size` cannot signal on bad dimensions, whatever their source.

**Non-Goals:**
- Validating fields at the content level, such as `filename` and `body` (see the note in the final report and Risks).
- Changing thumbnail or location handling, which is already defensive.
- Catching errors per event in the sync loop. This change removes the cause, not the blast radius.

## Decisions

1. **Read every `info` field through `neoment-events--get content 'info <field>`** instead of binding `info` first. This matches how `neoment-events--thumbnail` reads `thumbnail_url` and uses the PR #78 helper, as the issue asks. The other option, guarding with `(and (consp info) ...)` once, would still leave each field unchecked, so we would need the field checks anyway.

2. **Add small field validators in neoment-events.el**, for example `neoment-events--positive-int` (`natnump` and `> 0`) and `neoment-events--natnum` (`natnump`), plus `stringp` for the mimetype. Use them in `--attachment`, and refactor `--thumbnail` to use the positive-int validator so the two cannot drift apart. Rules:
   - `w`/`h`: positive integers, identical to the existing `thumbnail_info` rule and the Matrix spec (integer pixels). 0 is unusable as a maximum size.
   - `size`/`duration`: non-negative integers. 0 is a legitimate empty file or zero-length clip, and the formatters already handle it.
   - `mimetype`: string.
   Floats are rejected for every field. The Matrix spec says integers, and this matches the thumbnail behavior already specified (`1.5` is dropped). The other option, `numberp`, would let `1.5` through for the image while it is rejected for the thumbnail, which is inconsistent.

3. **Make `neoment-media-image-size` defensive too.** Treat `image-width`/`image-height` as known only when `(and (numberp x) (> x 0))`. Parsing alone is not enough: the attachment plist is persisted (`neoment-storage--message-to-json` saves it and the matching load restores it). A session saved before this fix can therefore still hold a message with `:width "10"` or `:height :false` (`neoment-json-decode` turns JSON `null` into nil, but `false` stays `:false`), and those values reach the sizing code with no new parsing. The cost is two checks. `numberp` with `(>= x 1)` rather than `natnump` here, because the function's job is only to avoid signaling, and a float of at least 1 is a usable cap. A positive float below 1 would truncate to a 0-pixel cap, so it is ignored like any other unusable value.

## Risks / Trade-offs

- [A sender sends float dimensions such as `640.0`, which some clients may do] → They are dropped and the image falls back to the window limits. It still renders, just possibly larger than its real size. This matches the thumbnail behavior already in place.
- [Other content-level fields have the same class of bug, for example a `filename` that is not a string reaching `concat` in neoment-rooms.el] → Out of scope here. Reported separately so it can get its own issue.
- [Forwarding passed malformed `mimetype`/`size` on before] → It now sends `:null` for them, which is better behavior. Messages saved before this fix are guarded at forward time (see Migration Plan).

## Migration Plan

No data migration. Attachments saved in the session file before this fix may still hold malformed values. They are not rewritten. Instead they are made harmless where they are read:
- the defensive check in `neoment-media-image-size` (Decision 3) handles stale dimensions;
- the bubble formatters already handle sizes and durations that are not numbers;
- forwarding (`neoment-room-forward`) passes on the saved `:mimetype` only when it is a string and `:size` only when it is a non-negative integer, and `neoment-compose-msgtype` treats a mimetype that is not a string as unknown (`m.file`), so forwarding a message saved with, say, `:mimetype 3` neither signals nor sends the bad value.

Rolling back means reverting the commit.

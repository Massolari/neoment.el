# Design

## Context

`neoment-rooms-refresh` saves `neoment-rooms--line-key` (`(room ID)` or `(section NAME)`) before erasing the buffer, then calls `neoment-rooms--goto-key`, which scans the `neoment-room` text property from `point-min` and stops at the first match. An open room has a line in Buffers and, under an unfolded space, a line in Spaces (space children are rendered by `neoment-rooms--space-lines` regardless of whether the room is open), so the Buffers line always wins. The refresh already computes the section of point with `neoment-rooms--section-at` (added in #239) to decide `was-in-buffers`.

## Goals / Non-Goals

**Goals:**
- Point on a room line stays in the same section across a refresh when the room is still shown there.
- Keep the change local to the refresh / lookup code.

**Non-Goals:**
- Telling apart several copies of a room inside the same section (for example a room that is a child of two unfolded spaces, or of a space and a nested sub-space). The first copy in the section is used, as before within one section.
- Changing the "Point stays when a room leaves Buffers" behavior.

## Decisions

- **Save the section next to the key, not inside it.** Before erasing, store `(neoment-rooms--section-at (point))` for room keys. `neoment-rooms--line-key` keeps its current shape, so other callers and tests that compare keys are untouched. Alternative: make the key `(room ID SECTION)`; rejected because it changes the key format for little gain.
- **Give `neoment-rooms--goto-key` an optional SECTION argument.** When given, it walks all matches of the key and moves to the first one whose `neoment-rooms--section-at` equals SECTION; if none matches, it moves to the first match (today's behavior). Section header keys ignore SECTION, since headers are unique. Alternative: do the section filtering inside `neoment-rooms-refresh`; rejected because the scan loop lives in `goto-key` and splitting it would duplicate the property walk.
- **Keep `was-in-buffers` as is.** With the section preference, a room still in Buffers is found in Buffers; a room that left Buffers falls back to its first match, which is then rejected by the existing `was-in-buffers` check and point goes to the old line number. So the two rules compose without reordering.

## Risks / Trade-offs

- [Calling `neoment-rooms--section-at` per match walks lines backwards] → Only called on lines that match the room id (at most a handful per refresh), so the cost is negligible.
- [A room present in Spaces moves out of Spaces on refresh, e.g. its space gets folded by another action] → Falls back to the first match, same as today.

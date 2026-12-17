# Design

## Context

See proposal.md for motivation; see specs/rooms-list/spec.md for the required behavior.

Today:

- `neoment-room--on-kill` (`neoment-room.el:1422`) runs on `kill-buffer-hook` of a room buffer and, after a `run-at-time 0` (so the buffer is gone), calls `neoment-rooms-refresh`.
- `neoment-rooms-refresh` (`neoment-rooms.el:452`) saves `neoment-rooms--line-key` (`(room ID)` or `(section SYM)`), the line number, column and window-start line; erases and re-renders; then calls `neoment-rooms--goto-key`, falling back to the line number only when the key is not found. It then calls `set-window-point` and `set-window-start` with NOFORCE `t`, so redisplay scrolls the window if point ends up off-screen. That is why the window "scrolls": point follows the room down, and redisplay follows point.
- `neoment-rooms--classify` puts a room with an open buffer in `buffers`; once its last buffer is killed it goes back to its normal section.
- Room lines carry `neoment-room` but no section property. Section header lines carry `neoment-section`. Every room line lies below its section header, including rooms in a space subtree (under the Spaces header).
- A room can only leave Buffers when its last room buffer goes away. Syncs never move a room out of Buffers; leaving a room removes it from the list entirely (already handled by the line fallback).

## Goals / Non-Goals

**Goals:**
- After closing a chat, point and window start stay where they were in the room list.
- Keep following the room on every other re-render.

**Non-Goals:**
- Moving point to a "smart" target (the next open room, the Buffers header). Same line number is what the issue asks for and matches the existing fallback.
- Changing `neoment-room--on-kill` or how often the list re-renders.
- Landing-line polish (for example skipping a blank separator line if the same line number now falls on one).

## Decisions

### Decide inside `neoment-rooms-refresh` from the section of point, before and after

Add a helper, `neoment-rooms--section-at (pos)`, returning the `neoment-section` value of the nearest header line at or before POS (search backwards with `previous-single-property-change` / a line walk; nil when none). In `neoment-rooms-refresh`:

1. Before erasing, when the key is a `room` key, record `was-in-buffers` = `(eq (neoment-rooms--section-at (point)) 'buffers)`.
2. After re-rendering, call `neoment-rooms--goto-key` as today. If it succeeded, `was-in-buffers` is true, and `(neoment-rooms--section-at (point))` is not `buffers`, treat it as not found: go back to `point-min` and use the existing `forward-line (1- line)` fallback.
3. Column and window-start restoration stay as they are. Since point now stays on a line that was visible, `set-window-start` keeps the old start.

Why this approach:
- It is local to the one function that has the problem and reuses its existing fallback path, so the "closed" case behaves exactly like the already-specified "room no longer shown" case.
- It keys on an observable fact (the room left Buffers) instead of on who triggered the refresh. It works the same whether the refresh comes from `neoment-room--on-kill`, a later scheduled refresh, `g`, or a window resize, so there is no ordering or timing state to keep in sync.
- Sync re-sorts, favourite/low-priority toggles and opening a room never move a room *out of* Buffers, so they keep following the room unchanged.

Alternatives considered:
- **Pass a flag from `neoment-room--on-kill`** (e.g. a `keep-line` argument or a dynamic variable around the refresh). Rejected: the refresh runs in a timer, and other refreshes (`neoment-rooms-schedule-refresh`, resize) can run first and would still follow the room; the flag would have to be stored and consumed, which is more state than a section check.
- **Fall back whenever the room changed section** (any section, not just Buffers). Rejected: toggling favourite (`a`) or low priority (`l`) on the room at point currently follows the room to its new section, and that is the useful behavior for a keyboard user who just acted on that room.
- **Store the section on each room line** (`neoment-section` or a new property on room lines) and include it in the line key. Rejected for now: it changes `neoment-rooms--line`/`--room-lines` and the key format, for no extra behavior. A backwards header lookup is cheap on a list of this size.
- **Move point to the next room in Buffers or to the Buffers header.** Rejected: more rules, and the Buffers section disappears when the last open room closes. Same line number is simpler and is what the issue's "same point and same scroll position" asks for.

## Risks / Trade-offs

- [Same line number may now show a different item: the next open room, a blank separator line, or a header of the next section when the closed room was last or the Buffers section vanished] → Accepted; this is the expected "list did not move" behavior, and `n`/`p` reach the neighbouring rooms. Tests pin the line number, not the item.
- [A room id can appear twice, e.g. in Buffers and in a space subtree] → `goto-key` finds the first occurrence. Buffers is above Spaces, so a room still in Buffers is found there; once it leaves Buffers, the first match is outside Buffers and the fallback applies, which is the desired result.
- [Point on a preview line of the closed room] → Preview lines carry only `neoment-preview`, so the key is nil and the line fallback already applies. No change needed.

## Migration Plan

None. Pure behavior fix; revert the commit to roll back.

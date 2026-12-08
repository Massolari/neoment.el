# Design

## Context

`neoment-space--insert` is the only place that replaces the space buffer text. Every render goes through it: the end of a hierarchy load, which `g` and the reloads after `a`, `d` and `s` all trigger. Right now it saves `(line-number-at-pos)`, minus 1 when an avatar line starts before the line of point, then erases the buffer, inserts the text, and moves to that line. Each tree line has a `neoment-space-item` text property, a plist with `:room-id`, `:via`, `:is-space`, `:parent` and `:content`. `neoment-space--tree` lists each room once, so `:room-id` alone is unique in a tree. The pair (`:room-id`, `:parent`) is also what `d` and `s` act on.

## Goals / Non-Goals

**Goals:**
- Keep point on the same (room, parent) item across a render.
- Keep today's line-number behavior for everything else: non-item lines, a removed item, and the avatar adjustment.

**Non-Goals:**
- Keeping the column. Point stays at the start of the line, as it does now.
- Changing how renders are triggered, or how the avatar is inserted.

## Decisions

1. **Save the item before erasing, and look it up after inserting.** Inside `neoment-space--insert`, read `(get-text-property (line-beginning-position) 'neoment-space-item)` and keep its `:room-id` and `:parent`. Compute the fallback line number exactly as now. After `insert`, if there was an item, search the new text from `point-min` for a position whose `neoment-space-item` has the same `:room-id` and `:parent`. Use `text-property-search-forward` with a predicate, or walk `next-single-property-change`. If one is found, go to its `line-beginning-position`. Otherwise do the current `goto-char point-min` / `forward-line (1- line)`. This is a small, local change, and the callers do not change.

2. **Match on both `:room-id` and `:parent`, not on `:room-id` alone.** The parent is part of what `d` and `s` target, so a room shown under a different parent counts as a different item. This also keeps the current behavior after a removal. In the fixture, `!geral:s` is a child of both `!sp:s` and `!sub:s`. When it is removed from `!sp:s`, it shows up again under `!sub:s`. Matching on the room alone would jump point down to it. Matching on both lets point fall back to the line number, which is now the next item (`!off:s`). The test `neoment-space-remove-point-on-next-item` expects exactly that. *Alternative:* fall back to `:room-id` alone before the line number. Rejected: it adds a third tier, and it moves point onto an item under a different parent right after a destructive action.

3. **Compare the root item correctly.** The root's `:parent` is nil, so the comparison uses `equal` on both fields, which treats nil as a value like any other. The root then matches the root of the new tree.

## Risks / Trade-offs

- [The tree is scanned once per render] → The tree is small (one line per room) and is already rebuilt in full on every render, so the cost is negligible.
- [A moved room loses point] → If a room moves to a different parent between renders, point falls back to the line number. This is intended (decision 2), because the old (room, parent) item no longer exists.
- [The avatar is inserted asynchronously after the render] → No change. It is inserted with `insert-before-markers` above the tree, so point moves with the text and stays on the matched item.

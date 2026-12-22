# Design

## Context

`neoment-room-info--permissions` (`neoment-room-info.el`) builds the section from `neoment-room-power-levels`; each permission line is labelled with `neoment-moderation-level-label (level users-default)` and carries `neoment-permission`. `neoment-room-user-level` (`neoment-client.el`) returns the user's level: a number, or `creator` for a recorded creator. `neoment-moderation-level-label` formats numbers only: given `creator` it reaches `(format "%d" 'creator)` and signals an error.

## Goals / Non-Goals

**Goals:** one plain line, built from existing helpers, re-rendered with the rest of the buffer.

**Non-Goals:** marking which listed permissions the user has; a key acting on the own level line (changing one's own level is the member list's `P`).

## Decisions

- **Line in `neoment-room-info--permissions`.** In the non-nil `levels` branch, prepend `(concat "Your level: " (neoment-moderation-level-label (neoment-room-user-level room) (plist-get levels :users-default)))` before the permission lines, with no text property. The `Permissions unknown` branch is unchanged. The buffer already re-renders when the power levels or creators change (the member role labels depend on the same data), so no new hook is needed.
- **`creator` in `neoment-moderation-level-label`.** Add a first clause `((eq level 'creator) "Creator")`. Alternative: special-case `creator` in room info only; rejected so that every level label (completion annotations included) stays safe and the same everywhere. Required levels are always numbers, so other callers see no change.
- **Keys from point.** RET/S/! already dispatch on the line's text properties; a line without `neoment-permission` takes the off-permission paths (`S` reads the permission, `RET` says `No member on this line`). Nothing to add.

## Risks / Trade-offs

- [Tests that read the section lines (`neoment-space-test--permission-lines`, the whole-buffer render expectation) shift by one line] → update their expectations; the unknown-levels render expectation is unchanged.

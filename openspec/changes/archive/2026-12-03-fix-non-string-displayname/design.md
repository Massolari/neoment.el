# Design

## Context

See proposal.md (Why) for the two failing read sites. Every `displayname` read site was surveyed:

| Read site | Current handling |
|---|---|
| `neoment-events-fetch-display-name` (profile response) | `stringp` check, safe |
| `neoment-events--store-member-name` (joined rooms) | `(and (stringp name) name)`, safe |
| `neoment-room--fetch-members` (`joined_members` `display_name`) | `stringp` check, safe |
| `neoment--room-member-name` / `neoment--set-name-if-newer` (client tables) | `stringp` check, safe |
| `neoment-events-member-message` (`displayname`, `prev_content.displayname`) | **raw**, `concat` signals |
| `neoment-events-handle-invited` `m.room.member` | **raw** `(or displayname id)`, stored and saved |
| `neoment-storage--invited-room-from-json` (members) | **raw**, restores whatever was saved |
| `neoment-room-display-name` invited branch → `neoment--display-name-from-members` | `string-join` on the stored values, signals on non-strings |

`avatar_url` in member events is only compared with `equal` in `neoment-events-member-message`, so it cannot signal. The fix is the same as in #67: check the type at the read site using the small validator helpers already in `neoment-events.el`. Here that is `neoment-events--string` (returns VALUE when it is a string, else nil), which already exists and is defined above both call sites.

Since the sync loop isolates failing events (`Failing events are skipped during sync`), the member-message bug drops one event after it was half applied (the name was stored by `--store-member-name` before the text was built). The invited-room bug is worse: the bad value persists in the model and the cache, and every render of the room list signals.

## Goals / Non-Goals

**Goals:**
- No `displayname` read signals, whatever its JSON type.
- A non-string `displayname` behaves exactly like a missing one, at every read site.
- An invited room's members alist holds only string ids mapped to string names, both in memory and after loading a cache written before this fix.

**Non-Goals:**
- Guarding `neoment--display-name-from-members` itself. It is fed only by the invited-members list (fixed at the source and at load) and by `neoment-display-name`, which always returns a string. Adding a filter there would hide future bugs at the source.
- Other sender-controlled fields with the same class of bug (room topic, see the final report).

## Decisions

1. **Normalize both names at the top of `neoment-events-member-message`.** Bind `name` and `prev-name` through `neoment-events--string`. The rest of the `pcase` is unchanged: `equal`, `if name` and `concat` then only see strings or nil. This gives the behavior in the matrix-events delta (number→string reads "changed display name to X"; string→number reads "removed their display name"; number on both sides is unchanged, so the Unchanged join rule applies). The other option, adding `stringp` around each `concat`, would leave `(not (equal 5 nil))` choosing the "changed" branch for a number→nothing change, so a message would appear for something the user cannot see.

2. **Invited members: `(or (neoment-events--string displayname) id)`, and skip a non-string `state_key`.** This matches the existing comment in `neoment--room-member-name` ("Invited members without a name are stored under their id"), so `neoment-display-name` for that user in the invite falls back to the global profile name or the id, as for a member with no name. Skipping a non-string `state_key` matches `--store-member-name`, which already requires `(stringp target)`. Without it, a numeric `state_key` would become an alist key that `neoment-json--normalize` cannot turn into a symbol, and `json-serialize` would signal when the session is saved. The branch still returns t (the event was handled) in both cases.

3. **Sanitize at cache load.** In `neoment-storage--invited-room-from-json`, map each `(id . name)` to `(id . (if (stringp name) name id))`. This mirrors #67's Migration Plan (make stale saved values harmless where they are read, no rewrite step). The cache is written again on the next save, so the bad value then disappears from disk. Member keys are always strings after load (`symbol-name` of the JSON key), so no key check is needed there.

## Risks / Trade-offs

- [A client that sends a numeric display name (for example `5`) would like it shown as "5"] → The Matrix spec defines `displayname` as a string. Coercing with `format` was considered and rejected: it would be inconsistent with the other read sites, which all treat non-strings as absent, and the issue asks for "absent".
- [The member-message text for a string→non-string change says "removed their display name"] → That matches what the user sees: the room name is cleared by `--store-member-name`, so the target's name falls back to the profile name or id.

## Migration Plan

No data migration. Caches written before this fix are sanitized when loaded (Decision 3) and rewritten clean on the next save. Rolling back means reverting the commit.

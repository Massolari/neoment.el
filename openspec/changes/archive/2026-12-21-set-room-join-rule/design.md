# Design

## Context

#255 put the room settings in `neoment-moderation.el`. The pieces this change reuses:

- `neoment-moderation--ensure-joined`, `neoment-moderation--allowed-p` and `neoment-moderation--state-check` (power level vs `events[type]`, else `state_default`, through `neoment-room-can-send-state-p` / `neoment--levels-state-level`, which read the plist of `neoment-power-levels-from-content`).
- `neoment-moderation--report-error` (`M_FORBIDDEN` → `Not allowed to ... in <room>: ...`).
- `neoment-moderation--prompt-later`, used by `neoment-moderation-set-power-level` to prompt after a fetch.
- `neoment-api-send-state` and `neoment-api-request` for the state `GET`.
- The avatar's local update pattern (`neoment-moderation--avatar-changed`: set the slot, `neoment-client-mark-room-changed`, `neoment-room-info-refresh` when `fboundp`).
- The entry points: `neoment-room-info-mode-map` with thin `neoment-room-info-*` wrappers on `neoment--room-id`, and the *Room settings* group of `neoment-room-menu` with `:inapt-if-not` predicates built on `neoment-room--menu-allows-p`.

State handling: `neoment-events-handle` stores `m.room.power_levels` and `m.room.create` through `neoment-events--set-room-state` (ignores history and non-empty state keys, returns non-nil on change). `neoment-room--fetch-power-levels` (`neoment-room.el`) fetches `m.room.create` when `creators-known` is nil and repeats, inline, what the sync handler does. `neoment-rooms-refresh-room-state` applies `neoment-rooms--refreshed-state-types` and compares `neoment-rooms--state-snapshot`. `neoment-storage.el` persists `power_levels`, `creators`, `creators_known` and `room_type`, and loads `creators_known` only when `room_type` is present so older caches refetch the create event.

Nothing stores the join rules or the room version today. `neoment-create.el` already sends a `restricted` join rule at creation and checks room version 8 for it, and asks `Publish <name> in the room directory of <server>?` for public rooms (via `createRoom`'s `visibility`). There is no API function for `/directory/list/room/{roomId}`; #261 (open) will add the directory status and toggling.

## Goals / Non-Goals

**Goals:**
- See the join rule in the room info buffer and change it from there (`J`) and from the room menu (`M J`), keyboard only, with `completing-read`, the current value as default.
- Offer only the rules the room version allows; pick spaces for restricted rules with `completing-read-multiple`.
- Say up front when the power level is too low.
- Offer to publish the room in the directory when it is made public.

**Non-Goals:**
- Accepting or refusing knock requests from the member list (knocks already show in the timeline as `... is knocking on the room`, and `I` invites the knocker). Worth a follow-up issue: track `knock` memberships like `invite`/`ban` and add a *Knocking* section with invite/kick actions.
- Showing whether the room is in the directory, unpublishing it when it stops being public, and managing aliases: #261. This change only adds the `PUT` API function that #261 will reuse.
- Guest access (`m.room.guest_access`): #260. That issue keeps the guest-access state; checking it when a room becomes public belongs there, since this change has no guest-access state to check.
- A timeline message for join-rule changes; the event stays silent as today.
- Join rules of invited rooms (stripped state) and previews.
- Unknown `allow` entry types are not preserved when the rule is rewritten (see Risks).

## Decisions

**State slots in `neoment-room`.** Add `join-rules` (nil = unknown, else a plist `(:rule STRING :allow (ROOM-ID ...))`) and `room-version` (nil = unknown, else a string). Parsers live in `neoment-client.el` next to `neoment-power-levels-from-content`:
- `neoment-join-rules-from-content (content)` → plist, or nil when `join_rule` is not a string. `:allow` keeps the string `room_id` of entries whose `type` is `m.room_membership`.
- `neoment-room-version-from-create-content (content)` → the `room_version` string, `"1"` when absent (the Matrix default), nil when present but not a string.
- `neoment-join-rule-supported-p (rule version)` → minimum versions `knock` 7, `restricted` 8, `knock_restricted` 10, `public`/`invite` always; a version that is not an integer string, or nil, supports all. It reuses the `\`[0-9]+\'` check of `neoment-creators-from-create-event` / `neoment-create--version-number`; the create module's helper is private to it, so the check is a one-liner in the client.

**Events.** `m.room.join_rules` is handled with `neoment-events--set-room-state` (getter/setter on `join-rules`), so history and other state keys are ignored for free and no message is added. A nil parse (non-string rule) must not overwrite: the compute function returns the old value in that case. The `m.room.create` branch gets a third `neoment-events--set-room-state` call for `room-version`.

**One create-event applier.** `neoment-room--fetch-power-levels` duplicates the create handling inline; adding the version there would make three copies. Extract `neoment-events-apply-fetched-create (room event)` in `neoment-events.el`: sets `creators-known`, room type, creators and version, and returns a plist `(:creators-changed B :type-changed B)` so `neoment-room--fetch-power-levels` keeps its current `neoment-rooms-schedule-refresh` / `neoment-room-refresh` calls. The join-rule command uses the same function when the version is unknown. Alternative (fetch via `neoment-room--fetch-power-levels` from moderation) rejected: `neoment-room` requires `neoment-moderation`, and that function has no callback.

**Refresh and cache.** Add `m.room.join_rules` to `neoment-rooms--refreshed-state-types` and `join-rules` / `room-version` to `neoment-rooms--state-snapshot`. Storage writes `join_rules` as `{join_rule, allow: [ids]}` or `null`, and `room_version` or `null`; on load `join_rules` is parsed back with `neoment-join-rules-from-content`-compatible data, and `:creators-known` additionally requires `(assq 'room_version data)`, so a pre-change cache refetches `m.room.create` on open and learns the version (same trick as `room_type`).

**Join rules fetch.** `neoment-moderation-fetch-join-rules (room-id &optional callback)`: `GET .../state/m.room.join_rules/`; `404` → `(:rule "invite")` (no event means invite-only in the auth rules); other errors leave the slot alone. Like the members fetch, an answer must not undo a live event that arrived meanwhile: the value of the slot is read when the request starts, and the answer is dropped when the slot no longer holds that value (`eq`). This is simpler than timestamps and enough, since only events and a successful change write the slot. `neoment-room-info-open` calls it when the room's `join-rules` is nil, then `neoment-room-info-refresh`.

**The command `neoment-moderation-set-join-rule (room-id)`.**
1. `neoment-moderation--ensure-joined`, then `neoment-moderation--state-check room "m.room.join_rules" "change who can join"` → `You need power level <n> to change who can join in <room>`. Done before any request, like the power-level command.
2. Fetch the current join rules (step above, with a callback) so the default and the unchanged check are fresh, and, when `room-version` is nil, `GET m.room.create` with `format=event` applied with `neoment-events-apply-fetched-create`. Both requests run, then one `neoment-moderation--prompt-later` prompts (a small counter joins the two callbacks). A failed join-rules fetch other than 404 goes on with the known join rules when sync gave them; when they are still unknown it reports `Failed to fetch who can join <room>: <error>` (its own wording, so `M_FORBIDDEN` on the read does not read as a refused change) and stops; a failed create fetch only means every rule is offered.
3. `completing-read` `Who can join <room>: ` over the supported candidates (alist label → rule, in the order public, invite, knock, restricted, knock_restricted), require-match, default the current rule's label. Labels: `Public (anyone can join)`, `Invite only`, `Ask to join (knock)`, `Space members`, `Space members or ask to join`. A current rule with no label (e.g. `private`) gives no default; an empty answer then shows `Who can join <room> is unchanged` and sends nothing.
4. For `restricted`/`knock_restricted`: candidates are the joined rooms for which `neoment-room-is-space` holds, minus the room itself, plus the currently allowed ids, labelled `<display name> (<room id>)`. `completing-read-multiple` splits on `crm-separator` (commas), so commas in display names are replaced by spaces in the labels, and the names are trimmed, as the answers are; labels map back to ids through an alist. Default: the current allowed spaces' labels joined with `,`, else the parent space (`neoment-room-space`) when it is a candidate. No candidate → `You are not in any space`; empty answer → `Choose at least one space`.
5. Unchanged (same rule, and same set of spaces for restricted rules) → `Who can join <room> is unchanged`, no request.
6. Content: a fresh alist `((join_rule . RULE))` plus `(allow . [((type . "m.room_membership") (room_id . ID)) ...])` as a vector for restricted rules. Fresh rather than editing the fetched content: the decoder turns empty arrays into nil, which would re-encode as `{}`; only `join_rule` and `allow` are defined by the spec.
7. `neoment-api-send-state` with state key `""`. Error → `neoment-moderation--report-error err "change who can join" nil room-id`. Success → set `join-rules` to the parsed sent content, `neoment-client-mark-room-changed`, `neoment-room-info-refresh` (guarded by `fboundp`), message `Changed who can join <room>: <access>`.

The access text is one function, `neoment-join-rules-access-label (join-rules)`, used by the info line and the success message (`Public (anyone can join)`, `Invite only`, `Ask to join`, `Members of <spaces>`, `Members of <spaces>, or ask to join` (`Space members` / `Space members, or ask to join` when no space is allowed), `Other (<rule>)`, `Unknown`; spaces by `neoment-room-display-name` when joined, else the id).

**Publishing.** New `neoment-api-set-room-visibility (room-id visibility callback)` in `neoment-http.el`: `PUT /_matrix/client/v3/directory/list/room/<encoded id>` with `{"visibility": VISIBILITY}`. After a successful change to `public` from another rule, `neoment-moderation--prompt-later` asks `y-or-n-p` with the same wording as `neoment-create` (`Publish <room> in the room directory of <server>? `, server from `neoment-api-server-name`). Yes → the request; success `Published <room> in the room directory`; error via `report-error` with `publish the room in the room directory`. No is silent. The server decides who may publish (Synapse checks the `m.room.canonical_alias` level); we don't pre-check it since that rule is server-specific. #261 adds `GET` and the toggle and reuses this function.

**Keys.** `J` in `neoment-room-info-mode-map` (free; `j` is unbound too but upper case matches `E`/`T`/`O`) → `neoment-room-info-set-join-rule`. Room menu *Room settings*: `("J" "Change who can join" neoment-room-set-join-rule :inapt-if-not neoment-room--may-set-join-rule-p)`; `J` is free in the menu and in `neoment-room-mode-map`, and like `E`/`T` it is not bound in the room keymap, so `neoment-room-menu-covers-room-keys` is unaffected. `neoment-room-set-join-rule` calls `neoment-room--ensure-room-buffer` then the moderation function. The info line is `Access: <access> [J] change` in the default face with the hint in `neoment-comment`, placed right after `Room Type:` for joined rooms only.

## Risks / Trade-offs

- [Unknown `allow` entry types dropped when rewriting a restricted rule] → Only `m.room_membership` exists in the spec today; acceptable.
- [Commas in space names] → Replaced by spaces in labels; ids disambiguate.
- [Fetch answer racing a live event] → The fetch only writes when the slot is unchanged since it started.
- [Directory publish refused (not enough rights on the server)] → Shown with the server's message; the join-rule change itself already succeeded and is reported first.
- [Room stays in the directory after leaving `public`] → Not handled here; #261 shows directory status and can unpublish.
- [Older caches] → Join rules load unknown and are fetched when the info buffer opens; the version arrives through the create refetch triggered by the missing `room_version` key.

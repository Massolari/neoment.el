# Design

## Context

See proposal.md - Why. Today `neoment-events-handle` ignores `m.room.power_levels` and `m.room.create`, and `neoment-room` has no slot for either. JSON is parsed with `json-parse-string` into alists, where an empty object decodes to nil, so a raw content slot could not tell "unknown" from "empty power levels". The sync filter lazy-loads members only, so both state events still arrive in the first sync's state block. A cache saved by today's version, though, has a sync token and no power levels, and incremental syncs only resend state that changes.

All entry points that lead to sending a message are in `neoment-room.el` (`neoment-room-compose`, `-reply`, `-edit`, `-open-thread`, `-react`, `-forward`), in `neoment-media.el` (`neoment-room-upload`, `-upload-clipboard-image`), and in `neoment-compose-send-and-close`.

## Goals / Non-Goals

**Goals:**
- One predicate, `(neoment-room-can-send-p ROOM EVENT-TYPE)`, used by every check, so the rule lives in one place and is unit-testable without HTTP.
- Fail open: whenever the data is missing or malformed, behave as today.

**Non-Goals:**
- Showing the user's power level or the room's level table anywhere.
- Checking state-event permissions (`state_default`), redacting messages, or membership changes. The one redaction checked is removing an own reaction.

## Decisions

**Normalized storage instead of raw content.** When an `m.room.power_levels` event is applied, its content is turned into a plist `(:users ALIST :users-default N :events ALIST :events-default N)`. The ALIST keys are strings and the values integers. Values that are neither integers nor integer strings are dropped, so they count as absent. The `power-levels` slot is nil when unknown, and that plist (possibly with all values nil) when known. *Alternative:* keep the raw content plus a separate `power-levels-known` flag. Rejected because parsing at read time would run on every render and every key press, and two slots can drift apart.

**Creators slot.** `m.room.create` sets `creators` to a list of user ids only when `room_version` is an integer string ≥ 12, and to nil otherwise. In v12 rooms creators cannot appear in `users`, and their power is unlimited. Without this, a creator of a v12 announcement room would be locked out of their own room. *Alternative:* ignore v12. Rejected because it gives a false refusal, which is worse than today's behavior.

**Creators-known flag.** Nil creators mean either "not a v12 room" or "never saw `m.room.create`", and power levels can arrive by sync while the create event does not (incremental syncs from an older cache). A separate `creators-known` slot is set once a current `m.room.create` is applied (sync, state refresh) or fetched, and is saved as `creators_known` in the cache; a cache without the key loads as unknown. The creators are fetched whenever they are unknown, independently of the power levels.

**Ignore power levels and create events in paginated history**, using the same `unless is-history` guard as `m.room.name`. Neither adds a state message. The handler returns non-nil when the slot changed, so open buffers re-render and the notice appears or disappears.

**Fetch on open only when unknown.** `neoment-room-open` calls `neoment-room--fetch-power-levels` next to `neoment-room--fetch-members`, for a new buffer and for an existing one. It requests `m.room.power_levels` when `power-levels` is nil and `m.room.create` when `creators-known` is nil, each on its own. A fetched create event sets `creators-known` even for older room versions, and is dropped when a sync set it meanwhile. A `404` on power levels stores the empty plist, which is allowed per Matrix defaults. Other errors stay silent and leave the slot nil, so a later open retries. The responses are applied through the same normalizers as sync events, and then `neoment-room-refresh` runs. *Alternative:* always fetch on open. Rejected because sync already keeps the data current. *Alternative:* request a full state sync on upgrade. Rejected as too heavy.

**Notice as a footer line, not a hidden input.** Neoment has no persistent input widget; the closest analogue to Element hiding its composer is refusing the compose commands and stating why at the end of the timeline. That is where the tombstone notice already is, and a keyboard-only user reaches it with `M->`. The notice is rendered in `neoment-room--render` between the tombstone block and the typing line, with `neoment-decoration` so it is excluded from copy. It is skipped when tombstoned, because the tombstone already tells the user where to go.

**One guard helper.** `neoment-room--ensure-can-post` (room id → non-nil when allowed, otherwise it calls `neoment-notify--error` with the message and returns nil). The compose, reply, edit and upload commands, and the start-thread branch of `neoment-room-open-thread`, wrap their bodies in it. The upload commands call it before `read-file-name` or the clipboard read. `neoment-compose-send-and-close` calls it before sending, and on refusal returns without closing. Reactions check `m.reaction` inside `neoment-room-react` after it has decided between redact and send, so removing an own reaction keeps working; the redact branch checks `m.room.redaction` instead. `a` and `A` also refuse before prompting when `m.reaction` is not allowed and the message has no reaction of the user, since then no pick could succeed.

**State refresh.** `neoment-rooms-refresh-room-state` (`u` in the room list) also lets `m.room.power_levels` and `m.room.create` through to `neoment-events-handle`, the same handlers sync uses, and its before/after snapshot includes the power levels, creators and known flag, so a change re-renders the room buffers.

**Forward filters candidates** in `neoment-room-forward` by adding `neoment-room-can-send-p … "m.room.message"` to the `neoment-rooms--member-rooms` list it passes to `neoment-rooms-pick`.

**Cache format.** `neoment-storage--room-to-json` writes `power_levels` as an object `{users, users_default, events, events_default}` (with `{}` for empty maps and `null` for absent defaults), or `null` when unknown. It writes `creators` as an array and `creators_known` as a boolean. Loading turns a present object back into the plist, and even `{}` counts as known. A missing key or `null` loads as unknown. `neoment-json--normalize` must serialize the empty users/events alists as objects, not `null`. Build them as hash tables or use the existing encoding helper for objects.

## Risks / Trade-offs

- [Power levels change while offline and the cache is stale] → Incremental sync delivers the changed state event, so the slot updates on the next sync.
- [Fetched state races a live sync event] → Both carry current state. A sync event that lands first is not overwritten as long as the fetch callback only fills the slot when it is still nil.
- [Creator detection misses experimental, non-numeric room versions with v12 semantics] → Such rooms fall back to the plain power-level rule. This is rare and only affects creators.
- [False refusal from a bug in the predicate] → Fail-open defaults and unit tests for each scenario in `specs/room-permissions`. The server stays the final authority: when a send goes through, errors still show `Error sending message: <e>`.

## Migration Plan

No user action. Rooms in an existing cache load with unknown power levels and creators, which allows sending, and get them on the next open, on a state refresh, or on the next change from sync. Rollback: older versions ignore the extra `power_levels`, `creators` and `creators_known` keys in `cache.json`.

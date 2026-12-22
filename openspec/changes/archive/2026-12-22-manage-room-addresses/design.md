# Design

## Context

The room settings live in `neoment-moderation.el` (#255 and its follow-ups for the join rule and history visibility). What this change reuses:

- `neoment-moderation--ensure-joined`, `neoment-moderation--allowed-p` and `neoment-moderation--state-check` (power level vs `events[type]`, else `state_default`, through `neoment-room-can-send-state-p` / `neoment--levels-state-level` on the plist of `neoment-power-levels-from-content`).
- `neoment-moderation--report-error` (`M_FORBIDDEN` → `Not allowed to ... in <room>: ...`), `neoment-moderation--prompt-later` (prompt from the command loop after a fetch).
- The fetch-then-prompt shape of `neoment-moderation-set-join-rule` (two requests joined by a counter, a failed read reported with its own wording) and the fetch guard of `neoment-moderation-fetch-join-rules` (an answer is dropped when the slot changed, `eq`, while it was in flight).
- The local update after success (`setf` slot, `neoment-client-mark-room-changed`, `neoment-room-info-refresh` when `fboundp`).
- `neoment-moderation--offer-publish` and `neoment-api-set-room-visibility` (`PUT /directory/list/room/{roomId}`), added by the join-rule change for this issue to reuse.
- Entry points: thin `neoment-room-info-*` wrappers on `neoment--room-id`, the *Room settings* group of `neoment-room-menu` with `:inapt-if-not` predicates built on `neoment-room--menu-allows-p`, and `neoment-room--ensure-room-buffer` in the `neoment-room-*` wrappers.
- `neoment-room-info-member-actions` / `neoment-room-info--member-actions` (action alist read with `completing-read`), the model for the address actions.
- `neoment-create--read-alias` (localpart prompt that drops `#` and asks again on blank, `:` or whitespace).

Today the `aliases` slot is `[alias] + alt_aliases` flattened (`neoment-events--aliases`), so the main address cannot be told from the first alternative. Nothing keeps local addresses or the directory visibility; neither comes through sync. Issue #93 (redacting a current state event does not reset the state) was closed as won't fix, so a recorded canonical alias can be stale after a redaction.

## Goals / Non-Goals

**Goals:**
- Main address, alternatives, local addresses and directory status visible in the room info buffer, each changeable from point with the keyboard.
- Never resend a stale `m.room.canonical_alias`: fetch it before every change.

**Non-Goals:**
- Handling redactions of `m.room.canonical_alias` (the #93 limitation stays; the fetch before a change covers the case that matters).
- Fixing the display name to use the main address only (see Risks).
- Refreshing an open room directory buffer after a toggle (`g` reloads it).
- Pre-checking the server's rules for deleting an address or publishing in the directory (server-specific; Synapse uses creator/admin rights and `room_list_publication_rules`). Errors are shown as the server words them.
- Addresses of invited rooms and previews (they keep the single `Aliases:` list).
- Legacy `m.room.aliases` events.

## Decisions

**State.** Three new `neoment-room` slots, next to `history-visibility`:
- `canonical-alias`: nil = unknown, else `(:alias STRING-OR-NIL :alt (STRING ...))`. Parsed by `neoment-canonical-alias-from-content (content)` in `neoment-client.el` with the same trimming as `neoment-events--aliases` (which then derives from it, so `aliases` and the new slot never disagree).
- `local-aliases`: `:unknown` by default, else a sorted list of strings once fetched (an empty list means "known, none"). In memory only.
- `directory-visibility`: nil = unknown, else `"public"` / `"private"`. In memory only.

`neoment-events--handle-canonical-alias` sets both `aliases` and `canonical-alias` when not history. Alternative (re-parse `aliases`) rejected: the flattened list loses whether a main address exists.

**Cache.** `neoment-storage` writes `canonical_alias` as `{"alias": STR|null, "alt_aliases": [...]}` or `null`; loading a room without the key leaves the slot unknown (the info buffer fetches it). `aliases` stays cached as today. `neoment-rooms--state-snapshot` gains the slot so the room-list state refresh notices a change.

**HTTP (`neoment-http.el`).** `neoment-api-room-aliases (room-id callback)` (`GET /rooms/{r}/aliases`), `neoment-api-create-alias (alias room-id callback)` (`PUT /directory/room/{alias}`), `neoment-api-delete-alias (alias callback)` (`DELETE`), `neoment-api-room-visibility (room-id callback)` (`GET /directory/list/room/{r}`). Aliases go through `neoment-api-encode` like `neoment-api-resolve-alias`.

**Fetches (`neoment-moderation.el`).** `neoment-moderation-fetch-local-addresses`, `neoment-moderation-fetch-canonical-alias` (404 → `(:alias nil :alt nil)`, applied through the same setter as the event, so `aliases` updates too) and `neoment-moderation-fetch-directory-visibility`, all with the `eq` in-flight guard and an optional callback, re-rendering the info buffer when they record something. `neoment-room-info-open` calls the local-address and directory fetches every time (no sync source) and the canonical alias fetch only when unknown.

**Publishing (`m`, `p`, publish/unpublish one).** One internal flow, `neoment-moderation--edit-published (room-id function)`: ensure joined → `--state-check room "m.room.canonical_alias" "change the published addresses"` → fetch canonical alias and local addresses (counter, like the join-rule command; a failed local fetch is ignored, a failed canonical fetch other than 404 stops with `Failed to fetch the addresses of <room>: <error>`) → `--prompt-later` → FUNCTION receives the fresh `(:alias :alt)` and the local list and returns the new plist or nil (unchanged/cancelled) → send. The content is built afresh: `alias` only when set, `alt_aliases` always as a vector (so an empty list encodes `[]`), duplicates and the main address removed from the alternatives. Success sets the slot (and `aliases`), marks the room changed, refreshes the info buffer, shows `Changed the published addresses of <room>`.
- Main address: `completing-read` with `Main address of <room>: `, candidates local ∪ main ∪ alt sorted, plus `No main address` when one is set; `require-match` nil so an address on another server can be typed; validated with `\`#[^:]+:.+\'` (`Not a room address: <x>`); default the current main. Old main is not moved to the alternatives (Element's behaviour); the user can add it with `p`.
- Alternatives: `completing-read-multiple` with the current alternatives as initial input joined by `,` (like the restricted-rule space prompt); each answer trimmed and validated; compared as sorted sets for the unchanged message.
- Run "for the address at point" (RET actions, `D` on a non-local published address): FUNCTION ignores the prompt and edits the plist directly.

**Add.** `neoment-moderation-add-address (room-id)`: ensure joined, read the localpart with a shared reader extracted from `neoment-create--read-alias` (prompt parameter; create keeps `Address: #`, this uses `New address: #`), build `#local:` + `neoment-api-server-name`, `PUT`. 409 → `<alias> is already taken`; other errors via `report-error` (`add the address <alias>`). Success: add to `local-aliases` when known, else fetch them (so the info buffer shows the new address), refresh, `Added <alias>`, then, if `neoment-room-can-send-state-p` holds, run `--edit-published` with a FUNCTION that asks the `y-or-n-p` from the freshly fetched content: main when it has no main address, else alternative (appended); yes returns the new plist. Deciding from the fetched content rather than the recorded slot (nil when unknown, possibly stale) means an existing main address is never replaced.

**Remove.** `neoment-moderation-remove-address (room-id &optional alias)`: ensure joined; without ALIAS read one of the local addresses (fetched first when unknown, via `--prompt-later`; none → `<room> has no local addresses`); confirm `Remove the address <alias>? `; `DELETE`. Success: drop from `local-aliases`, refresh, `Removed <alias>`, then fetch the canonical alias and, when it still lists the alias and the user may send it, send it without the alias (Synapse already does this server-side, other servers may not). Deleting first rather than unpublishing first: a failed delete leaves everything as it was.

**Directory.** `neoment-moderation-toggle-directory (room-id)`: ensure joined, fetch the visibility (always, the slot may be stale), `--prompt-later` → `y-or-n-p` (publish wording, with the `is not public ... anyway?` variant when the join rule is known and not `public`; or remove wording) → `neoment-api-set-room-visibility`. Success updates `directory-visibility`, refreshes, messages. `neoment-moderation--offer-publish` also sets the slot to `"public"` on success.

**Room info.** The Links section for joined rooms is rendered by a new `neoment-room-info--links` helper. Address lines carry a `neoment-address` text property (the alias); `neoment-room-info--line-address` reads it. Labels: `Published` / `Not published` / `Unknown`. Keys: `A` (`neoment-room-info-add-address`), `m` (`-set-main-address`), `p` (`-set-alt-addresses`), `V` (`-toggle-directory`). `RET` (`neoment-room-info-member-actions`) and `D` (`neoment-room-info-remove-avatar`) become dispatchers: on an address line they run `neoment-room-info-address-actions` / remove-or-unpublish, else their current behaviour; the existing command names are kept for the bindings so the README and tests stay valid. Address actions come from `neoment-room-info--address-actions (room alias)`, an alist like the member actions. Point preservation: `neoment-room-info-render-buffer` restores point by the `neoment-address` property, like members: it remembers the address and the label of its list (`Alternative addresses`, `Local addresses`, or `Room ID` for the main line) and goes back to that address in that list, else to its first line, else to the line number. `D` on a non-local address confirms `Unpublish the address <alias>? ` (as removal confirms); with unknown local addresses it fetches them first, then decides.

**Room menu.** A new `transient-define-prefix neoment-room-address-menu` ("Addresses": `a` `neoment-room-add-address`, `D` `neoment-room-remove-address`, `m` `neoment-room-set-main-address`, `p` `neoment-room-set-alt-addresses`, `v` `neoment-room-toggle-directory`), opened from `("#" "Addresses" neoment-room-address-menu)` in *Room settings*, like `M M` opens the player menu. `m`/`p` use `:inapt-if-not neoment-room--may-set-addresses-p` (canonical alias state). Suffixes run in the room buffer (transient keeps it current) and `neoment-room--menu-room` falls back to `current-buffer`, so the predicates work inside the child prefix. No key is added to `neoment-room-mode-map`, so `neoment-room-menu-covers-room-keys` is unaffected. Alternative (five new keys directly in *Room settings*) rejected: the free keys (`G`, `Q`, `S`, `Y`, `x`, `y`...) have no mnemonic and the group is already long.

## Risks / Trade-offs

- [`local-aliases` needs "unknown" distinct from "none"] → Default slot value is `:unknown`; code tests `listp`. (Same reason `creators-known` exists.)
- [Commas in an alias localpart break `completing-read-multiple`] → Rare; such an alias can still be published from its line with RET.
- [Stale canonical alias after a redaction (#93)] → Fetched before any change; the buffer may show the stale value until then.
- [Display name uses the first alternative when there is no main address] → Pre-existing (`neoment-room-display-name` takes `(car aliases)`); left unchanged to keep this change focused. Could switch to `(plist-get canonical-alias :alias)` in a follow-up.
- [Directory publishing allowed by the server for a non-public room] → Extra warning in the question.
- [Several requests on every info buffer open] → Two small GETs; failures are silent.

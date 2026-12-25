# image-packs Specification

## Purpose

Keeps the user's MSC2545 image packs (their own pack, enabled room packs and each joined room's packs) and lets the user send stickers from them from the keyboard, as `m.sticker` events.

## Requirements

### Requirement: User image pack data
The client SHALL keep the latest content of the global account data `im.ponies.user_emotes` and `im.ponies.emote_rooms`. A newer event of a type SHALL replace that type's stored content. After an initial sync (no `since` token), a type absent from the account data SHALL count as known and empty.

#### Scenario: User pack from sync
- **WHEN** the top-level account data of a sync holds `im.ponies.user_emotes` with an image `wave`
- **THEN** the stored user pack holds the image `wave`

#### Scenario: Newer event replaces the user pack
- **WHEN** a later sync delivers `im.ponies.user_emotes` with only an image `hi`
- **THEN** the stored user pack holds `hi` and no longer holds `wave`

#### Scenario: Enabled room packs from sync
- **WHEN** a sync delivers `im.ponies.emote_rooms` with `{"rooms": {"!a:s": {"cats": {}}}}`
- **THEN** the pack with state key `cats` of room `!a:s` is enabled everywhere

#### Scenario: Initial sync without pack data
- **WHEN** an initial sync has neither `im.ponies.user_emotes` nor `im.ponies.emote_rooms`
- **THEN** both are known and empty

### Requirement: Room image packs
For each joined room the client SHALL keep one pack per state key of `im.ponies.room_emotes` state events, from sync state blocks and live timelines. A pack event in paginated history MUST NOT change the room's packs. A pack state event adds no timeline message.

#### Scenario: Two packs in one room
- **WHEN** a sync delivers `im.ponies.room_emotes` with state keys `""` and `cats` for room `!a:s`
- **THEN** room `!a:s` has two packs, with state keys `""` and `cats`

#### Scenario: Newer pack event replaces the pack
- **WHEN** room `!a:s` has pack `cats` and a sync timeline delivers a new `im.ponies.room_emotes` with state key `cats`
- **THEN** pack `cats` holds the new content

#### Scenario: History does not change packs
- **WHEN** a history page holds an `im.ponies.room_emotes` with state key `dogs` for a room without that pack
- **THEN** the room has no pack `dogs`

### Requirement: Room image pack removal
A room pack SHALL be removed when a current `im.ponies.room_emotes` event for its state key has empty content or arrived redacted, or when a live redaction targets the event that set the pack.

#### Scenario: Empty content removes the pack
- **WHEN** room `!a:s` has pack `cats` and a sync delivers `im.ponies.room_emotes` with state key `cats` and content `{}`
- **THEN** room `!a:s` has no pack `cats`

#### Scenario: Redacted event removes the pack
- **WHEN** a sync delivers `im.ponies.room_emotes` with state key `cats` that arrived redacted
- **THEN** room `!a:s` has no pack `cats`

#### Scenario: Later redaction removes the pack
- **WHEN** pack `cats` was set by event `$p` and a sync timeline delivers an `m.room.redaction` of `$p`
- **THEN** room `!a:s` has no pack `cats`

### Requirement: Image packs survive a restart
The user pack data and each joined room's packs SHALL be saved in the cache and restored with it. Data that a cache from an older version does not hold SHALL be unknown, not empty.

#### Scenario: Cache round trip
- **WHEN** the client has a user pack and room `!a:s` has pack `cats`, and the cache is saved and loaded into a new client
- **THEN** the new client has the same user pack and room `!a:s` has pack `cats`

#### Scenario: Cache from an older version
- **WHEN** a cache without image pack data is loaded
- **THEN** it loads without error and the user pack data and each room's packs are unknown

#### Scenario: Unknown user pack data is not saved
- **WHEN** the user pack data is unknown and the cache is saved
- **THEN** the saved cache holds no user pack data, so it loads as unknown again

### Requirement: Fetch unknown user pack data
After a session is restored with a sync token while the user pack data is unknown, the client SHALL fetch `im.ponies.user_emotes` and `im.ponies.emote_rooms` once with `GET /user/<user>/account_data/<type>`. `404 M_NOT_FOUND` SHALL count as empty. An answer SHALL apply only while that type is still unknown. Other errors leave it unknown, with no error shown.

#### Scenario: Fetched after restore
- **WHEN** a session is restored from a cache without image pack data and the server returns a user pack
- **THEN** the stored user pack holds it

#### Scenario: Sync wins over the fetch
- **WHEN** a sync delivers `im.ponies.user_emotes` before the fetch answers
- **THEN** the fetched content is dropped

#### Scenario: Known data is not fetched
- **WHEN** a session is restored from a cache that holds the user pack data
- **THEN** no account data request is sent for image packs

### Requirement: Sticker usage filter
An image SHALL be a sticker candidate only when its effective usage includes `sticker`. The effective usage is the image's `usage` when it is a non-empty list, else the pack's `pack.usage` when that is a non-empty list, else both `sticker` and `emoticon`. A `usage` that is not a list SHALL count as absent.

#### Scenario: Pack for emoticons only
- **WHEN** a pack has `usage` `["emoticon"]` and its image `a` has no `usage`
- **THEN** `a` is not a candidate

#### Scenario: Image usage overrides the pack
- **WHEN** a pack has `usage` `["emoticon"]` and its image `b` has `usage` `["sticker"]`
- **THEN** `b` is a candidate

#### Scenario: No usage anywhere
- **WHEN** neither a pack nor its image `c` has a `usage`
- **THEN** `c` is a candidate

#### Scenario: Usage that is not a list
- **WHEN** an image has `usage` `"sticker"` and its pack has `usage` `["emoticon"]`
- **THEN** the image is not a candidate

### Requirement: Malformed pack images are skipped
An image SHALL be skipped when the pack's `images` is not an object, when the image's `url` is not a valid `mxc://` URI, or when its shortcode is empty or blank once control characters are replaced by spaces, so an empty answer to the prompt cannot choose it. Skipping one image MUST NOT drop the other images of the pack.

#### Scenario: Non-mxc URL
- **WHEN** a pack has image `a` with `url` `https://e.org/a.png` and image `b` with a valid mxc `url`
- **THEN** only `b` is a candidate

#### Scenario: Images not an object
- **WHEN** a pack's `images` is a list
- **THEN** the pack gives no candidates and no error

#### Scenario: Blank shortcode
- **WHEN** a pack has images with the shortcodes `""`, `" "` and `"\n"` and image `ok`, all with valid mxc `url`s
- **THEN** only `ok` is a candidate

### Requirement: Sticker candidate order
Candidates SHALL come from the user pack first, then the current room's packs, then the packs listed in `im.ponies.emote_rooms` whose room is joined and loaded. A pack SHALL be read once even when listed twice. An enabled pack of a room that is not joined or not loaded SHALL be skipped without any request.

#### Scenario: Order of sources
- **WHEN** the user pack has `a`, the current room's pack has `b` and an enabled pack of another joined room has `c`
- **THEN** the candidates are `a`, `b`, `c` in that order

#### Scenario: Enabled pack of a room not joined
- **WHEN** `im.ponies.emote_rooms` lists a pack of room `!x:s`, which the user has not joined
- **THEN** that pack gives no candidates and no request is sent

#### Scenario: Current room pack also enabled
- **WHEN** the current room's pack `cats` is also listed in `im.ponies.emote_rooms`
- **THEN** its images appear once

### Requirement: Sticker candidate labels
Each candidate SHALL be labelled by its shortcode. When two candidates share a shortcode, each SHALL be labelled `<shortcode> (<pack name>)`, so both are kept. The pack name is `pack.display_name` when it is a non-empty string, else the room pack's state key or room name, else `Your pack` for the user pack. The completion SHALL show the pack name as an annotation.

#### Scenario: Duplicate shortcode
- **WHEN** the user pack and room pack `Cats` both have shortcode `hi`
- **THEN** the candidates include `hi (Your pack)` and `hi (Cats)`

#### Scenario: Pack name annotation
- **WHEN** the candidate `wave` comes from pack `Greetings`
- **THEN** its completion annotation shows `Greetings`

### Requirement: Sticker content
A sent sticker SHALL be an `m.sticker` event with `url` (the image's mxc URI), `body` (the image's `body` when a non-empty string, else its shortcode) and `info`, which is always present. `info` SHALL hold the image's `w` and `h` only when positive integers, `size` only when a non-negative integer and `mimetype` only when a string; it is `{}` when none remain or the image's `info` is not an object.

#### Scenario: Full info
- **WHEN** a sticker with `body` `Waving`, `info` `{"w": 128, "h": 128, "mimetype": "image/png", "size": 4000}` is sent
- **THEN** the content has `body` `Waving`, that `url` and `info` with exactly those four fields

#### Scenario: No info in the pack
- **WHEN** sticker `wave` without `body` or `info` is sent
- **THEN** the content has `body` `wave` and `info` `{}`

#### Scenario: Invalid info fields
- **WHEN** a sticker's `info` has `w` `-1` and `mimetype` `5`
- **THEN** the sent `info` has neither `w` nor `mimetype`

### Requirement: Sticker relations
In a thread buffer the sticker content SHALL hold `m.relates_to` with `rel_type` `m.thread` and the thread root's `event_id`, marked `is_falling_back` true unless it is a reply. A reply SHALL add `m.in_reply_to` with the replied event's id.

#### Scenario: Sticker in a thread
- **WHEN** a sticker is sent from the thread buffer of root `$root`
- **THEN** its content has `m.relates_to` `{"rel_type": "m.thread", "event_id": "$root", "is_falling_back": true}`

#### Scenario: Sticker reply
- **WHEN** a sticker is sent as a reply to `$m` in the main timeline
- **THEN** its content has `m.relates_to` `{"m.in_reply_to": {"event_id": "$m"}}`

### Requirement: Sticker mentions
The sticker content SHALL always hold `m.mentions`: for a reply, `{"user_ids": [<sender of the replied event>]}` unless that sender is the current user; otherwise `{}`. Push rules for `m.room.message` do not apply to `m.sticker`, and without `m.mentions` servers fall back to matching the body against mention keywords, so the mention is what notifies the replied user.

#### Scenario: Sticker reply mentions the replied sender
- **WHEN** a sticker is sent as a reply to `$m`, sent by `@bob:s`, and the current user is `@me:s`
- **THEN** its content has `m.mentions` `{"user_ids": ["@bob:s"]}`

#### Scenario: Sticker reply to oneself
- **WHEN** a sticker is sent as a reply to a message of the current user
- **THEN** its content has `m.mentions` `{}`

#### Scenario: Sticker that is not a reply
- **WHEN** a sticker is sent without replying
- **THEN** its content has `m.mentions` `{}`, so nobody is notified by keyword

### Requirement: Send sticker command
In a room or thread buffer, `S` and the room menu's `S` ("Send sticker", in the "Attachments" group) SHALL read a sticker label with completion, requiring a match, and send `PUT /rooms/<r>/send/m.sticker/<txn>`. With a prefix argument the sticker replies to the message at point. On success the room's fully read marker moves to the sent event, and in the main timeline the read marker hold is cleared. A failure SHALL be shown as an error.

#### Scenario: Sticker sent
- **WHEN** the user presses `S` in room `!a:s` and chooses `wave`
- **THEN** a `PUT` to `/rooms/!a:s/send/m.sticker/<txn>` is sent with the content of `wave`

#### Scenario: Reply with a prefix argument
- **WHEN** the user presses `C-u S` with point on message `$m` and chooses `wave`
- **THEN** the sent content replies to `$m`

#### Scenario: Send failure
- **WHEN** the server answers the sticker request with an error
- **THEN** an error naming the failure is shown

#### Scenario: Not a room buffer
- **WHEN** `neoment-room-send-sticker` runs in a preview buffer
- **THEN** it stops with `Not in a room buffer` and sends nothing

### Requirement: Send sticker refusals
The command SHALL refuse with `You do not have permission to send stickers in this room` when the user may not send `m.sticker` (see `room-permissions`), and with `No stickers in your image packs` when there are no candidates. Neither case asks anything or sends any request.

#### Scenario: No sticker permission
- **WHEN** the power levels give `m.sticker` a level above the user's
- **THEN** `S` shows `You do not have permission to send stickers in this room` and sends nothing

#### Scenario: No candidates
- **WHEN** the user has no packs with sticker images
- **THEN** `S` shows `No stickers in your image packs` and sends nothing

### Requirement: Unknown packs fetched on demand
When the current room's packs, or those of a joined and loaded room named in `im.ponies.emote_rooms`, are unknown, the command SHALL fetch that room's state with `GET /rooms/<r>/state`, keep its `im.ponies.room_emotes` events as the room's packs, and then read the sticker. A room whose fetch fails SHALL give no candidates, with no error shown.

#### Scenario: Room packs loaded from an older cache
- **WHEN** the current room's packs are unknown and the room state holds `im.ponies.room_emotes` with image `cat`
- **THEN** the state is fetched, the room has that pack and `cat` is offered

#### Scenario: Fetch failure
- **WHEN** the current room's packs are unknown and the state request fails
- **THEN** the candidates come from the other sources only

### Requirement: Live pack events during a fetch
Live `im.ponies.room_emotes` events and redactions of a room that arrive while its state fetch is in flight SHALL be applied on top of the fetched state, which may be older than them. A failed fetch SHALL drop them and leave the room's packs unknown.

#### Scenario: Live pack event during the fetch
- **WHEN** the current room's packs are unknown, its state fetch is in flight, a live `im.ponies.room_emotes` event sets pack `cats` to image `newcat`, and the fetch then answers with pack `cats` holding `oldcat`
- **THEN** the room's pack `cats` holds `newcat`

### Requirement: Sticker prompts wait for the command loop
The sticker prompt after a pack fetch, and the preview confirmation after the image download, SHALL be asked from the command loop, not from the request callback, and only while the room buffer is live and the client unchanged. Quitting either prompt SHALL cancel silently; any other error SHALL be shown and cancel.

#### Scenario: Room buffer killed before the prompt
- **WHEN** the state fetch answers after the room buffer was killed
- **THEN** no sticker is asked for and nothing is sent

#### Scenario: Quit the sticker prompt
- **WHEN** the user quits the `Sticker: ` prompt with `C-g`
- **THEN** nothing is sent and no error is shown

### Requirement: Sticker preview
When the user option `neoment-sticker-preview` is non-nil, the command SHALL show the chosen sticker's image and ask for confirmation before sending; a declined confirmation sends nothing. When it is nil (the default) the sticker is sent without asking.

#### Scenario: Preview declined
- **WHEN** `neoment-sticker-preview` is t and the user declines the confirmation
- **THEN** no request is sent

#### Scenario: Default sends at once
- **WHEN** `neoment-sticker-preview` is nil and the user chooses `wave`
- **THEN** the sticker is sent without a confirmation

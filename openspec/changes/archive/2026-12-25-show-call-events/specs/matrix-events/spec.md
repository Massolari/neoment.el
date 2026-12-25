# Spec Delta

## ADDED Requirements

### Requirement: Call invite timeline text
An `m.call.invite` event from a timeline or a history page `chunk` SHALL add the state message `<sender> started a video call` when `content.offer.sdp` is a string that contains a line starting with `m=video`, and `<sender> started a voice call` otherwise. `<sender>` is the sender's display name in the room.

#### Scenario: Voice call
- **WHEN** Alice sends an `m.call.invite` with `call_id` `c1` and an SDP offer with only an `m=audio` line
- **THEN** the timeline has the state message `Alice started a voice call`

#### Scenario: Video call
- **WHEN** Alice sends an `m.call.invite` with `call_id` `c1` and an SDP offer with `m=audio` and `m=video` lines
- **THEN** the timeline has the state message `Alice started a video call`

#### Scenario: Invite without an offer
- **WHEN** Alice sends an `m.call.invite` with `call_id` `c1` and no `offer`
- **THEN** the timeline has the state message `Alice started a voice call`

### Requirement: Call answer and signalling events add no text
An `m.call.answer` SHALL add no timeline message. It SHALL only record its `origin_server_ts` as the answer time of its call. `m.call.candidates`, `m.call.select_answer`, `m.call.negotiate` and `m.call.sdp_stream_metadata_changed` SHALL add no message, change no room state and not mark the room as changed.

#### Scenario: Answer
- **WHEN** Bob sends an `m.call.answer` for `call_id` `c1`
- **THEN** no message is added to the timeline

#### Scenario: Candidates
- **WHEN** Alice sends an `m.call.candidates` for `call_id` `c1`
- **THEN** no message is added and the room is not marked as changed

### Requirement: Call hangup timeline text
An `m.call.hangup` SHALL add one state message, chosen in this order:
- `Missed call from <caller>` when `reason` is `invite_timeout`, or when the caller hung up and no answer was recorded
- `Call ended, <duration>` when an answer was recorded
- `<sender> ended the call` in any other case, including when the invite was not seen

`<caller>` is the display name of the invite's sender, or of the hangup's sender when the invite was not seen.

#### Scenario: Answered call ends
- **WHEN** Alice invites to `c1` at ts 0, Bob answers at ts 10000, and Alice hangs up at ts 190000
- **THEN** the hangup adds `Call ended, 3 min`

#### Scenario: Missed call by timeout
- **WHEN** Alice invites to `c1` and later sends a hangup for `c1` with `reason` `invite_timeout`
- **THEN** the hangup adds `Missed call from Alice`

#### Scenario: Caller cancels before an answer
- **WHEN** Alice invites to `c1` and hangs up `c1` with `reason` `user_hangup` before any answer
- **THEN** the hangup adds `Missed call from Alice`

#### Scenario: Timeout without a known invite
- **WHEN** a hangup for an unknown `c9` arrives from Alice with `reason` `invite_timeout`
- **THEN** the hangup adds `Missed call from Alice`

#### Scenario: Hangup without a known invite
- **WHEN** a hangup for an unknown `c9` arrives from Bob with `reason` `user_hangup`
- **THEN** the hangup adds `Bob ended the call`

#### Scenario: Callee hangs up without answering
- **WHEN** Alice invites to `c1` and Bob sends a hangup for `c1` with `reason` `user_busy` and no answer was recorded
- **THEN** the hangup adds `Bob ended the call`

### Requirement: Call duration format
The duration of `Call ended, <duration>` SHALL be the time from the recorded answer to the hangup, both by `origin_server_ts`. Under 60 seconds it SHALL be `<n> sec`, with whole seconds rounded down and never negative. From 60 seconds on it SHALL be `<n> min`, rounded to the nearest minute, with half a minute rounding up.

#### Scenario: Short call
- **WHEN** a call is answered at ts 1000 and hung up at ts 43500
- **THEN** the hangup adds `Call ended, 42 sec`

#### Scenario: Rounded minutes
- **WHEN** a call is answered at ts 0 and hung up at ts 150000
- **THEN** the hangup adds `Call ended, 3 min`

#### Scenario: Long call
- **WHEN** a call is answered at ts 0 and hung up 75 minutes later
- **THEN** the hangup adds `Call ended, 75 min`

### Requirement: Call reject timeline text
An `m.call.reject` SHALL add the state message `<sender> declined the call`.

#### Scenario: Reject
- **WHEN** Bob sends an `m.call.reject` for `call_id` `c1`
- **THEN** the timeline has the state message `Bob declined the call`

### Requirement: Per-room call table
A tracked room SHALL remember, for each `call_id` from an invite or answer it handled, the caller, the invite time and the answer time, in memory only. Events from history pages SHALL fill it too. The entry SHALL be dropped after its hangup or reject is handled, and the whole table SHALL be cleared when the room stops being tracked. It is never saved.

#### Scenario: Table cleared on untrack
- **WHEN** a tracked room handled an invite for `c1`, the room is untracked, and a hangup for `c1` from Bob then arrives
- **THEN** the hangup is treated as one with no known invite

#### Scenario: Invite and hangup in one history page
- **WHEN** a history page `chunk` holds an invite for `c1` from Alice and a hangup for `c1` from Alice with `reason` `invite_timeout`
- **THEN** both `Alice started a voice call` and `Missed call from Alice` are in the timeline

### Requirement: Call events follow state message rules
Call timeline messages SHALL be state messages. They SHALL never be desktop notification candidates. An untracked room SHALL keep none, and its last message SHALL stay as it was. A call event whose `call_id` is missing or not a non-empty string SHALL add no message, unless it arrived redacted.

#### Scenario: No desktop notification
- **WHEN** a sync delivers Alice's `m.call.invite` in a room that is not shown
- **THEN** the call message is not a notification candidate

#### Scenario: Missing call id
- **WHEN** Alice sends an `m.call.hangup` without `call_id`
- **THEN** no message is added

#### Scenario: Untracked room
- **WHEN** an untracked room receives an `m.call.invite`
- **THEN** its stored messages and last message are unchanged

### Requirement: Redacted call events
An `m.call.invite`, `m.call.hangup` or `m.call.reject` that arrived redacted SHALL show the redacted message text (`[Redacted]`, with ` by <redactor>` and `: <reason>`) in place of its call text, even though its `call_id` is gone. A later redaction of a call event whose message is loaded SHALL replace that message with the same text.

#### Scenario: Invite arrived redacted
- **WHEN** an `m.call.invite` from Alice arrives with empty content and `unsigned.redacted_because` from Alice
- **THEN** the state message is `[Redacted]`

#### Scenario: Invite redacted live
- **WHEN** the timeline has `Alice started a voice call` for `$i`, and Alice then redacts `$i`
- **THEN** the state message of `$i` becomes `[Redacted]`

### Requirement: Call member state
`org.matrix.msc3401.call.member` and `m.rtc.member` state events SHALL update the room's call members, keyed by state key, with an expiry time in ms. They come from a sync timeline, a sync state block or the room state response. They SHALL add no timeline message. They SHALL mark the room as changed only when the set of active members changes.

#### Scenario: Member joins
- **WHEN** a sync delivers an `org.matrix.msc3401.call.member` with state key `_@alice:s_DEV` and a session content
- **THEN** the room has an active call and no timeline message is added

#### Scenario: Member in the state block
- **WHEN** a sync's `state.events` holds an `m.rtc.member` with a session content
- **THEN** the room has an active call

#### Scenario: Member found by the room state refresh
- **WHEN** the user presses `u` on a room in the rooms list and the room state holds an `org.matrix.msc3401.call.member` with a session content
- **THEN** the room has an active call and `State updated for <room>` is shown

#### Scenario: Refresh of the same member
- **WHEN** a member with an active session sends a new session event for the same state key
- **THEN** the room still has an active call and the call set is reported unchanged

### Requirement: Call member content formats
A content with a `memberships` array SHALL be the legacy format. It counts as active until the latest expiry among its memberships. Each membership expiry is `expires_ts`, or `created_ts` (else the event's `origin_server_ts`) plus `expires`. Any other non-empty object content SHALL be a session. Its expiry is `created_ts` (else `origin_server_ts`) plus `expires`, or plus 4 hours when `expires` is not a number. A session whose `application` is a string other than `m.call` SHALL not count.

#### Scenario: Session with expires
- **WHEN** a session event has `origin_server_ts` 1000 and `expires` 60000, and the time is 30000
- **THEN** the room has an active call

#### Scenario: Default session expiry
- **WHEN** a session event without `expires` has `origin_server_ts` 0, and the time is 3 hours later
- **THEN** the room has an active call

#### Scenario: Legacy membership with future expiry
- **WHEN** a legacy event has `memberships` with one entry whose `expires_ts` is in the future
- **THEN** the room has an active call

#### Scenario: Other application
- **WHEN** a session event has `application` `m.other`
- **THEN** it does not make the room's call active

### Requirement: Leaving and expiry of call members
An empty content (`{}`, also from a redaction), an empty `memberships` array, or a content whose expiry has passed SHALL remove the state key from the call members. A room SHALL have an active call while at least one stored member has not expired, judged at the time of the check.

#### Scenario: Member leaves
- **WHEN** the only call member sends an event with content `{}`
- **THEN** the room has no active call and the room is marked as changed

#### Scenario: Expired session
- **WHEN** the only call member's session expired one minute ago
- **THEN** the room has no active call

#### Scenario: Empty legacy memberships
- **WHEN** the only call member sends a legacy event with an empty `memberships` array
- **THEN** the room has no active call

### Requirement: History pages keep call members
Call member events from a paginated history page, in its `chunk` or its `state`, SHALL NOT change the room's call members.

#### Scenario: Old call member in history
- **WHEN** a room has no call members and a history page delivers an older session event
- **THEN** the room still has no active call

# Spec Delta

## ADDED Requirements

### Requirement: Reach an older pinned message
When the chosen pinned message is not shown in the room buffer, Neoment SHALL go to it as in room-timeline "Go to an event", with no question: one context request, then point on the message in a detached view, showing `Found pinned message`. A failure SHALL show the message of room-timeline "Event not found".

#### Scenario: Pinned message from last year
- **WHEN** the user chooses a pinned message older than the loaded messages
- **THEN** no question is asked, one context request and no history request is sent, and point is on the message

#### Scenario: Pinned message no longer visible
- **WHEN** the context request fails with `M_FORBIDDEN`
- **THEN** `The message could not be found or you cannot see it` is shown and point does not move

## MODIFIED Requirements

### Requirement: Jump to a pinned thread reply
A pinned thread reply SHALL open its thread buffer and move to the reply there. When the root is not loaded, the root SHALL be fetched and the thread buffer SHALL open on it at once, with no room history loaded and no question. No failure SHALL be silent.

#### Scenario: Thread reply
- **WHEN** the chosen pinned message is a reply in thread `$root`, which is loaded
- **THEN** the thread buffer of `$root` opens and point moves to the reply

#### Scenario: Thread reply not in its thread
- **WHEN** the thread root is loaded but the thread buffer does not show the reply
- **THEN** `The pinned message was not found in its thread` is shown

#### Scenario: Thread root not loaded
- **WHEN** the chosen pinned reply's root `$root` is older than the loaded messages
- **THEN** no question is asked, no room history request is sent, and the thread buffer of `$root` opens on the reply

#### Scenario: Thread root passed without finding it
- **WHEN** the chosen pinned reply's root `$root` is not loaded
- **THEN** no room history is loaded looking for `$root`, so `The pinned message was not found in the room timeline` is never shown for it

#### Scenario: Thread root unavailable
- **WHEN** the root of the chosen pinned reply is not loaded and fetching it fails
- **THEN** `The thread of the pinned message is not available` is shown and no thread buffer opens

## REMOVED Requirements

### Requirement: Load history to reach a pinned message
**Reason**: The question and the paging back from the live end are replaced by one context request around the pinned message (issue #321).
**Migration**: See "Reach an older pinned message".

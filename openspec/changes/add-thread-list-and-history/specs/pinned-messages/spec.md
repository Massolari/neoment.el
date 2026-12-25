# Spec Delta

## ADDED Requirements

### Requirement: Pinned thread reply in an older thread page
When a pinned thread reply's thread buffer opens without showing the reply, Neoment SHALL wait for the thread page that is loading, then load older pages of the thread without asking until the reply is shown or the thread ends. Only then SHALL it show `The pinned message was not found in its thread`. This also applies to messages reached from search.

#### Scenario: Thread reply in an older thread page
- **WHEN** the chosen pinned reply is in thread `$root`, which is loaded, and the reply is only in the thread's second page
- **THEN** the thread's first and second pages are loaded, with no question, and point moves to the reply

#### Scenario: Thread reply not in the whole thread
- **WHEN** the thread root is loaded and the reply is in none of the thread's pages
- **THEN** `The pinned message was not found in its thread` is shown after the last page

#### Scenario: Server without thread history
- **WHEN** the server does not support thread history and the thread buffer does not show the reply
- **THEN** `The pinned message was not found in its thread` is shown, as before

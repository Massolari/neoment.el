## ADDED Requirements

### Requirement: Forwarded player keys
While `neoment-player-forward-keys` is non-nil (default), every unmodified key typed in `*neoment-player*` SHALL be sent to mpv as that key, so mpv's bindings, including the user's `input.conf`, apply. Forwarded keys are printable characters, `SPC`, `RET`, `TAB`, `DEL`, the arrow keys, `Home`/`End`, `PgUp`/`PgDn` and `F1`–`F12`. Keys mpv cannot act on without a window (fullscreen, stats overlay, on-screen display) have no visible effect.

#### Scenario: Speed key
- **WHEN** the user presses `]` in the player buffer
- **THEN** mpv receives the key `]` and the displayed speed changes

#### Scenario: Special key
- **WHEN** the user presses `<left>`
- **THEN** mpv receives the key `LEFT`

### Requirement: Player keys kept by Emacs
Keys typed in `*neoment-player*` with `C-` or `M-` modifiers SHALL NOT be forwarded to mpv and keep their Emacs meaning. `q` SHALL NOT be forwarded: it stops the player and closes the window.

#### Scenario: Chord not forwarded
- **WHEN** the user presses `C-x`
- **THEN** nothing is sent to mpv and Emacs handles the prefix

#### Scenario: Quit
- **WHEN** the user presses `q`
- **THEN** the player stops and its window closes

### Requirement: Player keys without forwarding
When `neoment-player-forward-keys` is nil, only the dedicated bindings `SPC` pause, `<left>`/`<right>` seek, `[`/`]` slower/faster, `=` reset speed and `q` stop SHALL apply in `*neoment-player*`.

#### Scenario: Forwarding disabled
- **WHEN** `neoment-player-forward-keys` is nil and the user presses `m`
- **THEN** nothing is sent to mpv

## REMOVED Requirements

### Requirement: Key forwarding
**Reason**: Its description exceeded the 500-character limit of strict validation; it is split into requirements that each state one behavior, with no change in behavior.
**Migration**: See the ADDED requirements "Forwarded player keys", "Player keys kept by Emacs", "Player keys without forwarding", which hold its text and all of its scenarios.

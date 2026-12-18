# Spec Delta

## MODIFIED Requirements

### Requirement: Quit stops helper processes and timers
`neoment-quit` SHALL delete a running audio playback process and a running desktop notification process, cancel the pending UI render timer, hide and delete the media popup, and cancel a pending login (the SSO listener and its timer, or OAuth device polling). No Neoment timer or process SHALL remain after it returns.

#### Scenario: Audio playing
- **WHEN** an attachment is playing in `mpv` and the user runs `neoment-quit`
- **THEN** the `mpv` process and its `*neoment-mpv*` buffer are gone

#### Scenario: Audio player open
- **WHEN** the audio player is playing a voice message and the user runs `neoment-quit`
- **THEN** the `mpv` process, its control connection and the `*neoment-player*` buffer are gone, and its control socket directory is deleted

#### Scenario: Login pending
- **WHEN** an SSO login waits for the browser, or an OAuth device login is polling, and the user runs `neoment-quit`
- **THEN** the SSO listener and its timer, or the polling timer, are gone

#### Scenario: Render pending
- **WHEN** a UI render is scheduled and the user runs `neoment-quit`
- **THEN** the render does not run afterwards and no buffer is recreated

#### Scenario: Popup shown
- **WHEN** a reaction popup is shown and the user runs `neoment-quit`
- **THEN** the popup buffer is gone and its animated image no longer plays

# Spec Delta

## MODIFIED Requirements

### Requirement: Quit stops helper processes and timers
`neoment-quit` SHALL delete a running audio playback process and a running desktop notification process, cancel the pending UI render timer and media popup timer, and cancel a pending login (the SSO listener and its timer, or OAuth device polling). No Neoment timer or process SHALL remain after it returns.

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

## ADDED Requirements

### Requirement: Quit ends network requests and connections
`neoment-quit` SHALL end every HTTP request Neoment has in flight, including requests url.el sends to follow a redirect, and close every connection Neoment opened to the homeserver, including connections kept open for reuse between requests, with either HTTP backend. A request waiting for a token refresh SHALL NOT be sent afterwards. A pooled connection that another package's request is using at that moment, and that package's buffer, SHALL be left alone.

#### Scenario: Requests in flight
- **WHEN** a sync request and other requests, such as a room history request and a media download, are in flight and the user runs `neoment-quit`
- **THEN** none of their processes is live once `neoment-quit` returns

#### Scenario: Idle keep-alive connection
- **WHEN** the `url.el` backend is used, a request to the homeserver has finished and its connection is kept open for reuse, and the user runs `neoment-quit`
- **THEN** that connection is closed once `neoment-quit` returns

#### Scenario: Redirected request
- **WHEN** the `url.el` backend follows a redirect for a request and the user runs `neoment-quit` before the redirected request ends
- **THEN** the redirected request's connection and buffer are gone, and a redirected download writes no file

#### Scenario: Connection used by another package
- **WHEN** another package's `url-retrieve` reuses a pooled connection that Neoment opened, and the user runs `neoment-quit` while that request is in flight
- **THEN** the connection and the other package's buffer stay live

#### Scenario: Request waiting for a token refresh
- **WHEN** the access token is stale, a request waits for its refresh, and the user runs `neoment-quit`
- **THEN** the refresh request is ended and the waiting request is never sent

### Requirement: Requests ended by quit have no effect
Results of requests ended by `neoment-quit` SHALL be discarded: no message SHALL be shown for them, no buffer SHALL be created or redrawn, and no state SHALL change. Requests sent after quit, such as by running `neoment` again, SHALL behave normally.

#### Scenario: Aborted callbacks are silent
- **WHEN** `neoment-quit` ends requests that were in flight
- **THEN** no error message is shown for them, no Neoment buffer is created or redrawn, and the sync loop is not restarted

#### Scenario: Restart after quit
- **WHEN** the user runs `neoment-quit` and then `neoment` in the same Emacs session
- **THEN** new requests are sent and their callbacks run normally

#### Scenario: Restart after quit during pending work
- **WHEN** the user runs `neoment-quit` while a token refresh, a media download, a display name fetch or a reply fetch is in flight, and then runs `neoment` in the same Emacs session
- **THEN** a request needing a fresh token starts a new refresh and is sent, and the media, display name and replied event are fetched again when needed

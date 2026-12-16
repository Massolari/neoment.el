# Spec Delta

## ADDED Requirements

### Requirement: Ending a request never waits for a name lookup
When a request ends early, because of `neoment-quit`, `neoment-sync-stop` or its timeout, while the host name of its connection is still being looked up, the client SHALL NOT wait for the lookup. The request's buffer SHALL be gone at once, the request SHALL NOT be sent, and its connection SHALL be closed when the connection attempt succeeds or fails. Quitting Emacs meanwhile SHALL NOT ask for confirmation because of that connection.

#### Scenario: Quit while the name server does not answer
- **WHEN** the `url.el` backend is used, a request is waiting for a name server that does not answer, and the user runs `neoment-quit`
- **THEN** `neoment-quit` returns without waiting for the name server, and Emacs stays responsive

#### Scenario: Timeout while the name server does not answer
- **WHEN** the `url.el` backend is used and a request reaches its timeout while its host name is still being looked up
- **THEN** the request fails with a timeout error and Emacs stays responsive

#### Scenario: Lookup ends while the request is being ended
- **WHEN** the host name lookup ends at the same moment as the request is ended
- **THEN** Emacs does not hang

#### Scenario: Lookup ends after the request was ended
- **WHEN** a request was ended during its lookup and its connection is then established or fails
- **THEN** the connection is closed, no HTTP request is sent over it, no message is shown and no callback runs

### Requirement: Ending a request does not send it again
When a request ends early, because of `neoment-quit`, `neoment-sync-stop` or its timeout, the client SHALL NOT send that request again and SHALL NOT open a new connection for it, including when the request was using a connection kept open from an earlier request.

#### Scenario: Quit during a request on a reused connection
- **WHEN** the `url.el` backend is used, a sync request is in flight on a connection kept open from an earlier request, and the user runs `neoment-quit`
- **THEN** the connection is closed and no new connection to the homeserver is opened

#### Scenario: Stop sync during a request on a reused connection
- **WHEN** the `url.el` backend is used, a sync request is in flight on a connection kept open from an earlier request, and `neoment-sync-stop` runs
- **THEN** the connection is closed, the request's buffer is gone and no new connection to the homeserver is opened

#### Scenario: Timeout of a request on a reused connection
- **WHEN** the `url.el` backend is used and a request on a connection kept open from an earlier request reaches its timeout
- **THEN** the request fails with a timeout error, the connection is closed and no new connection is opened for that request

### Requirement: Stopping sync ends only the sync request
`neoment-sync-stop` SHALL end the sync request in flight and SHALL NOT end another request, of Neoment or of another package, that now uses the connection of an earlier sync request. With the `url.el` backend, when the sync request was still waiting for the token refresh it started, the refresh SHALL fail at once for every request waiting for it, so that a sync started right after can refresh the token again.

#### Scenario: Old connection used by another request
- **WHEN** the server rejected the access token of a sync request, another request reuses its connection while the token is refreshed, and `neoment-sync-stop` runs
- **THEN** that other request is not interrupted

#### Scenario: Stop and start during the token refresh
- **WHEN** the `url.el` backend is used, a sync request waits for the token refresh it started, and sync is stopped and started again
- **THEN** a new refresh and then a new sync request are sent at once, without waiting for the timeout of the first refresh

## MODIFIED Requirements

### Requirement: Quit ends network requests and connections
`neoment-quit` SHALL end every HTTP request Neoment has in flight, including requests url.el sends to follow a redirect, and close every connection Neoment opened to the homeserver, including connections kept open for reuse between requests, with either HTTP backend. A request waiting for a token refresh SHALL NOT be sent afterwards. A pooled connection that another package's request is using at that moment, and that package's buffer, SHALL be left alone.

#### Scenario: Requests in flight
- **WHEN** a sync request and other requests, such as a room history request and a media download, are in flight, with their host names already looked up, and the user runs `neoment-quit`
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

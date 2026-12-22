# interactive-auth Specification

## Purpose

Completes Matrix User-Interactive Authentication for requests that need the user to prove who they are again, such as logging out other sessions, without storing any secret.

## Requirements

### Requirement: Authentication round
A request sent through User-Interactive Auth SHALL first go out without `auth`. A 401 reply whose body has `flows` SHALL start authentication: the client SHALL complete the next stage of a supported flow and send the same request again with an `auth` object carrying the reply's `session`. A 401 with an `errcode` in reply to a request carrying `auth` SHALL fail with that error. Any other reply SHALL be the result.

#### Scenario: No authentication needed
- **WHEN** the first request succeeds
- **THEN** the caller gets the success and no prompt is shown

#### Scenario: Authentication needed
- **WHEN** the first request returns 401 with `flows` `[{"stages": ["m.login.password"]}]` and `session` `S`
- **THEN** the request is sent again with `auth.session` `S`

#### Scenario: Plain error
- **WHEN** the first request returns 403 without `flows`
- **THEN** the caller gets the error and no prompt is shown

### Requirement: No authentication loop
When a resent request returns 401 with `flows` and its `completed` list did not grow, the client SHALL fail with `Authentication was not completed` instead of running the same stage again.

#### Scenario: SSO confirmed too early
- **WHEN** the user confirms the SSO stage without finishing it and the resend returns 401 with the same `flows` and an empty `completed`
- **THEN** the caller gets `Authentication was not completed` and no new prompt opens

### Requirement: Flow choice
A flow SHALL be usable when all its stages are supported (`m.login.password`, `m.login.sso`) and it starts with the stages in `completed`. When the usable flows have different next stages, the user SHALL pick one with completion, requiring a match, the first in the server's order being the default; `C-g` SHALL cancel. With one next stage it SHALL be used without asking. With no usable flow the client SHALL fail with `The server asks for an authentication this client does not support: <stages>`.

#### Scenario: Pick between password and SSO
- **WHEN** `flows` is `[{"stages": ["m.login.recaptcha"]}, {"stages": ["m.login.sso"]}, {"stages": ["m.login.password"]}]`
- **THEN** the user is asked to pick `Single Sign-On` or `Password`, `Single Sign-On` being the default, and the picked stage is used

#### Scenario: One usable flow
- **WHEN** `flows` is `[{"stages": ["m.login.recaptcha"]}, {"stages": ["m.login.password"]}]`
- **THEN** the password stage runs without asking which method to use

#### Scenario: Unsupported stages only
- **WHEN** `flows` is `[{"stages": ["m.login.email.identity"]}]`
- **THEN** the caller gets an error naming `m.login.email.identity` and nothing is resent

### Requirement: Password stage
The password stage SHALL read the password with hidden input (`Password for <user id>: `) and send `auth` `{"type": "m.login.password", "identifier": {"type": "m.id.user", "user": USER-ID}, "password": PASSWORD, "session": S}`. An empty answer or `C-g` SHALL cancel with `Operation canceled`. A rejected password SHALL fail the request with the server's error, without asking again.

#### Scenario: Password sent once
- **WHEN** the password stage runs and the user types `secret`
- **THEN** exactly one request carries `secret`, with identifier `m.id.user` and the user's id

#### Scenario: Wrong password
- **WHEN** the resent request returns 401 with errcode `M_FORBIDDEN`
- **THEN** the caller gets that error and no new prompt opens

#### Scenario: Cancelled
- **WHEN** the user answers the password prompt with an empty string
- **THEN** nothing is resent and `Operation canceled` is shown

### Requirement: Password confidentiality
The password MUST NOT be stored in any variable that outlives the request, in a file, in the minibuffer history or in a message. The client SHALL clear the password string once the reply to the request carrying it arrived; if that reply never arrives because the client was reset, the string is left to garbage collection.

#### Scenario: Not kept
- **WHEN** a password stage finished
- **THEN** no Neoment variable and no saved file contains the password

### Requirement: SSO fallback stage
The SSO stage SHALL open `<homeserver>/_matrix/client/v3/auth/m.login.sso/fallback/web?session=S` in the browser (over SSH, or when the browser fails, show the URL, copy it to the kill ring and say `(copied to the kill ring)`), then ask `Finished authenticating in the browser? `. A yes SHALL resend with `auth` `{"session": S}`; a no SHALL cancel with `Operation canceled`.

#### Scenario: SSO completed
- **WHEN** the SSO stage runs and the user answers yes
- **THEN** the browser was given the fallback URL with `session=S` and the request is resent with `auth` `{"session": "S"}`

#### Scenario: SSO over SSH
- **WHEN** Emacs runs over SSH and the SSO stage runs
- **THEN** no browser is started, the message shows the fallback URL and the URL is the newest kill ring entry

#### Scenario: SSO declined
- **WHEN** the user answers no
- **THEN** nothing is resent and `Operation canceled` is shown

### Requirement: Prompts outside callbacks
Prompts of an authentication stage SHALL open only after the reply's callback returned, and a round SHALL be dropped without effect when the client was reset (logout, quit, new login) before it continues.

#### Scenario: Logout meanwhile
- **WHEN** the user logs out while the SSO confirmation is pending and then answers yes
- **THEN** nothing is resent

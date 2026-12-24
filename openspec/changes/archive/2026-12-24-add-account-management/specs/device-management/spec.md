# Spec Delta

## ADDED Requirements

### Requirement: Shared account page opening unchanged for sessions
The sessions buffer SHALL open the account page through the same account page opening used by the account management commands, and its URLs, actions, prompts and messages SHALL stay as the other requirements of this capability state, including `The server did not say where to manage sessions` and `<What> on the page that opened, then press g to refresh`.

#### Scenario: Messages kept
- **WHEN** an OAuth session confirms `d` on `ABC` and the metadata has no `account_management_uri`
- **THEN** `The server did not say where to manage sessions` is shown, not the account management wording

#### Scenario: Hint kept
- **WHEN** an OAuth session confirms `x` and the browser opens
- **THEN** `Log out the sessions on the page that opened, then press g to refresh` is shown

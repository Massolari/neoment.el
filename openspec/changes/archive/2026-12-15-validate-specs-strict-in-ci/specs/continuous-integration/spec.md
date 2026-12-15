# Spec Delta

## ADDED Requirements

### Requirement: OpenSpec specs are validated strictly
The CI workflow SHALL validate every main spec and every active (non-archived) change under `openspec/` with OpenSpec's strict mode, and report failure when any of them has a validation error or warning. Informational notes SHALL NOT fail the workflow.

#### Scenario: Specs and changes are valid
- **WHEN** the CI workflow runs and every spec and active change passes strict validation
- **THEN** the validation job is reported as successful

#### Scenario: Strict-only problem
- **WHEN** a spec or active change has a problem that plain validation reports only as a warning, such as a requirement description longer than 500 characters
- **THEN** the validation job fails and the workflow run is reported as failed

#### Scenario: Validation error
- **WHEN** a spec or active change has a validation error, such as a requirement with no scenario
- **THEN** the validation job fails and the workflow run is reported as failed

#### Scenario: Informational note only
- **WHEN** validation reports only informational notes and no errors or warnings
- **THEN** the validation job is reported as successful

#### Scenario: Archived change
- **WHEN** a change under `openspec/changes/archive/` would not pass strict validation
- **THEN** the validation job is not affected by it

#### Scenario: Seeing what failed
- **WHEN** the validation job fails
- **THEN** its log names each failing spec or change and the problems found

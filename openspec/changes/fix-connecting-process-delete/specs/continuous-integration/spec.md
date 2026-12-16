# Spec Delta

## ADDED Requirements

### Requirement: Jobs have a time limit
Every job of the CI workflow SHALL have an explicit time limit of at most 15 minutes. A job that reaches it SHALL be stopped and reported as not successful.

#### Scenario: A job hangs
- **WHEN** a test hangs in a CI job
- **THEN** the job is stopped when it reaches its time limit, instead of after GitHub's default of 6 hours, and later runs on `main` can start

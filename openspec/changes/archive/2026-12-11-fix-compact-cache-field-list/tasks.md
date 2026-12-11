# Tasks

## 1. Spec alignment

- [x] 1.1 Re-check the keys written by `neoment-storage--room-to-json` and `neoment-storage--invited-room-to-json` in `neoment-storage.el` against the field lists in this change's `specs/session-management/spec.md`, and verify every written key is listed and every listed key is written
- [x] 1.2 Next to `neoment-storage-cache-compact-room` in `test/neoment-events-test.el`, add ERT tests for the "Saved room fields" and "Saved invited room fields" scenarios that compare the sorted key list of the saved room and invited room with the spec's lists, and verify they pass with `make test`
- [x] 1.3 Run `openspec validate fix-compact-cache-field-list` and verify it passes

## Workflow follow-up

- Archive the change so the delta replaces the "Compact room cache" requirement and adds "Compact joined room fields" in `openspec/specs/session-management/spec.md`.

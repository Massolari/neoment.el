# Tasks

## 1. Explain the refusal

- [x] 1.1 Add `neoment-preview--not-on-server` and an optional QUESTION argument to `neoment-preview-offer-join` in `neoment-preview.el`. Pass it when `/messages` answers 403, `M_FORBIDDEN`, 404 or `M_NOT_FOUND`. Verify `make compile` passes.
- [x] 1.2 Make the forbidden and not-found tests in `test/neoment-preview-test.el` expect the new question, and keep the not-world-readable tests on the old one. Verify the preview tests pass.

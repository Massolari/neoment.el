# Tasks

## 1. Implementation

- [x] 1.1 In `neoment-events.el`, classify fetch errors with `neoment-events--definite-error-p` (403/404 final) and keep the reply placeholder on transient failures.
- [x] 1.2 Add the `profile-retry-at` cooldown (60 s) for transient display-name failures and clear it in `neoment-events-reset-caches`.
- [x] 1.3 Add tests in `test/neoment-events-test.el`; `make test` passes.

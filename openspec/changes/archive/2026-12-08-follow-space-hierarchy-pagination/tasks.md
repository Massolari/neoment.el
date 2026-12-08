# Tasks

## 1. Follow `next_batch` in the space buffer

- [x] 1.1 In `neoment-space.el`, add the buffer-local load counter `neoment-space--load` and make `neoment-space-reload` increment and capture it before the first request; verify `make compile` and `make lint` stay clean.
- [x] 1.2 Replace the single hierarchy request with a page helper that sends `:query` `((from . <token>))` when a token is given, appends each page's `rooms`, requests the next page while `next_batch` is present and differs from the token just sent, and on the last page does what the old callback did (set `neoment-space--hierarchy`, render with `neoment-space--insert`, set and fetch the avatar); verify the existing tests in `test/neoment-space-info-test.el` still pass with `make test`.
- [x] 1.3 Make every page callback return without requesting, rendering or messaging when the buffer is dead or its `neoment-space--load` differs from the captured value, and show `Failed to fetch space hierarchy: <e>` without rendering on an error of a current load; verify by the tests in 1.4.
- [x] 1.4 Add ERT tests in `test/neoment-space-info-test.el`, mocking `/hierarchy` by the request's `:query` `from`, for each scenario of the delta spec: two pages (two requests, second with `from=t1`, both rooms in the tree), `Loading space...` kept while page two is pending, `d` from point on a page-two room targets it, later-page 500 keeps the previous tree and shows the error, repeated token stops paging, single page sends one request without `from`, killed buffer sends no `from` request and shows no message, a `g` during paging makes the older load stop and not render, and a late older single-page response does not overwrite the newer tree; verify with `make test`.
- [x] 1.5 Update the space section of `README.md` with one sentence saying the space buffer loads every page of the hierarchy before showing the tree; verify the sentence reads correctly in the rendered README.

## 2. Integration check

- [x] 2.1 Run `make all` (compile, lint, test) and `openspec validate follow-space-hierarchy-pagination --strict`; verify both succeed.

## Workflow follow-up

- Archive the change after review, syncing the new `spaces` requirements into `openspec/specs/spaces/spec.md`.

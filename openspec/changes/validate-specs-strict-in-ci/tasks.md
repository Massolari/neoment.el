# Tasks

## 1. Make the tree pass strict validation

- [ ] 1.1 Run `openspec validate --all --strict --no-interactive` (CLI 2.4.1) and fix any spec or active change it reports as failing, including this change itself; verify the command exits 0 and reports 0 failed items
- [ ] 1.2 Update the `## Purpose` of `openspec/specs/continuous-integration/spec.md` so it lists strict OpenSpec validation among the checks CI runs; verify `openspec validate continuous-integration --type spec --strict` still passes

## 2. Add the CI job

- [ ] 2.1 Add an `openspec` job to `.github/workflows/test.yml`: `actions/checkout@v7` (with `persist-credentials: false`), `actions/setup-node` (current major) on Node 22, `npm install -g @fission-ai/openspec@2.4.1`, then `openspec validate --all --strict --no-interactive`; no matrix and no `continue-on-error`. Verify the YAML parses (e.g. `ruby -ryaml -e 'YAML.load_file(".github/workflows/test.yml")'` or `actionlint` if available) and that the existing `test`, `compile` and `lint` jobs are unchanged
- [ ] 2.2 Update the README "Development" section: add `openspec validate --all --strict` to the command list (noting it needs the OpenSpec CLI, pinned in CI to 2.4.1) and mention the new check in the "CI runs ..." sentence; verify the documented command runs as written from the repo root and exits 0

## 3. Integration check

- [ ] 3.1 On the pull request for this change, verify the `openspec` job runs and passes alongside the existing jobs, and its log lists the validated items
- [ ] 3.2 Prove the gate fails on a strict-only problem: on a throwaway commit (or a local copy run with the pinned CLI), pad one requirement description past 500 characters and verify `openspec validate --all --strict --no-interactive` exits non-zero and names that spec; then revert

## Workflow follow-up

- If `main` has branch protection with required status checks, add the `openspec` check to the required list in the GitHub settings after merge.
- Archive the change once merged.

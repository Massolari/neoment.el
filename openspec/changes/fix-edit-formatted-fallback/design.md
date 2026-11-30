# Design

## Context

`neoment-events-event-to-message` computes `formatted` from the outer content. Then, if `m.new_content` exists, it sets `formatted` to `(or new_content.formatted_body formatted)`. A plain-text edit has no `new_content.formatted_body`, so the outer fallback survives. The live handler (`neoment-events--apply-new-content`) assigns `new_content.formatted_body` directly, so it gives nil. See proposal.md for the symptom.

## Goals / Non-Goals

**Goals:**
- Both paths give the same result for the same edit.
- The format check reads the content that supplies the body.

**Non-Goals:**
- Changing how `neoment-events--apply-new-content` works. It does not check `format`; aligning it is left out unless trivial.

## Decisions

- Pick the content once: `source = (or new-content content)`. Compute `body` and `formatted` from `source`, using the existing checks (`format` is `org.matrix.custom.html`, `formatted_body` is a string, it is not `"* "`). This keeps one code path, and the `"* "` check still applies to ordinary messages.
- Alternative: keep the `or` and only clear `formatted` when `new-content` is present. Rejected, because the format check would still read the outer content.
- `body` keeps its current fallback to the outer body when `new_content` has none.

## Risks / Trade-offs

- [An edit whose `m.new_content` has `formatted_body` but omits `format`] → it now shows as plain text. This follows the spec, and well-behaved clients send `format`.

# Design

## Context

`neoment-events-event-to-message` computes `formatted` from the outer content. Then, if `m.new_content` exists, it sets `formatted` to `(or new_content.formatted_body formatted)`. A plain-text edit has no `new_content.formatted_body`, so the outer fallback survives. The live handler (`neoment-events--apply-new-content`) assigns `new_content.formatted_body` directly, so it gives nil. See proposal.md for the symptom.

## Goals / Non-Goals

**Goals:**
- Both paths give the same result for the same edit.
- The format check reads the content that supplies the body.

**Non-Goals:**
- Making other fields (attachment, mentions, thread relation) of a fetched replacement come from `m.new_content`. That is a separate, pre-existing difference.

## Decisions

- Pick the content once: `source = (or new-content content)`. Compute `body` and `formatted` from `source`, using the existing checks (`format` is `org.matrix.custom.html`, `formatted_body` is a string, it is not `"* "`). This keeps one code path, and the `"* "` check still applies to ordinary messages.
- Alternative: keep the `or` and only clear `formatted` when `new-content` is present. Rejected, because the format check would still read the outer content.
- The format check lives in one helper, `neoment-events--formatted-body`, used by both `event-to-message` and `apply-new-content`, so the live and fetched paths agree.
- `neoment-events--new-content` returns `m.new_content` only when it has a string `body`. Otherwise the edit is ignored on both paths: the live handler drops it, and a fetched event keeps its original content. There is no fallback to the outer `"* "` body.

## Risks / Trade-offs

- [An edit whose `m.new_content` has `formatted_body` but omits `format`] → it now shows as plain text. This follows the spec, and well-behaved clients send `format`.

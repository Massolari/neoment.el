# Design

## Context

`neoment-compose-send-and-close` (`neoment-compose.el`) builds an edit from the compose buffer's relation plist. For an edit of a reply it passes `:reply-sender` only when `neoment-message-replying-to` is a loaded message; a placeholder (`neoment-message-placeholder` non-nil, created by `neoment-events--reply-to` while the replied event is being fetched) has no sender, so `:reply-sender` is nil. `neoment-compose-message-content` then puts only the body mentions in `m.new_content.m.mentions`, and the top-level `m.mentions` is those minus `:replaced-mentions` (the edited version's stored mentions, from #59 / PR #86). The send callback, and later sync, replace the stored mentions with `m.new_content`'s, which is where the sender is lost. See proposal.md for the resulting ping.

The edit buffer starts with the shown version's body (`neoment-message-content`). Neoment writes mentions in that body as literal user ids (`@bob:s`), which `neoment-compose--html-with-mentions` turns into links and mentions; the reply sender is the only mention it adds that is not in the text.

## Goals / Non-Goals

**Goals:**
- An edit sent while the replied message is a placeholder does not drop the replied-to sender from the message's mentions, and does not ping anyone new.
- Keep the change local to the compose module; the loaded-quote path stays as it is.

**Non-Goals:**
- Waiting for or fetching the replied event before sending.
- Replies whose quote was dropped (`replying-to` set to nil after a definitive 403/404 fetch failure): the message struct no longer says it is a reply, so they are treated as plain edits, as today.
- Recovering mentions of messages composed in other clients beyond what the rule below gives.

## Decisions

**Keep the edited version's "non-body" mentions when the sender is unknown.** When the relation is `replace`, the edited message's `replying-to` is a placeholder, and its stored mentions are a list, compute the kept mentions as the stored mentions whose user ids are not matched by `neoment-markdown-mention-regexp` in the edited version's body (`neoment-message-content`). For a reply composed in neoment that is exactly the replied-to sender (or nothing, when the sender was the user or was also named in the body). Pass them to `neoment-compose-send` / `neoment-compose-message-content` through a new `:kept-mentions` keyword; the content function appends them after the body mentions (and after any reply sender), skipping duplicates and the current user, before building `m.new_content`. Because they come from `:replaced-mentions`, the existing `seq-difference` already keeps them out of the top-level `m.mentions`.
- *Alternative: keep every stored mention.* Simpler, but a body mention the user deletes in the edit would stay mentioned. Rejected.
- *Alternative: fetch the replied event (`GET /rooms/{room}/event/{id}`) before sending.* Exact, but makes sending asynchronous with a second failure mode, after the compose buffer has closed. Rejected for a severity-low issue.
- *Alternative: reuse `:reply-sender` with a list.* Overloads a single-user argument and its self/duplicate rule; a separate keyword keeps the documented contract of `:reply-sender` intact.

**Only the placeholder case.** A nil `replying-to` cannot be told apart from a non-reply, and applying the rule to every edit would also keep, for messages from other clients, mentions whose body uses display names. Restricting it to the placeholder keeps existing behaviour and tests (`neoment-compose-edit-no-reply-no-mentions` still holds: no stored mentions, nothing kept) unchanged.

**Stored mentions callback unchanged.** It already copies `m.new_content.m.mentions`, which now include the kept sender, so the issue's second edit (quote loaded) finds `@bob:s` in `:replaced-mentions` and does not list it at top level.

## Risks / Trade-offs

- [The replied-to sender is also named literally in the old body and the user deletes that name in the unloaded edit] → the sender is dropped as before and a later edit can ping them. Rare (requires both conditions while the quote is still loading); accepted.
- [A body mention with trailing punctuation, such as `@bob:s,`, does not match the user id] → that user is kept even if the edit removes it. It is already in the stored mentions, so nobody is pinged; the mention just lingers until the next edit with the quote loaded.
- [A message composed elsewhere whose body names users by display name] → its pill mentions are kept in an unloaded-quote edit. They were already mentioned, so no ping; this is closer to the original than dropping them.

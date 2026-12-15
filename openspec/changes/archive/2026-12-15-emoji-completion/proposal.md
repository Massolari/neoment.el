# Proposal

## Why

The compose buffer completes `@` mentions but not emoji: to insert one the user has to leave the message and use `C-x 8 e`. The emoji table behind the reaction picker is built by hand from `ucs-names`. It holds only single code points, so it has no emoji whose standard form ends in the variation selector U+FE0F. Picking ❤ there sends U+2764 while Element sends ❤️ (U+2764 U+FE0F). Matrix groups reactions by exact key, so the same heart shows as two separate bubbles, and Element's ❤️ gets no name in the reaction popup.

## What Changes

- The emoji table is built from the data Emacs uses for `C-x 8 e` (`emoji.el`, CLDR names), with a fallback to `ucs-names` when that data is unavailable. Keys are the standard emoji strings, including variation selectors and multi-code-point sequences.
- Labels use CLDR short names: `😄 :grinning_face_with_smiling_eyes:` instead of `😄 :smiling_face_with_open_mouth_and_smiling_eyes:`. The reaction picker and the reaction popup show the new labels; their behavior is otherwise unchanged.
- Table order follows the CLDR grouping (smileys first) instead of code point order.
- New: in the compose buffer, typing `:` followed by at least two name characters offers emoji through `completion-at-point`. Choosing one replaces the typed `:name` with the emoji itself.
- The hand-picked code point ranges (`neoment-emoji-ranges`) are removed.

## Capabilities

### New Capabilities
- `emoji-table`: the single emoji table shared by the reaction picker, the reaction popup label and emoji completion: where its entries come from, the label format, the key of each entry and the fallback.

### Modified Capabilities
- `message-compose`: adds the requirement for `:` emoji completion in the compose buffer.

## Impact

- `neoment-emoji.el`: table construction rewritten on top of `emoji.el` (private `emoji--init` / `emoji--all-bases`, present since Emacs 29.1, the package minimum), with a fallback to the current `ucs-names` path.
- `neoment-compose.el`: new emoji completion function added to `completion-at-point-functions` beside the mention completion.
- `neoment-room.el` (`neoment-room-react-emoji`) and `neoment-media.el` (popup label): no code change expected; they read the same table.
- `test/neoment-actions-test.el`: emoji table test expectations change to the new labels; new tests for completion and the heart key.
- The existing requirements "Reactions toggle" (message-actions) and "Hover popups" (room-timeline) refer to "the emoji table" and keep their wording; `emoji-table` now defines it. This avoids touching "Reactions toggle", which the in-progress `custom-emoji-reactions` change also modifies.

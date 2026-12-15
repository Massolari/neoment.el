## MODIFIED Requirements

### Requirement: Open link at point
`o` (or mouse-1) on a spoiler link SHALL show its content in the echo area, and on any other non-`mxc://` link SHALL open the URL with `browse-url`.

#### Scenario: Open a link
- **WHEN** the cursor is on the visible text `docs` of `[docs](https://example.org)` and the user presses `o`
- **THEN** `https://example.org` is opened with `browse-url` and no attachment is fetched

#### Scenario: Reveal a spoiler
- **WHEN** the cursor is on `Spoiler` of `[Spoiler](<the end>)` and the user presses `o`
- **THEN** the echo area shows `the end`

#### Scenario: Open a bare URL
- **WHEN** the cursor is on any character of `https://example.com` in the body `see https://example.com.`, in a room or a thread buffer, and the user presses `o`
- **THEN** `https://example.com` is opened with `browse-url` and no attachment is fetched

#### Scenario: Open with on a bare URL
- **WHEN** the cursor is on `https://example.com` in the body `see https://example.com` and the user presses `O`
- **THEN** the echo area shows `No file to open here` and nothing is fetched, as for a markdown link

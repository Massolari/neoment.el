# Tasks

## 1. README

- [x] 1.1 In the "Not supported" section of `README.md`, rewrite the paragraph so it lists only end-to-end encryption (encrypted rooms are not readable), voice and video calls, pinned messages, server-wide moderation (policy lists, server ACLs, reporting) and room upgrades (Neoment shows an upgraded room's notice with the new room's address, but cannot upgrade a room itself), opening with "Like the original, Neoment does not support", dropping "per-room display names and avatars" and "room settings other than the name and the topic"; verify with `grep -n "per-room display names\|other than the name and the topic" README.md` returning nothing
- [x] 1.2 Check that every room setting the README documents elsewhere (room avatar, join rule, history visibility, guest access, required power levels, read-only, addresses and directory publication, per-room name and avatar) is not listed as unsupported, and verify the section still renders as one paragraph under `## Not supported`

## 2. Checks

- [x] 2.1 Run `openspec validate fix-readme-not-supported --strict` and verify it passes

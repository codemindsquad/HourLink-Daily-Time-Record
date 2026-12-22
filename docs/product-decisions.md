# HourLink beta decisions

The source brief is DTR App Development Plan.docx (22 December 2026), supplemented by the user's confirmed decisions in this conversation.

- Android and responsive web first; the web app also supports iPhone Safari. Native iOS source is included for later builds on macOS.
- The creator manages group details. Every member can invite friends and leave. Only a successful member vote removes someone. Nobody edits another person's DTR.
- Membership supports more than 100 people. Validate groups of 250 members before a broad release.
- Removal votes last 48 hours, require at least half the frozen eligible electorate to vote, and strictly more than two thirds of ballots to say yes. The target is excluded. No early passing. Individual ballots stay private. A failed vote has a seven-day cooldown. A removed member cannot be reinvited in this beta.
- Shared records begin when both the owner and viewer have joined the group. Blocking takes precedence over sharing. Membership changes are enforced on database reads and writes, not just in the interface.
- A single active shift, multiple breaks, server timestamps, retry-safe clock actions, and corrections with reasons. Daily reports split work at midnight in the selected time zone. Records remain self-reported, not certified attendance.
- Google OAuth is being configured by the project owner. Email/password is the fallback. Email confirmation remains enabled.
- January 1 is a private beta target. Store approval and native iOS distribution are separate milestones.

The publishable key in config/supabase.json is intentionally a client configuration value. Server secrets must never be put in Flutter assets, Dart definitions, or source files.

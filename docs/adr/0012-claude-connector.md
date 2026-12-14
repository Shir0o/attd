# ADR 0012: A Read-Write Claude Connector Over the Owner's Drive Files

- Status: Proposed
- Date: 2026-12-14

## Context

The owner wants to ask Claude about attendance and record it in plain words
("mark the Hendersons present for Friday", "who should I check on?") from any
Claude app, without opening the phone app. attd is local-first: the phone keeps
`events.json`, `families.json`, `sessions.json` and `sessions_history.json` and
syncs them both ways with the "Attendance Tracker Data" folder in the owner's
Google Drive, using only the `drive.file` scope. There is no server and no
database, and that should stay true for the app itself.

The owner's other connectors (the campus tracker, Budget) run as Cloudflare
Workers on the free plan. KV reached 90% of the free daily limit on
2026-12-11, so a new connector should use as little KV as it can.

## Decision

1. **Where it runs.** A small Cloudflare Worker in `mcp/`, on the free plan. It
   keeps no copy of attendance data. Each tool call reads the Drive files,
   answers or applies one change, and writes back only the files it changed.
   The phone picks the change up on its next sync, like an edit from a second
   phone.
2. **Sign-in.** MCP OAuth through `@cloudflare/workers-oauth-provider`, with
   Google as the only way in. The Worker asks Google for `openid email
   drive.file` with PKCE, using a web OAuth client in the app's own Google
   Cloud project, because `drive.file` grants access per project. Only the
   Google account named in the `ALLOWED_GOOGLE_EMAIL` secret is accepted; any
   other account's token is revoked and sign-in fails. Google tokens live in
   the encrypted grant, and the MCP token lasts as long as the Google token, so
   a refresh of one refreshes the other.
3. **KV use.** Only the OAuth library uses KV: about one read per request, and
   writes only at sign-in and about once an hour of active use when tokens
   refresh. Attendance data never touches KV.
4. **Tools.**
   - Read: `list_events`, `find_people`, `get_attendance`, `list_sessions`,
     `person_history`, `who_to_check_on` (the app's check-on rules, ported).
   - Write: `mark_attendance` (present, late, absent or clear for one or more
     people on one date; never a future date), `add_person` (a new person,
     optionally added to event rosters), `update_roster` (add or remove people
     from an event's roster).
   - Every write keeps the app's shapes: it bumps the session version, adds a
     history entry with actor "Claude" and keeps the last five versions. It
     re-checks each file's Drive version just before upload and retries once
     if the phone wrote in between.
5. **Left out on purpose.** Deleting people, events or sessions; renames and
   merges; creating or editing events and schedules; labels and notes;
   check-on follow-up ticks and "stop flagging"; handoffs; Sheets export;
   restoring history. Deletes and merges are hard to undo through sync and are
   rare, so they stay in the app. Removing someone from a roster is the only
   removal, and it keeps all of their past marks.

## Consequences

- Sync between the phone and Drive is last-write-wins per session record. If
  the phone has unsynced marks for the same session Claude changes, one side's
  marks can be lost. The handoff import already merges per mark; using that
  merge for Drive sync would close the gap and is a sensible follow-up.
- Setup is manual and the owner's: a KV namespace, a web OAuth client, three
  secrets, the Worker's URL in `mcp/worker/config.ts`, a deploy, then adding
  the connector in Claude. See `mcp/README.md`.
- While the Google consent screen is in Testing mode, Google expires refresh
  tokens after seven days, so the connector needs a reconnect weekly until the
  app is published.
- That a web client in the same project sees files the Android client created
  is Google's documented behaviour for `drive.file`, but it is unverified here
  until the first deploy.

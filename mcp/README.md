# attd connector for Claude

A remote MCP server that lets Claude read and record attendance in the owner's
attd data. It runs as a Cloudflare Worker and works on the same Drive files the
app syncs. See [ADR 0012](../docs/adr/0012-claude-connector.md) for the design.

## Tools

| Tool | What it does |
| --- | --- |
| `list_events` | Events with their schedule and roster size |
| `find_people` | Look people up by name |
| `get_attendance` | Who was present, late, absent or unmarked for an event on a date |
| `list_sessions` | Recent sessions of an event with counts |
| `person_history` | One person's marks over time |
| `who_to_check_on` | The app's "Who to check on" list |
| `mark_attendance` | Mark people present, late, absent, or clear a mark (today or earlier) |
| `add_person` | Add a new person, optionally to event rosters |
| `update_roster` | Add or remove people from an event's roster |

Nothing here deletes people, events or sessions, renames or merges, or edits
events, labels, notes or check-on ticks. Those stay in the app.

Changes reach the phone on its next sync. Sync is last-write-wins per session,
so sync the phone before asking Claude to change a session you just edited.

## Setup

1. `cd mcp && npm ci`
2. Create the KV namespace: `npx wrangler kv namespace create OAUTH_KV`, and
   put its id in `wrangler.toml`.
3. In the Google Cloud project the app already uses, create an OAuth client of
   type **Web application** with the redirect URI
   `https://<your worker host>/callback`. Put its client id in `wrangler.toml`
   as `GOOGLE_CLIENT_ID`.
4. Set your Worker's address as `PUBLIC_URL` in `worker/config.ts`.
5. Set the secrets:
   - `npx wrangler secret put GOOGLE_CLIENT_SECRET`
   - `npx wrangler secret put ALLOWED_GOOGLE_EMAIL` (the one Google account
     allowed in)
6. `npm run deploy`
7. In Claude, add a custom connector with the URL `https://<your worker host>/mcp`
   and sign in with Google.

Keep personal values (your email, your workers.dev subdomain, ids) out of
commits; this repository is public.

## Development

- `npm run typecheck`
- `npm test`

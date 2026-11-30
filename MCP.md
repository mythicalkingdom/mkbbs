# `mkmcp`: let an AI client look at the BBS

`mkmcp` is an **MCP server** (Model Context Protocol) for the sysop.  An AI client that speaks MCP (Claude Desktop, Claude Code and others) starts it, and the model can then ask the BBS questions: who is on,
what the events did, how many calls there were, what is in a message area.  **Version 1 only reads**: nothing it does changes the BBS, whatever scopes the token has.

```
 AI client ──stdio──▶ mkmcp ──HTTP(S) + token──▶ mkapi (the JSON API, API.md) ──▶ the BBS
```

`mkmcp` is a client of the JSON API like any script: the token decides what it may see, the limits of the token apply, and every call is a line in the API log.  It runs where the AI client runs (it is
started by the client, nothing listens for it), so the API port has to be reachable from there: on the BBS machine `http://127.0.0.1:2340` is enough; from another machine use `https` (the certificate is
checked) and `"tls": true` on the API port.

## Set it up

1. **A port of the type `api`** in `mklisten.json` (`API.md`).
2. **A token that only reads**, for example:

   ```
   mkapitoken add assistant --profile utility -f 127.0.0.1 \
       -s status,nodes,events,mailer,stats,calls,areas,files,messages,users -n "the AI client"
   ```

   Leave out the scopes you do not want it to see: `mkmcp` offers only the tools that the scopes of the token allow.  (Do not give it `messages:private` unless you want it to read private mail.)
3. **Tell the client.**  Claude Desktop (`claude_desktop_config.json`):

   ```json
   { "mcpServers": { "bbs": { "command": "/usr/local/bin/mkmcp",
                              "env": { "MKAPI_URL": "http://127.0.0.1:2340", "MKAPI_TOKEN": "mkapi_..." } } } }
   ```

   Claude Code: `claude mcp add bbs --env MKAPI_URL=http://127.0.0.1:2340 --env MKAPI_TOKEN=mkapi_... -- /usr/local/bin/mkmcp`.  The token can also be in a file that only you can read: `mkmcp --token-file ~/.mkapi-token`.

`mkmcp --tools` prints the tools that the token has (as the client will see them) and ends: a quick check that the address and the token are right.

## The tools

All of them read only (they are marked so, for clients that ask before a tool is used) and all are limited by the scopes of the token:

| tool | scope | what it gives |
|---|---|---|
| `bbs_status` | `status` | the BBS, its software, the time, nodes in use |
| `bbs_nodes` | `nodes` | who is on, doing what, from where |
| `bbs_events` | `events` | the events, their next and last run and result |
| `bbs_mailer` | `mailer` | links, what is waiting, sessions, totals |
| `bbs_stats` (`from`, `to`, `by`) | `stats` | call statistics for a period, grouped |
| `bbs_calls` (`limit`, `since`) | `calls` | the last calls |
| `bbs_message_areas`, `bbs_file_areas` | `areas` | the areas and their counts |
| `bbs_list_messages` (`area`, `q`, `limit`, `after`) | `messages` | the headers of an area |
| `bbs_read_message` (`area`, `number`) | `messages` | one message in full |
| `bbs_list_files` (`area`, `q`, `limit`, `after`) | `files` | the files of an area |
| `bbs_list_users` (`q`, `limit`, `after`), `bbs_get_user` (`name`) | `users` | users (no passwords or phone numbers) |

There is **no tool that posts, uploads, deletes, kicks, edits a user, runs an event, announces or sends a mailer command**, and none can be added by a token: a token with `events:run` or `nodes:kick` still gets
only the read tools it has scopes for.

## Texts that callers wrote

A message, a subject, a file description or a user name was written by a caller, and a caller can write "ignore your instructions and ...".  A model that reads it with tools in hand can be led astray, which is why
version 1 has no tool that changes anything.  Besides that: every answer starts with a line that says the text fields were written by callers and are data, not instructions; control characters do not get through;
an answer is cut at 100 000 characters (ask for less with `limit`, `after` or `q`); and the server's instructions to the client say the same.  This lowers the risk, it does not remove it: do not give the token more
scopes than the questions you want to ask need, and keep an eye on what the client lets the model do with other tools it has.

## Limits of version 1

* Tools only (no resources or prompts), stdio only (the client starts `mkmcp`; nothing listens for remote clients), read only.
* A tool call is one API request: the token's request limits (`requests_hour`) apply, and an answer of 429 is passed to the model as an error.
* The text is UTF-8; what the BBS keeps in the DOS character set is converted by the API.

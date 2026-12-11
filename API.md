# The JSON API

An API for the sysop's scripts, dashboards and monitoring: what the BBS is doing now (nodes, events, the mailer), what it did (calls, statistics) and what it has (areas, files, users).
It **reads** with `GET` and `HEAD`; the only things it changes are three actions that the sysop monitor has keys for (run an event now, call a link now, hang up a node, post a message, upload a file) and the QWK packet exchange of a node.  Every action needs its own scope, which `*` does not include.  The design and its reasons are in `API-PLAN.md`.

```
 your script ──HTTPS──▶ mklisten (port of the type "api") ──▶ mkapi (one process for each request) ──▶ the BBS files
                          bad tokens: the login guard           token file apitokens.json, mode 600
```

## Set it up

1. **A port in `mklisten.json`** (the example file has one on 2340):

   ```json
   { "port": 2340, "type": "api", "config": "/bbs/ra" }
   ```

   It listens on `127.0.0.1` unless you say `"bind"` (`"::1"` is loopback too; an IPv6 address needs TLS like any other).  Any other address **needs TLS** (below), or `"insecure": true` if you really want tokens to travel in the clear (the log warns).  The port stays open while
   an exclusive event runs.  `"maxperip"` defaults to 10.  `mkapi` is started from the directory of `mk` (or named with `"mkapi": "/path"` at the top level).

2. **A token** for each program that will call:

   ```
   mkapitoken -c /bbs/ra add dash -s status,nodes,stats -n "the dashboard"
   ```

   prints the token **once** (`mkapi_` and 43 characters).  Only its SHA-256 is kept, in `apitokens.json` in the BBS directory (mode 600).  Lose it and `rotate` makes a new one.

3. **Call it:**

   ```
   curl -H "Authorization: Bearer mkapi_..." http://127.0.0.1:2340/v1/status
   ```

## Tokens: `mkapitoken`

```
mkapitoken [-c config dir] add ID -s scope,scope [-e yyyy-mm-dd] [-f address,net] [-u "User Name"] [-n note] [-q]
mkapitoken [-c config dir] list | revoke ID | rotate ID [-q]
```

* `-e` the last day the token works (none: no end).  `-f` the addresses it may be used from (`10.0.0.0/8` nets understood; none: anywhere).  `-q` prints only the token, for scripts.
* `list` shows scopes, expiry, addresses, the last use (time and address) and never a token.  `revoke` and `rotate` act at once, **no restart**: `mkapi` reads the file at every request.
* `-u "User Name"` names a BBS user **by name**: the token acts for that user (it reads as him, posts and uploads as him, and has his own mail: `self:mail`, `self:delete`).  The `self:` scopes are for
  tokens that name a user.

### Scopes with a parameter

A scope can be made narrower: after the scope comes `=` and the values it is for, joined with `+`.  A value is a number (an area, an event, a node), a range of numbers (`7-9`) or a word (a link address, a field name).
A scope without a parameter is for every value.

| scope | the values | example |
|---|---|---|
| `events:run` | event numbers | `events:run=3+5` |
| `nodes:kick` | node numbers | `nodes:kick=1-4` |
| `messages`, `messages:private`, `messages:post` | message areas | `messages=1+4,messages:post=4` |
| `files`, `files:download`, `files:upload` | file areas | `files=2,files:upload=2` |
| `mailer:poll` | link addresses; `{"all": true}` needs a token that is not limited to links | `mailer:poll=2:250/1+2:250/2` |
| `mailer:control` | the commands `rescan`, `reload`, `hold`, `free` | `mailer:control=hold+free` |
| `users:edit` | the fields: `level flags flagon flagoff city elapsed credit` | `users:edit=city+credit` |
| `announce` | node numbers; an announcement to every node needs a token that is not limited to nodes | `announce=3` |

```
mkapitoken add watcher --profile utility -s nodes,nodes:kick=1-4,events:run=3 -f 10.0.0.5
```

A request for another value is `403 not allowed for <value>` (a good token, so the login guard does not count it).  For the reading scopes the lists of areas show only the areas of the parameter
(`messages=1` and `files=2` give `/v1/areas/messages` and `/v1/areas/files` one area each).  `/v1` shows the scopes as they are written.

**Toss, scan, hatch.**  There is no endpoint for each of these: they are **events** of the BBS (`mkconfig` > Events, a command or a mailer action).  `events:run=<n>` lets a program run the one event that does it.

### Limits of a token

Each token can have limits on what it does; a request over a limit is **`429`** with `Retry-After` (seconds to the end of the hour or day) and `{"error": "the limit of this token is reached: ..."}`.  A limit of 0 is no limit.

| limit | counts | window |
|---|---|---|
| `requests_hour` | every request of the token | the clock hour |
| `actions_hour` | events run, links polled, nodes kicked | the clock hour |
| `posts_day` | messages posted (a duplicate is not a post) | the day (midnight to midnight, local time) |
| `upload_files_day`, `upload_bytes_day` | files uploaded and their bytes | the day |
| `download_bytes_day` | bytes of files downloaded (`HEAD` is not counted) | the day |

The profiles have defaults: **`user`** 600 requests an hour, 60 actions, 50 posts, 20 files and 100 MB uploaded and 500 MB downloaded a day; **`node`** 3000 requests, 600 actions, 5000 posts, 200 files, 1 GB up and 2 GB
down; **`qwk`** 600 requests an hour (the QWK packets have their own limits); **`utility`** and tokens without a profile have none.  A limit that is set for the token wins over the default:

```
mkapitoken add anna --profile user -u "Anna Smith" --limits posts_day=10,upload_bytes_day=0   (at most 10 posts a day, no limit on upload bytes)
mkapitoken limit anna posts_day=20          change a limit of a token that is there (at once, no restart; 0 = no limit)
mkapitoken usage [anna]                      what the token has used in this hour and day, and its limits
```

The counters are in `apilimits/<id>.cnt` (mode 600), changed under a lock.  A request over a limit is refused before it acts and is not counted; what was done is counted when it was done.  A 429 is not kept for an
`Idempotency-Key` (the same request goes through when there is room), and a replay of a kept answer does not count as a post again (it still counts as a request).  The limits are fixed windows (a
client can use a full allowance on each side of midnight).

### Profiles

A token is made for one kind of client.  `--profile` gives it the scopes of that kind, checks what it needs, and keeps it from getting more than the kind should have:

| profile | for | starts with | needs |
|---|---|---|---|
| `user` | a person who reads and posts messages and files as himself | `areas, messages, messages:private, messages:post, files, files:download, files:upload` | `-u "User Name"` |
| `qwk` | a QWK node | `qwk, qwk:reply` | `-u` (the user of the QWK node), `-f` |
| `node` | another network node that reads and writes messages and files | `areas, messages, messages:post, messages:sender, files, files:download, files:upload` | `-u` (the user it acts as), `-f` |
| `utility` | a trusted program of the sysop | nothing: `-s` names what it may do | `-f`, `-s` |

```
mkapitoken add anna    --profile user    -u "Anna Smith" -n "her reader"
mkapitoken add hubnode --profile qwk     -u "Hub Node" -f 203.0.113.9
mkapitoken add ops     --profile utility -s nodes,nodes:kick,events:run -f 10.0.0.5
mkapitoken add ops2    --profile user    -u "Anna Smith" -x files:upload        (the profile without one scope)
mkapitoken profiles                                                                (what each one is)
```

* `-s` **adds** scopes to those of the profile and `-x` takes some away; a scope that the profile does not allow (`*` or an action for a `user`, anything but QWK for a `qwk`) is refused.  A `utility` takes any scope.
* `-f` (the addresses the token may come from) is required for `qwk`, `node` and `utility`; `--anywhere` says on purpose that it may come from anywhere.
* The profile is **kept in the token and checked at every request**: a scope that is written into `apitokens.json` by hand but that the profile does not allow does nothing.
* A token **without a profile** (made before profiles, or `-s` alone) works as before.  `mkapitoken list` shows the profile.

**Scopes** (an endpoint needs its scope; `*` is all of them):

| scope | for |
|---|---|
| `metrics` | `/v1/metrics` (Prometheus text) |
| `status` | `/v1/status` |
| `nodes` | `/v1/nodes` |
| `events` | `/v1/events` |
| `mailer` | `/v1/mailer` |
| `stats` | `/v1/stats` |
| `calls` | `/v1/calls` |
| `areas` | `/v1/areas/messages`, `/v1/areas/files` (the areas with their counts) |
| `files` | `/v1/areas/files/<area>` (the files themselves: names and descriptions) |
| `messages` | `/v1/messages/<area>`, `/v1/messages/<area>/<number>` (the public messages: headers and text) |
| `messages:private` | with `messages`: private messages too (netmail, mail between users) |
| `users` | `/v1/users`, `/v1/users/<name>` |
| `users:private` | reserved: nothing in version 1 gives phone numbers or addresses |
| `qwk` | the QWK packet of a node and its acknowledgement (below); the token must name the user of a QWK node (`-u "User"`) |
| `qwk:reply` | uploading a reply packet (`PUT /v1/qwk/reply`, below); the token must name the user of a QWK node; named, not part of `*` (it writes) |
| `events:run` | **action:** `POST /v1/events/<n>/run` (below) |
| `mailer:poll` | **action:** `POST /v1/mailer/poll` (below) |
| `nodes:kick` | **action:** `POST /v1/nodes/<n>/kick` (below) |
| `messages:post` | **action:** `POST /v1/messages/<area>` (below); the token must name a user (`-u`) |
| `messages:sender` | with `messages:post`: the request may set the sender (`"from"`) |
| `files:upload` | **action:** `PUT /v1/areas/files/<area>/<name>` (below); the token must name a user (`-u`) |
| `files:download` | `GET /v1/areas/files/<area>/<name>`: the file itself (below); named, not part of `*` |
| `self:mail` | the user's own mail: `GET /v1/self/mail`, one message, mark as received (below); the token must name a user; part of the `user` profile |
| `self:delete` | the user deletes a message of his own mail (below); named, not part of `*` |
| `users:edit` | **action:** `POST /v1/users/<name>`: change a user (below) |
| `mailer:control` | **action:** `POST /v1/mailer/rescan`, `reload`, `hold`, `free` (below) |
| `announce` | **action:** `POST /v1/announce`: a message to the callers of the nodes (below) |

**The scope `*` is every scope that reads; it never includes `events:run`, `mailer:poll`, `nodes:kick`, `messages:post`, `messages:sender`, `files:upload`, `files:download`, `qwk:reply`, `users:edit`, `mailer:control`, `announce` or `self:delete`.**  A token that may act has to name those scopes, so a dashboard token that was made with `*` cannot hang up a caller.

A request with no token, a token that is not known, expired or used from the wrong address gets **401**, a token without the scope **403**.  The answer never says which check failed.  Both count for the **login guard**
of `mklisten` (`MKLISTEN.md`): five of them from one address within ten minutes block the address for an hour (the machine itself, `127.0.0.1`, is never blocked unless you change `allow`).

## Reading as a user, reading as a utility

A token that **names a user** (`-u`) reads as that user; a token that names none (a trusted utility) reads everything.  For a user token:

* `/v1/areas/messages`, `/v1/messages/<area>...` list and give only the message areas where the user has **read access**; any other area is `404` (as if it was not there).
* `/v1/areas/files`, `/v1/areas/files/<area>` only the file areas the user may **view** (`404` otherwise).
* **Private messages** (scope `messages:private`) are only the user's own: from him or to him.  A utility token with `messages:private` reads all of them.
* the user must be there and not deleted; a token whose user is gone reads nothing (`403`).

### `GET /v1/areas/files/<area>/<name>`  (`files:download`)
The file itself: `application/octet-stream`, `Content-Disposition: attachment; filename="..."`, `Content-Length` (`HEAD` gives the headers).  The name must be one of the files of the area (the list
files and paths are not files: `404`; another case of the name finds the file when it is one file).  A user token needs the user's **view and download access** to the area (`404` / `403`) and the
user's **daily download limit** (K): a file that does not fit is `403`.  A file that is sent counts for the user (download count and K of the day).  Not supported: ranges (a download starts again from the
start).  A utility token (no user) downloads from every area.  `files:download` must be named; `*` does not hold it.  (If the user is on a node while his record is written, his next log-off writes the old counts again.)

## What every answer looks like

* JSON, UTF-8 (the BBS's CP437 text is converted), `Content-Type: application/json; charset=utf-8`, with `Content-Length`, `Cache-Control: no-store` and `Connection: close`.  One request for each connection.
* Times are ISO 8601 with the zone (`2026-11-24T10:15:00-05:00`), days are `yyyy-mm-dd`.
* Errors: `{"error": "..."}` with 400 (bad request or parameter), 401, 403, 404, 405 (anything but GET and HEAD; `Allow: GET, HEAD`), 414, 431.  `HEAD` gives the headers and the length.
* Large answers are paged: `limit` (default 100, at most 1000 or 500 where it says so) and `after`; `next` is what to give as `after` for the following page, `null` on the last one.

## Endpoints

### `GET /v1`
The token's id and scopes, the name of the BBS and the list of paths.  Needs any good token.

### `GET /v1/status`  (`status`)
```json
{ "bbs": "Mythical Kingdom", "software": "Mythical Kingdom Bbs - Version 0.4.1 Alpha", "time": "2026-11-24T10:15:00-05:00", "nodes": { "in_use": 2 } }
```

### `GET /v1/nodes`  (`nodes`)
The nodes in use, as `mkmon` shows them: `node`, `user`, `handle`, `activity` (browsing, file transfer, messages, door, chat, questionnaire, ready, offline mail, connecting, logging in), `port`, `type`, `baud`, `address`,
`since`; and `count`.

### `GET /v1/events`  (`events`)
`available` (false when `mklisten` has no events), `new_logons_refused`, `callers`, `queued`, `running`, `stale` (`mklisten` has not refreshed the file for 15 seconds) and `events`: `number`, `enabled`, `time` (`HH:MM`),
`days` (`sun`..`sat`), `state` (idle, waiting, retry, running, disabled), `exclusive`, `next_in_minutes`, `last_run`, `last_result`, `errorlevel`, `action`.

### `GET /v1/metrics`  (`metrics`)
The numbers of the BBS as **Prometheus text** (`text/plain; version=0.0.4`), for a scrape job; not JSON.  Counters (`_total`) are sums over all the monthly statistics files; the rest are gauges.

| metric | what |
|---|---|
| `mkbbs_info{version,bbs}` | always 1 |
| `mkbbs_nodes_in_use`, `mkbbs_nodes_activity{activity}` | nodes with a caller or a connection, and by what the caller does |
| `mkbbs_calls_total{result}` | `ok`, `failed`, `no_logon` |
| `mkbbs_call_minutes_total`, `mkbbs_upload_files_total`, `mkbbs_upload_kbytes_total`, `mkbbs_download_files_total`, `mkbbs_download_kbytes_total`, `mkbbs_messages_total` | caller activity |
| `mkbbs_calls_today`, `mkbbs_failed_logons_today`, `mkbbs_callers_today` | since midnight |
| `mkbbs_events_up`, `mkbbs_events_stale`, `mkbbs_new_logons_refused`, `mkbbs_event_callers`, `mkbbs_events_queued`, `mkbbs_events_running` | the event scheduler of `mklisten` (the others are there only when `events.info` is) |
| `mkbbs_event_enabled`, `mkbbs_event_last_result`, `mkbbs_event_next_minutes` `{event}` | each event |
| `mkbbs_mailer_up` | 1 when `mkbink` answers on its control socket |
| `mkbbs_mailer_calls_total{result}`, `mkbbs_mailer_bytes_total{direction}`, `mkbbs_mailer_files_total{direction}`, `mkbbs_mailer_sessions{direction}` | the mailer |
| `mkbbs_mailer_link_failures`, `_link_waiting_files`, `_link_waiting_bytes` `{link}` | each link |

Prometheus: `bearer_token_file` with a token made by `mkapitoken add prom -s metrics`, `metrics_path: /v1/metrics`.  Alerts worth having: `mkbbs_events_stale == 1`, `mkbbs_mailer_up == 0`, `increase(mkbbs_calls_total{result="failed"}[10m]) > 5`.

### `GET /v1/mailer`  (`mailer`)
What the mailer (`mkbink`) says on its control socket; nothing is sent to it.  `{"running": false}` when there is none, otherwise `me` (address, name, sysop, started, port, version), `statistics` (calls, ok,
failed, answered, bytes and files sent and received), `links` (address, name, host, flags, poll minutes, state, failures, `next_call`, `last_result`, waiting files and bytes, `last_call`) and `sessions` (id, direction,
remote, system, sysop, location, started, state, bytes and files).

### `GET /v1/stats?from=&to=&by=`  (`stats`)
What `mkstats` reports, from `stats/YYYY-MM.tsv`.  `from` and `to` are days (default: the first of this month to today).  `by` is `day`, `hour`, `node`, `label`, `port`, `user`, `result` or `type`.

```json
{ "from": "2026-11-01", "to": "2026-11-30", "files": 1,
  "totals": { "calls": 412, "logons": 380, "failed": 9, "no_logon": 23, "minutes": 5120.4, "upload_files": 14, "upload_k": 3300, "download_files": 98, "download_k": 41200, "messages": 77,
              "callers": 41, "longest_minutes": 85.2, "busiest_hour": 21, "busiest_day": "2026-11-14" },
  "by": "user", "rows": [ { "user": "Ann", "calls": 30, "logons": 30, ... } ] }
```

### `GET /v1/calls?limit=&since=`  (`calls`)
The last calls, newest first (`limit` default 50, at most 500).  `since` is a day or a unix time.  Each: `start`, `end`, `node`, `type`, `label`, `port`, `address`, `user`, `result` (ok, failed, nologon), `seconds`,
`upload_files`, `download_files`, `upload_k`, `download_k`, `messages` and, for a failed log-on, `reason`.

### `GET /v1/areas/messages`  (`areas`)
Every message area: `number`, `name`, `type` (local, echomail, netmail), `base` (the kind of base: H Hudson, S Squish, J JAM, F Fido `*.msg`, M Merlin, Y Synchronet, W Wildcat 3.x, V Wildcat 2.6 (read only)), `messages`, `highest` (null when the base cannot be opened).

### `GET /v1/areas/files`  (`areas`)
Every file area: `number`, `name`, `available` (false when its directory is not there), `files` (on the disk), `listed` (in `files.bbs`), `bytes`, `newest`.

### `GET /v1/areas/files/<area>?q=&limit=&after=`  (`files`)
The files of one area, sorted by name without regard to case: `name`, `description` (from `files.bbs`; continuation lines are joined with a line feed; `null` for a file the list does not name), `size`, `date`.
A file the list names that is not on the disk is left out.  `q` searches names and descriptions; `after` is the name the page before ended with (`next`).  An area that is not there: 404.

### `GET /v1/messages/<area>?q=&limit=&after=`  (`messages`)
The headers of the messages of an area, by number: `messages` (each: `number`, `from`, `to`, `subject`, `date` (`yyyy-mm-dd`), `time` (`HH:MM`), `private`, `received`, `local`, `reply_to` (the number of the message it
answers, or null)), `count` and `next` (the number to give as `after` for the following page, null on the last).  `limit` default 100, at most 500; `q` searches subject, sender and recipient (any case).
**Deleted messages are never shown; private ones only to a token with `messages:private`** (with the plain scope the list leaves them out and a request for one is a 404).  A message base that cannot be opened: 404.

### `GET /v1/messages/<area>/<number>`  (`messages`)
One message: the header of the list, and `area`, `see_also`, `origin_address` and `destination_address` (`zone:net/node.point`, or null), `kludges` (the control lines of a Fido message without their ^A),
`text` (the message text; the BBS's CP437 is converted to UTF-8, lines are separated by a line feed, a line that was wrapped by the base is joined again) and `truncated` (true when the text was cut at 200000
characters).  Reading a message through the API does **not** mark it as read or change anything.

### `GET /v1/users?q=&limit=&after=&deleted=1`  (`users`)
`users`, `count`, `next`.  Each: `number` (the position in the user file: it changes when `mkuserpack` packs the file, see `MAINT.md`), `name`, `handle`, `city`, `level`, `calls`, `first_call`, `last_call`, `upload_files`, `download_files`,
`upload_k`, `download_k`, `messages`, `deleted`, `qwk_node`.  No passwords, no phone numbers, no street addresses.  **Deleted users are hidden** unless you ask with `deleted=1`.  `q` searches names and handles.

### `GET /v1/users/<name>`  (`users`)
One user by name (any case, URL encoded: `/v1/users/Mark%20May`); 404 when there is none.

## QWK packets for a node

A **QWK node** (a user record with the QWK Node flag: `NETWORKING.md`) can take its packet with two requests.  The token names the node's user (`mkapitoken add node5 -s qwk -u "Chuck Ebenschweiger" -f 203.0.113.0/24`);
the node gets what `mk -Q` would give it: the areas of its **offline mail** (what it chose, or what the sysop set), its packet type (QWK) and packer, its limits.  The flag is checked at every request.

| request | |
|---|---|
| `GET /v1/qwk` | the node, `bbs_id`, `packet_type`, its `conferences` (number, name), `limits` (`max_packet` 10 MB, `max_reply` 5 MB, `keep_days` 7, `messages_per_packet`) and `waiting` (the packet that waits for its acknowledgement: `id`, `messages`, `bytes`, `since`, or null) |
| `GET /v1/qwk/packet` | **step 1.**  `200`, `application/zip`, the body is `<BBSID>.QWK`; headers `X-QWK-Packet` (the id), `X-QWK-Messages`, `X-QWK-SHA256` (hex), `Content-Disposition`.  **Nothing is marked as sent.**  **`204`** with `X-QWK-Packet: none` when there is nothing new.  A packet that is waiting is sent **again, the same** (same id, same bytes); `?rebuild=1` throws it away and builds a new one.  `HEAD` makes the waiting packet the same way and sends the headers only |
| `POST /v1/qwk/packet/<id>/ack` | **step 2**, when the node has the file: the last-read pointers move and the waiting packet is deleted: `{"acknowledged": true, "packet": "<id>", "messages": n}`.  The same acknowledgement again (a lost answer) is `200` with `"already": true`.  An id that was never waiting: `404`; a packet that expired: `410`; **`409`** when the node's pointers are not where they were when the packet was made (it fetched by Telnet meanwhile, or the sysop reset them): nothing moves, the packet is dropped, the next `GET` builds a new one |

* **The size limit.**  A packet is at most `max_packet` bytes (and the node's own `messages_per_packet`); what does not fit **waits for the next packet**: ask again after the acknowledgement until `204`.  Change the limits in
  the `"qwk"` object of `apitokens.json` (`{"qwk": {"max_packet": 5000000, "keep_days": 14}}`); `mkapitoken limits` shows what is in effect.
* **Expiry.**  A packet that is not acknowledged within `keep_days` is dropped at the next request of the node; its acknowledgement is then `410`.
* **One request at a time for a node** (`423` while another one is running).  The state is in `qwkapi/<user>/` in the BBS folder (the waiting packet, its state file, `acked.log`).
* **The reply packet.**  `PUT /v1/qwk/reply` (scope **`qwk:reply`**): the body is the reply packet, `<BBSID>.REP`, a ZIP (`Content-Type: application/zip` or `application/octet-stream`; at most `max_reply`,
  5 MB by default: `413` over it).  It is posted **as the node**: its write access decides where, a conference it may not post in is refused (and said so), and its **control messages** (`ADD`, `DROP`,
  `RESET`, `RESETALL`, `CONTROL ON/OFF` to `MK` or `SBBS`: `NETWORKING.md`) are carried out.  The answer:

  ```json
  { "status": "imported", "posted": 2, "refused": 1,
    "areas": [ { "conference": 6, "area": "FIDO-MK", "posted": 2, "duplicates": 0, "moved_to_bad_area": 0, "skipped": 0, "refused": 0, "failed": 0, "reason": "" },
               { "conference": 999, "area": null, "posted": 0, "duplicates": 0, "moved_to_bad_area": 0, "skipped": 0, "refused": 1, "failed": 0, "reason": "the node may not post in this conference (no such area, or no write access)" } ],
    "commands": ["DROP 6: done"] }
  ```

  **Once only:** the SHA-1 of every reply packet goes into `qwkapi/<user>/reply.ledger` (`started`, then `done`).  The same packet again is `{"status": "duplicate"}` and posts nothing, so a node can retry after a lost answer.
  If the BBS stopped in the middle of an import the line stays `started` and the retry is **`409`** ("an earlier upload of this packet did not finish"): nothing is posted twice, the log says how far it got, and the
  sysop looks at the area and removes that line of `reply.ledger` to let the packet through again.  Other answers: `415` (not a ZIP, or another content type), `400` (not a reply packet for this BBS id, or it cannot
  be unpacked), `403` (the token has no `qwk:reply`), `423` (another request of the node is running).
* **A script** (a node that fetches with `curl`; `contrib/qwk/qwk-http-fetch.sh` and `qwk-http-ack.sh` are the working version, installed in `share/mkbbs/qwk`; MK nodes use `transport https` of `mk -G`, `HUBS.md`):

  ```
  curl -sf -D h.txt -H "Authorization: Bearer $TOKEN" -o mail.qwk https://hub.example.org:2341/v1/qwk/packet   # 200: the file; 204: nothing new
  ID=$(awk -F': ' 'tolower($1)=="x-qwk-packet"{print $2}' h.txt | tr -d '\r')
  # check the packet, toss it ... then, only when it is safe:
  curl -sf -X POST -H "Authorization: Bearer $TOKEN" https://hub.example.org:2341/v1/qwk/packet/$ID/ack
  ```

## TLS

* **Native:** `"tls": true` on the port with the `"tls"` section of `mklisten.json` (certificate chain and key, the same ones as for the TLS telnet ports; needs the OpenSSL library `libssl`).  Without the library or
  the files the port is **not opened** and the log says why; the other ports run.

  ```json
  "tls": { "cert": "/etc/letsencrypt/live/bbs.example.org/fullchain.pem", "key": "/etc/letsencrypt/live/bbs.example.org/privkey.pem" },
  "ports": [ { "port": 2341, "type": "api", "tls": true, "config": "/bbs/ra" } ]
  ```

  `curl --cacert fullchain.pem https://bbs.example.org:2341/v1/status -H "Authorization: Bearer ..."`
* **A front end** (nginx, stunnel, HAProxy) on the same machine: keep the api port on `127.0.0.1` and, so the log and the token's address list see the real caller, send the PROXY protocol and say `"proxy": true`
  (this needs `"bind": "127.0.0.1"`, as for the other ports).

## Logging, and what to watch

* Every request is one line in the `mklisten` log: `api: <token id> <address> GET /v1/status 200`.  The token itself is never logged.  A line `api request ended (exit 88)` is a refused token.
* `apitokens.use` (next to the token file) has the last use of each token; `mkapitoken list` shows it.
* The token file only has hashes, but it names who may call and from where: it is in the BBS directory, so a backup of that directory holds it; keep such copies private.  Give each program its own token with the least scope it needs.
* Tokens do not expire unless you set `-e`; rotate the ones of people who leave.

## Actions

What the sysop monitor does with a key, for a script.  Each is a `POST` with the scope of its own; each leaves a line in the `mklisten` log with the token id (`api: action: node 3 (Mark May) was hung up (asked for by token ops)`).

| request | scope | what it does |
|---|---|---|
| `POST /v1/events/<n>/run` | `events:run` | runs event `n` now, as the `R` key of `mkmon` does (the request goes to `mklisten` in `events.cmd`).  `202 {"queued": true, "event": 1}`.  `404` no such event, `503` the scheduler is not running (`events.info` is missing or older than 15 seconds).  No body |
| `POST /v1/mailer/poll` | `mailer:poll` | calls a link now (the mailer ignores its retry wait and a hold).  The body is JSON: `{"link": "1:110/290"}`, or `{"all": true}` for every link that has mail waiting.  `200 {"ok": true, "reply": "..."}` with what the mailer answered; `404` the address is not a link, `409` the mailer refused (nothing waits), `400` bad body, `503` no mailer, `504` it did not answer |
| `POST /v1/nodes/<n>/kick` | `nodes:kick` | hangs up the caller on node `n` (the `K` of `mkmon`).  `200 {"kicked": true, "node": 3, "user": "Mark May"}`; `404` no caller on that node, `502` the node did not answer.  No body |

```
curl -X POST -H "Authorization: Bearer $TOKEN" https://bbs.example.org:2341/v1/events/2/run
curl -X POST -H "Authorization: Bearer $TOKEN" -d '{"link": "1:110/290"}' https://bbs.example.org:2341/v1/mailer/poll
```

### `POST /v1/messages/<area>`  (`messages:post`)

Posts a message **as the user that the token names** (`mkapitoken add poster -s messages:post -u "Mark May"`): the name on the message is that user's, and it is posted only where that user could write when calling
(the write security of the area: level and flags).  A token that names no user, a user who is not there or is deleted, and a user without write access are all `403`.  The body is JSON:

```json
{ "to": "All", "subject": "Hello from a script", "text": "first line\nsecond line", "private": false }
```

`subject` and `text` are needed; `to` is `All` unless it says more; `private: true` needs `to` to be a user of this BBS.  The area decides whether it takes public and private messages (as at the prompt: an area that takes
only one kind makes the message that kind, and one that takes neither is `403`).  Netmail areas are not served (`400`: a netmail needs an address).  The text is UTF-8 and becomes the DOS character set of the message
base (what it has no place for becomes `?`), a line of more than 78 characters is broken at a blank, 500 lines and 100 000 bytes at most.  A message in an echo area gets the tear line and origin of the area
as a message typed at the BBS would.

**Setting the sender (`messages:sender`).**  A token with this scope too (`-s messages:post,messages:sender -u "Gateway"`) may add `"from": "Some Name"` to the body (35 characters at most):

* a name that is a **user of the BBS** (any case) posts as that user, with that user's access (so it needs the write access of *that* user, not of the token's user);
* **any other name** is posted as it is, with the access of the token's user: for a gateway or a bot that speaks for people who have no account.

Without the scope a `from` is `403` and nothing is posted.  The scope lets the token write in the name of any user (the sysop's too), so give it to few programs and only with `-f` (the addresses it may come from).
The log line says both names: `api: action: message 58 posted in area 1 as Gateway Bot by the user of the token Mark May (token gw)`.

`201 {"posted": true, "area": 1, "number": 57, "from": "Mark May", "to": "All", "private": false}`; the number is the one to read it back with (`GET /v1/messages/1/57`).

**`msgid` and `reply` (with `messages:sender`).**  A gateway that passes on a message it got elsewhere keeps the message's identity: `"msgid": "1:110/290 3a5f7c01"` and `"reply": "2:250/1 00ab12cd"`
(the MSGID of the message that is answered) are put at the top of the text as the kludge lines `MSGID:` and `REPLY:` (one line of printable ASCII, 120 characters at most; `403` without the scope).  They work in echomail and in local areas (not netmail: it is not served); in a local area the
kludge lines are stored and an offline reader that keeps them (QWK networks) passes them on, nothing else reads them.  `mktoss` keeps the MSGID of a message when it scans it out, so the message leaves with the identity it came with and the systems behind us drop it as a duplicate; without `msgid` the scan makes
a new one (our address and a serial that never repeats).  With a `msgid` the dupe check below is by the MSGID in the area (the same MSGID in any case is the same message, whatever the words); in an echomail area **also**
`dupe.mk` of the tosser (in its inbound directory, as `mktoss` keeps it: 14 days) is asked as well: a message that came in with that MSGID is `200 {"posted": false, "duplicate": true, "number": null}`, and the
MSGID of a message that is posted is entered there, so that it is dropped if it comes back from the network.  `GET /v1/messages/<area>/<number>` shows the kludge lines.  The check is off with `--dupes off`.

**Dupe check.**  The same message again is not posted again: the area, the sender, the recipient, the subject, private or not, and the text (the case of the names and blanks at the ends of lines do not count)
make a key, kept 15 days in `apidupe.dat` in the BBS directory (mode 600, locked while a request checks and posts, so two at the same moment are not both posted).  The answer for a duplicate is
**`200 {"posted": false, "duplicate": true, "area": 1, "number": 57}`** with the number of the message that is there, so a client that retries or a gateway that sees its own message come back can treat it as done.
Another text, subject, recipient, area or sender is a new message.  The check is **on** for every token except those of the `utility` profile (a program that posts "Daily status: all green" every day would
be refused); `mkapitoken add ... --dupes on|off` decides for one token, and `mkapitoken list` says what it is.  It is not the dupe check of the tosser (which looks at MSGIDs of packets) and not the
`Idempotency-Key` (which is for the retry of one request): a message that is posted by a different token with the same content is a duplicate too.  Every post is a line in the log
(`api: action: message 57 posted in area 1 as Mark May (token poster)`).  **A post is not idempotent**: if the answer is lost, look at the area before you send it again.

```
curl -X POST -H "Authorization: Bearer $TOKEN" -d '{"subject": "Backup done", "text": "all green"}' https://bbs.example.org:2341/v1/messages/3
```

### `PUT /v1/areas/files/<area>/<name>`  (`files:upload`)

Puts a file into a file area **as an upload of the user that the token names** (`mkapitoken add uploader -s files:upload -u "Mark May" -f 10.0.0.0/8`).  The body is the file itself (`Content-Length`, no
multipart, no chunked body); `?description=` carries the description (URL encoded UTF-8; `%0A` between lines; 10 lines of 60 characters at most).

```
curl -X PUT -H "Authorization: Bearer $TOKEN" --data-binary @report.zip \
     "https://bbs.example.org:2341/v1/areas/files/3/report.zip?description=Monthly%20report%0Afor%20May"
```

It goes through **the same checks as a caller's upload** (`UPLOADS.md`), one policy for both:

* the user needs the area's upload security and the area must allow uploads (`403` otherwise);
* the name is made safe (only `A-Z a-z 0-9 . _ - +`, other characters become `_`, no leading dot, 64 characters); a name that is in the area already is `409`; an empty file or a name with nothing left is `400`;
* the limit of the area (`maxsize` in `uploads.cfg`; 100 MB when none, whichever is less) is **checked before the body is read**: `413`; not enough free disk (`minfree`): `507`;
* the test of the file's type and the scanner (in the sandbox when it works): a file that fails is `422` with the words of the tool, and goes to the quarantine with a `.why` note that names the user; a scanner that
  itself fails is `503` (or lets the file in when `scanfail = accept`);
* the description is the one in the request; without one `FILE_ID.DIZ` of the archive (the type's `diz` command), else "(no description)"; an area with `ask = never` always takes the DIZ;
* it is listed in `files.bbs` (or the PCBoard DIR file of the area) and counted for the user (upload count and K).

`201 {"stored": true, "area": 3, "name": "report.zip", "size": 12345, "description": ["Monthly report", "for May"]}`; `name` is the name it got.  The line in the log:
`api: action: file report.zip (12345 bytes) uploaded to area 3 as Mark May (token uploader)`.  What an API upload does **not** do: run the `upload` hook of `extensions.cfg` (it needs a session), and give time back (nobody is on line).

A token for these should be made with the least it needs: `mkapitoken add ops -s nodes,nodes:kick -f 10.0.0.0/8`.

## A token of your own (menu command 176)

A caller can make, renew and delete **his own token** without the sysop: the menu command **176 "Your API token"** (put it on a menu with `mkmenu`; whoever may use the item may do this).  He sees his
tokens, and **C**reates, **R**enews or **D**eletes one; each of these asks for his **password again**.  The token is shown **once** (`mkapi_` and 43 characters) and only its SHA-256 is kept.

* It is a token of the profile `user` for his own name, with the scopes and the limits of the profile (his messages, files and mail; `self:mail`, not `self:delete`).  Its id is `u-<name>`; its note is
  `self-service`: a caller sees and changes only the tokens that this command made, never those that you made with `mkapitoken` for the same user.
* **The data of the menu item** (all optional, separated by blanks): `max=1` (how many tokens he may have, 1 to 5), `days=365` (a token ends after that many days; 0 = no end), `from=10.0.0.0/8,192.168.1.5`
  (the addresses it may be used from; none = anywhere).
* Renewing gives the token a new secret at once (the old one stops); deleting takes it away at once.  Every make, renew and delete is a line in the BBS log (never the token), and a wrong password is one too.
* The sysop sees these tokens with `mkapitoken list` and can revoke them as any other.  The API port still has to be there (`"type": "api"`).

## The user's own mail (`self:mail`, `self:delete`)

For a token that names a user (the profile `user` has `self:mail`).  "Mail" is what the BBS shows at log-on as *your mail*: the messages **addressed to the user**, by his name or his handle, private or not, in every
message area he may read.  These endpoints work for the token's own user only.

| request | |
|---|---|
| `GET /v1/self/mail?unread=1&limit=100&after=3.57` | the mail, by area and number, each header with its `area` and `received`; `unread` is the number of unread messages in all; `next` (`<area>.<number>`) is what to give as `after` for the next page |
| `GET /v1/self/mail/<area>/<number>` | one message in full (as `GET /v1/messages/...`: header, kludge lines, text), when it is **to him or from him**; anything else is `404` |
| `POST /v1/self/mail/<area>/<number>/received` | marks a message **to him** as received (the BBS then no longer reports it as new); marking again is fine |
| `POST /v1/self/mail/<area>/<number>/delete` (`self:delete`) | deletes a message to him or from him |

Sending mail is `POST /v1/messages/<area>` with `"private": true` and `"to"` (scope `messages:post`): it is posted as the user.  Reading does not mark a message as received: the client says so with
`/received` when the user has read it.  Bases with an index of the mail of a name (Hudson, Squish, Fido `*.msg`, Ezycomm) are asked for it; the others (JAM, Merlin, Synchronet ...) are looked through message by message (up to 200 000
in an area, 3 000 messages of mail in all).  The POSTs take an `Idempotency-Key` and count for `actions_hour`.

## More tasks for trusted programs

All of these are actions: named scopes (not in `*`), every one counts for `actions_hour`, takes an `Idempotency-Key`, and leaves a line in the log with the token id.

* **`POST /v1/announce`** (`announce`): `{"text": "The BBS goes down in 5 minutes", "node": 0}` puts a message of the sysop before the callers of every node (`node` 0 or none) or one node: they see it at the
  next key wait (what `mkchatctl announce` does).  200 characters at most (`400`); UTF-8 text.  `{"sent": true, "node": 0}`.
* **`POST /v1/users/<name>`** (`users:edit`): `{"level": 50, "flagon": 5, "flagoff": 7, "city": "Dayton", "elapsed": 0, "credit": 100}` (any of these; `flags` sets all 32 flags as a number).  The name is the
  user's name, not a number.  It is what the scripts of the sysop can do with a user, and **never the password**.  A user who is on a node now is `409` (the change would be lost when the call ends); a user
  that is not there `404`; a field that is not one, or a value out of range, `400` and nothing changes.  `{"user": "Mark May", "changed": ["city", "flagon"]}`.  With `users:edit=city` only the city can be changed.
* **`POST /v1/mailer/rescan`, `/reload`, `/hold`, `/free`** (`mailer:control`): the commands of the mailer that `mkmon` has keys for: look at the outbound again, read the settings again, hold a link
  (`{"link": "2:250/1"}`) until it is freed (or a restart), free it.  The answer is what the mailer says; `503` when there is no mailer.  `mailer:poll` (calling a link now) is the scope of its own.

## Idempotency keys

A request that acts can be **sent again safely** when its answer was lost.  Send the header `Idempotency-Key: <key>` (1 to 64 characters of `A-Z a-z 0-9 . _ : -`; a random UUID is fine) with
`POST /v1/messages/<area>`, `PUT /v1/areas/files/<area>/<name>`, `POST /v1/events/<n>/run`, `POST /v1/mailer/poll`, `POST /v1/nodes/<n>/kick` and the tasks above:

| the same key again... | answer |
|---|---|
| with **the same request** (method, path, query, body) after the first one ended | the **first answer** again, with the header `Idempotent-Replayed: true`; nothing is done twice |
| with **another request** | `422`: a key is for one request |
| while the first one **has not ended** (it is still running, or it stopped without an answer) | `409`: nobody knows whether it did its work, so it is not done again.  The sysop looks at the result and deletes the record in `apiidem/<token id>/` to allow it |
| **no header** | as before: every request acts |

The key belongs to the token (two tokens may use the same key).  Answers of `4xx` are kept (the same request gets the same refusal: use a new key for the corrected request); answers of `5xx` are not (the
request may be tried again with the same key).  Records are files in `apiidem/` in the BBS directory (mode 600), kept 24 hours and taken away when the token next sends a key.  The QWK requests have their own
ledger and need no key.  A different key with the same content is **not** noticed: that is a different request.

```
curl -X POST -H "Authorization: Bearer $TOKEN" -H "Idempotency-Key: $(uuidgen)" -d '{"subject":"Backup done","text":"all green"}' https://bbs.example.org:2341/v1/messages/3
```

## Not in version 1

BBS-to-BBS calls, the user's own profile and offline settings (`self:profile`, `self:offline`), (a user's own token is the menu command 176, above).  The token file already has the `user` field for the callers
who come later, and the plan is in `API-PLAN.md`.

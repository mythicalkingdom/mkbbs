# Ban lists: addresses and names

Two lists, both plain text files you can edit by hand, and one tool, `mkban`, to keep them.

| list | what it bans | who reads it | where it is |
| --- | --- | --- | --- |
| `banip.lst` | addresses and nets (`203.0.113.7`, `203.0.113.0/24`, `2001:db8::/32`) | `mklisten`, before a node is used | in the folder of `mklisten.json`, or the file that `"banlist"` names |
| `banname.lst` | names (the name a caller types at log-on, new or old) | `mk` at the name prompt | in the BBS folder (where `mailer.mk` is) |

The login guard (`MKLISTEN.md`) still blocks an address for an hour after failed log-ons; a ban list is for what you decide yourself and it stays until you take it out (or its end date).
(`trashcan.ctl`, the classic list of words that may not be in a name, still works as before.)

## The format

```
# comment
203.0.113.0/24   until=2027-01-31   # a spam net, until the end of that day
2001:db8::7                         # a scanner
"fake sysop"                        # a name with blanks is in quotes
*admin*          until=2027-03-01T18:30
Bob ?ones
```

* An entry is a pattern, then `until=DATE` (optional), then `# a reason` (optional; it goes to the log and to `mkban list`).
* `until=2027-01-31` holds to the end of that day, `until=2027-01-31T18:30` to that time (local time).  Without it the entry holds until it is taken out.  A date that is not a date makes
  the line count for nothing (an entry that you meant to end must not become one that never does).
* **Addresses:** one address, or a net with `/bits`; IPv4 and IPv6.
* **Names:** the whole name is matched, any case, `*` is anything and `?` one character: `*admin*` bans every name with `admin` in it, `root` only the name `root`.

## mklisten

```
"banlist": "/etc/mkbbs/banip.lst",           the file (default: banip.lst in the folder of the configuration)
"banmessage": "Access from this address is not allowed."
```

A banned address is told the message and cut off before a node is used (the log says `refused 1.2.3.4: banned (203.0.113.0/24: spam net)`).  The file is looked at once a second and read again when it has
changed: **no restart**.  It applies to every port except the sysop port, and it counts the address that the proxy header or the SSH front reports (`maxperip`, the guard and the ban list all see the real caller).

## mk

At the name prompt a name on `banname.lst` gets the same message as a name from `trashcan.ctl` ("Name entered is not acceptable on this system!", prompt 302), no password is asked, the caller is
dropped and the log has `banname.lst: <name> is banned (<entry>: <reason>)`.  It is the name as typed, so it keeps a banned user out as well as a new registration.  The handle field is not asked
at registration, so only the name is checked.

## mkban

```
mkban [-l mklisten.json] [-f file] [-c BBS config dir] ip   add ADDRESS|NET [-d DAYS | -u DATE] [reason ...]
mkban ... ip   del ADDRESS|NET | list | check ADDRESS | purge
mkban ... name add PATTERN [-d DAYS | -u DATE] [reason ...]   (and del PATTERN | list | check NAME | purge)
```

`-l` names the mklisten configuration (`/etc/mkbbs/mklisten.json` by default; the address list is its `"banlist"`), `-f` the list file itself, `-c` the BBS (or `MK`) for the names.  `add` of a pattern that is
there replaces it; comments and other entries stay (the file is replaced as a whole).  `check` says what bans an address or name and exits 0 when it is banned, 1 when it is not; `list` shows the
entries and marks the ones that are over; `purge` takes those out.  `-d 7` is seven days from now.

```
mkban ip add 203.0.113.0/24 -d 30 port scans from this net
mkban name add '*sysop*' pretending
mkban ip check 203.0.113.9
```

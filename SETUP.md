# Getting started: `mksetup`

`mksetup` makes a new BBS that `mk` can run at once, so that you can look at it and decide what to change.  It only **makes**: a folder that has a configuration is never touched (exit 2).

```
mksetup [-d dir] [-n "BBS name"] [-s "Sysop name"] [-l american|english] [-L language dir] [-a FTN address] [-c mklisten.json] [-u] [-p password] [-N] [-y]
```

Without `-y` it asks for the folder (default `/opt/bbs`), the name of the BBS, the name of the sysop and the language, for each that was not given as an option, then whether to make the sysop account and
`mklisten.json`.  With `-y` what is not given is the default (`/opt/bbs`, "My BBS", "Sysop", american, no account, `mklisten.json` made).  `-u` makes the **account of the sysop** and `-p password` gives its password
(4 to 15 characters; without it one is made up); `-N` leaves `mklisten.json` out.

**An FTN address** (`-a 1:2/3`, or `1:2/3.4@fidonet` with a point and a domain; without `-y` it is asked, Enter = none): it becomes the main address of the BBS (`General > Addresses`), the **binkp mailer** and the tosser are switched on (listening on port 24554, domain `fidonet` unless given) and a first `mkbinkcfg` run would work.  The links to the uplink and the echo areas are still to be added in `mkconfig` (`EchoMail`).  Without an address nothing of FidoNet is set up, and switching the mailer on in `mkconfig` without a main address is reported by `mklisten` in its log with the reason.

**The listener of the system** (`-c FILE`, default `/etc/mkbbs/mklisten.json`, the file the package makes from `mklisten.example.json`): when it still has the folder of the example (`"/bbs/ra"`) in its ports, `workdir` and `mailer`, `mksetup` changes those to this BBS (the old file is kept as `FILE.orig`); without `-y` it asks first.  It needs the right to write the file (run it as root, or as the owner of the file); if it cannot, the `sed` command that does the same is shown.  `-c none` leaves it alone.  The folder is made when it is not there; it must not have a configuration (`config.mk`, `messages.mk`, `files.mk`, `bbsconfig.json`).  The name of the folder is limited
(the configuration holds the path of a file area in 50 characters): `/opt/bbs/files/area01/` is fine, a long one is refused with the reason.

## What it makes

| | |
|---|---|
| **the configuration** | `config.mk`, `messages.mk`, `files.mk` and the others, from the defaults of `mkconfig` with: the names, the paths of the folder, the language, new callers at security level 10, zip and unzip as the packers |
| **the language** | `american.lc` (or `english.lc`) and `mkmenu.lc` copied from the compiled files (`-L dir`, else next to the programs, `/usr/local/share/mkbbs/lang`, `/usr/share/mkbbs/lang`) |
| **two message areas** | **General Messages** and **Comments to the Sysop**, both local, Merlin bases (`msgs/gen.mer`, `msgs/sys.mer`), nothing purged by age or count |
| **a file area** | **Example Files** in `files/area01/` with one short file (`readme.txt`) and its `files.bbs` |
| **sample doors** | `games/cowsandbulls.pas`, the Pascal game, on menu key B (command 170), `games/wordguess.lua` with its word lists, the Lua game, on key O (command 177), and `games/doctor.bas`, a talk-it-over program in BASIC, on key K (command 169). The Lua and BASIC ones are made and put on the menu only when the programs were built with those interpreters (`MKLUA.md`, `build.sh`) |
| **the menu** | `menus/top.mnu`: read, post, jump, mail, file list, download, upload, file area, users, who is on, time statistics, page the sysop, the game, version, goodbye; the title and the current areas use `\kY` and `\kZ` (`MKBBS.md`, Menu items) |
| **the screens** | `txtfiles/welcome.asc`, `goodbye.asc` and `newuser1.asc`: one short line each (`Welcome to <name>`, `Thank you for visiting <name>` ...) |
| **the sysop account** (`-u`, `-p`) | a user with the sysop's name and security level 110, written the way `mk` writes a caller (`users.bbs`, `extusers.bbs`, `usersidx.bbs`; the password hashed if the configuration says so): the sysop logs on at once instead of registering |
| **`mklisten.json`** (unless `-N`) | the listener configuration, mode 600: `mk` and the folder, nodes 1-4, a telnet port **2323** and the sysop monitor on **127.0.0.1:2330** with a made-up password (shown once; the file keeps its sha1), logs in `logs/mklisten.log` |
| **the rest** | `newuser.q-a` (the questionnaire of a new caller, only a thank-you line), `limits.ctl` (time and download limits by level), the empty data files (`users.bbs`, `extusers.bbs`, ... so that `mk` keeps them in the folder and not in the directory it was started from), and `node1`, `mail`, `attach`, `sem`, `nodelist`, `tmp` |

Everything is an ordinary file of the BBS: change the settings with `mkconfig`, the menus with `mkmenu`, the screens with `mkdraw` (`.asc` text or `.ans` art), the users with `mkusered`.

## Checking a BBS: `mkcheck`

```
mkcheck [-c config dir] [-l mklisten.json] [-q] [-v]
```

`mkcheck` looks at a BBS and changes nothing.  Each line is `ok` (fine, with `-v`), `info` (good to know), `WARN` (it works, but probably not as you want) or `FAIL` (`mk` will not work, or not for a new caller).
It looks at: the configuration and the folders it names; the language file; **the menus** (every item of every menu reachable from `top`: the menus it goes to, the screens it shows, the programs and games it runs, the
questionnaires, keys used twice, and a way to log off); the files a new caller needs (`newuser.q-a`, `limits.ctl` with a line for the level of a new caller) and the screens `mk` shows; **the message areas** (each
base is opened) and the file area folders; the **user files** (record sizes, `extusers.bbs` and `usersidx.bbs` in step with `users.bbs`, the account of the sysop); the new caller's level against the areas; and the
listener configuration (`mklisten -t`).  The exit code is 0 when there is no FAIL (WARN is possible), 1 when there is no configuration to look at, 2 when something is FAIL.  Run it after `mksetup`, after
editing a menu, and before you put a restored backup into use: `mkcheck -c /opt/bbs`.  On a BBS from DOS days it shows what its menus lead to that was never there.

## Then

```
MK=/opt/bbs mk -L              # log in at the console; the sysop (with -u), or the first caller who registers (name, city, phones, birth date, password)
MK=/opt/bbs mkusered           # without -u: raise the first user to sysop (security level 110)
MK=/opt/bbs mkconfig           # names, areas, security, protocols ...
mklisten -c /opt/bbs/mklisten.json -t  # check the listener configuration, then without -t to let callers in (MKLISTEN.md); change the ports there
```

A new caller starts in the first message area and the first file area (a caller used to start in area 0, which nobody may use).  A data file that belongs in the BBS folder (`users.bbs`, `timelog.bbs` ...) is
made there by `mk`, whatever directory it was started from; only the `exitinfo.bbs` of the node is made in the node's own directory.

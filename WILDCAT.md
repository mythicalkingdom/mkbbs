# Wildcat! 3.x message bases (kind `W`)

`MKMsgWC` (`src/MKMsgWC.pas`) reads and writes the message bases of Mustang Software's Wildcat! 3.0/3.5 (DOS).  It is an ordinary
message base object, so everything that works with the other kinds works with it: reading, posting, scanning, the API, `mkmsgconv`,
`mkbackup`, `mkmaint`.

## Setting it up

In `mkconfig`, message areas, give the area the base type **W**.  The area's *path* and *file id* name the base **without extension**:
path `/wc/msgs/`, file id `msg004` is `/wc/msgs/msg004.dat` and `/wc/msgs/msg004.ix` (Wildcat's name for conference 4).  In the
configuration files the area id is `W/wc/msgs/msg004`.  `mkmsgconv -t W` copies an area of any other kind into a new Wildcat base
(and a Wildcat base into any other kind).

**Close the base in Wildcat first.**  MK takes no locks against a running Wildcat (its network mode is a different locking scheme),
so the base must not be used by Wildcat while MK has it open.  Sharing live is not supported.

## The format

One B-Tree Filer fileblock per conference (`MKBTF`, which is the same code as the `mkbtf` project, does the B-trees).  Record 1 of
the `.dat` is the status record (lowest, highest, active message number); every other record starts a variable length record with
a 247 byte header (`MsgHeaderType` of Wildcat's `GLOTYPE.PAS`) and the text (lines ended by CR, the text ended by Ctrl-Z).  Six keys:
message number; from; to; subject (each: the name packed in 6-bit characters, 19 bytes, and the number); *to* again for messages
that can be received and have not been; the number of a deleted message.  `MKMsgWC.pas` documents the details and `tests/data/wildcat/`
holds real bases made by Wildcat.  An empty base made by MK is byte for byte the same as Wildcat's (`.ix`).

## What is kept, what is not

* Kept: number, from, to, subject, date and time, private, received (with the time), deleted, echo, receipt requested, the number of
  the message answered (`Reference`; the answered message gets "has replies"), text up to 12000 characters (longer text is cut).
* Not kept: addresses (Wildcat had no FidoNet in the base), kludge lines (dropped when posting), cost, see-also links.  `ThreadRef`
  is 0 in every sample and is left alone.
* Deleting a message sets Wildcat's *deleted* flag (and key 6), as the sysop's delete in Wildcat does; it is gone for good when
  Wildcat packs the base.  `mkmaint` does not pack Wildcat bases.
* Last-read pointers are in Wildcat's user database (`ALLUSERS`), which MK does not use; MK keeps its own, and `mkuserpack` has
  nothing to do for a `W` area.
* A Wildcat 3.0 base (key 4 of 4 bytes) and files that cannot be written are read only.  A message number is a Word: 65535 at most.
* No `.DIA` file is made (the samples have none): a crash while writing can leave the base to be repaired with Wildcat's own tools.

## Tests

`build/wctest` (`tests/wctest.pas`): the keys, the sample bases, creating, posting, rewriting, deleting, replies, long text, a check
of every key in the index, and the `.ix` against Wildcat's empty base; `btfcheck.py` of `mkbtf` checks the structure of the files.
`tests/msgconvtest.py` converts between all seven kinds.

## Wildcat 2.6 (kind `V`, read only)

Wildcat 2.6 keeps all its conferences in **one** file, `msgfile.dat` and `msgfile.ix` (256 byte records, five keys; `message.dat` next to
it holds the message counts, MK does not use it).  `MKMsgW2` reads it, one conference per message area: the area's **file id is the
conference letter** (`A`, `B` ...), the path is the directory of the files.  The kind is **read only** because the format was decoded
from samples only (`tests/data/wildcat/msgfile.*`, a small base made with 2.6) and nothing is known about what Wildcat checks when it opens
the file; it is there to be read and to be converted with `mkmsgconv` (as the source; `V` is not offered as a destination).

* The message numbers run through the whole file, so those of one conference have gaps.
* A deleted message is moved by Wildcat into conference **Y** (the wastebasket); there it is an ordinary message, in the other
  conferences nothing is "deleted".
* The text is kept as lines of up to 80 characters, each in a record slot; MK gives them back as lines ended by CR.
* Flags: private, received.  A reply and its original have a "thread" flag that MK does not show (a reply carries no reference to the
  message it answers).  No addresses, no kludge lines, no last-read pointers (as for Wildcat 3.x).
* The name keys (to, from) are packed with the last word first (`MARK MAY` is `MAY MARK`), at most 15 characters: "your mail" uses them.
* Wildcat before 2.6 had another format that is not read.

`build/wc2test` tests the reading on the sample, `tests/wc2convtest.py` converts conferences of it into JAM, Wildcat 3.x and Hudson.

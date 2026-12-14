# nice_bbs

A bulletin board system in BASIC for the MEGA65 R6 with
[NiceMon](https://github.com/MJoergen/NiceMonMEGA65). Callers reach it with
`telnet`, and read and post messages on a wall that is kept on the SD card.

This is V0.3: three callers at once, and no passwords, so anyone can use any name.
**Keep it on your own network**: it is not ready for the Internet.

## Set it up

You need a MEGA65 R6 with NiceMon V3.3.1 or later, an SD card, and a network
cable.

1. Copy `src/bbs.bas` to the card as `NICE/BBS/BBS.BAS`. With a checkout of
   NiceMonMEGA65 beside this one, the network can do it: type `DIR` on the board,
   which mounts the card, and then `make put ETH=IP` on the PC, with the board's
   address in place of `IP`.
2. On the board, type `RUN "BBS/BBS"`.

The BBS asks the network for an address if the board has none. `IP`, typed
before the start, shows the address.

If the start gives `Out of memory`, a program that ran before has lowered BASIC's
`HIMEM`, as the example `MANDELC` does. Type `NEW` and `HIMEM = 121856`, and start the
BBS again.

## The sysop's screen

While the BBS runs, the board's screen shows the callers, the messages, and a log of
what happens. These keys work on the board's keyboard:

| Key | What it does |
|---|---|
| `D`, a number, RETURN | Deletes that message, after a `Y` |
| `R`, a number, RETURN | Reads that message. Any key goes back, or on if it is longer than the screen |
| `T`, a channel, RETURN | Throws out the caller on that channel, the number in the column `CH` |
| `N`, `P` | Older and newer messages |
| `L` | The log on more rows, and back |
| `Q` | Stops the BBS, after a `Y` if someone is on. CTRL-C stops it at once, and leaves the screen as it is, so type `CLS` before another command |

ESC drops a number or a question. Callers do not see a deleted message, and its
number is not used again. It stays in your list as `(deleted)`, and its text stays in
the file.

The log is also written to `NICE/BBS/BBS.LOG`, with the dates. The file only grows, so
delete it now and then while the BBS is stopped.

## Call it

    telnet IP 2323

Give a name of up to 16 characters, and then:

| Command | What it does |
|---|---|
| `L` | Lists the latest 20 messages |
| `R n` | Reads message `n` |
| `P` | Posts a message: a subject, then up to 20 lines. `.` ends it, and `/A` drops it |
| `W` | Who is on |
| `?` | Help |
| `Q` | Quits |

The terminal must use UTF-8. Danish letters and the rest of ISO 8859-1 work, and
any other character becomes a `?`. A line holds 78 characters. A
fourth caller is told that the board is full, and a caller who types nothing for 5
minutes is logged off.

## Change the settings

The settings are at the top of the program. To change one for a single run, type
its line after a `LOAD`:

    LOAD "BBS/BBS"
    110 PORT = 2400
    RUN

| Line | Setting |
|---|---|
| 110 | `PORT`, the port |
| 150 | `NCH`, the callers at once, 1 to 3 |
| 182 | `SCRN`, 1 for the sysop's screen, or 0 for a log that scrolls, where `Q` is the only key |
| 191 | `LOGF$`, the log file, or `""` for none |
| 194 | `AMAX`, the characters of a name, and `LISTN`, the messages that `L` lists |
| 198 | `IDLE`, the minutes without input before a caller is logged off |

To keep a change, edit the file on the card.

## The messages

They are in `NICE/BBS/WALL.MSG`. Copy that file to back them up, and delete it
while the BBS is stopped to start afresh. It has room for 5000 messages.

It is a text file, but an editor must keep its encoding, ISO 8859-1, and its line
ends, LF. Each message's header also counts the bytes of its text, so a changed
text needs a new count.

## More

[PLAN.md](PLAN.md) has the architecture and the stages to come, and `make help`
lists the targets for tests and development.

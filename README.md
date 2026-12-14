# nice_bbs

A bulletin board system in BASIC for the MEGA65 R6 with
[NiceMon](https://github.com/MJoergen/NiceMonMEGA65). Callers reach it with
`telnet`, and read and post messages on a wall that is kept on the SD card.

This is V0.4: three callers at once, and each has an account with a password.
**Keep it on your own network**: it is not ready for the Internet, and `telnet` sends
passwords in the clear.

## Set it up

You need a MEGA65 R6 with NiceMon V3.3.1 or later, an SD card, and a network
cable. NiceMon V3.4, which is not released yet, makes a login much faster: about 1.3
seconds in place of about 7.

1. Copy `src/bbs.bas` to the card as `NICE/BBS/BBS.BAS`. With a checkout of
   NiceMonMEGA65 beside this one, the network can do it: type `DIR` on the board,
   which mounts the card, and then `make put ETH=IP` on the PC, with the board's
   address in place of `IP`.
2. On the board, type `RUN "BBS/BBS"`.

If you used V0.3, read [Move from V0.3](#move-from-v03) first.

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
| `U` | The users, and back |
| `L` | The log on more rows, and back |
| `Q` | Stops the BBS, after a `Y` if someone is on. CTRL-C stops it at once, and leaves the screen as it is, so type `CLS` before another command |

ESC drops a number or a question. Callers do not see a deleted message, and its
number is not used again. It stays in your list as `(deleted)`, and its text stays in
the file.

`U` shows the users in place of the messages, with who is on, who is locked, and the wrong
passwords since each one's last call. `N` and `P` then show the next and previous users, and
these keys work there in place of `D` and `R`:

| Key | What it does |
|---|---|
| `K`, a number, RETURN | Locks that user, and ends their call, or unlocks them |
| `C`, a number, RETURN | Gives that user a new password, after a `Y`, if they forgot theirs. The bottom row shows it until the next key, so write it down. The user can change it with their own `C` |

The log is also written to `NICE/BBS/BBS.LOG`, with the dates. The file only grows, so
delete it now and then while the BBS is stopped.

## Call it

    telnet IP 2323

Give a name of up to 16 characters. If no one has it, you can register it: answer `Y`, and
choose a password of 8 to 64 characters. Capitals count in a password, but not in a name.
`telnet` does not show the password as you type it, but `nc` does.

**Choose a password that you use nowhere else**, as anyone on the network's path can read it.

After a wrong password you wait 3 seconds, and the third one ends the call. An empty line
goes back to the name. If you log in while an older call of yours is still on, that one ends.

These are the commands:

| Command | What it does |
|---|---|
| `L` | Lists the latest 20 messages |
| `R n` | Reads message `n` |
| `P` | Posts a message: a subject, then up to 20 lines. `.` ends it, and `/A` drops it |
| `W` | Who is on |
| `C` | Changes your password |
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
    10120 PORT = 2400
    RUN

| Line | Setting |
|---|---|
| 10120 | `PORT`, the port |
| 10170 | `NCH`, the callers at once, 1 to 3 |
| 10220 | `SCRN`, 1 for the sysop's screen, or 0 for a log that scrolls, where `Q` is the only key |
| 10310 | `LOGF$`, the log file, or `""` for none |
| 10290 | `USER$`, the users' file, and `UMAX`, the most users |
| 10340 | `ITER`, the work in a password's hash, where a login takes longer with more. A change counts for new passwords only. `PWAIT`, the microseconds after a wrong password, `AMAX`, the characters of a name, and `LISTN`, the messages that `L` lists |
| 10360 | `IDLE`, the minutes without input before a caller is logged off |

To keep a change, edit the file on the card.

## The messages

They are in `NICE/BBS/WALL.MSG`. Copy that file to back them up, and delete it
while the BBS is stopped to start afresh. It has room for 5000 messages.

It is a text file, but an editor must keep its encoding, ISO 8859-1, and its line
ends, LF. Each message's header also counts the bytes of its text, so a changed
text needs a new count.

## The users

They are in `NICE/BBS/USERS.TXT`, with room for 100. Back it up with the messages. Each
line is a registration or a change of a user, and the last line of a name counts, so the
file only grows.

It has no passwords, only a salted hash of each. **Keep the file to yourself all the same**:
whoever has a copy can try many passwords on a PC, and will find the short and common ones.

To delete a user, stop the BBS and remove all the lines with that name. Anyone can then
register the name.

## Move from V0.3

The messages stay as they are. Every caller has to register, and nobody owns a name before
that: whoever registers one first is taken for the author of its old messages. So:

1. Stop the BBS, and copy the new `bbs.bas` to the card, as in [Set it up](#set-it-up).
2. Start it, and register your own name at once.
3. Let the callers you know do the same before you tell anyone else.

If someone took a name that is not theirs, lock it with `K`, or delete it as above.

## More

[PLAN.md](PLAN.md) has the architecture and the stages to come, and `make help`
lists the targets for tests and development.

# nice_bbs

A bulletin board system in BASIC for the MEGA65 R6 with
[NiceMon](https://github.com/MJoergen/NiceMonMEGA65). Callers reach it with
`ssh` or `telnet`, or with the [client](#the-client) from another MEGA65 or a Nexys4DDR, and read,
post, and answer messages in up to 8 forums that are kept on the SD card.

This is V0.8: calls over [SSH](#ssh), encrypted, a [client](#the-client) with menus and an
editor for the MEGA65 and the Nexys4DDR, three callers at once, each with an account and a
password, forums that the sysop names on the board, replies, the messages that are new for
each user, and limits for each address that make it fit for the Internet. `telnet` still
sends passwords in the clear, and the banner says so: read
[On the Internet](#on-the-internet) before you open a port.

## Set it up

You need a MEGA65 R6 with NiceMon V4.0.2 or later, an SD card, and a network cable. An
older NiceMon has no SSH, and cannot run this BBS.

The BBS does not run on NiceMon's other board, the Nexys4DDR, but the
[client](#the-client) is made for both. The Nexys4DDR has half the MEGA65's
memory, so the BBS starts with about 2000 words free, and runs out of memory as soon as
callers come. Lower limits in the settings do not make it fit, as the program itself
takes most of the memory.

1. Copy `src/server.bas` to the card as `NICE/BBS/SERVER.BAS`. With a checkout of
   NiceMonMEGA65 beside this one, the network can do it: type `DIR` on the board,
   which mounts the card, and then `make put ETH=IP` on the PC, with the board's
   address in place of `IP`.
2. Give the board a [host key](#the-host-key) for SSH. Without one the BBS serves `telnet`
   alone.
3. On the board, type `RUN "/BBS/SERVER"`.

The program was `BBS.BAS` in V0.6 and before. Delete that file from the card, so that nobody
starts the old one by mistake. The messages, the users, and the log stay as they are.

V0.6 and V0.7 need no other step than the host key: put the new program on the card, and
start it. If you used V0.5, read
[Move from V0.5](#move-from-v05) first, for V0.4 [Move from
V0.4](#move-from-v04), or for V0.3 [Move from V0.3](#move-from-v03).

The BBS asks the network for an address if the board has none. `IP`, typed
before the start, shows the address.

If the start gives `Out of memory`, a program that ran before has lowered BASIC's
`HIMEM`, as the example `MANDELC` does. Type `NEW` and `HIMEM = 378880`, the default,
and start the BBS again.

### The host key

It proves to the callers that they reach your board, and not another computer. It is the
file `NICE/SSH/HOSTKEY` on the card. `make hostkey ETH=IP` makes one, puts it on the
board's card, and prints its fingerprint. It never replaces a key. Without the network,
make it on a PC and copy the file `HOSTKEY` to the folder `NICE/SSH`, but not
`HOSTKEY.pub`:

    ssh-keygen -t ed25519 -N "" -C nice_bbs -f HOSTKEY

The log shows the fingerprint at each start. Give it to your callers in a way that is not
the BBS itself, so that they can compare it at their first call.

**Keep the key to yourself**: whoever has a copy of the card can pass for your board. Keep
the same key when you change the program or the card, as with a new one `ssh` warns every
caller and refuses to call.

## The sysop's screen

While the BBS runs, the board's screen shows the callers, the messages, and a log of
what happens. These keys work on the board's keyboard:

| Key | What it does |
|---|---|
| `D`, a number, RETURN | Deletes that message, after a `Y` |
| `R`, a number, RETURN | Reads that message. Any key goes back, or on if it is longer than the screen |
| `T`, a channel, RETURN | Throws out the caller on that channel, the number in the column `CH` |
| `N`, `P` | Older and newer messages |
| `F` | The forums, and back |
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

The messages are those of one forum at a time, whose name is in their title, and `D` and `R`
are about that one. `F` shows the forums in place of the messages, and these keys work there:

| Key | What it does |
|---|---|
| `S`, a number, RETURN | Shows the messages of that forum |
| `E`, a number, RETURN | Edits the name of that forum in the bottom row. RETURN saves it, and ESC drops the change. A number with no forum makes a new one, and an empty name hides the forum, after a `Y` |

A change counts at once, while the callers are on. A caller in a forum that is hidden is told
so at their next command, and goes on in the first forum. A hidden forum keeps its messages,
and gets them back with a new name, so do not use its number again for another subject.

The log is also written to `NICE/BBS/BBS.LOG`, with the dates. The file only grows, so
delete it now and then while the BBS is stopped.

The log and the list of the callers tell with `tel` and `SSH` how each one came. A caller of
SSH whose keys are not exchanged yet has the state `keys`.

## Call it

### SSH

    ssh -p 2222 NAME@IP

`NAME` is your name on the BBS. At the first call `ssh` shows the fingerprint of the
board's key, and asks whether to go on. Compare it with the one that the sysop gave you, and
answer `yes`. Take no more than 30 seconds for it, or call again. `ssh` keeps the key, and
warns you if another computer ever answers in the board's place.

There is no password for SSH itself: the BBS asks for yours, over the encrypted
connection. If the name is not the one you want, answer `N`, or give an empty password, and
the BBS asks for a name.

`ssh` has to be that of OpenSSH 9.6 or later, and PuTTY 0.80 or later. An older one is
refused. The latest versions of OpenSSH warn that the connection is not safe against a quantum
computer, one that may exist some day and read what was recorded today. That is so, as
NiceMon has no newer key exchange, and the call works all the same. In PuTTY, give the
address and the port 2222, and choose UTF-8 under Window, Translation.

### telnet

    telnet IP 2323

### On the BBS

Give a name of up to 16 characters. If no one has it, you can register it: answer `Y`, and
choose a password of 8 to 64 characters. Capitals count in a password, but not in a name.
`telnet` does not show the password as you type it, but `nc` does.

**Choose a password that you use nowhere else**: with `telnet`, anyone on the network's path
can read it.

After a wrong password you wait 3 seconds, and the third one ends the call. An empty line
goes back to the name. If you log in while an older call of yours is still on, that one ends.

These are the commands:

| Command | What it does |
|---|---|
| `L` | Lists the latest 20 messages. RETURN right after a list goes on with the older ones |
| `L n` | Lists 20 from message `n` down |
| `R n` | Reads message `n` |
| `P` | Posts a message: a subject, then up to 20 lines. `.` ends it, and `/A` drops it |
| `A`, `A n` | Answers the message read last, or message `n`. The subject is the old one behind `Re: ` |
| `N` | Reads the next new message, here or in the next forum that has one |
| `N *` | Marks all messages in this forum as seen |
| `F` | Lists the forums, with their messages and the new ones |
| `F n` | Goes to forum `n` |
| `W` | Who is on |
| `C` | Changes your password |
| `?` | Help |
| `Q` | Quits |

You are in the first forum after the login, and the prompt has its name when there are more.
A message is new until `N` has shown it, or `N *` marked it. `R n` does not count, as you
have not seen the ones before it. On your first visit to a forum its latest 20 messages are
new. Counts stop at `99+`.

The terminal must use UTF-8. Danish letters and the rest of ISO 8859-1 work, and
any other character becomes a `?`. A line holds 78 characters. A
fourth caller is told that the board is full, and a caller who types nothing for 5
minutes is logged off.

## The client

`src/client.bas` calls the BBS from another board, a MEGA65 or a Nexys4DDR, with menus, a bar
that the cursor keys move, and an editor for a whole message. It needs NiceMon V4.0.2 or
later, and a BBS of V0.7 or later: it says so when a BBS is too old. A board is server or
client, not both at once.

1. Copy `src/client.bas` to the card as `NICE/BBS/CLIENT.BAS`. `make put ETH=IP` copies
   it with the server.
2. On a Nexys4DDR, for SSH, copy `SSH-V4.0.2.BIN` of NiceMon's release to the card as
   `NICE/SSH.BIN`. It has to be of the same version as the board's NiceMon. Without it the
   client calls with telnet only. The MEGA65 needs no file.
3. Type `RUN "/BBS/CLIENT"`.

The bottom row always shows the keys that work, and the rows above it what the BBS says. ESC
goes back a step everywhere.

### The phone book

The client starts with the BBSs that you call, up to 20, and every call ends there.

| Key | What it does |
|---|---|
| Up, down | Move the bar |
| RETURN | Calls the BBS under the bar |
| `N`, `E` | Adds a BBS, or changes the one under the bar: its name, its address, SSH or not, its port, and your user name there. RETURN goes to the next field, and up to the one before |
| `D` | Deletes it, after a `Y` |
| ESC | Leaves the client |

The address is an IP address, or a name if the network has a DNS server. With a user name in
the entry you type only the password. Without one the BBS asks for it, and the first login
puts it in the entry.

With SSH the client shows the fingerprint of the BBS's key at the first call, and sends
nothing before you answer. `Y` keeps the key in the phone book. If another key answers later,
the client ends the call, and says so. When the BBS really has a new key, set SSH to `N` in
the entry, and then to `Y` again.

The book is in `NICE/BBS/PHONE.TXT`, with lines `NAME|ADDRESS|PORT|USER|KEY` in ISO 8859-1.
`KEY` is empty for telnet, and `SSH` for a key that is not known yet. The book of V0.7 works
as it is, and its entries call with telnet until you change them. It never has a password. Without a card the client works too, but forgets the book when it ends.

### Log in

If no one has the name that you give, `Y` registers it. The rules for passwords are those of
[Call it](#call-it), and the client shows a `*` for each character. **Without SSH the
password goes over the network in the clear**, as with `telnet`, so use one that you have
nowhere else.

### Read and write

After the login you see the latest messages of the forum, with a `*` at the new ones.

| Key | Where | What it does |
|---|---|---|
| Up, down | Lists | Move the bar, and past the end of a page of messages to the next one. Page up and page down go there at once: CTRL with cursor up or down on the MEGA65 |
| RETURN | Lists | Reads the message, or opens the forum |
| Up, down | A message | Read the one above or below it in the list |
| `N` | Everywhere | Reads the next new message, here or in the next forum that has one |
| `M` | The messages | Marks all messages in this forum as seen |
| `P` | The messages, a message | Writes a message |
| `A` | The messages, a message | Answers the one under the bar, or the one that you read |
| `F` | Everywhere | The forums |
| `W` | Everywhere | Who is on |
| `C` | The forums | Changes your password |
| ESC | Everywhere | Goes from a message to the list, from there to the forums, and then ends the call |

While you wait for an answer, the keys that you type are kept for after it. When the bottom row
says `Please wait`, ESC ends the call.

The Nexys4DDR takes every keyboard for a US one, so `æ`, `ø`, and `å` cannot be typed there,
and some symbols are not where the keys show them: `@` is SHIFT-2 (NiceMonMEGA65 #267). That
counts for a password too. The client shows those letters in what others wrote.

In the editor the cursor keys, HOME, DEL, and RETURN work as you expect, and a word that does
not fit goes to the next line. A message has 20 lines of 76 characters, and a subject 70. **F1
sends the message**, and ESC drops it, after a `Y`.

The BBS knows nothing of your message until F1, so it may log you off as idle while you write.
Your text is not lost: log in again, and `P` goes on with it. It is kept until it is posted, you
drop it, or you leave the client.

### Its settings

They are at the top of the program, as those of the BBS below. With an address in `HOST$`, and
its port in `PORT`, the client calls that BBS at once when it starts, over telnet, or over SSH
with `SSH` or the key's fingerprint in `HKEY$`. The two `DATA` lines are
the shades of the 16 colors, red, green, and blue from 0 to 15, with little blue.

## Change the settings

The settings are at the top of the program. To change one for a single run, type
its line after a `LOAD`:

    LOAD "/BBS/SERVER"
    10120 PORT = 2400
    RUN

| Line | Setting |
|---|---|
| 10120 | `PORT`, the port for telnet, and `SPORT`, the one for SSH. 0 turns one off |
| 10170 | `TCLOSE`, the microseconds that a closing channel gets before it is reset, `RCLOSE`, those of a caller who got no session, and `SYNWAIT`, those that a handshake gets before it is reset |
| 10140 | `WARN$`, a line of the banner that tells that telnet sends passwords in the clear, or `""` for none |
| 10200 | `NCH`, the callers at once, 1 to 3 |
| 10250 | `SCRN`, 1 for the sysop's screen, or 0 for a log that scrolls, where `Q` is the only key |
| 10256 | `INKR`, `INKG`, `INKB`, the color of the screen, red, green, and blue from 0 to 15. The default has little blue, which is easy on the eyes |
| 10330 | `USER$`, the users' file, `UMAX`, the most users, and `SEEN$`, the file of what they have seen |
| 10340 | `WALL$`, the wall's file, `NMAX`, the highest number of a message in a forum, `BMAX`, the most lines of a message, `FORUM$`, the forums' list, `FMAX`, the most forums, and `FPRE$`, what the other forums' files start with |
| 10350 | `LOGF$`, the log file, or `""` for none |
| 10380 | `ITER`, the work in a password's hash, where a login takes longer with more. A change counts for new passwords only. `PWAIT`, the microseconds after a wrong password, `AMAX`, the characters of a name, and `LISTN`, the messages that `L` lists |
| 10420 | `TMAX`, the addresses that the BBS keeps count of, `ASES`, the callers from one address at once, `ACON`, the connections of one address in a minute, after which it is refused for the rest of the minute, and `LOGIN`, the seconds that a caller has to log in |
| 10460 | `AWRONG`, the wrong passwords from one address in an hour, after which its callers are asked for no more in that hour, `AREG`, the users who may register from one address in a day, `DREG`, those on the whole board in a day, and `UPOST`, the messages that a user may post in an hour |
| 10470 | `NOREG$`, the names that no one can register, each between two `\|` |
| 10490 | `IDLE`, the minutes without input before a caller is logged off |

To keep a change, edit the file on the card.

## The messages

Forum 1, the wall, is in `NICE/BBS/WALL.MSG`, and forums 2 to 8 are in `F02.MSG` to
`F08.MSG`. Copy those files to back them up, and delete one while the BBS is stopped to
start that forum afresh. Each has room for 1000 messages. A board with few forums may
have a lower `FMAX` and a higher `NMAX`, such as 1 and 5000.

The forums' names are in `NICE/BBS/FORUMS.TXT`, with lines `NUMBER|NAME`, which `E` writes.
The last line of a number counts, and one with no name hides the forum. Without the file
there is only the wall. An editor on the PC works too, while the BBS is stopped.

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

What each user has seen is in `NICE/BBS/SEEN.TXT`, a line for each call that changed it,
of which the last of a name counts. It is written when a call ends, so if the BBS stops
without its `Q`, the calls that were on lose theirs, and those messages are new again. Delete
the file while the BBS is stopped, and everything counts as unseen.

## On the Internet

Forward one outside port of the router to the BBS's port for SSH, 2222, for TCP only, and
none to telnet's, 2323, so that no password crosses the Internet in the clear. Give the
board a fixed address on the LAN, so the forward keeps pointing at it. **Never forward
port 4510**, NiceMon's link for development, which has no password, and use no DMZ and no
UPnP for the board.

Scanners will find the port within hours, connect, send `root` or nothing, and come back;
a week on the Internet brought about 500 connections a day from 350 addresses. The BBS
keeps each of them cheap:

| Limit | Default | What it does |
|---|---|---|
| `ASES` | 2 | callers from one address at once |
| `ACON` | 6 | connections from one address in a minute; more, and it is refused for the rest of the minute, with one line in the log |
| `LOGIN` | 60 | seconds to log in, after which the caller is logged off |
| `AWRONG` | 10 | wrong passwords from one address in an hour, after which it is asked for no more |
| `AREG` | 2 | users that may register from one address in a day |
| `DREG` | 10 | users that may register on the whole board in a day |
| `UPOST` | 10 | messages that a user may post in an hour |
| `NOREG$` | `SYSOP`, `ROOT`, `ADMIN`, `GUEST` | names that no one can register |

They are in [Change the settings](#change-the-settings). The counts are kept for `TMAX`,
32, addresses, in memory only, and start afresh with the BBS. Register your own name
before you open the port, or add it to `NOREG$` until you do.

A caller of SSH over `ASES` or `ACON` is reset without a word, as a word would first take the
work of a handshake.

With NiceMon V4.0.2 a stranger can stop the whole BBS for 3 seconds at a time, up to `ACON`
times a minute from each address: the board waits for a caller who breaks SSH to close
(NiceMonMEGA65 #271). It harms nothing else, and a later NiceMon is to end it.

The log grows by about 70 KB a day on the Internet, most of it scanners that connect and
hang up, so look at the card's room now and then.

## Move from V0.5

Nothing needs a conversion: the forums, the users, and what they have seen stay as they
are.

1. Stop the BBS, and copy the new `server.bas` to the card, as in [Set it up](#set-it-up).
2. Start it. The banner now has a line that says that telnet sends passwords in the clear;
   set `WARN$` to `""` to leave it out on a LAN.

The new limits hold on the LAN too. A test or a family that calls from one address, such as
the PCs behind a router, may need a higher `ASES` or `ACON`.

## Move from V0.4

Nothing needs a conversion: the wall stays forum 1, and the users stay as they are.

1. Stop the BBS, and copy the new `server.bas` to the card, as in [Set it up](#set-it-up).
2. Start it, and make the forums with `F` and `E`.

The wall's room shrinks from 5000 messages to 1000. Older ones above that number are not
shown, and the log calls them damage; with so many, set `FMAX` to fewer forums and `NMAX`
higher. V0.4 cannot read replies, so go back to it only with a copy of the files from
before.

## Move from V0.3

The messages stay as they are. Every caller has to register, and nobody owns a name before
that: whoever registers one first is taken for the author of its old messages. So:

1. Stop the BBS, and copy the new `server.bas` to the card, as in [Set it up](#set-it-up).
2. Start it, and register your own name at once.
3. Let the callers you know do the same before you tell anyone else.

If someone took a name that is not theirs, lock it with `K`, or delete it as above.

## More

[PLAN.md](PLAN.md) has the architecture and the stages to come, and `make help`
lists the targets for tests and development.

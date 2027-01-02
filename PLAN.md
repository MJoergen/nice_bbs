# Plan

How nice_bbs, a bulletin board system in BASIC for the MEGA65 R6, is to be
built: the architecture, the files on the card, and the stages. The idea and
the limits of BASIC that shape it are in
[NiceMonMEGA65 #208](https://github.com/MJoergen/NiceMonMEGA65/issues/208).

## Decisions

Taken on 2026-12-13.

| Question | Decision | Why |
|---|---|---|
| Language | The server is all BASIC. Python runs on the PC only, for tests and tools. | The point of the project. |
| First version | One message wall, one caller at a time, no passwords. | It tries TCP, the card, and the main loop end to end, and is already a BBS. |
| Source | One file with line numbers, `src/server.bas`. | The board loads it exactly as it is in git, with no build step. |
| Network | The LAN first, the Internet only after a stage of its own. | NiceMon V3.3.1 has TCP sequence numbers that can be guessed (#211). |
| Look | Plain text of 80 columns, ANSI colors later. | Works in `telnet` and `nc`, and tests compare text. |
| Characters | ISO 8859-1 in the program and on the card, UTF-8 to the caller. | A letter such as `ø` is one character, so `LEN`, backspace, and columns work, and NiceMon's font, `UPPER$`, and `LOWER$` have the Danish letters. |

The issue was written before BASIC had TCP. Since then:

- TCP is there
  ([#207](https://github.com/MJoergen/NiceMonMEGA65/issues/207)), in V3.3.1.
- `TCP SEND#N, A$, K` never waits, so a slow peer need not hold the others.
- `TCPIP$(N)` gives the peer's address, for the log and for limits.

## The platform

| NiceMon | What the BBS uses |
|---|---|
| V3.3.1 | What V0.1 to V0.5 need. `RUN "/BBS/SERVER"` enters the folder `NICE/BBS`, so the program finds its data files beside it. |
| V3.4 | What the BBS needs after V0.5. [#211](https://github.com/MJoergen/NiceMonMEGA65/issues/211): a random word at `0xFFFFFF52`, for the passwords' salts, and TCP sequence numbers that cannot be guessed, which the Internet needs. `COMPILE`, `WADD`, and `ROR`, which make the hash of V0.4 about 12 times as fast, and more with the last two. `SCROLL`, for the rows of the log on the sysop's screen. |
| V3.5 | [#237](https://github.com/MJoergen/NiceMonMEGA65/issues/237): a new channel's block goes into a hole above a pinned block, where each connection took 291 words for good, and the BBS ran out of memory after about 110 calls that overlapped. |
| V4.0 | [#239](https://github.com/MJoergen/NiceMonMEGA65/issues/239): the sweep moves strings into the room above a pinned block, which a channel's block low in the heap trapped until it closed: 8513 words on the R6. BASIC's default `HIMEM` is `0x5DC00`. A board that stays up for days needs it. |
| V4.0.1 | [#243](https://github.com/MJoergen/NiceMonMEGA65/issues/243): two channels with one handle, when callers hang up together. BASIC's default `HIMEM` is `0x5C800`, 5120 words lower, so the free words are about 5100 fewer than with V4.0. `tools/board.py` sets it again, as a program that ran before may have lowered it. |
| V4.0.2 | [#245](https://github.com/MJoergen/NiceMonMEGA65/issues/245): an SSH server on the MEGA65, `TCP LISTEN#N, P, SSH`, and [#250](https://github.com/MJoergen/NiceMonMEGA65/issues/250): an SSH client on both boards, `TCP OPEN#N, "USER@HOST", P, SSH`. V0.8 needs both. |
| V4.1 | What the BBS and the client need now. [#271](https://github.com/MJoergen/NiceMonMEGA65/issues/271): `TCP CLOSE` and a failure of SSH do not wait for the caller, who could hold the whole board for 3 s. The channel is in state 4 meanwhile, and listens again once it is in 0, as the server has it anyway. |

A NiceMon before V3.4 stops the server at its start, with a line that says
so: `COMPILE` is a `Syntax error` there.

Candidates for issues in NiceMonMEGA65, filed only when a stage proves the
need: rename a file, tell a file's read position, a hash function, and more
than 4 connections.

## The repo

    README.md           for the users and the sysop: how to configure and use
                        the BBS, not how it is built
    src/server.bas      the server
    src/client.bas      the client, from V0.7 on
    tests/              tests in Python, which run it in niceemu
    tools/bridge.py     a TCP port of the PC, passed on to the BBS in niceemu
    tools/format.py     writes the server as BASIC's LIST shows it, and renumbers it
    tools/places.py     finds lines of the server by name, for the tests, and
                        writes the lines of the settings and of the layers
    tools/board.py      the server on the board, for its tests
    tools/hostkey.py    a new host key for SSH, on the board's card
    tools/sshcall.py    a caller with ssh, as a socket, for the tests on the board, corners.py, and soak.py
    tools/corners.py    corner cases on the board, one after the other
    tools/soak.py       a run of hours on the board, with callers at random
    tools/internet.py   a run of days with the board's own files, which goes on
                        when the PC lets go, and is picked up again
    tools/scanners.py   a listener on the PC, which notes what callers of SSH offer, and hangs up
    Makefile            test, format, renumber, play, play-client, card, load, put, hostkey, board-test

`NICEMON`, `../NiceMonMEGA65` by default, is a checkout of NiceMonMEGA65 with its
submodule, as for nice_chess, of V4.1 or later. From it come:

- `nice_cpu/emulator/zig-out/bin/niceemu`, and `build/rom_test.bin`, the ROM
  of the tests.
- `tools/lib/tcppeer.py`, a TCP peer on niceemu's Ethernet frames.
- `tools/nicemon.py`: `load --bas` types the program into the board and runs
  it, and `sd` copies files to its card.
- `card()` and `Run` in `tools/weathertest.py`, the pattern for a card's
  image and a run with a peer.

## Architecture

### One loop that never waits for a caller

Each round of the main loop visits every channel: it reads `TCPSTATE`, feeds
the bytes of `TCP$` to the line editor, and gives a whole line to the routine
of the session's state, with `ON ... GOSUB`. A `GET` takes the sysop's keys.

A session's data is in arrays indexed by its channel from V0.1 on, with
`NCH = 1`, so V0.3 raises a number and does not rewrite the program.

### Layers

Each layer starts with a `REM ###` in `src/server.bas`, but the first, and calls only those
below it in this table, or its own. `make renumber` writes their lines here:

| Lines | Layer |
|---|---|
| 10000–11880 | The settings (port, limits), `DIM`, the start, and the main loop |
| 12000–14280 | The sysop's lists of users and of forums |
| 15000–18750 | The sysop's keys and screen |
| 19000–20550 | Connections: listen, accept, close, timeouts |
| 21000–28810 | The states of a session: name, menu, list, read, compose, register, and password |
| 29000–30410 | The terminal: the telnet filter, the line editor, `PROCSEND` |
| 31000–34130 | The store: the only code that touches the card, of the forum in `FM`, and the forums' list |
| 35000–35740 | The log, and its file |
| 36000–38860 | The users' store, which touches the card too, and calls the hash |
| 39000–39090 | The error handler |
| 40000–41130 | The table of addresses, and the limits of the board, which call nothing |
| 42000–43590 | The hash, which calls nothing |

**The line numbers** have 5 digits, from 10000 in steps of 10. A layer starts at a multiple
of 1000, with `REM ###`, and a section, mostly a procedure or a function with the remark
above it, at a multiple of 100, with `REM ##`. A short helper may share its section. New
lines go between the others, and `make renumber` then numbers all of them afresh: BASIC's
`RENUMBER` does it, and knows the marks since NiceMon V3.4. The file is as `LIST` shows it
after `LISTO 7`, with an empty line before each section, which a `LOAD` passes over. No test
has a line number: `tools/places.py` finds its places.

### The life of a channel

| `TCPSTATE` | What the loop does |
|---|---|
| 0 | `TCP LISTEN#N` |
| 5, or 1 | Nothing: no caller yet, or one whose handshake is not done |
| 2 | The first time, a new session and the banner; then its queue of output, and its input when that is empty |
| 3 | The same, and `TCP CLOSE#N` when no input and no output is left |
| Negative | Takes the input that is left, and `TCP CLOSE#N` |
| 4 | Waits. A peer that vanished can hold this state for 2 minutes, so after a few seconds `TCP CLOSE#N, 1` |

### Input

- Telnet's option sequences, which start with `IAC`, are dropped by a small
  state machine, whose state is kept per session, as a sequence may be split
  over two reads. Only `DO TIMING-MARK` has an answer, `WONT TIMING-MARK`:
  `telnet` sends it after a Ctrl-C, and shows nothing from the BBS until then.
- The banner starts with `IAC DO BINARY`. Without it, GNU `telnet` 2.5 drops the
  byte `85` that is typed, so an `Å` is lost. `nc` strips nothing, and passes
  the 3 bytes on to the terminal, which may show them as strange characters.
- The banner also offers `WILL ECHO` and `WILL SGA`. A client that answers `DO ECHO`
  shows nothing of its own, and the BBS echoes each character that the line editor
  keeps, `BS SPACE BS` for one it deletes, and CR LF at the end of a line, but nothing
  of a password. A client that does not answer, such as `nc`, echoes for itself, and a
  password is hidden from it with `WILL ECHO` and `WONT ECHO` as before. Without the
  BBS's echo, GNU `telnet` on port 23, or with no port, agrees to binary in a mode that
  sends a bare CR and shows it as `^M`, with the answer on the same row
  ([#3](https://github.com/MJoergen/nice_bbs/issues/3)).
- CR, LF, CR LF, and CR NUL each end one line, so `telnet`, PuTTY, and `nc`
  all work.
- After the telnet filter, UTF-8 is decoded to ISO 8859-1. The decoder's state
  is kept per session too, as a letter may be split over two reads:

  | Bytes | What the decoder gives |
  |---|---|
  | 32 to 126 | The same code |
  | `C2`, then `A0` to `BF` | The code of the second byte |
  | `C3`, then `80` to `BF` | The code of the second byte + 64: all the Danish letters are here |
  | Any other sequence, from `C4` to `F4` | One `?` for the whole character |
  | Anything else | Nothing |

- So only the codes 32 to 126 and 160 to 255 are kept, and backspace and DEL
  delete. The codes 128 to 159 are controls, and 155 starts an escape sequence
  on some terminals, so they are dropped after the decoding, also as `C2 9B`. No
  caller can send escape sequences to another's terminal.
- A line is cut at 78 characters, far from the 255 where BASIC gives `String
  too long`.

### Output

All of it goes through `PROCSEND`, which adds to a queue of the session.
`PROCFLUSH` sends from it with `TCP SEND` and `K`, which never waits. A session
with output in its queue gets no new input handled, so a queue never holds much
more than one page. V0.3 below has the rules.

`PROCSEND` also encodes to UTF-8: a code `C` from 160 is sent as
`CHR$(192 + INT(C / 64)) + CHR$(128 + C MOD 64)`. A line of 78 characters is at
most 156 bytes, which fits in a string. No byte of UTF-8 is 255, telnet's `IAC`,
so none needs doubling.

`src/server.bas` itself is ASCII, so a Danish letter in the BBS's own texts is
written as `CHR$(248)` and so on.

### Errors

- There is one `TRAP`. The handler sets `FAIL`, shows `ERR$(ER)`, `EL`, and
  `DS$` on the board's screen, and does `RESUME NEXT`. It never touches the
  card, as an error in the handler stops the program.
- It must not `RESUME` at the main loop. After an error the frames of the
  `GOSUB`s and procedures that were running stay, and a `FOR` does not drop
  them either, so each error would leak some of the 512 words of frames, up to
  an `Out of memory`.
- `RESUME NEXT` after an error in an `IF` goes on at the next line, and an
  `EOF` of a file that did not open fails each time. So the store's procedures
  test `FAIL` after each open and in each loop that reads.
- More than 50 errors in 10 seconds end in `RUN`: every channel is reset, and the
  server starts again from what is on the card. Without a card a command gives one
  or two errors, so a caller who types does not come near it.

## The files on the card

They are in `NICE/BBS`, text with LF line ends, and they only grow. A message
is gathered in memory and written with one open, append, and close, so a caller
who drops leaves no half message. A message is:

    @1|17|2026-12-13 14:30:00|MICHAEL|2|46|Hello world
     The first line of the body.
     The second one.

The header has the format's version, the message's number, the date, the author,
the lines of the body, the bytes of the body with its blanks and LFs, and the
subject. Each line of the body starts with a blank, so no text can pass for a
header. A name has no `|`, and the subject comes last, so it may have one.

- **The scan at the start** reads a header, and uses the bytes of the body to
  `SEEK#` to the next. BASIC cannot tell where it is in a file, so the program
  counts: that is why a line must end in LF alone, also after an edit on a PC.
- **The text is ISO 8859-1**, a byte for each character, so the bytes of a body
  are its `LEN`. An editor on a PC must keep that: a file saved as UTF-8 has
  wrong counts.
- **The index** is an array of whole numbers, the offset of each message plus 1
  by the message's number, or 0. It has room for 5000, and then the wall is full.
  `LOF` right after `APPEND#` is the offset of a new one.
- **A damaged file**: where a header should start with `@` and does not, the
  scan goes on from the last good header, byte by byte, to the next line that
  does, and tells the sysop. It goes by bytes, as a line read does not tell
  whether it ended in CR LF, which the offsets need. A file that does not end in
  a LF gets one before the next message.
- **A card that fails**: the next use of the store reads the file again, so a
  post never takes a number that is in use, and a card that is put back works. A
  post that failed keeps its text, and `.` tries again.
- **The wall** of V0.1, `WALL.MSG`, has this format too, so it becomes the first
  forum with no conversion.
- **A change**, such as a new password or a deleted message, is a new record,
  and the last one counts. A PC makes the files smaller.

## Stages

Each is usable, has its tests, and gets a tag.

### V0.1: the wall

One caller at a time, on port 2323. The server gets an address with `DHCP` if it
has none. The caller gives a name, any name, with no password, and then:

| Command | What it does |
|---|---|
| `L` | Lists the latest 20 messages |
| `R n` | Reads message `n` |
| `P` | Posts: a subject, then up to 20 lines. `.` ends it, and `/A` drops it |
| `?` | Help |
| `Q` | Quits |

A caller with no input for 5 minutes is logged off, as one idle caller would
block the board. The board's own screen shows a line for each event, and `Q` on
its keyboard stops the server.

A name is kept and shown in capitals, with `UPPER$`, so `søren` and `SØREN` are
the same. It has up to 16 characters: letters, digits, blanks, and `. - _ '`. An
empty subject drops the post, as `/A` does, and the 20th line ends it, as `.` does.
The server does not echo what the caller types: `telnet` on a port
other than 23 normally does that itself, as does a terminal that runs `nc`.

A draft of a session, with made-up messages:

```
$ telnet 192.168.1.64 2323
Trying 192.168.1.64...
Connected to 192.168.1.64.
Escape character is '^]'.

NICE BBS V0.1
A bulletin board in BASIC on a MEGA65

Your name: søren
Welcome, SØREN. There are 16 messages. Type ? for help.

> ?
L     List the latest 20 messages
R n   Read message n
P     Post a message
?     This help
Q     Quit

> l
  No  Date              Author            Subject
  16  2026-12-13 11:02  SØREN             Blåbærgrød, the recipe
  15  2026-12-12 22:47  ANNA              test
  14  2026-12-12 20:15  ANNA              Which SD card do you use?
  (...)

> r 14
Message 14, by ANNA, 2026-12-12 20:15
Subject: Which SD card do you use?

Mine is slow when a file gets long.
(...)

> p
Subject: Re: Which SD card do you use?
Up to 20 lines. A line with only . ends the message, /A drops it.
 1: An old one of 8 GB.
 2: It works fine, også med æ, ø og å.
 3: .
Message 17 is posted.

> r 99
There is no message 99.

> q
Goodbye, SØREN.
Connection closed by foreign host.
```

Steps, each with its tests:

1. [x] The Makefile, the card's image, the bridge, and a server that greets and
       echoes
2. [x] The line editor, the telnet filter, and UTF-8 in and out
3. [x] The store: append, scan, read, and an error handler that sets `FAIL`
4. [x] The commands, the idle limit, and the error handler's limit on errors
5. [x] A run on the R6 with `telnet`, and the times of the card

Not in it: a second caller, whose connection simply gets no answer, accounts,
and forums.

### V0.2: the sysop

At the board's own screen and keyboard, as there are no accounts yet: delete a
message, throw out the caller, a screen of the sessions, and a log file. The
screen goes over all `NCH` channels, so it needs no change for V0.3.

A deleted message stays in the sysop's list as `(deleted)`, and callers do not see
it at all. The bottom row gathers the sysop's keys with `GET`, as an `INPUT` would
stop the main loop.

- **The screen** is drawn with `CHAR`, which neither moves the cursor nor scrolls,
  and only what changed is drawn again: the clock and the idle times once a second,
  the rest after an event. A state is `name`, `menu`, or `writing`, and `LAST` is the
  caller's last command. `today` counts the callers since midnight, or since the
  start if that is later.
- **No `PRINT` while the server runs**, as it would scroll the screen. Errors and the
  store's remarks become lines of the log.
- **A setting turns the screen off**, and the log is then printed as in V0.1.
  `CHAR` does not reach the console, so without it `make play` would show nothing.
  `make play WINDOW=1` leaves the screen on, in niceemu's window. With the screen off,
  `Q` is the only key, and it stops the server at once.
- **The keys**: `N`, `P`, `L`, and `Q` act at once. `D`, `R`, and `T` gather a number
  up to RETURN, and ESC drops it. `D` asks first, as does `Q` while a caller is on.
  CTRL-C stops the server at once.
- **`R` and `L`** use the rows of the messages and the log: `R` for a message, up
  to the next key, and `L` for the log alone, up to the next `L`. The log's latest
  lines are in an array, so `L` reads no file. The sysop's message is in row 0 of
  `BD$`, which no channel uses.
- **A thrown out caller** is told so, and an unfinished post is lost.
- **A deleted message** is a new record with its number, date, and author, no body,
  and an empty subject, which no post can have. So the format stays the same:

      @1|15|2026-12-12 22:47:10|ANNA|0|0|

  `MP%` has the offset of such a record as a negative number, so `L` skips it
  without a read of the card. The number is not used again. The text stays in the
  file until a PC makes it smaller.
- **The log file**, `BBS.LOG`, gets the lines of the screen's log with the date. They
  are gathered, and written at most once a second, with one open, append, and close,
  and at the stop. The error handler only adds to them, as it must not touch the
  card. When the write fails, the log says so once, and the next try is a minute
  later, so a missing card does not reach the limit on errors.

A draft of the screen, which is 80×32 characters. The frame only marks its edges,
and the empty rows have room for the two more sessions of V0.3:

```
+--------------------------------------------------------------------------------+
| NICE BBS V0.2            192.168.1.64 port 2323            2026-12-13 14:32:10 |
|                                                                                |
| SESSIONS                                                on 1 of 1, today 7     |
| CH VIA  STATE   NAME             ADDRESS         SINCE    IDLE   LAST          |
|--------------------------------------------------------------------------------|
| 1  tel  menu    SØREN            192.168.1.23    14:29:41 0:12   R 17          |
|                                                                                |
| MESSAGES                                                17, deleted 1          |
|   NO  DATE             AUTHOR           LINES  SUBJECT                         |
|--------------------------------------------------------------------------------|
|   17  2026-12-13 14:30 MICHAEL              2  Hello world                     |
|   16  2026-12-13 11:02 SØREN                5  Blåbærgrød, the recipe          |
|   15  2026-12-12 22:47 ANNA                 0  (deleted)                       |
|   14  2026-12-12 20:15 ANNA                12  Which SD card do you use?       |
|   13  2026-12-12 19:58 MICHAEL              3  Re: the fan of the R6           |
|   12  2026-12-11 21:30 BO                   7  The fan of the R6               |
|                                                                                |
| LOG                                                                            |
|--------------------------------------------------------------------------------|
| 14:24:07  1  192.168.1.40     connected                                        |
| 14:24:15  1  192.168.1.40     logged in as ANNA                                |
| 14:29:15  1  192.168.1.40     idle for 5 minutes, logged off                   |
| 14:29:33  1  192.168.1.23     connected                                        |
| 14:29:41  1  192.168.1.23     logged in as SØREN                               |
| 14:31:58  1  192.168.1.23     read message 17                                  |
|                                                                                |
|                                                                                |
|                                                                                |
|                                                                                |
|--------------------------------------------------------------------------------|
| D n Delete   R n Read   T ch Throw out   N/P Older/newer   L Log   Q Quit      |
| Delete message 16, "Blåbærgrød, the recipe", by SØREN (Y/N)? _                 |
+--------------------------------------------------------------------------------+
```

Steps, each with its tests:

1. [x] Tests that press a key during a run and read the screen, in niceemu and on
       the board
2. [x] The screen: the sessions, the messages, the log, and the clock, and the
       setting that turns it off
3. [x] The sysop's keys: the bottom row, `N` and `P`, `R`, `L`, `T`, and `Q`
4. [x] `D`: the record of a deleted message, in the store, for the callers, and on
       the screen
5. [x] The log file
6. [x] A run on the R6 at its own screen and keyboard, and the times of the screen
       and of the log file

Not in it: a second caller, a sysop who calls over the network, and locking a user,
which needs accounts.

### V0.3: several callers

Three sessions at once, the queue of output, and `W`, who is on. A fourth caller is
told that the board is full.

With `NCH = 3` alone, V0.2 serves three callers in niceemu (tried 2026-12-14), but one
who takes no output holds all of them, and the sysop, for up to 10 seconds.

- **The queue** of a session is a row of strings, sent in order with
  `TCP SEND#N, A$, K`. `K` is less than the length when the channel's ring of 512 bytes
  is full, and the rest stays in the queue. `PROCSEND` only adds to the queue, and joins
  short texts up to 255 bytes. Each visit to a channel first sends what fits.
- **Input waits for the queue**: while it has output, the visit does not read `TCP$`. The
  ring of the input then fills, and TCP holds the caller back. So a queue gets the
  output of one visit at most: a page, and telnet's answers to 255 bytes of input.
- **The end of a session** sends the queue first. `Q`, the idle limit, and the sysop's `T`
  add their last words, and the session then takes no more input. `TCP CLOSE#N` comes when
  the queue is empty, or after `TCLOSE` with the rest dropped. After another `TCLOSE` the
  channel is reset, as now.
- **A caller who hung up**, `TCPSTATE` 3, may still read. The lines that are left are
  handled one in each visit, each after the output of the last, and then comes the close.
  A connection that is lost, a negative state, drops its queue at once, but its last
  lines are still handled, as one of them may end a post.
- **The sysop's screen** shows `leaving` for a session that is over and still has a queue.
- **The idle limit** counts input only, so it also ends a caller who takes no output.
- **The full board**: channel `NCH + 1` listens only while no session's channel does, as
  any listening channel may get the next caller. It is closed *before* a session's channel
  listens again, so no caller is told `full` while there is room. It has no session, and
  takes no input: it sends one line, closes, and adds a line to the log. While it does so,
  one more caller is refused.
- **The same name twice** is allowed until V0.4, as without a password it could as well be
  a caller whose old connection has not ended yet.
- **Two posts at once** are no conflict, as each body is in its channel's row of `BD$`, and
  a message gets its number when it is written.
- **`W`** lists the callers who have given a name, the asker too. It shows no
  addresses, which are for the sysop only.
- **`NCH`** may be 1 to 3, as the monitor has 4 connections. The sysop's screen needs no
  change: two more sessions take two rows from the log.

A draft of `W`, whose states are those of the sysop's screen, and of a full board:

```
> w
Name              Since     Idle   State
ANNA              14:02:11  3:05   writing
SØREN             14:29:41  0:00   menu

$ telnet 192.168.1.64 2323
(...)
The board is full, with 3 callers. Please try again later.
Connection closed by foreign host.
```

Steps, each with its tests:

1. [x] `NCH = 3`: tests with several callers at once, at the prompts and on the sysop's
       screen
2. [x] The queue of output, with a caller who takes none, and the end of a session that
       sends its queue first
3. [x] The fourth channel, which says that the board is full
4. [x] `W`, and its line in the help
5. [x] A run on the R6 with three callers, the times of a round of the main loop, and the
       README

Not in it: accounts, chat, and limits for each address, so one PC can still take all
three sessions.

### V0.4: accounts

A name belongs to the one who registered it, with a password that the card keeps only as
a salted hash. Every caller logs in, and the sysop can lock a user.

Tried on the PC (2026-12-14):

- **SHA-256 in BASIC works.** A block of 64 bytes takes 12.6 ms in niceemu as lines of
  BASIC, and 1.0 ms with `COMPILE`, which V3.4 has and V3.3.1 has not. The R6 is yet to be
  timed.
- **GNU `telnet` hides the password** after `IAC WILL ECHO`. It still sends whole lines and
  takes backspace, and after `IAC WONT ECHO` it shows what is typed again.

The rules:

- **The hash** is PBKDF2 with HMAC-SHA-256, so a test can compare it with Python's `hashlib`.
  The input is the bytes in ISO 8859-1. Each iteration is two blocks of SHA-256. The number
  of iterations is the setting `ITER`, and each user's record has its own, so it can be
  raised later. It is 1000, for a login that takes about 1.1 seconds on the R6, by the times
  of 300 below. It was 300 until the hash had `WADD` and `ROR`, which made an iteration 4 times
  as fast: a login took 1.3 seconds then. The users of that time keep their 300 until they
  change their password.
- **`COMPILE`** turns the function of SHA-256 into machine code. Where it cannot, the same
  lines run, only slower, and the log tells so. A compiled function can have no `LOCAL`, so
  its variables have names that nothing else uses. Since V3.4 is out, they all have `%`, and
  the sums are `WADD` and the rotations `ROR`, so the code computes with the processor and
  not the FPU.
- **The hash is made in slices** of about 10 ms, one in each visit to the channel, so the
  others are served meanwhile. The session takes no input until it is done, and a lost
  connection ends it.
- **The salt** is 16 bytes of the random word at `0xFFFFFF52`, which V3.4 has. Until it was
  out, the salt fell back to `RND` where the word reads 0, as on V3.3.1.
- **Log in**: the name, then the password, or an empty line to go back to the name. After a
  wrong one the next question comes 3 seconds later, and the third one in a call ends it.
  The next login that works tells how many were wrong since the last one, counted since the
  server's start. No account is locked by wrong passwords, as anyone could then lock out
  another.
- **Register**: a name that is not known gets a question, so that a typing error makes no
  account, and then the password twice. A password has 8 to 64 characters, and capitals
  count. A longer line is refused, not cut.
- **`C`** changes the password: the old one, and the new one twice. `/A` in place of a
  password drops a registration or a change, and so no password is `/A`.
- **The same user twice**: a login with the right password ends the older call, which is
  most likely a connection that was lost. This replaces V0.3's rule for names.
- **No guests**: without an account one can only register. Anyone may do that, so a guest
  would gain nothing.
- **No password is shown or logged**, also not its length, and the arrays do not keep it
  once the hash is made. But telnet sends it in the clear, so the server says at the
  registration not to use one from elsewhere. `nc` takes no options, and shows it as typed.
- **Old messages** keep their authors' names. Whoever registers such a name first is taken
  for the author, so on a wall that is in use the known callers should register first.

**`USERS.TXT`**, on the card beside the wall, has a line for each record. The last one of a
name counts, and a change is a new record, as for the messages. After the name come the
date of the registration, the state, the iterations, the salt, and the hash, both in hex:

    @1|ANNA|2026-12-20 14:02:11|U|500|<32 digits>|<64 digits>

- **The state** is `U` for a user, or `L` for a locked one.
- **A record counts only if it is whole**, with every digit of its hash. A damaged line is
  skipped, and the log tells so. A file that does not end in a LF gets one before the next
  record.
- **A file that cannot be read is not an empty one.** Then no one can log in or register, and
  callers are told so, as otherwise a missing card would let anyone take a name. Only where
  the folder can be read and has no such file does the board start with no users. If the
  file is gone after users were read from it, it counts as one that cannot be read.
- **100 users** are read into arrays at the start, `UMAX`. After that, no one can register.

**The sysop** gets the key `U`, which shows the users in place of the messages, `N` and `P`
for the next and previous ones, and two keys that gather a number from the list:

| Key | What it does |
|---|---|
| `K n` | Locks user `n`, and throws them out if they are on, or unlocks them |
| `C n` | After a `Y`, gives user `n` a new random password, for one who forgot theirs. The bottom row shows it until the next key, and the log does not. Keys are dropped while its hash is made, so that none hides it at once |

Both work only in the list, and `U` there goes back to the messages.

A draft of a session, where `(hidden)` is what the caller types and telnet does not show:

```
Your name: anna
There is no user ANNA. Register this name (Y/N)? y
Choose a password of 8 to 64 characters. It is sent in the clear, so use one
that you have nowhere else. /A drops the registration.
Password: (hidden)
Again: (hidden)
Welcome, ANNA. There are 17 messages. Type ? for help.

Your name: bo
Password: (hidden)
That is not the password.
Password: (hidden)
Welcome, BO. There are 17 messages. Type ? for help.
There was 1 wrong password since your last call.
```

And of the sysop's list of users:

```
 USERS                                                   3 of 100, locked 1
   NO  NAME             REGISTERED        STATE    WRONG
--------------------------------------------------------------------------------
    1  ANNA             2026-12-20 14:02  on           0
    2  BO               2026-12-20 14:10               1
    3  CARL             2026-12-21 09:30  locked       0
```

Steps, each with its tests:

1. [x] The hash: SHA-256, HMAC, and PBKDF2, against known values and Python's `hashlib`, with
       and without `COMPILE`, in slices, and its times on the R6, which give `ITER`. If it is
       too slow without `COMPILE`, V0.4 needs V3.4
2. [x] The users' store: the scan, a search by name, a new record, and the salt
3. [x] Register and log in, with no echo, the hash in slices, the wrong passwords, and a user
       who is on already
4. [x] `C`, the change of a password
5. [x] The sysop's list of users, `K`, and `C`
6. [x] A run on the R6 with `telnet`, the longest round of the main loop during a login, and
       the README, also on how to move from V0.3, and a try by hand on the R6 (2026-12-15)

Not in it: limits for each address and for the registrations of a day, which come with the
Internet in V0.6, a sysop who calls over the network, and deleting a user, whose name could
then be taken by another.

### V0.5: forums

Several walls, each with a subject of its own, replies, a list that goes on to older
messages, and the messages that are new since the last visit. A board with no `FORUMS.TXT`
has one forum, the wall, and looks as in V0.4 but for the new commands.

Tried in niceemu (2026-12-14): V0.4 leaves 53300 words free at its start, without the
sysop's screen, and a string takes a word for each character. With an index of 8 forums with
1000 messages each, and the users' salts and hashes in whole numbers and not in strings,
15400 words are left after step 3 when all texts are there: 100 users, 100 lines of the
log, and three callers with the longest post written and a page in Danish in the queue. A
count over 1000 entries of the index takes 23 ms.

The rules:

- **`FORUMS.TXT`** has lines `NUMBER|NAME`, with a number from 1 to 8 and a name of up to 30
  characters. The last line of a number counts, and one with no name hides the forum. Forum 1
  is `The wall` until a line says otherwise. A damaged line is skipped, and the log tells so.
- **The sysop edits the forums on the board**, while the server runs: each change is a new
  line at the end of the file, and counts at once. No PC is needed, but as it is plain text,
  an editor there works too, while the server is stopped.
- **The number gives the file**: 1 is `WALL.MSG`, so the wall needs no conversion, and 2 to 8
  are `F02.MSG` to `F08.MSG`. A hidden forum keeps its file, and gets its messages back with
  a new name. So a number should not be used again for another subject.
- **A forum is hidden** while callers may be in it: their next command tells them so, and puts
  them in the first forum of the list. A post that is being written is still saved. The last
  forum that is left cannot be hidden.
- **A forum that is added** has its file scanned then, if there is one, which holds the callers
  up for about 1.1 ms a message on the R6.
- **If `FORUMS.TXT` is there but cannot be read**, the server has only the wall, tells the
  sysop, and takes no change of the forums before it can be read.
- **Each forum is a wall of its own**: its messages count from 1, and its file has the scan,
  the damage, and the failures of V0.1. A failure makes only that forum be read again.
- **1000 messages a forum**, `NMAX`, in place of 5000 for the wall, as the index is now
  `MP%(FMAX, NMAX)`, 8000 words. A message above that number is not shown, and the log calls
  it damage. A board with few forums may have a lower `FMAX` and a higher `NMAX`, such as 1
  and 5000.
- **The start** scans all forums, at about 1.1 ms a message on the R6, so 8 forums of 1000
  messages take about 9 s. The server takes no callers before its end.
- **A session is in one forum**, the first of the list after a login, and all commands are
  about it. With more than one forum the prompt has its name. A post goes to the forum where
  it was begun, as its writer gives no commands before its end.
- **A reply** is a message whose header tells what it answers. `A n` answers message `n`, and
  `A` alone the one read last. The subject is the old one behind `Re: `, which is not put
  there twice, and cut at 78 characters, and the caller is not asked for it. Reading it
  shows `Reply to message 17, by ANNA`, or the number alone if that message is deleted.
- **The header of a reply** has one field more, and the version 2:
  `@2|18|2026-12-20 14:30:00|BO|2|46|17|Re: Hello world`. Other messages keep `@1`, so a file
  without replies is still one of V0.4. V0.4 takes a reply for damage, and skips it.
- **Pages**: `L` lists the latest 20 messages, and an empty line right after a list goes on
  with the next 20 older ones, as the last line of a list tells while there are some. `L n`
  starts at message `n`. At other times an empty line does
  nothing, as now.
- **New messages**: each user has a mark in each forum, the number of the last message that
  counts as seen. What is above it and not deleted is new. `N` reads the next new one, and
  moves the mark to it. After the last new one of a forum, `N` goes on to the next forum that
  has some, and says so.
- **`R n` moves no mark**, as a caller who reads the latest message has not seen those before
  it. `N *` marks all in the forum as seen. A post of one's own moves the mark if nothing was
  new before it.
- **The first visit**: for a user with no mark in a forum, the latest 20 messages are new, so
  that a newcomer does not get thousands.
- **A count stops at 99**, shown as `99+`, so that `F` and the login stay short.

**`SEEN.TXT`** has the marks, one record for each call in which they changed, written at its
end: `@1|ANNA|2026-12-20 15:10:40|1:17,2:4`. The last record of a name counts. It is not in
`USERS.TXT`, as that file has the passwords' hashes, and is better not written at each call.
If the server stops without its `Q`, the marks of the calls that were on are lost, and those
messages are new once more. A failure to write it is a line in the log, and stops no one. A
file that cannot be read counts as no marks, and then none are written before the next start,
so that the old ones are not lost.

The commands that are new or change:

| Command | What it does |
|---|---|
| `F` | Lists the forums, with the messages and the new ones of each |
| `F n` | Goes to forum `n` |
| `L`, `L n` | Lists the latest 20 messages, or 20 from `n` down. RETURN goes on |
| `N`, `N *` | Reads the next new message, or marks all in this forum as seen |
| `A`, `A n` | Answers the message read last, or message `n` |

**The sysop's** rows of messages show one forum at a time, with its name in their title, and
`D` and `R` are about that one. The log tells the forum with a message's number, as `read
message 2/17`, when there is more than one. The bottom row has no room for another key as it
is, so its texts get shorter: the `n` of `D n` goes, as the key itself asks for the number. The new key `F` shows the list of forums in place of the
messages, and back, with a row for each of the 8 numbers, and so two rows less of the log:

| Key | What it does |
|---|---|
| `S n` | Shows the messages of forum `n` |
| `E n` | Edits the name of forum `n` in the bottom row. RETURN saves it, and ESC drops the change. A number that is free makes a new forum, and an empty name hides the forum, after a `Y` |

```
 FORUMS                                                  3 of 8
   NO  NAME                            MESSAGES  DELETED  FILE
--------------------------------------------------------------------------------
    1  The wall                              17        1  WALL.MSG
    2  Retro computers                        4        0  F02.MSG
    3  For sale                               0        0  F03.MSG
    4
 (...)
 S Show  E Name  T Throw out  F Messages  U Users  L Log  Q Quit
 Name of forum 4: Music_
```

The name is the first text that the sysop types: until now the keys gathered only numbers.
Its keys are the printable ones, also the Danish letters, and backspace. The callers are
served meanwhile, and all other commands wait for RETURN or ESC.

A draft of a session:

```
Welcome, ANNA. There are 17 messages, 2 of them new. Type ? for help.
There are 3 new messages in other forums. F lists the forums.

1 The wall> f
  No  Forum                           Messages   New
   1  The wall                              17     2
   2  Retro computers                        4     3
   3  For sale                               0     0

1 The wall> n
Message 16, by BO, 2026-12-20 14:30
Subject: Re: Hello world
Reply to message 12, by ANNA

I agree.

1 The wall> a
Answer to message 16: Re: Hello world
Up to 20 lines. A line with only . ends the message, /A drops it.
 1: 
```

Steps, each with its tests:

1. [x] The store for several forums: `FORUMS.TXT`, an index, counts, and a state of the file
       for each forum, and the scan of all. The server still shows forum 1 alone, and the
       tests of V0.1 to V0.4 pass as they are
2. [x] `F`, the prompt with the forum's name, and posts in different forums
3. [x] The sysop's screen: the forum in the title, the list of forums, `S`, and the log
4. [x] `E`: the editor of a name, and a forum that is added, renamed, or hidden while callers
       are on
5. [x] `L n`, and the empty line that goes on with a list
6. [x] Replies: the header of version 2, `A`, and the line that tells what is answered
7. [x] `SEEN.TXT`, `N`, `N *`, and the counts at the login and in `F`
8. [x] A run on the R6 with 8 forums, and names typed on its keyboard: the time of the start,
       the memory left with three callers on, the longest round during `F` and `N`, and the
       README, also on how to move from V0.4

   On the R6 (2026-12-15, with a build of NiceMon dev-V3.4): the board's 121 tests pass, after
   three fixes of the tests. The start reads 8 forums of 1000 messages in 8.6 s. The counts of
   the new messages in all 8 take 20 ms at a login, at a first visit or with 100 new in each,
   and 0.7 ms with none. The longest round is 23 ms during `F`, and 114 ms during `N`, which
   sends a page, as `R n` does (115 ms for one in Danish). With everything full 8900 words are
   left. A login takes 0.8 s, and two at once 1.5 s. The names typed on the board's own keyboard,
   and the rest of a try by hand, work as they should.

Not in it: the list of forums in another order than by number, a view of a thread, a search,
moving a message to another forum, and forums that only some users may read or write.

### V0.6: the Internet

Needs NiceMon V3.4, for #211. Limits for each address, for the registrations of
a day, and for the posts of an hour; tests with hostile input, and a run of some
days. The banner says that telnet sends passwords in the clear. Only then does
the router forward a port.

On the Internet the callers are not only people. Scanners try every telnet port, connect,
send `root` and `admin`, or nothing, and come again; a vandal can register names and post
until the card is full. Each of them must cost the others little, and the log and the card
must not grow with each try.

The rules:

- **A table of addresses**, `TMAX` of them, 32, in memory only, has for each the time of
  its last connection and its counts: the connections of the last minute, the wrong
  passwords of the last hour, and the registrations of the day. A new address takes the
  row of the oldest. It is empty at each start, so it costs nothing on the card.
- **Sessions of one address**: at most `ASES` at once, 2, so one PC cannot take all three.
  In niceemu every caller of the bridge is `10.0.0.2`, so the tests of several callers
  raise it to 3, and a test of two addresses uses a `Script` of `tcppeer.py` with an
  address of its own.
- **Connections of one address**: more than `ACON`, 6, in a minute, and the address is
  refused for the rest of that minute.
- **A refused caller** gets one line and a close, as the full board's does, and no session.
  The log tells of the first refusal of an address in its minute, so a flood of connections
  is a line a minute and not a line each. A caller turned away by a full board counts as a
  connection, and is a refusal for the log too.
- **A refused caller who does not hang up** has `RCLOSE`, 1 s, for it, and not the 5 s of
  `TCLOSE`, and is then reset with no line in the log. Past `ACON + 1` connections in its
  minute, an address is reset at once, with no line sent: the one before was told why. So a
  flood of SYNs from one address takes a channel for a round of the main loop each.
- **A handshake that is not done** in `SYNWAIT`, 3 s, is reset. NiceMon would keep its
  channel for 45 s, so that 4 SYNs that get no ACK would hold the whole board.
- **The time to log in**: a caller who has not logged in after `LOGIN` seconds, 60, is
  logged off, so a scanner that connects and waits holds a session for a minute and not
  for 5.
- **Wrong passwords of one address**: after `AWRONG`, 10, in an hour, its callers get no
  more questions for a password in that hour: they are told so, and the call ends. With the
  wait of 3 seconds and the 3 of a call, a guesser has 10 tries an hour from each address.
  A user is still never locked by wrong passwords, as V0.4 says.
- **Registrations**: at most `AREG`, 2, from one address in a day, and `DREG`, 10, on the
  whole board in a day, by the board's date. After that a name that is not known gets no
  question to register, but a line that tells why, as for a board with no room for users.
  The registration itself counts again, as two callers may have been asked at once. The
  names of `NOREG$`, `SYSOP`, `ROOT`, `ADMIN`, and `GUEST`, cannot be registered.
- **Posts**: at most `UPOST`, 10, from one user in an hour, counted in an array of `UMAX`.
  The 11th is refused at `P` or `A`, before the subject, so no text is lost.
- **The banner** says, after the name of the board, that telnet sends passwords in the clear.
  That line is a setting, so a board on the LAN may leave it out.
- **The window of a count** starts at its first event, and the count is 0 again when the
  window is over, so no timer runs through the table.

A draft of the refusals:

```
$ telnet bbs.example.net 2323
(...)
Too many connections from your address. Please try again in a minute.
Connection closed by foreign host.

Password: (hidden)
That is not the password.
There were too many wrong passwords from your address. Please try again later.
Connection closed by foreign host.

Your name: carl
There is no user CARL, and no more users can register today.
Please try again tomorrow.
```

Steps, each with its tests:

1. [x] The line of the banner, and a `Script` with an address of its own: two addresses at
       once in niceemu, and TCP's sequence numbers of V3.4, which show no pattern over 100
       connections

   The second address is `Peers` in `tools/bridge.py`, which answers ARP for it, so
   `tcppeer.py` stays as it is. In niceemu (2026-12-16) each of the 32 bits of the board's
   first sequence number is set in about half of 100 connections. The board's own are not
   tested, as a socket of the PC does not show them.
2. [x] The table of addresses: `ASES`, `ACON`, the refusals, their lines in the log, and
       `LOGIN`

   The tests set `ASES` to 3 and `ACON` to 1000, as all their callers have one address, but
   where a test has its own. A refused caller who does not hang up holds the channel for
   `TCLOSE`, as any closing one does, which step 4 looks at. With all full, 8763 words are
   left, 140 fewer than in V0.5.
3. [x] The limits of a user and of a day: `AWRONG`, `AREG`, `DREG`, the names that are not
       allowed, and `UPOST`

   The tests open all the limits of an address, as their callers have one, but those that a
   test sets itself. With all full, 6334 words are left, 2430 fewer than after step 2: the
   new arrays take 730, and the code, most of all its remarks, the rest.
4. [x] Hostile input, in each state of a session: random bytes, telnet's options without an
       end, a flood of connections, handshakes that are never done, a caller who sends a byte
       a minute, and GNU `telnet` on port 23, which sends its options first. Afterward the
       server answers, and has the same memory free and no frames lost

   Found in niceemu (2026-12-16), and fixed: 4 handshakes that are never done held the board
   for 45 s, and refused callers who do not hang up held a channel for `TCLOSE` each, with a
   line in the log each, so the rules of `SYNWAIT` and `RCLOSE` above. Random bytes in each of
   the 8 states of a session, 3000 a state, leave the same words free after a second round
   as after the first, and after a fourth too in a try by hand, once the log's latest lines
   are counted, and trap no error. With all full, 5792 words are left. `telnet` with a port of `-N` sends 11 options first, as on port 23, and gets none
   answered. A flood of SYNs from one address still keeps others out while it lasts.
5. [x] A run of a day on the LAN, on the R6, with callers from the PC who log in, read, post,
       and hang up at random, and the memory and the log after it

   On the R6 (2026-12-21, NiceMon V4.0.1): 24 hours, 1145 calls, 1129 logins, and 1000 posts,
   which filled the forum. The slowest answer took 2.0 s, and no error was trapped. After the
   first minutes the free words stay between 60800 and 61700. All messages in the file are
   whole, and the log file grew to 390 KB.
6. [x] Corner cases on the R6, after the day-long run, which has two callers at most:
       `tools/corners.py`. With three sessions of an address allowed: three callers at once,
       so channel 3, and a fourth who finds the board full; three who hang up or reset at
       the same moment, and three who call right after; the same user twice; a caller who
       does not read; a byte at a time with telnet's commands and CR NUL; lines and bodies
       that are too long; a post cut off; the timeouts of three at once; resets while the
       board sends; 100 connections that close at once. Then with the board's own limits,
       `ASES` and `ACON`. After each, the memory, and no error trapped

   In niceemu (2026-12-18, NiceMon V4.0): all 14 pass in 9 minutes, with 10 rounds, and the
   free words stay between 66321 and 67480. Callers who hang up together can meet
   [#243](https://github.com/MJoergen/NiceMonMEGA65/issues/243), two channels with one
   handle; the run counts such a stall, and waits for the board to recover.

   On the R6 (2026-12-21, NiceMon V4.0.1, which fixes #243): 12 of the 14 pass in 10 minutes,
   with no stall. The other two are "three at once", which failed by a fault of the tool
   ([#2](https://github.com/MJoergen/nice_bbs/issues/2)): the board's log has the callers on
   channel 3. The free words stay between 60768 and 62269.
7. [x] The router forwards the port, and a run of some days on the Internet: the log read
       after it, the size of the files, and the README, also on the limits and on how to move
       from V0.5

   On the R6 (2026-12-21 15:18 to 2026-12-27 00:18, NiceMon V4.0.1, `tools/internet.py`),
   129 hours with outside port 23 forwarded to 2323, on the card's own files. 2607
   connections came from 350 outside addresses, 1299 of them on the first full day and
   190 on the last; one address made 969. None but the sysop's own logged in, no wrong
   password was given, and nobody registered from outside but in a test by hand. The board
   refused 13 floods for `ACON`, one for `ASES`, and turned 7 away when it was full; 41 were
   logged off by `LOGIN`. A probe logged in every 10 minutes, 773 times, all ok, the
   slowest login 1.4 s, and no error was trapped. The card's log, `BBS.LOG`, grew by 7636 lines,
   to 392 KB, about 70 KB a day, most of it the scanners' connected and hung up.

   A test by hand from the Internet (2026-12-25, 25 minutes): bytes at random, long lines,
   telnet's options with no end, a flood of connections, a slow sender, the reserved names,
   bad numbers for `R`, `A`, and `L`, and 11 posts, of which the 11th met `UPOST`. All
   held, with the free words the same before and after.

   The free words: 62086 at the start, 60239 at the end, and 56642 at the least. They fall
   by about 160 words a call, and come back 1500 to 4000 at once, each time to about 60700
   ([#4](https://github.com/MJoergen/nice_bbs/issues/4)). Four times no caller came from
   outside for 2 hours or so, while the board answered on the LAN: the router's or the
   provider's doing. GNU `telnet` with no port showed a `^M` at each line
   ([#3](https://github.com/MJoergen/nice_bbs/issues/3)), which the BBS's echo fixes
   (see Input).

Not in it: a list of addresses that the sysop bars, limits for whole networks and not only
addresses, a cipher, which BASIC cannot do, and a sysop who calls over the network.

### V0.7: the client

A program in BASIC, `src/client.bas`, that calls the BBS from another board, a MEGA65 or a
Nexys4DDR, with menus, lists to walk through with the cursor keys, and an editor for a whole
message. `telnet` and `nc` work as before. The server's program was `BBS.BAS` until now, and
is `SERVER.BAS` beside it: `RUN "/BBS/SERVER"` and `RUN "/BBS/CLIENT"`.

Tried in niceemu (2026-12-28), with BASIC's `HIMEM` of each board: an empty BASIC has 116200
words free on the MEGA65 and 55800 on the Nexys4DDR. The server's 2026 lines take 36900 of
them, before its arrays. So a client of 1000 lines leaves about 37000 on the Nexys4DDR.
The server has 32900 words left with all full, on NiceMon V4.0.1's `HIMEM`, so the client mode
below fits in it.

**The client mode of the server.** The client does not read the text that is meant for
people, as each new wording would break it. It asks the server for records instead:

- **The start**: at `Your name:` the client sends the line `@CLIENT 1`, where 1 is the version
  of the records. No name can have an `@`, so a server of V0.6 answers that it is no name, and
  the client tells that the server is too old. A server that knows the mode answers `@HELLO`,
  and the client drops all that came before it, the banner and telnet's options too.
- **The commands stay as they are**, and so do the states of a session, the limits, and the
  log. Only what the server sends differs, in place of the prompt and in the lists of `L`, `R`,
  `N`, `F`, and `W`.
- **A record** is a line that starts with `@`, with `|` between its fields. A text that may
  have a `|` is the last field.
- **Each answer ends with `@P`**, in place of the prompt, so the client knows when it is whole,
  and what the next line is taken for. After a password it comes when the hash is made, or the
  wait is over. A call that the server ends has no `@P`, but a remark and the close.
- **Any other line is a remark for the user**, such as `There is no message 99.`, which the
  client shows as it is. So the server's refusals and errors need no records of their own. No remark
  starts with a text that a user or the sysop chose, which may have an `@`.
- **A body** goes both ways with a blank before each line, as on the card, so a line with only
  `.` or `/A` can be posted. The server takes the blank away. A line of a body that it takes has
  no answer, so the client sends all of them and the `.` at once, and that one has. Lines past
  `BMAX` are dropped, and only the `.` ends the message.
- **No echo and no telnet options** in this mode. The client hides the password itself. The
  text is UTF-8 as for all callers, which leaves the terminal's layer as it is.

| Record | When |
|---|---|
| `@HELLO\|1\|V0.7\|78\|20\|20` | The answer to `@CLIENT 1`: the version of the records, the server's, `LMAX`, `BMAX`, and `LISTN` |
| `@P\|STATE\|FORUM\|MESSAGES\|NEW\|NAME` | The end of an answer: the session's state, as in `ST`, and its forum, 0 before the login. `NEW` is 100 for more than 99, and both counts are -1 when the forum cannot be read |
| `@F\|NO\|MESSAGES\|NEW\|NAME` | A forum, of `F`, with the counts as in `@P` |
| `@M\|NO\|DATE\|AUTHOR\|NEW\|SUBJECT` | A message of a list, with `NEW` 1 above the user's mark |
| `@O\|NO` | After a list: the message that older ones start at, or 0 for none |
| `@R\|NO\|DATE\|AUTHOR\|REPLY TO\|ITS AUTHOR\|SUBJECT` | The header of a message, before its body: the message that it answers, or 0, and the author of that one, or nothing when it is deleted |
| `@T\| TEXT` | A line of a body |
| `@W\|NAME\|SINCE\|IDLE\|STATE` | A caller, of `W` |

The rules of the client:

- **One program for both boards**, with no setting for either: it uses no TLS, no SSH, and no
  sprites, which only the MEGA65 has, and stays within the Nexys4DDR's memory. It needs
  NiceMon V4.0.1, as the server does.
- **The card is not needed**, but for the phone book. Without one the client asks for the
  address each time.
- **The phone book**, `PHONE.TXT` beside the program, has lines `NAME|HOST|PORT|USER`, which the
  client writes. It never has a password.
- **The network**: with no IP address the client does `DHCP`. A name in place of an address
  needs a DNS server, which `DHCP` gives.
- **The screen** is drawn with `CHAR` in colors: a title with the board and the forum, the rows
  of a list or a message, a row for remarks, and a row with the keys that work. Only what
  changed is drawn. The shades have little blue, on the server too, as the user asked after the
  first look at the boards (2026-12-29).
- **The keys** are the same everywhere: up and down move the bar, RETURN opens, ESC goes back,
  and a letter does what the bottom row says. While an answer is on its way, keys are kept
  for after it, but ESC, which closes a call that hangs.
- **The editor** has all `BMAX` lines on the screen. The cursor keys move in it, a word that
  does not fit goes to the next line, and nothing is sent before the user says so.
- **A post is not lost** with the connection, or by `UPOST`: the text stays in the client until
  the server has said that it is posted, or the user drops it.
- **A call that ends**, by the idle limit, the sysop, or the network, goes back to the phone
  book with the server's last remark. The client sends nothing on its own to stay on, as the
  idle limit is there for the others.
- **What comes from the server is not trusted**: a control character, a field that is missing, a
  number out of range, or a line without an end is dropped, and never stops the client.

A draft of the messages of a forum, of 80×32 characters:

```
+--------------------------------------------------------------------------------+
| NICE BBS     Michael's board                         ANNA in 1 The wall        |
|                                                                                |
|     NO  DATE              AUTHOR            SUBJECT                            |
|--------------------------------------------------------------------------------|
|  *  17  2026-12-28 14:30  MICHAEL           Hello world                        |
|> *  16  2026-12-28 11:02  SØREN             Blåbærgrød, the recipe            <|
|     14  2026-12-27 20:15  ANNA              Which SD card do you use?          |
|     13  2026-12-27 19:58  MICHAEL           Re: the fan of the R6              |
| (...)                                                                          |
|--------------------------------------------------------------------------------|
| 17 messages, 2 of them new                                                     |
| RETURN Read  N Next new  P Post  A Answer  F Forums  W Who  ESC Back           |
+--------------------------------------------------------------------------------+
```

And of the editor:

```
+--------------------------------------------------------------------------------+
| NICE BBS     Michael's board                         ANNA in 1 The wall        |
|                                                                                |
| Answer to message 14, by ANNA                                                  |
| Subject: Re: Which SD card do you use?                                         |
|--------------------------------------------------------------------------------|
|  1 An old one of 8 GB.                                                         |
|  2 It works fine, også med æ, ø og å._                                         |
|  3                                                                             |
| (...)                                                                          |
| 20                                                                             |
|--------------------------------------------------------------------------------|
|                                                                                |
| F1 Send   ESC Drop                                                             |
+--------------------------------------------------------------------------------+
```

**The tests** run two niceemus (`tests/test_client.py`), one with the server and one with the client, whose keys and
screen they use over the debug link, as for the sysop's screen. `tools/bridge.py` learns to
pass a connection that a program opens on to a port of the PC. Each test of the client runs
with `HIMEM = 0x4DC00`, the Nexys4DDR's. What a real server does not send, such as damaged
records, comes from a server in Python.

Steps, each with its tests:

1. [x] The tools for two programs: `format`, `renumber`, `put`, `card`, and `places.py` for
       both, a bridge for calls out of niceemu, and `make play-client`. A client that
       connects and shows what comes. Which codes the cursor keys and F1 give with `GET`, on
       both boards

   The codes are those of NiceMon's SYSTEM.md, the same on both boards: `ESC [ A` to
   `ESC [ D` for the cursor keys, and `ESC O P` for F1. The tests send them over the debug
   link; the keyboards themselves are for step 8. With the Nexys4DDR's `HIMEM`, 52700 words
   are left during a call. In niceemu (2026-12-28) the client takes 0.19 s for 1600
   characters of ASCII, and 1.07 s for 1600 Danish letters, which step 3 should make faster.
2. [x] The client mode of the server, tested with plain sockets, and the tests of V0.1 to V0.6
       as they are

   With all full, 31550 words are left on the MEGA65, 1400 fewer than before. The banner says
   V0.6 until the last step.
3. [x] The client's frame: the screen, the keys, the line input, the records, and the end of a
       call

   The screen has the title in row 0, what the page has in row 2, 22 rows of the page from row
   4, 3 rows of remarks from row 27, the line that is typed in row 30, and the keys in row 31.
   Three rows of remarks, where the draft has one, as a login has several.

   A compiled function, `FNTEXT`, takes telnet's options, control characters, and UTF-8 out of
   the text in place. In niceemu (2026-12-28) a page of 20 lines of 78 letters takes 0.15 s with
   Danish letters and 0.09 s with ASCII, and 47700 words are left after a call with the
   Nexys4DDR's `HIMEM`. The question of a registration is no line of its own in the client mode,
   so the client asks it by the state.
4. [x] The phone book, log in, register, and the change of a password

   The book has up to 20 entries, in the order that they were added. `N` and `E` open a form of
   four fields, and `D` asks first. A user name in an entry is sent at once, so a login needs only
   the password, and the first login with an entry that has none puts it there. A line of
   `PHONE.TXT` that is no entry is written back as it was. A file that cannot be read, or with
   more lines than fit, is never written, and the client says that changes are not kept. BASIC
   cannot rename a file, so a power cut during a write may lose the book.

   ESC goes back where the BBS has an answer for it: `/A` at a new password, and an empty line at
   the password. Y or N answers the question of a registration with no RETURN. The setting
   `HOST$` calls a BBS at the start, and the end of any call is the phone book.
5. [x] The forums, the lists with older messages, reading, `N`, `N *`, and who is on

   After a login, a post, and any answer with no page of its own, the client asks for the latest
   messages by itself. ESC goes from a message or the callers to the list, on to the forums, and
   from there it sends `Q`. The bar goes past the end of a page to the older messages, and back,
   and in a message up and down read the others of its list. `M` is the server's `N *`.

   An ESC during an answer waits with the other keys, and ends the call only once the client has
   said `Please wait`, after half a second, as a second ESC would else hang up by mistake.
6. [x] The editor: posts and answers, and a text that is kept when the call ends

   The server hears of a message only at F1. The client then sends the `P` or `A n`, the subject,
   and the text, with an `F n` first when the user is in another forum. What the server does not
   take is in the editor again, with its remark. When the call ends the message is kept, and `P`
   goes on with it after the next login. When it ends right after the text was sent, the client
   cannot know if it was posted, and says so. While the user writes, nothing is sent, so the
   server's idle limit may end the call.

   A line has 76 characters, as the row has its number too, and a subject 70. The subject of an
   answer is the server's. The keys go through a queue, as fast typing was lost while the client
   drew. With the Nexys4DDR's `HIMEM`, 37200 words are left.

   `TestHostile.test_junk` failed at times, and found a fault of the server: the output that a
   caller had not got when the connection was lost kept its room until a later caller used it.
7. [x] Damaged and hostile records, a server that stops in the middle of an answer, and one of
       V0.6

   A test answers random keys with random records, most of them damaged, for 25 s. 20 runs with
   other seeds found no error of the client, which had about 36000 words left. What else
   changed:

   - A remark of more than 175 characters was a `String too long`.
   - A server that names another forum in each answer had the client ask for the list for ever,
     and ESC waited behind it. The client asks 5 times at most before the next key.
   - A server that goes on after `Q` does not hold the user: the call ends then.
   - A login with no name wrote the phone book at each answer.
   - Keys typed before the user can see that the call is over are dropped, as a second ESC left
     the client.

   The client tells that the server of V0.6 is too old, tried with that program itself
   (2026-12-28). With a network that is gone in the middle of a post, `TCP SEND` gives up after
   10 seconds, and the message is kept.
8. [x] A run with the R6 as the server and the Nexys4DDR as the client, and the other way round
       with the server in niceemu and the client on the R6: the times of a page, the memory
       left, and the README, for the callers too

   Done on 2026-12-29 with V4.0.1. The user tried the keyboards and the screens of both boards,
   and all worked but this: the Nexys4DDR takes every keyboard for a US one, so it has no `æ`,
   `ø`, and `å` (NiceMonMEGA65 #267), and white and blue were too bright, so the shades now have
   little blue. The log's `lost, error 54` is now `lost, reset by the caller`.

   Between the boards a list of 20 messages comes in 0.12 to 0.18 s, the next new message in
   0.11 s, and other keys answer in 0.06 s or so. The client leaves 36700 words free on the
   Nexys4DDR, and 95100 on the R6.

Not in it: chat, files to fetch, a board that is server and client at once, a sysop who calls
with the client, and a cipher: the password goes in the clear, as with `telnet`, and the client
says so at a registration.

### V0.8: SSH

Issue [#1](https://github.com/MJoergen/nice_bbs/issues/1): a call over SSH, so that no password
goes in the clear, and a caller can check that it is this board. `ssh -p 2222 anna@bbs.example`
calls the BBS, and so does `client.bas`. Telnet stays on 2323, for the LAN. SSH is in the BASIC of
NiceMon V4.0.2, and V0.8 needs V4.1, which fixes its close:

| | MEGA65 | Nexys4DDR |
|---|---|---|
| The server, `TCP LISTEN ..., SSH` | In the ROM | None. The BBS does not run there anyway, for its memory |
| The client, `TCP OPEN ..., SSH` | In the ROM | With NiceMon's file `SSH-V4.1.BIN` on the card, as `NICE/SSH.BIN` |

SSH is only the transport: NiceMon lets every caller in, with any name and no password, and the
BBS asks for the password in the encrypted channel. So the accounts, the hash, the wrong
passwords, the states of a session, and the client mode stay as they are.

Tried in niceemu (2026-12-30, V4.0.2), with a few lines of the server and the client changed:

- OpenSSH 9.6 registers, logs in, and gets the help, and after `Q` it ends with the status 0.
- With all full, 30300 words are left with four telnet channels, and 21200 with four of SSH, as
  each takes 2284 more. When channels change between SSH and telnet all the time, 575 changes in
  35 s, the free words settle, between 50300 and 53300 after the first 125.
- `TCPIP$` has the address in state 6, so a caller can be reset before the handshake's work. It
  takes 0.24 ms, where a whole handshake is 0.26 s of the R6's time.
- **`TCP CLOSE#N` waits on a channel of SSH** until the caller has closed too, up to 3 s, and the
  whole board with it. A caller who froze at `Q` held the main loop for 3.0 s. V4.1 ended that.
- The client calls the BBS with `SSH.BIN` and the Nexys4DDR's `HIMEM`, and `TCPKEY$` gives what
  `ssh-keygen -l` prints. 27500 words are left there, and 94100 on the MEGA65.

**The server:**

- **Two ports**: `PORT`, 2323, for telnet, and `SPORT`, 2222, for SSH. 0 turns one off.
- **Four equal channels.** NiceMon has 4 connections, and a channel listens on one port. Until now
  channels 1 to `NCH` have the sessions, and `NF` says that the board is full. With two ports,
  the last free channel of a session could listen on one of them only. So any of the 4 channels
  may have a session, and `NCH`, at most 3, is the most sessions at once:
  - A free channel listens on the port with fewer listeners, SSH's first. When one port has none
    and the other has two, one of them changes over. So with up to 2 callers both ports answer.
  - With 3 callers the last channel listens on `SPORT`, and tells that the board is full. NiceMon
    passes over a caller of telnet, whose TCP tries again, so the call is answered once there is
    room. When all three came by SSH, it is reset.
  - With one port off, it is as in V0.7.
- **One look at a channel in each round**: each `TCPSTATE` of a handshake does up to 25 ms of its
  work, so the round keeps the states in an array, where `FNROOM` asks again today.
- **The host key** is `NICE/SSH/HOSTKEY` on the card, which `TCP LISTEN` reads each time. The
  start reads `SSHKEY$`, and the log has the fingerprint. With no key the BBS serves telnet alone,
  and says so. A card that fails later has the listen tried again every few seconds, and not in
  each round.
- **Echo**: `ssh` shows nothing that is typed, so the BBS echoes as after telnet's `DO ECHO`, and
  not a password. No telnet option is sent, and none is looked for in what comes.
- **The name**: `TCPUSER$` is taken as the answer to `Your name:`, after the banner. `ssh` with no
  name sends that of the PC's user, so `N` at the question of a registration, or an empty password,
  goes back to `Your name:`. A text that cannot be a name is passed over with no remark.
- **`WARN$`** and the README's warning are for telnet alone.
- **Errors**: a failure of SSH, `DS` 82 to 85, is a trapped error, which a scanner makes with any
  bytes that are no SSH. The handler takes it for a lost caller, with a line in the log, and does
  not count it for `EMAX`, or a few scanners would start the server again.

**The limits:**

- A caller of SSH counts for `ACON` and `ASES` from state 6 on. One who is over a limit is reset
  there, with no text, as the text would cost the handshake. The log has its line as for telnet.
- A handshake has NiceMon's 30 s, and no less: at the first call `ssh` asks the user about the
  fingerprint in the middle of it. Whoever takes longer has to call again, which the README says.
- `LOGIN` starts when the shell is open.
- **The close**: only a caller who has logged in gets `TCP CLOSE#N`, after `Q` or a last word of the
  BBS. All others are reset, a second after the queue is empty, so that the last words arrive. A
  user can hold the board for 3 s a call, and so can a failure of SSH, until NiceMon does not wait
  there (step 4).

**The client:**

- **The phone book** gets a fifth field: nothing for telnet, `SSH` for a BBS whose key is not known
  yet, or its fingerprint. The lines of V0.7 stay as they are. The form asks `SSH (Y/N)`, with Y and
  port 2222 for a new entry.
- **The key**: at the first call the client shows the fingerprint, and asks before it sends
  anything. `Y` keeps it in the book. With another key than the book's it ends the call, and says
  why. To take a new key, the user sets SSH to `N` and back to `Y` in the entry.
- **The login of SSH** is always `@`, which is no name, so the BBS asks `Your name:` and the client
  answers `@CLIENT 1` as before. A host with a wrong key thus never gets the user's name.
- **On the Nexys4DDR** the start sets `HIMEM = 0x4C400` and loads `/SSH.BIN`. It looks for the file
  first, as a `LOAD` that finds none ends the program. Without the file telnet works, and a call
  with SSH tells what is missing.

A draft of a first call:

```
$ ssh -p 2222 anna@bbs.example
The authenticity of host '[bbs.example]:2222' can't be established.
ED25519 key fingerprint is SHA256:7TE22Avr4RO0fgGJmr1rJhS/ct5hhGeE2DZTD5ZMJKM.
Are you sure you want to continue connecting (yes/no/[fingerprint])? yes

NICE BBS V0.8
A bulletin board in BASIC on a MEGA65

There is no user ANNA. Register this name (Y/N)?
```

Steps, each with its tests:

1. [x] The tools: a host key for the tests on the card's image, a second port in `tools/bridge.py`,
       `make play` with `ssh`, and `make hostkey ETH=IP`, which puts a new key on the board's card,
       and never replaces one. The tests of V0.7 on V4.0.2

   `tests/test_ssh.py` has OpenSSH's `ssh` in a terminal, and calls a short program in BASIC with
   it, as the server takes no SSH before step 3. Until then `make play` only passes the port on,
   and nothing answers there. `make hostkey` was tried on a card in niceemu, not on the board. The
   tests of V0.7 pass on V4.0.2 in niceemu (2026-12-30).
2. [x] The four equal channels and the two ports, both with telnet, on the sysop's screen and for
       `T` too

   `SPORT` is 0 until step 3, so the board answers on 2323 alone. With one port too, a caller who
   comes while another's channel closes now gets a session, where the board was full before. With
   all full, 30600 words are left in niceemu. The screen has a row for channel 4, taken from
   the log.
3. [x] SSH on `SPORT`: state 6, the echo, the password that is hidden, the name of the login, the
       close, and a server with no key

   `SPORT` is 2222, and the log has the fingerprint in two lines at the start. With no host key the
   log says `no SSH: No SSH host key`, and telnet goes on. A key that cannot be read later is tried
   again every 5 s, and the log has a line when it fails and when it is back. A failure of SSH is
   a line of the caller in the log, and not counted for `EMAX`, which step 4 tries with more faults.
   With all full, of telnet, 29300 words are left in niceemu. Run in niceemu alone, with OpenSSH.
4. [x] The limits, the failures of SSH, and hostile callers: `sshpeer.py`'s faults, bytes that are no
       SSH, handshakes that stop, and callers who do not close

   `ACON` and `ASES` count a caller of SSH in state 6, so a fourth caller from one address is reset
   where one of telnet is told that the board is full. 11 faults of `sshpeer.py` give a line of the
   log each at most, on the right channel, and do not count for `EMAX`. A handshake that stops holds
   its channel for 30 s, and the others are served.
   **On V4.0.2 a stranger can hold the board too**: `TCPSTATE` waits up to 3 s when it raises a
   failure and the caller does not close, 3.0 s measured, and the BBS cannot avoid it. `ACON` allows
   it that many times a minute for each address. With the change of
   [NiceMonMEGA65 #271](https://github.com/MJoergen/NiceMonMEGA65/issues/271), as it was in work on
   2026-12-30, it is 0.11 s, also after `Q`. The tests pass with both ROMs, in niceemu. V4.1 has the
   change, and the tests need it now.
5. [x] The transport in the log and on the sysop's screen, and the memory with all full

   The screen has the column `VIA`, `tel` or `SSH`, and a caller in the handshake has a row with the
   state `keys`. The log says `connected with SSH`, and `connected` for telnet, as before. With all
   full, the four channels too, 27500 words are left with telnet and 18400 with SSH. After 144
   calls in 50 s that change between the two, the free words stay at 42000 or more. All in niceemu.
   These calls also showed a fault: with SSH, a caller who closed with text on its way kept its
   channel until `LOGIN` or `IDLE`, as the text can never go. Now it is `lost, closed by the caller`
   when nothing went for `TCLOSE`, 5 s.
6. [x] The client: SSH, the fifth field, the key, and `SSH.BIN`

   The form asks for SSH before the port, and changes the port between 2222 and 2323 with it. The
   list has the column `VIA`. A `Y` that was typed before the question of the key is on the screen
   is no answer. `HKEY$` is the setting for a call with `HOST$`, "" for telnet as before.
   `DIR$("/", "SSH.BIN")` looks for the file. The words that are left, in niceemu with V4.0.2: 28300
   on the Nexys4DDR with SSH, 34500 there with telnet and no `SSH.BIN`, and 94900 on the MEGA65
   with SSH. The tests of the Nexys4DDR's ROM take `ROM32=FILE` and `SSHBIN=FILE`, or the checkout's.
7. [x] Runs on the R6, with `ssh`, PuTTY, and the client on the Nexys4DDR: the times of a round
       during a handshake, `tools/corners.py` and `tools/soak.py` over SSH, and the README

   On the R6 and the Nexys4DDR (2026-12-30, NiceMon V4.0.2, the R6's BASIC three commits newer,
   with `TYPE` and `DIS` of a file). `make board-test` has the tests of SSH now, but those that need
   raw packets or another host key. All its tests have passed, though not in one run: the first found a
   stranger from the Internet on 2323, who took a channel of a test, and gaps in the tests.
   A handshake takes 0.31 s, and holds a round up for 26 ms at most ([Risks](#risks-and-open-questions)). With all full,
   27400 words are left with telnet and 18300 with SSH.
   `tools/corners.py --ssh`: all 14 cases pass in 14 minutes, with no stall, and the free words stay
   between 47000 and 53100. The client on the Nexys4DDR asks about the key 0.7 s after RETURN, logs
   in, posts, and reads, and the next call takes the key from the book. It leaves 28100 words free.
   `tools/soak.py --ssh`, an hour with a caller on each port: 40 calls, 18 of them with SSH, 51
   posts, and no error. The slowest answer took 1.3 s, the free words stay between 48800 and 53100,
   and the log has each call, login, and post.
   PuTTY was tried as `plink` 0.81, not with its window.

   On V4.1 (2026-12-31), with no change but remarks: all 233 tests in niceemu, all 150 on the R6 in one
   run of 28 minutes, the client on the Nexys4DDR, and `plink`. The free words with all full are the
   same as before. A caller who speaks no SSH and does not close holds a round up for 9 ms, where it
   was 3 s.
   `tools/corners.py --ssh`: all 14 cases again, with 47000 to 54400 words free.
   `tools/soak.py --mixed`, an hour with three callers who take telnet or SSH at random for each
   call: 487 calls, 230 of them with SSH, 521 posts, and the slowest answer took 2.9 s. The heap does
   get holes, but they do not add up: in the 13 pauses with nobody on, the free words went up and down
   between 46200 and 52000, and the holes between 0 and 5800, while their sum stayed between 51700
   and 52100, the same at the end as at the start. The only errors were three calls from the
   Internet, from two addresses, that were no SSH.
8. [x] The router forwards to 2222 in place of 2323, and two nights on the Internet

   First a night with outside port 22 forwarded to 2222, as scanners that speak SSH come there most,
   then one with outside port 2222, as it is to stay, and not the days that were planned.
   `tools/internet.py` lets go when the PC restarts, and picks the BBS up again.

   The first night (2026-12-31 06:09 to 2027-01-01 08:54, NiceMon V4.1), with the PC away for an upgrade
   from 06:24 to 08:16: no stop, and no error of BASIC. All 300 logins of the probe went well, half of
   them over SSH, with at most 0.4 s to the banner and 1.2 s for the login. The free words went
   between 46600 and 52900, and came back to 52000 or more in most hours to the end.
   109 addresses of strangers called, and none got as far as the BBS: 280 calls had no SSH algorithm
   in common or no strict key exchange, which NiceMon does not tell apart
   ([NiceMonMEGA65 #278](https://github.com/MJoergen/NiceMonMEGA65/issues/278)), 58 were too slow with
   the handshake, 19 spoke no SSH, and 22 were refused by the limits for an address. So the night
   tried the handshake and the limits, but not a stranger in a session over SSH. Some may have come
   through the handshake: who asks for a command in place of a shell, and stays, is too slow as well
   after 30 s, and who left before the shell was open had no line in the log. It has one
   since, `no call, hung up`.
   `TestBots` does what such programs do once they are in, in niceemu and on the R6 (2027-01-01).

   A NiceMon after V4.1 tells the two causes of #278 apart, with a `DS` of its own, 88, for no strict
   key exchange. The BBS takes it as a failed call too, tried in niceemu with a ROM of `dev-V4.1.1`.
   Before that it was an error of the BBS.

   The whole suite on the R6 (2027-01-01, V4.1): 154 of 154. Its first run had 10 failures, as the
   tests called up to 30 ms too early, before the board had opened its ports.

   The second night (2027-01-01 18:45 to 2027-01-02 06:32), on outside port 2222: no stop, and no
   error of the BBS. All 142 logins of the probe went well, half of them over SSH, again with at most
   0.4 s to the banner and 1.2 s for the login, and the free words were 52800 at the start, 45800 at
   the least, and 52100 at the end. It was quiet: 13 addresses of strangers, with 35 lines in the
   log, and none of them opened a session. One call from outside by a known user went well.

   In that log an address was refused for more than 6 connections after 5 lines only. NiceMon gives
   state 6 from a caller's SYN on, so one whose TCP connection is never done is counted, and has no line
   ([NiceMonMEGA65 #282](https://github.com/MJoergen/NiceMonMEGA65/issues/282)). It is the likely
   cause there, and gives the same lines in niceemu.

   What the callers of outside port 22 offer, as `tools/scanners.py` noted it on the PC (2027-01-01
   09:06 to 2027-01-02 06:40), 1070 calls from 205 addresses: 333 calls, of 135 addresses, had all
   that NiceMon needs. 608 missed something: 607 of them strict key exchange, and 586 of those nothing
   else, in bursts from 11 addresses, one with 412 calls. Only 22 missed an algorithm, mostly
   `chacha20-poly1305`, so more algorithms would let hardly anyone else in. Of the other 129, 73
   hung up before their lists, 38 were too slow, 11 spoke no SSH, and 7 reset. So strict key exchange
   was probably the reason for most of the first night's 280 too.

Not in it: a login with a key, which needs
[NiceMonMEGA65 #251](https://github.com/MJoergen/NiceMonMEGA65/issues/251), the size of the
terminal, more than one host key, and files over SSH.

### V1.0: the look

ANSI colors that each user may turn on, a choice of characters for terminals
without UTF-8 (ISO 8859-1, code page 437 or 865, or ASCII with `ae` for `æ`), which
changes only the terminal's layer, and a README.md that is complete for the
users and the sysop.

### Ideas with no stage

Mail between users, chat, files to fetch, and games.

## Tests

`make test` runs the real program in niceemu, with a new card's image, and talks
to it through the bridge with plain sockets. What a real TCP stack cannot be made
to do, a window of 0 or a peer that vanishes, is a `Script` of `tcppeer.py`.
It runs 10 tests at a time, each in an emulator of its own, at most 4 of them with a window, which
take two cores each, and those that measure time one by one after the others
(`tests/parallel.py`). `JOBS=1` runs one at a time, for a busy PC. The ROM is that of the checkout
of NiceMonMEGA65, or another one with `ROM=FILE`, such as a release's `rom_test-V4.1.bin`.
`make play` starts the same for a person: `telnet localhost 2323`, with no board.

`make board-test ETH=IP` runs the same tests on the board, with its card and real
TCP, but for a peer that vanishes, a full card, and no card. It stops what runs
there, copies the server to `NICE/BBS`, keeps its messages in `TEST.MSG`, never in
`WALL.MSG`, and prints the times of the card and of the output.

niceemu without its window takes the console's keys from a file, as a read of a
pipe or a terminal would stop the whole system until a key came. So a test gives
its keys before the run.

The tests of V0.2 need a key during a run, and the screen, so they use niceemu's
debug link, as those on the board do (`LinkedBbs` in `tools/bridge.py`):

- `--link` alone does not do, as a read of the console waits there too. With
  `--link` and `--window` together it does not wait, and `--eth-udp` works beside them.
- That needs a niceemu built with its window. `make emu` builds one in `build/emu`,
  and leaves the one of the checkout as it is. `SDL_VIDEODRIVER=dummy` runs it with
  no display.
- The link reads the screen's memory, at `0xFFFF0000`, only while the program is
  paused, so a test pauses it, reads, and lets it go on. Many looks slow the program
  down a lot, so a test does not look at the screen during the `LOAD`.

niceemu runs in real time here, so the timeouts are settings at the top of the
program, which a test lowers.

The cases of V0.1:

- A message posted, listed, and read, and found again after a restart
- A missing card, which gives the caller a message and does not stop the server
- A body line that looks like a header, and a damaged file
- A name with characters that are not allowed, and a line of 1000 characters
- The four line ends, and an option of telnet split over two segments
- `æøåÆØÅ` posted, listed, and read, and one byte a letter on the card
- A letter split over two segments, and backspace over `ø`
- Bytes that are no UTF-8, `C2 9B`, which is dropped, and `€`, which gives `?`
- A caller who leaves in the middle of a post, and one who vanishes, after which
  the next one gets in
- 200 trapped errors, with no frames lost

The cases of V0.2:

- The screen before, during, and after a call, with Danish letters, a long subject,
  and more messages than rows
- A trapped error, which is a line of the log and does not scroll the screen
- A caller who is served while the sysop has typed half a command
- A caller thrown out at the menu and in the middle of a post, after which the next
  one gets in
- A deleted message: gone for callers, `(deleted)` for the sysop, also after a
  restart, and its number not used again
- `D`, `R`, and `T` with a number that is not there, and `N` answered to the question
- The log file after a stop, and with no card

The cases of V0.3:

- Three callers who list, read, and post in turn, and two who write a post at the same
  time: each gets only its own output, and each message its own number and text
- A letter in UTF-8 and an option of telnet split over two segments, with another caller's
  input between them
- A caller whose window is 0 in the middle of a page, a `Script`: the others and the
  sysop's keys are served meanwhile, and the page is complete once the window opens
- That caller with the window never opened: the idle limit, `T`, and then the next caller
  on that channel, who gets nothing of the old queue
- Many commands in one segment, also with a FIN behind them: every answer, in order
- 255 bytes of `DO TIMING-MARK`: every answer, and no error
- `Q` behind a long page: the page and the goodbye arrive before the close
- A fourth caller, who is told that the board is full, and gets in after one has left;
  and 50 callers one after another with two others on, none of whom is told so
- `T 2` and the idle limit, which end one caller and leave the others on
- `W` with one, two, and three callers, one of them with no name yet
- The sysop's screen with three callers, its `Q`, which counts them, and the tests of
  V0.1 and V0.2 with `NCH = 1`

The cases of V0.4, where a low `ITER` keeps the tests fast:

- The known values of SHA-256 and HMAC, and PBKDF2 of random passwords with `hashlib`, also
  with Danish letters, and of 8 and 64 characters
- The same hash compiled, as lines, and in slices with two other callers' between them
- Two users with the same password, whose salts and hashes differ, and a NiceMon with no
  `COMPILE`, where the server does not start
- Register, log in again, also after a restart, and with capitals changed in the password
- A question answered `N`, two passwords that differ, one of 7 and one of 65 characters, `/A`
- Three wrong passwords, the wait between them, and the count at the next login
- The bytes of `WILL` and `WONT ECHO`, and GNU `telnet` itself in a terminal, whose screen does
  not have the password
- The card, the log, and the sysop's screen searched for the password, which none has
- A caller served while another's hash is made, and one who hangs up in the middle of it
- A second login of the same user, which ends the first, also in the middle of a post
- `C` with the right and a wrong old password, after which only the right one works
- `USERS.TXT` missing, with a damaged line, with no LF at its end, and with no card: in the
  last case no one can register
- The 101st user
- `K` on a user who is on, the login of a locked one, and `K` again; the sysop's `C`, whose
  password works, and the old one does not
- Two who register the same name at the same time: the second is told that it is taken

The cases of V0.5:

- No `FORUMS.TXT`, and a wall of V0.4: the same session as in V0.4, and the same file after it
- `FORUMS.TXT` with a damaged line, a number twice, a number of 9, a name that is too long,
  Danish letters, and no LF at its end
- The sysop's `E`: a new forum, a new name, and a hidden one that comes back with its messages,
  each seen by a caller at once, and also after a restart
- `E` with ESC, with backspace, Danish letters, a name of 31 characters, cursor keys, and a
  number of 0 and 9; `N` answered to the question; and the last forum, which cannot be hidden
- A forum hidden while one caller reads in it and another writes a post in it
- A caller who is served while the sysop has typed half a name, and a key `Q` in a name, which
  does not stop the server
- `E` when the card fails, which changes nothing
- Two callers who write posts in two forums at the same time, and two in the same forum
- A damaged file of one forum, and one that fails: the others work, and the failed one is read
  again
- `F` with a number that is not there, and `R 1` in two forums, which gives two messages
- The sysop's `D` and `R` in the second forum, after which the message of the same number in
  the first is still there
- A list of 0, 20, 21, and 45 messages, with deleted ones among them, to its end; an empty line
  after another command; `L n` with the highest number, a deleted one, and one that is not there
- `A`, before any message was read, and to one that is deleted; a reply to a reply, with one
  `Re: `; a subject of 78 characters; and a reply that is found again after a restart
- `N` over two forums with deleted messages among the new ones, `N` with nothing new, and `N *`
- The marks after `Q`, a hang-up, a lost connection, the idle limit, a second login of the same
  user, and a stop of the server, each followed by a restart
- A first visit to a forum of 5 and of 45 messages, and more than 99 new ones
- `SEEN.TXT` with a damaged line, with a user or a forum that is gone, with a mark above the
  highest message, and one that cannot be read or written
- 1001 messages in a file, and 8 forums with `NMAX` messages of index and three callers who read
  full pages, without `Out of memory`

The cases of V0.6, with callers from several addresses, which are `Script`s with an address of
their own:

- Callers from two addresses at once, each in the log with its own, and a banner without its warning
- `ASES`: a third caller from one address is refused, and one from another address gets in
- `ACON`: the first one refused is told so, and the next ones are reset, with one line in the log;
  another address gets in, and the first one does again after its minute
- A full table of addresses, where a new one takes the row of the oldest
- `LOGIN`, which ends a caller with no login and leaves one who has logged in
- `AWRONG`, after which the address is asked for no password, and another one still is
- `AREG` and `DREG`, also with two who are asked at the same time, after which those who have
  registered still log in; and the names of `NOREG$`, in any case
- `UPOST`, for `P` and `A`, while another user may still post
- The first sequence numbers of 100 connections, with each bit set in about half of them
- Random bytes in each state of a session, twice: the server answers, has as many words free after
  the second time as after the first, and has trapped no error
- An option of telnet without an end, and a caller who sends a byte now and then: `LOGIN` ends both
- 200 connections that close at once, and 30 that stay open: a few lines in the log, and another
  address gets in after them
- Handshakes that are never done, on every channel, which hold them for `SYNWAIT` alone
- GNU `telnet` that sends its options first, as on port 23: no `^M`, and no password on the screen

Two tools run cases on the board that take longer: `tools/soak.py`, callers who do random things for
hours, and `tools/corners.py`, the 14 cases of V0.6's step 6. `--ssh` has them call over SSH.
`tools/soak.py --mixed` has three callers with short pauses, each call over telnet or SSH, and notes
the free words and the holes in the heap every few minutes, when all have left.

`tools/internet.py` runs the BBS for the Internet, with its own files, and has a probe log in every
10 minutes over telnet and over SSH. The PC may go away meanwhile: a CTRL-C or a kill lets go, the BBS
runs on and writes its log to its card, and `--pick-up` watches it again. A test on the board has a
caller who stays on over both, and gets its answers in 0.01 s.

The cases of V0.7, the client mode of the server first, with plain sockets:

- Post, list, read, and answer with the records after `@CLIENT 1`, and a body whose lines look like
  the end of a post or like a record
- The new messages of another caller, `N` and `N *`, and a list that goes on at an older message
- A post with more lines than `BMAX`, a wrong password, and a change of the password
- The next caller on that channel, who gets text again, and a forum whose name looks like a record

Then the client, in niceemu with its window, against the real server and against sockets of the
test that play one:

- A whole call with the real server: register, post, list, read, the forums, who is on, and `Q`,
  and the memory that a Nexys4DDR has left
- Records and letters split over two segments, telnet's options, and control characters, of which
  none reaches the screen
- The line input, the keys with a code of their own, and keys and ESC during an answer
- A list of three pages, over their ends, with a way back from a message; `N` that goes on in
  another forum; and a forum that is hidden while its list comes
- The editor: the cursor, words that go to the next line, a full text, and a full subject
- A message that the server refuses, and one whose call ends while it is written or sent: both are
  in the editor again, and the second goes to its forum after the next login
- The phone book: a form with each field wrong, a change, and `D`; lines that are no entries, more
  lines than fit, and no card
- A login from the book, a wrong password, a registration, a change of the password, and ESC in
  each state
- Random and damaged records as answers to random keys: no error, and the same memory after it
- A server that names another forum each time, goes on after `Q`, says nothing, closes right after
  its last line, resets in the middle of a record, or vanishes during a post
- A server of V0.6, one with records of another version, one that is full, and none at all
- A page of 20 lines of Danish letters, in less than half a second

The cases of V0.8, most with OpenSSH's `ssh` in a terminal, and the faults with NiceMonMEGA65's
`sshpeer.py`, which needs Python's `cryptography`:

- Register, log in, post with Danish letters, and `Q`: the status is 0, and the terminal does not
  show the password
- `ssh` with a name that is known, not known, reserved, with Danish letters, and no name at all
- Three callers, of telnet and SSH mixed, each with its own output, and a fourth on each port;
  one leaves, and both ports answer again
- One port off, no host key, a key with a passphrase, and a card that is pulled out
- A caller served while another's handshake runs, and while another does not close
- A drop at each phase of the handshake, no algorithm in common, a changed byte, a line of HTTP, and
  a caller who says nothing; more than `EMAX` of them in 10 s do not start the server again
- `ACON` and `ASES` over SSH, and of one address over both ports
- A key exchange again in the middle of a page (`RekeyLimit`)
- Bots: a command, `sftp`, and tunnels are refused at once, with no session, commands typed at the
  shell are answers to the BBS's questions, one who asks for a command and stays has its channel
  for 30 s, and junk in each state of a session, again and again, leaves as many words free
- The free words after many calls that change between telnet and SSH
- The client: a first call with `Y` and `N`, a key that is known, one that has changed, a book of
  V0.7, a BBS with telnet alone, and the Nexys4DDR with and without `SSH.BIN`

## Risks and open questions

- **The card holds the network up.** No connection moves during a statement of
  the card. On the R6, with messages of 5 lines (2026-12-13), in ms:

  | Messages | The scan at the start | A header | A message | A post |
  |---:|---:|---:|---:|---:|
  | 10 | 52 | 2.1 | 3.6 | 8.7 |
  | 100 | 141 | 2.2 | 3.7 | 8.8 |
  | 1000 | 1052 | 3.4 | 5.2 | 9.0 |

  So only the scan is slow, about 1 ms a message.
- **The log file grows** (V0.2): an append takes longer as the file does, as BASIC
  follows its chain of clusters. In niceemu, on a card with clusters of 512 bytes, the
  worst case, a line takes 0.6 ms in a new file, 3.3 ms at 1 MB, and 27 ms at 10 MB.
  On the R6 and its card (2026-12-14) it takes 3.7 ms in a new file and at 100 KB,
  and in two runs 6 and 19 ms at 1 MB, and 16 and 18 ms at 10 MB.
- **The sysop's screen** (V0.2) holds the loop up for 35 ms on the R6 when all of it is
  drawn, 0.7 ms for the sessions each second, and 0.04 ms when there is nothing to draw.
- **A round of the main loop** (V0.3) visits three callers, and a page that one of them
  asks for holds up the others while BASIC encodes it. On the R6 (2026-12-14), with
  NiceMon's dev-V3.4 at 40732bb, the sysop's screen on, and a page of 19 lines of 78,
  in ms:

  | What one caller does | The mean round | The longest |
  |---|---:|---:|
  | Nothing | 1.0 | 5 |
  | Reads a page of ASCII | 1.2 | 84 |
  | Reads a page of Danish letters | 1.3 | 111 |
  | `L`, with 2 messages | 1.1 | 18 |
  | `W` | 1.1 | 12 |
  | Logs in (V0.4), which takes 0.35 s | 9.6 | 18 |
  | Two log in at once (V0.4), 0.65 s for both | 18 | 25 |
  | A handshake of SSH (V0.8), 0.31 s | 6.5 | 26 |
  | Two handshakes at once (V0.8), 0.60 s for both | 12 | 37 |
  | Reads a page of ASCII over SSH (V0.8) | 1.7 | 100 |
  | Speaks no SSH, and does not close (V0.8) | 1.0 | 9 |

  The rows of V0.8 are of V4.0.2 (2026-12-30), where a round with nothing to do takes 1.4 with a
  caller of SSH on, and a page of ASCII over telnet 89 at the longest. The last row is of V4.1
  (2026-12-31), where the others came out the same. With V4.0.2 it was 3013 at the longest, which is
  [NiceMonMEGA65 #271](https://github.com/MJoergen/NiceMonMEGA65/issues/271).

  The rows of V0.4 are of V3.4 (2026-12-16), with `WADD` and `ROR` in the hash and an `ITER`
  of 300, where the others came out the same. Before those, a login took 1.3 s, and two
  2.5 s.

  So a page is made in one go, as a wait of a tenth of a second is hardly seen.
- **The memory** (V0.5) is short: 15400 words are left at the worst after step 3, for the code
  of steps 4 to 7 and the marks of step 7, which take 900. `test_memory` watches it.
- **A copy of `USERS.TXT` gives weak passwords away** (V0.4). Whoever has one can try far more passwords a second on a PC than the R6 can, so a short password can
  be found. The README must say so.
- **The time of the hash** (V0.4) on the R6 (2026-12-16, NiceMon V3.4, with `WADD` and
  `ROR`), in ms. The server's start takes 5 ms more. Three logins at once would hold a round
  up for 45 ms, or 80 as lines, by these. An iteration took 3.9 ms before `WADD` and `ROR`.

  | | With `COMPILE` | As lines |
  |---|---:|---:|
  | The start of a hash | 24 | 69 |
  | A slice | 15 | 27 |
  | An iteration | 0.97 | 20 |
- **A flood of SYNs** (V0.6): NiceMon has 4 connections in all, and every SYN competes for
  them, so whoever sends SYNs without a pause, also from one address, keeps others out
  while it lasts, though each takes a channel for a round at most. The BBS cannot stop
  that: the router or a firewall in front of it must limit the SYNs of an address.
- **COMPILE is new** (V0.4). The tests run the hash both ways, compiled and as lines.
- **The time of UTF-8** (V0.1): `PROCSEND` visits each character in BASIC. A page
  of 20 lines of 78 takes 56 ms on the R6, and 93 ms when all are Danish letters.
- **A handshake holds a channel** (V0.8) for 30 s when the caller stops in it, so two addresses
  with `ASES` each can fill the board, as those who do not log in can for `LOGIN` seconds.
- **A SYN alone holds a channel for SSH** (V0.8) for about 15 s, not for `SYNWAIT`, and counts as a
  call of its address, which may be forged. Four of them held the whole board in niceemu. It needs
  [NiceMonMEGA65 #282](https://github.com/MJoergen/NiceMonMEGA65/issues/282), and then, it seems, no
  change here.
- **OpenSSH warns** (V0.8) in its latest versions that the key exchange is not safe against a
  quantum computer, as NiceMon has only `curve25519-sha256`. The README must say so, and that a
  client older than OpenSSH 9.6 or PuTTY 0.80 is refused.

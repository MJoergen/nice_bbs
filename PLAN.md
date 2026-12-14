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
| Source | One file with line numbers, `src/bbs.bas`. | The board loads it exactly as it is in git, with no build step. |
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
| V3.3.1 | What V0.1 to V0.5 need. `RUN "BBS/BBS"` enters the folder `NICE/BBS`, so the program finds its data files beside it. |
| V3.4 | [#211](https://github.com/MJoergen/NiceMonMEGA65/issues/211): a random word at `0xFFFFFF52`, for the passwords' salts, and TCP sequence numbers that cannot be guessed. Needed before the Internet. `COMPILE`, which makes the hash of V0.4 about 12 times as fast. |
| V3.5 | Not planned yet, so nothing depends on it. |

What depends on the version sits in one procedure each, such as `PROCSALT`,
which falls back to `RND` where the random word reads 0, so a migration
changes one place.

Candidates for issues in NiceMonMEGA65, filed only when a stage proves the
need: rename a file, tell a file's read position, a hash function, and more
than 4 connections.

## The repo

    README.md           for the users and the sysop: how to configure and use
                        the BBS, not how it is built
    src/bbs.bas         the server
    tests/              tests in Python, which run it in niceemu
    tools/bridge.py     a TCP port of the PC, passed on to the BBS in niceemu
    tools/format.py     writes the server as BASIC's LIST shows it
    tools/board.py      the server on the board, for its tests
    Makefile            test, format, play, card, load, put, board-test

`NICEMON`, `../NiceMonMEGA65` by default, is a checkout of NiceMonMEGA65 of
V3.3.1 or later with its submodule, as for nice_chess. From it come:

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

Each layer has a range of lines, and calls only those below it in this table,
or its own:

| Lines | Layer |
|---|---|
| 10-490 | The settings (port, limits), `DIM`, the start, and the main loop |
| 500-990 | From V0.4: the sysop's list of users, a part of the next layer |
| 1000-1990 | The sysop's keys and screen |
| 2000-2990 | Connections: listen, accept, close, timeouts |
| 3000-5990 | The states of a session: name, menu, list, read, compose, and from V0.4 register and password |
| 6000-6990 | The terminal: the telnet filter, the line editor, `PROCSEND` |
| 7000-7990 | The store: the only code that touches the card |
| 8000-8690 | The log, and its file |
| 8700-8990 | From V0.4: the users' store, which touches the card too, and calls the hash |
| 9000-9190 | The error handler |
| 9200-9990 | From V0.4: the hash, which calls nothing |

No line has 5 digits, as `LIST` then indents each line by one more, and the whole file
would change.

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

`src/bbs.bas` itself is ASCII, so a Danish letter in the BBS's own texts is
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
| CH STATE      NAME             ADDRESS          SINCE     IDLE   LAST          |
|--------------------------------------------------------------------------------|
| 1  menu       SØREN            192.168.1.23     14:29:41  0:12   R 17          |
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
  raised later. It is 300, for a login that takes about 1.3 seconds on the R6, or 7 with no
  `COMPILE`.
- **`COMPILE`** is used where BASIC has it. Without it the same lines run, only slower, so
  V3.3.1 still does. A compiled function can have no `LOCAL`, so its variables have names
  that nothing else uses.
- **The hash is made in slices** of about 10 ms, one in each visit to the channel, so the
  others are served meanwhile. The session takes no input until it is done, and a lost
  connection ends it.
- **The salt** is 16 bytes of the random word at `0xFFFFFF52`. Where that reads 0, as on
  V3.3.1, `PROCSALT` falls back to `RND`.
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
6. [ ] A run on the R6 with `telnet`, the longest round of the main loop during a login, and
       the README, also on how to move from V0.3

Not in it: limits for each address and for the registrations of a day, which come with the
Internet in V0.6, a sysop who calls over the network, and deleting a user, whose name could
then be taken by another.

### V0.5: forums

`FORUMS.TXT`, and `F01.MSG` and so on, pages, replies, and the messages that are
new since the last visit.

### V0.6: the Internet

Needs NiceMon V3.4, for #211. Limits for each address, for the registrations of
a day, and for the posts of an hour; tests with hostile input, and a run of some
days. The banner says that telnet sends passwords in the clear. Only then does
the router forward a port.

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
- Two users with the same password, whose salts and hashes differ, and a salt where the
  random word reads 0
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
  | Logs in (V0.4), which takes 1.3 s | 12.5 | 25 |
  | Two log in at once (V0.4), 2.5 s for both | 24 | 36 |

  The rows of V0.4 are of dev-V3.4 at 40bcc56, where the others came out the same.

  So a page is made in one go, as a wait of a tenth of a second is hardly seen.
- **Messages in a forum** (V0.5): how many, which follows from those times.
- **A copy of `USERS.TXT` gives weak passwords away** (V0.4). Whoever has one can try far more passwords a second on a PC than the R6 can, so a short password can
  be found. The README must say so.
- **The time of the hash** (V0.4) on the R6 (2026-12-14, NiceMon's dev-V3.4 at 40732bb), in ms.
  The server's start takes 5 ms more. Three logins at once would hold a round up for 45 ms, or
  75 as lines, by these.

  | | With `COMPILE` | As lines |
  |---|---:|---:|
  | The start of a hash | 20 | 60 |
  | A slice | 15 | 25 |
  | An iteration | 3.9 | 22 |
- **COMPILE is not released** (V0.4). Its rules may change before V3.4, so the tests run the
  hash both ways.
- **The time of UTF-8** (V0.1): `PROCSEND` visits each character in BASIC. A page
  of 20 lines of 78 takes 56 ms on the R6, and 93 ms when all are Danish letters.

10000 REM nice_bbs's client, for a MEGA65 or a Nexys4DDR (PLAN.md, V0.7). It needs
10010 REM NiceMon V4.0.1 or later. RUN "/BBS/CLIENT" starts it, and ESC ends a call.

10100 REM ## The settings. A line typed after a LOAD changes one for the run.
10110 VER$ = "V0.7"
10120 REM The BBS's address, or "" to ask for it, and its port
10130 HOST$ = "": PORT = 2323
10140 REM The characters of a line of input, and the bytes that wait to be read
10150 LMAX = 78: RSIZE = 2048

10200 REM ## The start. The keys that are no character have the codes of control
10210 REM characters that no key types, 128 to 159, so each key is one character.
10220 KUP = 129: KDOWN = 130: KRIGHT = 131: KLEFT = 132: KHOME = 133
10230 KPGUP = 134: KPGDN = 135: KF1 = 136: KF3 = 137
10240 REM The rows of the page, the remarks, and the fields of a record
10250 PMAX = 22: RMAX = 3
10260 DIM RM$(RMAX), FD$(6), LB$(8)
10270 FOR I = 1 TO 8: READ LB$(I): NEXT I
10280 DATA "Your name", "Command", "Subject", "Text", "Register (Y/N)", "Password", "New password", "Again"
10290 LF$ = CHR$(10): NL$ = CHR$(13) + LF$
10300 DONE = 0: LIVE = 0: BUSY = 0: FAIL = 0: BAD = 0: E$ = "": KQ$ = ""
10310 IN$ = "": CP = 0: ST = 0: NP = 0: OP = 0: FRESH = 0: NM = 0: SM = 0: BT = 0
10320 TN% = 0: UL% = 0: XQ% = 0: XC% = 0: XK% = 0: XI% = 0
10330 IF PEEK(0xFFFFFFB0) = 0 THEN DHCP
10340 IF PEEK(0xFFFFFFB0) = 0 THEN PRINT "The client needs an IP address": END
10350 IF HOST$ = "" THEN INPUT "The address of the BBS"; HOST$
10360 IF HOST$ = "" THEN END
10370 COMPILE FNTEXT
10380 TRAP 19000
10390 CURSOR OFF
10400 PROCCALL

10500 REM ## The main loop. While an answer is on its way, BUSY, the keys wait in
10510 REM KQ$ for its end, but ESC.
10520 DO
10530  IF LIVE THEN PROCNET
10540  IF KQ$ <> "" AND BUSY = 0 THEN K = ASC(KQ$): KQ$ = MID$(KQ$, 2) ELSE K = FNKEY
10550  IF BUSY AND K <> 27 AND K <> 3 THEN PROCKEEP(K): K = 0
10560  IF K > 0 THEN PROCKEY(K)
10570 LOOP UNTIL DONE
10580 CLS: CURSOR ON
10590 END

11000 REM ### The keys
11010 DEF PROCKEY(K)
11020  IF K = 3 THEN K = 27
11030  IF K = 27 AND LIVE THEN PROCOVER("The call is ended."): ENDPROC
11040  IF K = 27 THEN DONE = 1: ENDPROC
11050  IF LIVE = 0 THEN IF K = 13 THEN PROCCALL: ENDPROC ELSE ENDPROC
11060  IF K = 13 THEN PROCRETURN ELSE PROCEDIT(K)
11070 ENDPROC

11100 REM ## A key for later. After half a second the user is told to wait.
11110 DEF PROCKEEP(K)
11120  IF K > 0 AND LEN(KQ$) < 200 THEN KQ$ += CHR$(K)
11130  IF BT <> 0 THEN IF TI - BT > 500000 THEN BT = 0: PROCKEYS("Please wait...   ESC End the call")
11140 ENDPROC

11200 REM ## The line is typed. A line of a message has no answer, but its end.
11210 DEF PROCRETURN
11220  LOCAL A$
11230  A$ = IN$: IN$ = "": CP = 0
11240  IF ST = 4 AND A$ <> "." AND UPPER$(A$) <> "/A" THEN PROCPUT(" " + A$): PROCADD(" " + A$, 15): PROCINPUT: ENDPROC
11250  IF ST = 1 THEN US$ = UPPER$(TRIM$(A$))
11260  PROCASK(A$)
11270 ENDPROC

11300 REM ## Changes the line IN$, whose cursor is behind its first CP characters
11310 DEF PROCEDIT(K)
11320  IF K = KLEFT THEN CP = MAX(CP - 1, 0)
11330  IF K = KRIGHT THEN CP = MIN(CP + 1, LEN(IN$))
11340  IF K = KHOME THEN CP = 0
11350  IF (K = 8 OR K = 127) AND CP > 0 THEN IN$ = LEFT$(IN$, CP - 1) + MID$(IN$, CP + 1): CP -= 1
11360  IF (K AND 127) >= 32 AND K <> 127 AND LEN(IN$) < LMAX THEN IN$ = LEFT$(IN$, CP) + CHR$(K) + MID$(IN$, CP + 1): CP += 1
11370  PROCINPUT
11380 ENDPROC

11400 REM ## The next key, or 0: its character's code, or one of KUP and so on. The
11410 REM bytes of a cursor key follow its ESC at once, so an ESC alone is ESC.
11420 DEF FNKEY
11430  LOCAL A$, K$
11440  GET K$
11450  IF K$ = "" THEN = 0
11460  IF ASC(K$) > 127 AND ASC(K$) < 160 THEN = 0
11470  IF K$ <> CHR$(27) THEN = ASC(K$)
11480  K$ = FNSOON$
11490  IF K$ = "O" THEN = FNMATCH(FNSOON$, "PR", KF1)
11500  IF K$ <> "[" THEN = 27
11510  DO
11520   K$ = FNSOON$: A$ += K$
11530   IF K$ = "" OR LEN(A$) > 8 THEN = 0
11540  LOOP UNTIL ASC(K$) >= 64
11550  IF A$ = "5~" THEN = KPGUP
11560  IF A$ = "6~" THEN = KPGDN
11570 = FNMATCH(A$, "ABCDH", KUP)

11600 REM ## The code of the key A$ of those in B$, whose first has the code K, or 0
11610 DEF FNMATCH(A$, B$, K)
11620  IF LEN(A$) <> 1 THEN = 0
11630  IF INSTR(B$, A$) = 0 THEN = 0
11640 = K + INSTR(B$, A$) - 1

11700 REM ## A byte of a key that has begun, or "" after 30 ms
11710 DEF FNSOON$
11720  LOCAL K$, T
11730  T = TI
11740  DO
11750   GET K$
11760  LOOP UNTIL K$ <> "" OR TI - T > 30000
11770 = K$

12000 REM ### The screen: 0 the title, 2 what the page has, 4 to 25 the page, 27 to
12010 REM 29 the remarks, 30 the line that is typed, and 31 the keys
12020 DEF PROCFRAME
12030  CLS
12040  PROCROW(3, STRING$(80, "-"), 14, 0)
12050  PROCROW(26, STRING$(80, "-"), 14, 0)
12060  PROCTITLE
12070 ENDPROC

12100 REM ## Row R has A$ alone, in the colors F and B
12110 DEF PROCROW(R, A$, F, B)
12120  CHAR 0, R, LEFT$(A$ + STRING$(80, " "), 80), F, B
12130 ENDPROC

12200 REM ## The BBS, and the user and the forum after the login
12210 DEF PROCTITLE
12220  LOCAL A$, B$
12230  IF CF > 0 THEN B$ = US$ + " in " + STR$(CF) + " " + LEFT$(FT$, 30)
12240  A$ = LEFT$(" NICE BBS     " + HOST$, 77 - LEN(B$))
12250  PROCROW(0, A$ + STRING$(79 - LEN(A$) - LEN(B$), " ") + B$, 1, 6)
12260 ENDPROC

12300 REM ##
12310 DEF PROCKEYS(A$): PROCROW(31, " " + A$, 1, 6): ENDPROC

12400 REM ## The line that is typed, with its cursor. A password is not shown.
12410 DEF PROCINPUT
12420  LOCAL A$, B$, W, L
12430  A$ = LB$(ST) + ": ": W = 79 - LEN(A$): L = MAX(CP + 1 - W, 0)
12440  B$ = IN$: IF ST > 5 THEN B$ = STRING$(LEN(IN$), "*")
12450  B$ += " "
12460  PROCROW(30, A$ + MID$(B$, L + 1, W), 7, 0)
12470  CHAR LEN(A$) + CP - L, 30, MID$(B$, CP + 1, 1), 0, 7
12480 ENDPROC

12500 REM ## The first record of an answer starts a new page, with A$ above it.
12510 REM OP: the rows of the old one, of which those that are left go at the end.
12520 DEF PROCTOP(A$)
12530  IF FRESH = 0 THEN ENDPROC
12540  FRESH = 0: OP = MAX(NP, OP): NP = 0
12550  PROCROW(2, A$, 3, 0)
12560 ENDPROC

12600 REM ## A row more of the page
12610 DEF PROCADD(A$, F)
12620  IF NP >= PMAX THEN ENDPROC
12630  PROCROW(4 + NP, A$, F, 0): NP += 1
12640 ENDPROC

12700 REM ## A remark, of which the last RMAX are kept
12710 DEF PROCREMARK(A$)
12720  LOCAL I
12730  IF NM = RMAX THEN FOR I = 1 TO RMAX - 1: RM$(I) = RM$(I + 1): NEXT I: NM -= 1
12740  NM += 1: RM$(NM) = A$
12750 ENDPROC

12800 REM ## The end of an answer: the old rows go, and the remarks are shown.
12810 REM SM: how many were there before
12820 DEF PROCTIDY
12830  LOCAL I
12840  IF FRESH = 0 AND OP > NP THEN FOR I = NP TO OP - 1: PROCROW(4 + I, "", 15, 0): NEXT I
12850  OP = 0
12860  FOR I = 1 TO RMAX
12870   IF I <= NM THEN PROCROW(26 + I, " " + RM$(I), 13, 0) ELSE IF I <= SM THEN PROCROW(26 + I, "", 13, 0)
12880  NEXT I
12890  SM = NM
12900 ENDPROC

13000 REM ### The records, the lines that start with @. The one that ends an answer
13010 REM is @P. A record with a field that is missing or wrong is dropped.
13020 DEF PROCRECORD(A$)
13030  LOCAL K
13040  IF MID$(A$, 3, 1) <> "|" THEN ENDPROC
13050  K = INSTR("PFMORTW", MID$(A$, 2, 1))
13060  IF K = 0 THEN ENDPROC
13070  BAD = 0
13080  PROCSPLIT(MID$(A$, 4), VAL(MID$("5451614", K, 1)))
13090  IF BAD THEN ENDPROC
13100  IF K = 1 THEN PROCANSWERED
13110  IF K = 2 THEN PROCFORUM
13120  IF K = 3 THEN PROCMESSAGE
13130  IF K = 4 THEN PROCOLDER
13140  IF K = 5 THEN PROCHEAD
13150  IF K = 6 THEN PROCTOP(""): PROCADD(FD$(1), 15)
13160  IF K = 7 THEN PROCCALLER
13170 ENDPROC

13200 REM ## The N fields of A$, FD$. The last one has all the rest.
13210 DEF PROCSPLIT(A$, N)
13220  LOCAL I, P
13230  DO WHILE I < N - 1
13240   I += 1: P = INSTR(A$, "|")
13250   IF P = 0 THEN BAD = 1: ENDPROC
13260   FD$(I) = LEFT$(A$, P - 1): A$ = MID$(A$, P + 1)
13270  LOOP
13280  FD$(N) = A$
13290 ENDPROC

13300 REM ## The whole number of field I, from L to H, or else BAD. An E, as in
13305 REM 9E9999, would be an Overflow.
13310 DEF FNNUM(I, L, H)
13320  LOCAL X
13330  X = L - 1
13340  IF FD$(I) <> "" AND LEN(FD$(I)) < 8 AND INSTR(UPPER$(FD$(I)), "E") = 0 THEN X = VAL(FD$(I))
13350  IF X < L OR X > H THEN BAD = 1: = L
13360  IF STR$(X) <> FD$(I) THEN BAD = 1: = L
13370 = X

13400 REM ## @P, the end of an answer: the state ST, and after the login the forum
13410 REM CF, its messages MC, the new ones NW, 100 for more than 99, and its name.
13420 REM Both counts are -1 when it cannot be read.
13430 DEF PROCANSWERED
13440  LOCAL S, F, M, W
13450  S = FNNUM(1, 1, 8): F = FNNUM(2, 0, 9): M = FNNUM(3, -1, 999999): W = FNNUM(4, -1, 100)
13460  IF BAD THEN ENDPROC
13470  ST = S: CF = F: MC = M: NW = W: FT$ = FD$(5): BUSY = 0
13475  IF ST = 5 THEN PROCREMARK("There is no user " + US$ + ".")
13480  IF ST = 2 AND NM = 0 THEN PROCREMARK(FNCOUNTS$)
13490  IF ST = 4 THEN FRESH = 1: PROCTOP(" The message. A line with only . posts it, and /A drops it.")
13500  PROCTIDY: PROCTITLE: PROCINPUT
13510  PROCKEYS("RETURN Send   ESC End the call")
13520 ENDPROC

13600 REM ##
13610 DEF FNCOUNTS$
13620  LOCAL A$
13630  IF MC < 0 THEN = "The messages cannot be read now."
13640  A$ = STR$(MC) + " messages": IF MC = 1 THEN A$ = "1 message"
13650  IF NW = 0 THEN = A$ + ", none of them new"
13660 = A$ + ", " + FNNEW$(NW) + " of them new"

13700 REM ##
13710 DEF FNNEW$(W)
13720  IF W > 99 THEN = "more than 99"
13730 = STR$(W)

13800 REM ## @F, a forum: its number, messages, new ones, and name
13810 DEF PROCFORUM
13820  LOCAL F, M, W, A$
13830  F = FNNUM(1, 1, 9): M = FNNUM(2, -1, 999999): W = FNNUM(3, -1, 100)
13840  IF BAD THEN ENDPROC
13850  PROCTOP("     NO  FORUM                           MESSAGES   NEW")
13860  A$ = "       -     -": IF M >= 0 THEN A$ = STR$(M, 8) + STR$(W, 6)
13870  IF W > 99 THEN A$ = STR$(M, 8) + "   >99"
13880  PROCADD(STR$(F, 7) + "  " + LEFT$(FD$(4) + STRING$(32, " "), 32) + A$, 15 - 14 * ABS(W > 0))
13890 ENDPROC

13900 REM ## @M, a message of a list: its number, date, author, if it is new, and
13910 REM its subject
13920 DEF PROCMESSAGE
13930  LOCAL M, W
13940  M = FNNUM(1, 1, 999999): W = FNNUM(4, 0, 1)
13950  IF BAD THEN ENDPROC
13960  PROCTOP("     NO  DATE              AUTHOR            SUBJECT")
13970  PROCADD("  " + MID$(" *", W + 1, 1) + STR$(M, 4) + "  " + FNPAD$(FD$(2)) + FNPAD$(FD$(3)) + FD$(5), 15 - 14 * W)
13980 ENDPROC

14000 REM ##
14010 DEF FNPAD$(A$) = LEFT$(A$ + STRING$(16, " "), 16) + "  "

14100 REM ## @O, the end of a list: the message that the older ones start at, or 0
14110 DEF PROCOLDER
14120  LOCAL M
14130  M = FNNUM(1, 0, 999999)
14140  IF BAD THEN ENDPROC
14150  IF M > 0 THEN PROCREMARK("RETURN lists older messages.")
14160 ENDPROC

14200 REM ## @R, a message: its number, date, author, the message that it answers,
14210 REM or 0, the author of that one, and the subject. Its lines are @T.
14220 DEF PROCHEAD
14230  LOCAL A$, M, R
14240  M = FNNUM(1, 1, 999999): R = FNNUM(4, 0, 999999)
14250  IF BAD THEN ENDPROC
14260  A$ = " Message " + STR$(M) + ", by " + FD$(3) + ", " + FD$(2)
14270  IF R > 0 THEN A$ += ", answers " + STR$(R)
14280  IF R > 0 AND FD$(5) <> "" THEN A$ += " by " + FD$(5)
14290  PROCTOP(A$)
14300  PROCADD(" " + FD$(6), 7): PROCADD("", 15)
14310 ENDPROC

14400 REM ## @W, a caller: the name, since when, how long idle, and doing what
14410 DEF PROCCALLER
14420  PROCTOP(" NAME              SINCE             IDLE              STATE")
14430  PROCADD(" " + FNPAD$(FD$(1)) + FNPAD$(FD$(2)) + FNPAD$(FD$(3)) + FD$(4), 15)
14440 ENDPROC

16000 REM ### The network, on channel 1. HI: the BBS has answered @CLIENT, or -1
16010 REM once that is sent. RS$: a line that has begun, and SKIP: it is too long.
16020 DEF PROCCALL
16030  US$ = "": CF = 0: FT$ = "": MC = 0: NW = 0: ST = 1: KQ$ = "": IN$ = "": CP = 0
16040  HI = 0: RS$ = "": SKIP = 0: TN% = 0: UL% = 0: NM = 0: SM = 0: NP = 0: OP = 0
16050  PROCFRAME
16060  PROCREMARK("Calling " + HOST$ + "..."): PROCTIDY: NM = 0
16070  PROCKEYS("ESC End the call")
16080  LIVE = 1: BUSY = 1: BT = 0: FRESH = 1: FAIL = 0
16090  TCP OPEN#1, HOST$, PORT, RSIZE, 512
16100  IF FAIL THEN PROCOVER(E$)
16110 ENDPROC

16200 REM ## The end of a call, for the reason A$, below the BBS's last remarks
16210 DEF PROCOVER(A$)
16220  PROCHANGUP
16230  LIVE = 0: BUSY = 0: KQ$ = "": IN$ = "": CP = 0: CF = 0
16240  PROCREMARK(A$): PROCTIDY: PROCTITLE
16250  PROCROW(30, "", 7, 0)
16260  PROCKEYS("RETURN Call again   ESC Leave")
16270 ENDPROC

16300 REM ## Closes the channel, for the next call, or resets it after a second
16310 DEF PROCHANGUP
16320  LOCAL T
16330  TCP CLOSE#1
16340  T = TI
16350  DO UNTIL TCPSTATE(1) <= 0 OR TI - T > 1000000: LOOP
16360  TCP CLOSE#1, 1
16370 ENDPROC

16400 REM ## What came, and the end of the call. The state is taken first, so that
16410 REM no byte that comes after the last read is lost.
16420 DEF PROCNET
16430  LOCAL A$, S
16440  S = TCPSTATE(1)
16450  A$ = TCP$(1)
16460  IF A$ <> "" THEN PROCTAKE(A$): ENDPROC
16470  IF S = 1 OR S = 2 THEN ENDPROC
16480  A$ = "The BBS ended the call."
16490  IF S = -53 THEN A$ = "No BBS answers at " + HOST$ + ", port " + STR$(PORT) + "."
16500  IF S = -54 THEN A$ = "The connection was reset."
16510  IF S = -55 THEN A$ = "No answer from " + HOST$ + "."
16520  PROCOVER(A$)
16530 ENDPROC

16600 REM ## Cuts what came into lines. No line of the BBS has over 200 characters.
16610 DEF PROCTAKE(A$)
16620  LOCAL B$, N, P, Q
16630  N = FNTEXT(POINTER(A$), LEN(A$))
16640  A$ = LEFT$(A$, N): P = 1
16650  DO WHILE P <= N AND LIVE
16660   Q = INSTR(A$, LF$, P)
16670   IF Q = 0 THEN B$ = MID$(A$, P) ELSE B$ = MID$(A$, P, Q - P)
16680   IF LEN(RS$) + LEN(B$) > 200 THEN SKIP = 1: RS$ = ""
16690   IF SKIP = 0 THEN RS$ += B$
16700   IF Q = 0 THEN EXIT
16710   B$ = RS$: RS$ = "": P = Q + 1
16720   IF SKIP = 0 AND B$ <> "" THEN PROCLINE(B$)
16730   SKIP = 0
16740  LOOP
16750  IF HI < 1 AND INSTR(RS$, "Your name:") > 0 THEN PROCHELLO
16760 ENDPROC

16800 REM ## A BBS before V0.7 takes the @CLIENT 1 for a name, and asks once more.
16810 DEF PROCHELLO
16820  RS$ = ""
16830  IF HI = -1 THEN NM = 0: PROCOVER("This BBS is too old for the client, which needs V0.7."): ENDPROC
16840  HI = -1: PROCPUT("@CLIENT 1")
16850 ENDPROC

16900 REM ## A whole line: a record, or a remark for the user
16910 DEF PROCLINE(A$)
16920  IF HI = 1 AND LEFT$(A$, 1) = "@" THEN PROCRECORD(A$): ENDPROC
16930  IF LEFT$(A$, 7) <> "@HELLO|" THEN PROCREMARK(A$): ENDPROC
16940  HI = 1: NM = 0
16950  IF MID$(A$, 8, 2) <> "1|" THEN PROCOVER("This BBS needs another version of the client.")
16960 ENDPROC

17000 REM ## In the string of XN% characters at XP%, one a word, leaves those of the
17010 REM text, in ISO 8859-1, and gives their count. UL% is the first byte of a
17020 REM letter in UTF-8, and TN% the place in an option of telnet, both of which
17030 REM may go on in the next string. Of the control characters only LF stays.
17040 REM It is compiled, and makes no string, which could move this one.
17050 DEF FNTEXT(XP%, XN%)
17060  XQ% = XP%
17070  FOR XI% = XP% TO XP% + XN% - 1
17080   XC% = PEEK(XI%): XK% = 0
17090   IF TN% > 0 THEN
17100    IF TN% = 1 AND XC% >= 251 AND XC% < 255 THEN TN% = 2 ELSE TN% = 0
17110   ELSE
17120    IF XC% >= 32 AND XC% < 127 OR XC% = 10 THEN XK% = XC%
17130    IF UL% > 0 AND XC% >= 128 AND XC% < 192 THEN XK% = XC% + 64 * (UL% - 194)
17140    IF XK% > 127 AND XK% < 160 THEN XK% = 0
17150    UL% = 0
17160    IF XC% = 194 OR XC% = 195 THEN UL% = XC%
17170    IF XC% = 255 THEN TN% = 1
17180   ENDIF
17190   IF XK% > 0 THEN POKE XQ%, XK%: XQ% += 1
17200  NEXT XI%
17210 = XQ% - XP%

17300 REM ## Sends A$ as a line, and waits for its answer
17310 DEF PROCASK(A$)
17320  PROCPUT(A$)
17330  BUSY = 1: BT = TI: FRESH = 1: NM = 0
17340  PROCROW(30, "", 7, 0)
17350 ENDPROC

17400 REM ## Sends A$ as a line, in UTF-8
17410 DEF PROCPUT(A$)
17420  LOCAL B$, C, I
17430  DO WHILE I < LEN(A$)
17440   I += 1: C = ASC(MID$(A$, I, 1))
17450   IF C < 128 THEN B$ += CHR$(C) ELSE B$ += CHR$(192 + C DIV 64) + CHR$(128 + C MOD 64)
17460  LOOP
17470  TCP SEND#1, B$ + NL$
17480 ENDPROC

19000 REM ### The error handler. A failure of the network has a DS$. Row 1 shows
19010 REM the last error.
19020 FAIL = 1
19030 IF ER = 5 OR ER = 112 OR ER = 113 THEN E$ = DS$ ELSE E$ = ERR$(ER) + " in " + STR$(EL)
19040 PROCROW(1, " " + E$, 10, 0)
19050 RESUME NEXT

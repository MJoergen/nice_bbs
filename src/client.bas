10000 REM nice_bbs's client, for a MEGA65 or a Nexys4DDR (PLAN.md, V0.7). It needs
10010 REM NiceMon V4.0.1 or later. RUN "/BBS/CLIENT" starts it, and ESC ends a call.

10100 REM ## The settings. A line typed after a LOAD changes one for the run.
10110 VER$ = "V0.7"
10120 REM The address of a BBS to call at the start, or "" for the phone book
10130 HOST$ = "": PORT = 2323
10140 REM The phone book's file, beside the program, and the most BBSs in it
10150 BOOK$ = "PHONE.TXT": BMOST = 20
10160 REM The characters of a line of input, and the bytes that wait to be read
10170 LMAX = 78: RSIZE = 2048

10200 REM ## The start. The keys that are no character have the codes of control
10210 REM characters that no key types, 128 to 159, so each key is one character.
10220 KUP = 129: KDOWN = 130: KRIGHT = 131: KLEFT = 132: KHOME = 133
10230 KPGUP = 134: KPGDN = 135: KF1 = 136: KF3 = 137
10240 REM The rows of the page, the remarks, the fields of a record, the labels of
10250 REM the states, and the phone book with its lines that are no entries
10260 PMAX = 22: RMAX = 3
10270 DIM RM$(RMAX), FD$(6), LB$(8), FL$(4), FM(4), FV$(4)
10280 DIM PN$(BMOST), PH$(BMOST), PP$(BMOST), PU$(BMOST), BL$(BMOST)
10290 FOR I = 1 TO 8: READ LB$(I): NEXT I
10300 DATA "Your name", "Command", "Subject", "Text", "Register (Y/N)", "Password", "New password", "Again"
10310 FOR I = 1 TO 4: READ FL$(I), FM(I): NEXT I
10320 DATA "Name", 24, "Address", 64, "Port", 5, "Your user name", 16
10330 LF$ = CHR$(10): NL$ = CHR$(13) + LF$
10340 DONE = 0: LIVE = 0: BUSY = 0: FAIL = 0: BAD = 0: E$ = "": KQ$ = "": MODE = 0
10350 IN$ = "": CP = 0: ST = 0: NP = 0: OP = 0: FRESH = 0: NM = 0: SM = 0: BT = 0
10360 LA$ = "": MX = LMAX: HIDE = 0: US$ = "": CF = 0: FT$ = "": CE = 0: BAR = 1: BN$ = ""
10370 TN% = 0: UL% = 0: XQ% = 0: XC% = 0: XK% = 0: XI% = 0
10380 IF PEEK(0xFFFFFFB0) = 0 THEN DHCP
10390 IF PEEK(0xFFFFFFB0) = 0 THEN PRINT "The client needs an IP address": END
10400 COMPILE FNTEXT
10410 TRAP 19000
10420 CURSOR OFF
10430 PROCFRAME
10440 PROCREADBOOK
10450 IF HOST$ = "" THEN PROCBOOK ELSE BN$ = HOST$: PROCCALL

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

11000 REM ### The keys. MODE is 0 in the phone book, 1 in the form of an entry, and
11010 REM 2 at the question of D.
11020 DEF PROCKEY(K)
11030  IF K = 3 THEN K = 27
11040  IF LIVE THEN PROCCALLKEY(K): ENDPROC
11050  IF MODE = 0 THEN PROCBOOKKEY(K): ENDPROC
11060  IF MODE = 1 THEN PROCFORMKEY(K) ELSE PROCDELETEKEY(K)
11070 ENDPROC

11100 REM ## A key for later. After half a second the user is told to wait.
11110 DEF PROCKEEP(K)
11120  IF K > 0 AND LEN(KQ$) < 200 THEN KQ$ += CHR$(K)
11130  IF BT <> 0 THEN IF TI - BT > 500000 THEN BT = 0: PROCKEYS("Please wait...   ESC End the call")
11140 ENDPROC

11150 REM ## A key of a call. ESC goes back, which the BBS has an answer for in most
11160 REM states, and at the name, the menu, and during an answer it ends the call.
11170 DEF PROCCALLKEY(K)
11180  IF K = 27 AND (BUSY OR ST < 3) THEN PROCOVER("The call is ended."): ENDPROC
11190  IF K = 27 THEN PROCASK(TRIM$(MID$("/A/AN   /A/A", 2 * ST - 5, 2))): ENDPROC
11200  IF ST = 5 THEN IF INSTR("YNyn", CHR$(K)) > 0 THEN PROCASK(CHR$(K)): ENDPROC ELSE ENDPROC
11210  IF K = 13 THEN PROCRETURN ELSE PROCEDIT(K)
11220 ENDPROC

11230 REM ## The line is typed. A line of a message has no answer, but its end.
11240 DEF PROCRETURN
11250  LOCAL A$
11260  A$ = IN$
11270  IF ST = 4 AND A$ <> "." AND UPPER$(A$) <> "/A" THEN PROCPUT(" " + A$): PROCADD(" " + A$, 15): PROCTYPE(LB$(4), "", LMAX): ENDPROC
11280  IF ST = 1 THEN A$ = UPPER$(TRIM$(A$)): US$ = A$: IF A$ = "" THEN ENDPROC
11290  PROCASK(A$)
11300 ENDPROC

11310 REM ## Changes the line IN$, whose cursor is behind its first CP characters
11320 DEF PROCEDIT(K)
11330  IF K = KLEFT THEN CP = MAX(CP - 1, 0)
11340  IF K = KRIGHT THEN CP = MIN(CP + 1, LEN(IN$))
11350  IF K = KHOME THEN CP = 0
11360  IF (K = 8 OR K = 127) AND CP > 0 THEN IN$ = LEFT$(IN$, CP - 1) + MID$(IN$, CP + 1): CP -= 1
11370  IF (K AND 127) >= 32 AND K <> 127 AND LEN(IN$) < MX THEN IN$ = LEFT$(IN$, CP) + CHR$(K) + MID$(IN$, CP + 1): CP += 1
11380  PROCINPUT
11390 ENDPROC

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
12240  A$ = LEFT$(" NICE BBS     " + BN$, 77 - LEN(B$))
12250  PROCROW(0, A$ + STRING$(79 - LEN(A$) - LEN(B$), " ") + B$, 1, 6)
12260 ENDPROC

12300 REM ##
12310 DEF PROCKEYS(A$): PROCROW(31, " " + A$, 1, 6): ENDPROC

12320 REM ## A new line to type, with the label A$. It has B$ and takes M characters.
12330 DEF PROCTYPE(A$, B$, M)
12340  LA$ = A$ + ": ": IN$ = B$: CP = LEN(B$): MX = M

12360  PROCINPUT
12370 ENDPROC

12380 REM ##
12390 DEF PROCNOINPUT: IN$ = "": CP = 0: PROCROW(30, "", 7, 0): ENDPROC

12400 REM ## The line that is typed, with its cursor. HIDE: it is a password.
12410 DEF PROCINPUT
12420  LOCAL B$, W, L
12430  W = 79 - LEN(LA$): L = MAX(CP + 1 - W, 0)
12440  B$ = IN$: IF HIDE THEN B$ = STRING$(LEN(IN$), "*")
12450  B$ += " "
12460  PROCROW(30, LA$ + MID$(B$, L + 1, W), 7, 0)
12470  CHAR LEN(LA$) + CP - L, 30, MID$(B$, CP + 1, 1), 0, 7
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

13300 REM ## The whole number of field I, from L to H, or else BAD
13310 DEF FNNUM(I, L, H) = FNWHOLE(FD$(I), L, H)

13320 REM ## The same of A$. An E, as in 9E9999, would be an Overflow.
13330 DEF FNWHOLE(A$, L, H)
13340  LOCAL X
13350  X = L - 1
13360  IF A$ <> "" AND LEN(A$) < 8 AND INSTR(UPPER$(A$), "E") = 0 THEN X = VAL(A$)
13370  IF X < L OR X > H THEN BAD = 1: = L
13380  IF STR$(X) <> A$ THEN BAD = 1: = L
13390 = X

13400 REM ## @P, the end of an answer: the state ST, and after the login the forum
13410 REM CF, its messages MC, the new ones NW, 100 for more than 99, and its name.
13420 REM Both counts are -1 when it cannot be read.
13430 DEF PROCANSWERED
13440  LOCAL S, F, M, W
13450  S = FNNUM(1, 1, 8): F = FNNUM(2, 0, 9): M = FNNUM(3, -1, 999999): W = FNNUM(4, -1, 100)
13460  IF BAD THEN ENDPROC
13470  IF S = 2 AND (ST = 1 OR ST > 4) THEN PROCTOP("")
13480  ST = S: CF = F: MC = M: NW = W: FT$ = FD$(5): BUSY = 0: HIDE = ST > 5
13490  IF ST = 1 AND CE > 0 THEN IF PU$(CE) <> "" AND NAMED = 0 THEN NAMED = 1: US$ = PU$(CE): PROCASK(US$): ENDPROC
13500  IF CF > 0 THEN PROCKEEPNAME
13510  IF ST = 1 OR ST > 4 THEN FRESH = 1: PROCTOP(" " + FNDOING$)
13520  IF ST = 5 THEN PROCREMARK("There is no user " + US$ + ".")
13530  IF ST = 2 AND NM = 0 THEN PROCREMARK(FNCOUNTS$)
13540  IF ST = 4 THEN FRESH = 1: PROCTOP(" The message. A line with only . posts it, and /A drops it.")
13550  PROCTIDY: PROCTITLE
13560  M = LMAX: IF ST = 1 THEN M = 16 ELSE IF ST > 5 THEN M = 64
13570  PROCTYPE(LB$(ST), "", M)
13580  IF ST = 5 THEN PROCKEYS("Y Register   N Another name"): ENDPROC
13590  IF ST < 3 THEN PROCKEYS("RETURN Send   ESC End the call") ELSE PROCKEYS("RETURN Send   ESC Go back")
13595 ENDPROC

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

13740 REM ## What the line of a login is for
13750 DEF FNDOING$
13760  IF CF > 0 THEN = "Change the password of " + US$
13770  IF ST = 1 THEN = "Log in to " + BN$
13775  IF ST = 6 THEN = "Log in to " + BN$ + " as " + US$
13780 = "Register " + US$ + " at " + BN$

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

15000 REM ### The phone book, the BC lines NAME|HOST|PORT|USER of a file. Its lines
15010 REM that are no entries, BL$, are written back as they were. RO$: why the book
15020 REM is not written, as when it could not be read, or "".
15030 DEF PROCREADBOOK
15040  LOCAL A$, F$
15050  BC = 0: BX = 0: RO$ = "": FAIL = 0
15060  F$ = DIR$("", BOOK$)
15070  DCLOSE
15080  IF FAIL = 0 AND F$ = "" THEN ENDPROC
15090  IF FAIL = 0 THEN DOPEN#1, BOOK$
15100  DO WHILE FAIL = 0
15110   IF EOF(1) THEN EXIT
15120   LINE INPUT#1, A$
15130   IF FAIL = 0 AND A$ <> "" THEN PROCENTRY(A$)
15140  LOOP
15150  DCLOSE
15160  IF FAIL THEN RO$ = "Changes are not kept: " + E$
15170  IF RO$ <> "" THEN PROCREMARK(RO$)
15180  IF BX > 0 THEN PROCREMARK("Lines of " + BOOK$ + " that are no entries: " + STR$(BX))
15190 ENDPROC

15200 REM ## A line of the file
15210 DEF PROCENTRY(A$)
15220  LOCAL I
15230  BAD = 0: PROCSPLIT(A$, 4)
15240  FOR I = 1 TO 4
15250   IF BAD = 0 THEN IF FNWRONG$(I, FD$(I)) <> "" THEN BAD = 1
15260  NEXT I
15270  IF BAD = 0 AND BC < BMOST THEN BC += 1: PN$(BC) = FD$(1): PH$(BC) = FD$(2): PP$(BC) = FD$(3): PU$(BC) = UPPER$(FD$(4)): ENDPROC
15280  IF BX < BMOST THEN BX += 1: BL$(BX) = A$ ELSE RO$ = "Changes are not kept: " + BOOK$ + " has too many lines."
15290 ENDPROC

15300 REM ## What is wrong with A$ as the field I of an entry, or ""
15310 DEF FNWRONG$(I, A$)
15320  IF INSTR(A$, "|") > 0 THEN = "It cannot have a |."
15330  IF LEN(A$) > FM(I) THEN = "It has up to " + STR$(FM(I)) + " characters."
15340  IF I = 4 THEN = ""
15350  IF A$ = "" THEN = "It cannot be empty."
15360  IF I = 2 AND INSTR(A$, " ") > 0 THEN = "It is an IP address or a name, with no blanks."
15370  IF I <> 3 THEN = ""
15380  BAD = 0
15390  IF FNWHOLE(A$, 1, 65535) < 1 OR BAD THEN = "It is a number from 1 to 65535."
15400 = ""

15410 REM ##
15420 DEF PROCWRITEBOOK
15430  LOCAL I
15440  IF RO$ <> "" THEN PROCREMARK(RO$): ENDPROC
15450  FAIL = 0
15460  DOPEN#1, BOOK$, W
15470  DO WHILE I < BC AND FAIL = 0
15480   I += 1: PRINT#1, PN$(I); "|"; PH$(I); "|"; PP$(I); "|"; PU$(I)
15490  LOOP
15500  I = 0
15510  DO WHILE I < BX AND FAIL = 0
15520   I += 1: PRINT#1, BL$(I)
15530  LOOP
15540  IF FAIL = 0 THEN DCLOSE#1
15550  IF FAIL THEN PROCREMARK("The phone book is not saved: " + E$)
15560  DCLOSE
15570 ENDPROC

15580 REM ## The first login with an entry that has no user name gives it one
15590 DEF PROCKEEPNAME
15600  IF CE = 0 THEN ENDPROC
15610  IF PU$(CE) <> "" THEN ENDPROC
15620  PU$(CE) = US$: IF RO$ = "" THEN PROCWRITEBOOK
15630 ENDPROC

15640 REM ## The page of the book, with the bar on entry BAR
15650 DEF PROCBOOK
15660  LOCAL I
15670  MODE = 0: BN$ = "Phone book": CF = 0: CE = 0
15680  BAR = MAX(MIN(BAR, BC), 1)
15690  PROCTITLE
15700  FRESH = 1: PROCTOP("  NAME                      ADDRESS                      PORT   USER")
15710  IF BC = 0 THEN PROCADD("  The phone book is empty. N adds a BBS.", 15)
15720  DO WHILE I < BC
15730   I += 1: PROCADD(FNENTRY$(I), 15)
15740  LOOP
15750  PROCBAR(1)
15760  PROCTIDY: PROCNOINPUT
15770  PROCKEYS("RETURN Call   N New   E Edit   D Delete   ESC Leave")
15780 ENDPROC

15790 REM ##
15800 DEF FNENTRY$(I) = "  " + FNFILL$(PN$(I), 24) + "  " + FNFILL$(PH$(I), 27) + "  " + FNFILL$(PP$(I), 5) + "  " + PU$(I)
15810 DEF FNFILL$(A$, W) = LEFT$(A$ + STRING$(W, " "), W)

15820 REM ## The bar on its entry, or that entry without it
15830 DEF PROCBAR(X)
15840  IF BC = 0 THEN ENDPROC
15850  IF X THEN PROCROW(3 + BAR, ">" + MID$(FNENTRY$(BAR), 2), 0, 3) ELSE PROCROW(3 + BAR, FNENTRY$(BAR), 15, 0)
15860 ENDPROC

15870 REM ##
15880 DEF PROCBOOKKEY(K)
15890  LOCAL K$
15900  K$ = UPPER$(CHR$(K))
15910  IF K = 27 THEN DONE = 1: ENDPROC
15920  IF K = KUP AND BAR > 1 THEN PROCBAR(0): BAR -= 1: PROCBAR(1)
15930  IF K = KDOWN AND BAR < BC THEN PROCBAR(0): BAR += 1: PROCBAR(1)
15940  IF K$ = "N" AND BC = BMOST THEN NM = 0: PROCREMARK("The phone book is full."): PROCTIDY: ENDPROC
15950  IF K$ = "N" THEN PROCFORM(BC + 1)
15960  IF BC = 0 THEN ENDPROC
15970  IF K$ = "E" THEN PROCFORM(BAR)
15980  IF K$ = "D" THEN MODE = 2: NM = 0: PROCREMARK("Delete " + PN$(BAR) + "?"): PROCTIDY: PROCKEYS("Y Delete   N Keep")
15990  IF K = 13 THEN CE = BAR: BN$ = PN$(BAR): HOST$ = PH$(BAR): PORT = VAL(PP$(BAR)): PROCCALL
16000 ENDPROC

16010 REM ## The answer to D's question
16020 DEF PROCDELETEKEY(K)
16030  LOCAL I
16040  IF K <> 27 AND INSTR("YNyn", CHR$(K)) = 0 THEN ENDPROC
16050  NM = 0
16060  IF K <> 89 AND K <> 121 THEN PROCBOOK: ENDPROC
16070  I = BAR: BC -= 1
16080  DO WHILE I <= BC
16090   PN$(I) = PN$(I + 1): PH$(I) = PH$(I + 1): PP$(I) = PP$(I + 1): PU$(I) = PU$(I + 1): I += 1
16100  LOOP
16110  PROCWRITEBOOK
16120  PROCBOOK
16130 ENDPROC

16140 REM ## The form of the entry FE, a new one or one of the book. FQ: its field
16150 REM that is typed.
16160 DEF PROCFORM(I)
16170  MODE = 1: FE = I: FQ = 1: NM = 0
16180  FV$(1) = "": FV$(2) = "": FV$(3) = "2323": FV$(4) = ""
16190  IF I <= BC THEN FV$(1) = PN$(I): FV$(2) = PH$(I): FV$(3) = PP$(I): FV$(4) = PU$(I)
16200  PROCFIELDS
16210  PROCKEYS("RETURN Next   UP Back   ESC Drop")
16220 ENDPROC

16230 REM ##
16240 DEF PROCFIELDS
16250  LOCAL I
16260  FRESH = 1
16270  IF FE > BC THEN PROCTOP(" A new BBS") ELSE PROCTOP(" Change " + PN$(FE))
16280  FOR I = 1 TO 4
16290   PROCADD("  " + FNFILL$(FL$(I), 16) + FV$(I), 15 - 8 * ABS(I = FQ))
16300  NEXT I
16310  PROCADD("", 15): PROCADD("  With no user name, the BBS asks for it, and the first login puts it here.", 15)
16320  PROCTIDY
16330  HIDE = 0: PROCTYPE(FL$(FQ), FV$(FQ), FM(FQ))
16340 ENDPROC

16350 REM ##
16360 DEF PROCFORMKEY(K)
16370  LOCAL A$
16380  IF K = 27 THEN NM = 0: PROCBOOK: ENDPROC
16390  IF K <> 13 AND K <> KUP AND K <> KDOWN THEN PROCEDIT(K): ENDPROC
16400  NM = 0: FV$(FQ) = TRIM$(IN$)
16410  IF FQ = 4 THEN FV$(4) = UPPER$(FV$(4))
16420  IF K = KUP THEN FQ = MAX(FQ - 1, 1): PROCFIELDS: ENDPROC
16430  A$ = FNWRONG$(FQ, FV$(FQ))
16440  IF A$ <> "" THEN PROCREMARK(A$): PROCFIELDS: ENDPROC
16450  IF FQ < 4 THEN FQ += 1: PROCFIELDS: ENDPROC
16460  IF K = KDOWN THEN PROCFIELDS: ENDPROC
16470  BC = MAX(BC, FE): BAR = FE
16480  PN$(FE) = FV$(1): PH$(FE) = FV$(2): PP$(FE) = FV$(3): PU$(FE) = FV$(4)
16490  PROCWRITEBOOK
16500  PROCBOOK
16510 ENDPROC

17000 REM ### The network, on channel 1. HI: the BBS has answered @CLIENT, or -1
17010 REM once that is sent. RS$: a line that has begun, and SKIP: it is too long.
17020 REM CE: the entry of the phone book, or 0, and NAMED: its user name was sent.
17030 DEF PROCCALL
17040  US$ = "": CF = 0: FT$ = "": MC = 0: NW = 0: ST = 1: KQ$ = "": NAMED = 0
17050  HI = 0: RS$ = "": SKIP = 0: TN% = 0: UL% = 0
17060  PROCTITLE: PROCNOINPUT
17070  FRESH = 1: PROCTOP("")
17080  NM = 0: PROCREMARK("Calling " + HOST$ + "..."): PROCTIDY: NM = 0
17090  PROCKEYS("ESC End the call")
17100  LIVE = 1: BUSY = 1: BT = 0: FRESH = 1: FAIL = 0
17110  TCP OPEN#1, HOST$, PORT, RSIZE, 512
17120  IF FAIL THEN PROCOVER(E$)
17130 ENDPROC

17200 REM ## The end of a call, for the reason A$, below the BBS's last remarks
17210 DEF PROCOVER(A$)
17220  PROCHANGUP
17230  LIVE = 0: BUSY = 0: KQ$ = ""
17240  PROCREMARK(A$): PROCBOOK
17250 ENDPROC

17300 REM ## Closes the channel, for the next call, or resets it after a second
17310 DEF PROCHANGUP
17320  LOCAL T
17330  TCP CLOSE#1
17340  T = TI
17350  DO UNTIL TCPSTATE(1) <= 0 OR TI - T > 1000000: LOOP
17360  TCP CLOSE#1, 1
17370 ENDPROC

17400 REM ## What came, and the end of the call. The state is taken first, so that
17410 REM no byte that comes after the last read is lost.
17420 DEF PROCNET
17430  LOCAL A$, S
17440  S = TCPSTATE(1)
17450  A$ = TCP$(1)
17460  IF A$ <> "" THEN PROCTAKE(A$): ENDPROC
17470  IF S = 1 OR S = 2 THEN ENDPROC
17480  A$ = "The BBS ended the call."
17490  IF S = -53 THEN A$ = "No BBS answers at " + HOST$ + ", port " + STR$(PORT) + "."
17500  IF S = -54 THEN A$ = "The connection was reset."
17510  IF S = -55 THEN A$ = "No answer from " + HOST$ + "."
17520  PROCOVER(A$)
17530 ENDPROC

17600 REM ## Cuts what came into lines. No line of the BBS has over 200 characters.
17610 DEF PROCTAKE(A$)
17620  LOCAL B$, N, P, Q
17630  N = FNTEXT(POINTER(A$), LEN(A$))
17640  A$ = LEFT$(A$, N): P = 1
17650  DO WHILE P <= N AND LIVE
17660   Q = INSTR(A$, LF$, P)
17670   IF Q = 0 THEN B$ = MID$(A$, P) ELSE B$ = MID$(A$, P, Q - P)
17680   IF LEN(RS$) + LEN(B$) > 200 THEN SKIP = 1: RS$ = ""
17690   IF SKIP = 0 THEN RS$ += B$
17700   IF Q = 0 THEN EXIT
17710   B$ = RS$: RS$ = "": P = Q + 1
17720   IF SKIP = 0 AND B$ <> "" THEN PROCLINE(B$)
17730   SKIP = 0
17740  LOOP
17750  IF HI < 1 AND INSTR(RS$, "Your name:") > 0 THEN PROCHELLO
17760 ENDPROC

17800 REM ## A BBS before V0.7 takes the @CLIENT 1 for a name, and asks once more.
17810 DEF PROCHELLO
17820  RS$ = ""
17830  IF HI = -1 THEN NM = 0: PROCOVER("This BBS is too old for the client, which needs V0.7."): ENDPROC
17840  HI = -1: PROCPUT("@CLIENT 1")
17850 ENDPROC

17900 REM ## A whole line: a record, or a remark for the user
17910 DEF PROCLINE(A$)
17920  IF HI = 1 AND LEFT$(A$, 1) = "@" THEN PROCRECORD(A$): ENDPROC
17930  IF LEFT$(A$, 7) <> "@HELLO|" THEN PROCREMARK(A$): ENDPROC
17940  HI = 1: NM = 0
17950  IF MID$(A$, 8, 2) <> "1|" THEN PROCOVER("This BBS needs another version of the client.")
17960 ENDPROC

18000 REM ## In the string of XN% characters at XP%, one a word, leaves those of the
18010 REM text, in ISO 8859-1, and gives their count. UL% is the first byte of a
18020 REM letter in UTF-8, and TN% the place in an option of telnet, both of which
18030 REM may go on in the next string. Of the control characters only LF stays.
18040 REM It is compiled, and makes no string, which could move this one.
18050 DEF FNTEXT(XP%, XN%)
18060  XQ% = XP%
18070  FOR XI% = XP% TO XP% + XN% - 1
18080   XC% = PEEK(XI%): XK% = 0
18090   IF TN% > 0 THEN
18100    IF TN% = 1 AND XC% >= 251 AND XC% < 255 THEN TN% = 2 ELSE TN% = 0
18110   ELSE
18120    IF XC% >= 32 AND XC% < 127 OR XC% = 10 THEN XK% = XC%
18130    IF UL% > 0 AND XC% >= 128 AND XC% < 192 THEN XK% = XC% + 64 * (UL% - 194)
18140    IF XK% > 127 AND XK% < 160 THEN XK% = 0
18150    UL% = 0
18160    IF XC% = 194 OR XC% = 195 THEN UL% = XC%
18170    IF XC% = 255 THEN TN% = 1
18180   ENDIF
18190   IF XK% > 0 THEN POKE XQ%, XK%: XQ% += 1
18200  NEXT XI%
18210 = XQ% - XP%

18300 REM ## Sends A$ as a line, and waits for its answer
18310 DEF PROCASK(A$)
18320  PROCPUT(A$)
18330  BUSY = 1: BT = TI: FRESH = 1: NM = 0
18340  PROCNOINPUT
18350 ENDPROC

18400 REM ## Sends A$ as a line, in UTF-8
18410 DEF PROCPUT(A$)
18420  LOCAL B$, C, I
18430  DO WHILE I < LEN(A$)
18440   I += 1: C = ASC(MID$(A$, I, 1))
18450   IF C < 128 THEN B$ += CHR$(C) ELSE B$ += CHR$(192 + C DIV 64) + CHR$(128 + C MOD 64)
18460  LOOP
18470  TCP SEND#1, B$ + NL$
18480 ENDPROC

19000 REM ### The error handler. A failure of the card or the network has a DS$, and
19010 REM who asked for it tells the user. Row 1 shows an error of the program.
19020 FAIL = 1
19030 IF ER = 4 OR ER = 5 OR ER = 112 OR ER = 113 THEN E$ = DS$: RESUME NEXT
19040 E$ = ERR$(ER) + " in " + STR$(EL)
19045 PROCROW(1, " " + E$, 10, 0)
19050 RESUME NEXT

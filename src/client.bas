10000 REM nice_bbs's client, for a MEGA65 or a Nexys4DDR (PLAN.md, V0.7). It needs
10010 REM NiceMon V4.0.2 or later. RUN "/BBS/CLIENT" starts it, and ESC ends a call.

10020 REM ## SSH on a Nexys4DDR is NiceMon's file SSH.BIN, below a lower HIMEM, which
10030 REM clears the variables. A LOAD that finds no file ends the program.
10040 TRAP 22000
10050 F$ = "": IF HIMEM < 0x50000 THEN F$ = DIR$("/", "SSH.BIN"): DCLOSE
10060 IF F$ <> "" THEN HIMEM = 0x4C400: LOAD "/SSH.BIN"
10070 NOSSH = HIMEM < 0x50000 AND HIMEM <> 0x4C400

10100 REM ## The settings. A line typed after a LOAD changes one for the run.
10110 VER$ = "V0.7"
10120 REM The address of a BBS to call at the start, or "" for the phone book
10130 HOST$ = "": PORT = 2323
10132 REM "" for telnet, or "SSH", or the key that the BBS must have, SHA256:...
10134 HKEY$ = ""
10140 REM The phone book's file, beside the program, and the most BBSs in it
10150 BOOK$ = "PHONE.TXT": BMOST = 20
10160 REM The characters of a line of input, and the bytes that wait to be read
10170 LMAX = 78: RSIZE = 2048
10180 REM The shades of the 16 colors, red, green, and blue from 0 to 15, in the
10182 REM order of FOREGROUND, with little blue, which is easy on the eyes. 6 is the
10184 REM background of the first row and the last, 3 the bar, and 15 the text.
10186 DATA 0, 0, 0, 15, 14, 9, 13, 3, 1, 13, 10, 3, 12, 8, 5, 6, 11, 3, 0, 6, 1, 14, 13, 6
10188 DATA 14, 7, 1, 9, 6, 2, 15, 7, 3, 5, 5, 3, 8, 8, 5, 10, 13, 6, 8, 8, 4, 12, 12, 8

10200 REM ## The start. The keys that are no character have the codes of control
10210 REM characters that no key types, 128 to 159, so each key is one character.
10220 KUP = 129: KDOWN = 130: KRIGHT = 131: KLEFT = 132: KHOME = 133
10230 KPGUP = 134: KPGDN = 135: KF1 = 136: KF3 = 137
10240 REM The rows of the page, the remarks, the fields of a record, the labels of
10250 REM the states, and the phone book with its lines that are no entries
10260 PMAX = 22: RMAX = 3: TMAX = 60: EMOST = 20: EW = 76
10270 DIM RM$(RMAX), FD$(6), LB$(8), FL$(5), FM(5), FV$(5)
10275 DIM RT$(PMAX), RF(PMAX), RK(PMAX), LM(PMAX), TS(TMAX)
10277 DIM SJ$(PMAX), WHO$(PMAX), EL$(EMOST)
10280 DIM PN$(BMOST), PH$(BMOST), PP$(BMOST), PU$(BMOST), PK$(BMOST), BL$(BMOST)
10285 DIM CR(15), CG(15), CB(15)
10287 FOR I = 0 TO 15: READ CR(I), CG(I), CB(I): NEXT I
10290 FOR I = 1 TO 8: READ LB$(I): NEXT I
10300 DATA "Your name", "Command", "Subject", "Text", "Register (Y/N)", "Password", "New password", "Again"
10310 FOR I = 1 TO 5: READ FL$(I), FM(I): NEXT I
10320 DATA "Name", 24, "Address", 64, "Port", 5, "Your user name", 16, "SSH (Y/N)", 1
10330 LF$ = CHR$(10): NL$ = CHR$(13) + LF$
10340 DONE = 0: LIVE = 0: BUSY = 0: FAIL = 0: BAD = 0: E$ = "": KQ$ = "": MODE = 0
10350 IN$ = "": CP = 0: ST = 0: NP = 0: OP = 0: FRESH = 0: NM = 0: SM = 0: BT = 0
10360 LA$ = "": MX = LMAX: HIDE = 0: US$ = "": CF = 0: FT$ = "": CE = 0: BAR = 1: BN$ = ""
10365 VW = 0: WANT = 0: BR = 0: LC = 0: OL = 0: TD = 0: CUR = 0: LAST = 0: LF = 0
10367 DRAFT = 0: EDIT = 0: SS = 0: SR = 0: AGAIN = 0: QUIT = 0: LATE$ = "": EX = 0: EY = 0: DM = 0: DW = 0: DB$ = "": DA$ = "": CS$ = "": CA$ = ""
10369 KOK = 0: ASKING = 0: NK$ = "": FK$ = ""
10370 TN% = 0: UL% = 0: XQ% = 0: XC% = 0: XK% = 0: XI% = 0
10380 IF PEEK(0xFFFFFFB0) = 0 THEN DHCP
10390 IF PEEK(0xFFFFFFB0) = 0 THEN PRINT "The client needs an IP address": END
10400 COMPILE FNTEXT
10410 TRAP 22000

10430 PROCFRAME
10440 PROCREADBOOK
10450 IF HOST$ = "" THEN PROCBOOK ELSE BN$ = HOST$: PROCCALL

10500 REM ## The main loop. The keys go through KQ$, as drawing may take longer than
10510 REM the next few, and wait there while an answer is on its way, BUSY, but an
10515 REM ESC after the user was told to wait.
10520 DO
10530  IF LIVE THEN PROCNET
10535  K = FNKEY
10540  DO WHILE K > 0
10545   IF BUSY AND BT = 0 AND (K = 27 OR K = 3) THEN KQ$ = "": PROCKEY(K): K = 0: EXIT
10550   IF LEN(KQ$) < 200 THEN KQ$ += CHR$(K)
10555   K = FNKEY
10560  LOOP
10565  IF BUSY THEN PROCWAITING ELSE IF KQ$ <> "" THEN K = ASC(KQ$): KQ$ = MID$(KQ$, 2): PROCKEY(K)
10570 LOOP UNTIL DONE
10580 FOREGROUND 1: BACKGROUND 0: CLS: CURSOR ON
10590 END

11000 REM ### The keys. MODE is 0 in the phone book, 1 in the form of an entry, 2 at
11010 REM the question of D, and 3 at that of ESC with a message that is not posted.
11020 DEF PROCKEY(K)
11030  AGAIN = 0: IF K = 3 THEN K = 27
11040  IF LIVE THEN PROCCALLKEY(K): ENDPROC
11050  IF MODE = 0 THEN PROCBOOKKEY(K): ENDPROC
11055  IF MODE = 3 THEN PROCLEAVEKEY(K): ENDPROC
11060  IF MODE = 1 THEN PROCFORMKEY(K) ELSE PROCDELETEKEY(K)
11070 ENDPROC

11100 REM ## After half a second the user is told to wait
11110 DEF PROCWAITING
11120  IF BT = 0 THEN ENDPROC
11130  IF TI - BT > 500000 THEN BT = 0: PROCKEYS("Please wait...   ESC End the call")
11140 ENDPROC

11150 REM ## A key of a call. ESC goes back, which the BBS has an answer for, but at
11160 REM the name and during an answer it ends the call.
11170 DEF PROCCALLKEY(K)
11175  IF ASKING THEN PROCTRUST(K): ENDPROC
11180  IF K = 27 AND (BUSY OR ST = 1) THEN PROCOVER("The call is ended."): ENDPROC
11185  IF EDIT THEN PROCEDITOR(K): ENDPROC
11187  IF ST = 2 THEN PROCMENUKEY(K): ENDPROC
11190  IF K = 27 THEN PROCASK(TRIM$(MID$("/A/AN   /A/A", 2 * ST - 5, 2))): ENDPROC
11200  IF ST = 5 THEN IF INSTR("YNyn", CHR$(K)) > 0 THEN PROCASK(CHR$(K)): ENDPROC ELSE ENDPROC
11210  IF K = 13 THEN PROCRETURN ELSE PROCEDIT(K)
11220 ENDPROC

11230 REM ## The line is typed
11240 DEF PROCRETURN
11250  LOCAL A$
11260  A$ = IN$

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
11410 REM bytes of a cursor key follow its ESC at once, so an ESC alone is ESC, and
11415 REM another key right behind it waits in LATE$.
11420 DEF FNKEY
11430  LOCAL A$, K$
11440  K$ = LATE$: LATE$ = ""
11445  IF K$ = "" THEN GET K$
11450  IF K$ = "" THEN = 0
11460  IF ASC(K$) > 127 AND ASC(K$) < 160 THEN = 0
11470  IF K$ <> CHR$(27) THEN = ASC(K$)
11480  K$ = FNSOON$
11490  IF K$ = "O" THEN = FNMATCH(FNSOON$, "PR", KF1)
11500  IF K$ <> "[" THEN LATE$ = K$: = 27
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
12025  PROCINK(15, 0)
12030  CLS: CURSOR OFF
12040  PROCROW(3, STRING$(80, "-"), 14, 0)
12050  PROCROW(26, STRING$(80, "-"), 14, 0)
12060  PROCTITLE
12070 ENDPROC

12100 REM ## Row R has A$ alone, in the colors F and B
12110 DEF PROCROW(R, A$, F, B)
12120  PROCAT(0, R, LEFT$(LEFT$(A$, 80) + STRING$(80, " "), 80), F, B)
12130 ENDPROC

12140 REM ## A$ at column C of row R
12150 DEF PROCAT(C, R, A$, F, B): PROCINK(F, B): CHAR C, R, A$: ENDPROC

12160 REM ## The colors F and B, in the shades of the settings
12170 DEF PROCINK(F, B)
12180  FOREGROUND CR(F), CG(F), CB(F): BACKGROUND CR(B), CG(B), CB(B)
12190 ENDPROC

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
12470  PROCAT(LEN(LA$) + CP - L, 30, MID$(B$, CP + 1, 1), 0, 7)
12480 ENDPROC

12500 REM ## The first record of an answer starts a new page, with A$ above it.
12510 REM OP: the rows of the old one, of which those that are left go at the end.
12520 DEF PROCTOP(A$)
12530  IF FRESH = 0 THEN ENDPROC
12540  FRESH = 0: OP = MAX(NP, OP): NP = 0
12550  PROCROW(2, A$, 3, 0)
12560 ENDPROC

12600 REM ## A row more of the page. RT$, RF: its text and color, for the bar, and
12605 REM RK: the number of its forum or message, or 0
12610 DEF PROCADD(A$, F)
12620  IF NP >= PMAX THEN ENDPROC
12630  PROCROW(4 + NP, A$, F, 0)
12635  NP += 1: RT$(NP) = A$: RF(NP) = F: RK(NP) = 0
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
13440  LOCAL S, F, G, M, W
13450  S = FNNUM(1, 1, 8): F = FNNUM(2, 0, 9): M = FNNUM(3, -1, 999999): W = FNNUM(4, -1, 100)
13460  IF BAD THEN ENDPROC
13470  G = CF
13480  ST = S: CF = F: MC = M: NW = W: FT$ = FD$(5): BUSY = 0: HIDE = ST > 5
13490  IF EDIT AND SS = 0 THEN ENDPROC
13492  IF SS > 0 THEN PROCTITLE: PROCSENT: ENDPROC
13495  IF ST = 1 AND CE > 0 THEN IF PU$(CE) <> "" AND NAMED = 0 THEN NAMED = 1: US$ = PU$(CE): PROCASK(US$): ENDPROC
13500  IF CF > 0 THEN PROCKEEPNAME
13510  IF ST = 2 THEN PROCTITLE: PROCMENU(G): ENDPROC
13515  IF ST = 1 OR ST > 4 THEN FRESH = 1: PROCTOP(" " + FNDOING$)
13520  IF ST = 5 THEN PROCREMARK("There is no user " + US$ + ".")

13550  PROCTIDY: PROCTITLE
13560  M = LMAX: IF ST = 1 THEN M = 16 ELSE IF ST > 5 THEN M = 64
13570  PROCTYPE(LB$(ST), "", M)
13580  IF ST = 5 THEN PROCKEYS("Y Register   N Another name"): ENDPROC
13590  IF ST = 1 THEN PROCKEYS("RETURN Send   ESC End the call") ELSE PROCKEYS("RETURN Send   ESC Go back")
13595 ENDPROC

13600 REM ##
13610 DEF FNCOUNTS$
13620  LOCAL A$
13630  IF MC < 0 THEN = "The messages cannot be read now."
13635  IF MC = 0 THEN = "There are no messages here yet."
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
13885  RK(NP) = F
13890 ENDPROC

13900 REM ## @M, a message of a list: its number, date, author, if it is new, and
13910 REM its subject
13920 DEF PROCMESSAGE
13930  LOCAL M, W
13940  M = FNNUM(1, 1, 999999): W = FNNUM(4, 0, 1)
13950  IF BAD THEN ENDPROC
13960  PROCTOP("     NO  DATE              AUTHOR            SUBJECT")
13970  PROCADD("  " + MID$(" *", W + 1, 1) + STR$(M, 4) + "  " + FNPAD$(FD$(2)) + FNPAD$(FD$(3)) + FD$(5), 15 - 14 * W)
13975  RK(NP) = M: SJ$(NP) = FD$(5): WHO$(NP) = FD$(3)
13980 ENDPROC

14000 REM ##
14010 DEF FNPAD$(A$) = LEFT$(A$ + STRING$(16, " "), 16) + "  "

14100 REM ## @O, the end of a list: the message that the older ones start at, or 0
14110 DEF PROCOLDER
14120  LOCAL M
14130  M = FNNUM(1, 0, 999999)
14140  IF BAD THEN ENDPROC
14150  OL = M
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
14290  PROCTOP(A$): CUR = M: CS$ = FD$(6): CA$ = FD$(3)
14300  PROCADD(" " + FD$(6), 7): PROCADD("", 15)
14310 ENDPROC

14400 REM ## @W, a caller: the name, since when, how long idle, and doing what
14410 DEF PROCCALLER
14420  PROCTOP(" NAME              SINCE             IDLE              STATE")
14430  PROCADD(" " + FNPAD$(FD$(1)) + FNPAD$(FD$(2)) + FNPAD$(FD$(3)) + FD$(4), 15)
14440 ENDPROC

14500 REM ### The menu. VW: what the page is, 1 the forums, 2 a list of messages, 3 a
14510 REM message, and 4 the callers. WANT: what the BBS was asked for, or 0 for no
14520 REM page, after which the latest messages come by themselves. AGAIN counts those
14525 REM since the last key, as a damaged BBS may give no page, or another forum,
14527 REM each time. QUIT: Q was sent.
14530 DEF PROCMENU(G)
14540  IF QUIT THEN PROCOVER("The call is ended."): ENDPROC
14545  IF AGAIN < 5 AND (WANT = 0 OR WANT = 2 AND G <> CF) THEN AGAIN += 1: PROCLATEST: ENDPROC
14550  IF WANT = 2 THEN PROCTOP(""): LF = CF
14560  IF FRESH = 0 THEN VW = WANT: PROCPLACE
14570  IF NM = 0 THEN PROCREMARK(FNCOUNTS$ + LEFT$(". More below.", 13 * ABS(VW = 2 AND OL > 0)))
14580  PROCTIDY: PROCNOINPUT
14590  IF VW = 0 THEN PROCKEYS("L List   F Forums   ESC End the call")
14600  IF VW = 1 THEN PROCKEYS("RETURN Open  N Next new  W Who is on  C Change password  ESC End the call")
14610  IF VW = 2 THEN PROCKEYS("RETURN Read  N Next new  M Mark all seen  P Post  A Answer  W Who  ESC Forums")
14620  IF VW = 3 THEN PROCKEYS("N Next new  UP DOWN The others of the list  P Post  A Answer  ESC Back")
14630  IF VW = 4 THEN PROCKEYS("W Look again  ESC Back")
14640 ENDPROC

14650 REM ## Where the bar is on a new page, its row BR, or 0 for none: the forum, or
14660 REM the message read last, or else the first row, or with LAST the last one
14670 DEF PROCPLACE
14680  LOCAL I, N
14690  N = CUR: BR = 0
14700  IF VW > 2 THEN ENDPROC
14710  IF VW = 1 THEN N = CF ELSE LC = 0
14720  DO WHILE I < NP
14730   I += 1
14740   IF VW = 2 THEN IF RK(I) > 0 THEN LC += 1: LM(LC) = RK(I)
14750   IF RK(I) > 0 AND (BR = 0 OR LAST OR RK(I) = N) THEN BR = I
14760  LOOP
14770  LAST = 0: PROCMARK(1)
14780 ENDPROC

14790 REM ## The bar on its row, or that row without it
14800 DEF PROCMARK(X)
14810  IF BR = 0 THEN ENDPROC
14820  IF X THEN PROCROW(3 + BR, ">" + MID$(RT$(BR), 2), 0, 3) ELSE PROCROW(3 + BR, RT$(BR), RF(BR), 0)
14830 ENDPROC

14840 REM ## Asks for the page V with the line A$
14850 DEF PROCWANT(V, A$): PROCASK(A$): WANT = V: ENDPROC

14860 REM ## The list from the message TS(TD) down, or the latest for 0. TS has the
14870 REM starts of the pages above it, for the way back. The remarks stay.
14880 DEF PROCLIST
14890  LOCAL A$, N
14900  N = NM: OL = 0: A$ = "L"
14910  IF TS(TD) > 0 THEN A$ = "L " + STR$(TS(TD))
14920  PROCWANT(2, A$): NM = N
14930 ENDPROC

14940 REM ##
14950 DEF PROCLATEST: TD = 0: CUR = 0: LAST = 0: PROCLIST: ENDPROC

14960 REM ## A key of the menu. With no page, as after a damaged answer, some work.
14970 DEF PROCMENUKEY(K)
14980  LOCAL K$, N
14990  K$ = UPPER$(CHR$(K))
15000  IF BR > 0 AND VW < 3 THEN N = RK(BR)
15010  IF VW = 3 THEN N = CUR
15020  IF K = KUP OR K = KDOWN THEN PROCMOVE(2 * ABS(K = KDOWN) - 1): ENDPROC
15030  IF K = KPGUP OR K = KPGDN THEN PROCPAGE(2 * ABS(K = KPGDN) - 1): ENDPROC
15040  IF K = 27 THEN PROCBACK: ENDPROC
15050  IF K = 13 AND VW = 1 AND N > 0 THEN PROCASK("F " + STR$(N)): ENDPROC
15060  IF K = 13 AND VW = 2 AND N > 0 THEN PROCWANT(3, "R " + STR$(N)): ENDPROC
15070  IF K$ = "N" THEN PROCWANT(3, "N"): ENDPROC
15080  IF K$ = "M" AND VW = 2 THEN PROCASK("N *"): ENDPROC
15090  IF K$ = "F" THEN PROCWANT(1, "F"): ENDPROC
15100  IF K$ = "W" THEN PROCWANT(4, "W"): ENDPROC
15110  IF K$ = "L" THEN NM = 0: PROCLATEST: ENDPROC
15120  IF K$ = "P" AND (VW = 2 OR VW = 3) THEN PROCWRITE(0): ENDPROC
15130  IF K$ = "A" AND (VW = 2 OR VW = 3) AND N > 0 THEN PROCWRITE(N): ENDPROC
15140  IF K$ = "C" AND VW = 1 THEN PROCASK("C")
15150 ENDPROC

15160 REM ## ESC: from a message or the callers to the list, on to the forums, and
15170 REM from there out of the BBS
15180 DEF PROCBACK
15190  NM = 0
15200  IF VW < 2 THEN QUIT = 1: PROCASK("Q"): ENDPROC
15210  IF VW = 2 THEN PROCWANT(1, "F"): ENDPROC
15220  PROCBACKTOLIST
15230 ENDPROC

15232 REM ##
15234 DEF PROCBACKTOLIST
15236  IF LF <> CF THEN PROCLATEST ELSE PROCLIST
15238 ENDPROC

15240 REM ## The bar a row up, D = -1, or down, 1, and past the end of a list to the
15250 REM next page. In a message it is the one above or below it in the list.
15260 DEF PROCMOVE(D)
15270  LOCAL I
15280  IF VW = 3 THEN
15290   IF LF <> CF THEN ENDPROC
15300   DO WHILE I < LC
15310    I += 1
15320    IF LM(I) = CUR THEN IF I + D > 0 AND I + D <= LC THEN PROCWANT(3, "R " + STR$(LM(I + D))): ENDPROC
15330   LOOP
15340  ENDPROC
15350 ENDIF
15360 IF VW > 2 OR BR = 0 THEN ENDPROC
15370 I = BR + D
15380 IF I > 0 AND I <= NP THEN IF RK(I) > 0 THEN PROCMARK(0): BR = I: PROCMARK(1): ENDPROC
15390 IF VW = 2 THEN PROCPAGE(D)
15400 ENDPROC

15410 REM ## The page of older messages, D = 1, or the one above, -1
15420 DEF PROCPAGE(D)
15430  IF VW <> 2 THEN ENDPROC
15440  IF D = 1 AND (OL = 0 OR TD = TMAX) THEN ENDPROC
15450  IF D = -1 AND TD = 0 THEN ENDPROC
15460  TD += D: CUR = 0: LAST = D < 0: NM = 0
15470  IF D = 1 THEN TS(TD) = OL
15480  PROCLIST
15490 ENDPROC

16000 REM ### The editor. EL$: the subject, 0, and the lines. EX, EY: the cursor.
16010 REM The BBS hears of the message, the DRAFT, when it is sent, so it is kept when
16020 REM the call ends. DM: the message that it answers, or 0, DW: its forum, DB$:
16030 REM its BBS, and DA$: the author of DM. EDIT: 1 while writing, 2 at a question.
16040 DEF PROCWRITE(M)
16050  LOCAL I
16060  NM = 0
16070  IF DRAFT THEN PROCREMARK("This message is not posted yet."): PROCREWRITE: ENDPROC
16080  DO WHILE I <= EMOST
16090   EL$(I) = "": I += 1
16100  LOOP
16110  DRAFT = 1: DM = M: DW = CF: DB$ = FNBOARD$: DA$ = "": EX = 0: EY = ABS(M > 0)
16120  IF M > 0 THEN PROCREPLY
16130  PROCPAPER
16140 ENDPROC

16150 REM ##
16160 DEF FNBOARD$ = HOST$ + " " + STR$(PORT)

16170 REM ## The subject of an answer, as the BBS makes it, and to whom it is
16180 DEF PROCREPLY
16190  LOCAL A$
16200  IF VW = 3 THEN A$ = CS$: DA$ = CA$ ELSE A$ = SJ$(BR): DA$ = WHO$(BR)
16210  IF UPPER$(LEFT$(A$, 4)) <> "RE: " THEN A$ = "Re: " + A$
16220  EL$(0) = A$
16230 ENDPROC

16240 REM ## A draft of before goes on. On another BBS an answer is a message like
16250 REM others, and one that answers none goes to the forum of the user.
16260 DEF PROCREWRITE
16270  IF DB$ <> FNBOARD$ THEN DM = 0: DB$ = FNBOARD$: EL$(0) = LEFT$(EL$(0), 70)
16280  IF DM = 0 THEN DW = CF
16290  PROCPAPER
16300 ENDPROC

16310 REM ## The page of the editor
16320 DEF PROCPAPER
16330  LOCAL I
16340  EDIT = 1: VW = 0: BR = 0: FRESH = 1
16350  IF DM > 0 THEN PROCTOP(" Answer to message " + STR$(DM) + ", by " + DA$) ELSE PROCTOP(" A new message in " + STR$(CF) + " " + FT$)
16360  NP = PMAX: OP = 0
16370  PROCROW(5, "", 15, 0)
16380  DO WHILE I <= EMOST
16390   PROCPAPERROW(I): I += 1
16400  LOOP
16410  PROCTIDY: PROCNOINPUT
16420  PROCKEYS("F1 Send   ESC Drop")
16430 ENDPROC

16440 REM ## The row of line Y, and the cursor when it is there
16450 DEF PROCPAPERROW(Y)
16460  LOCAL C, R
16470  IF Y = 0 THEN C = 10: R = 4: PROCROW(4, " Subject: " + EL$(0), 7, 0) ELSE C = 3: R = Y + 5: PROCROW(R, STR$(Y, 2) + " " + EL$(Y), 15, 0): PROCAT(0, R, STR$(Y, 2), 12, 0)
16480  IF Y = EY THEN PROCAT(C + EX, R, MID$(EL$(Y) + " ", EX + 1, 1), 0, 7)
16490 ENDPROC

16500 REM ## The cursor goes to column X of line Y, or as near as can be
16510 DEF PROCGOTO(X, Y)
16520  LOCAL I
16530  I = EY
16540  EY = MIN(MAX(Y, ABS(DM > 0)), EMOST): EX = MIN(X, LEN(EL$(EY)))
16550  PROCPAPERROW(EY): IF I <> EY THEN PROCPAPERROW(I)
16560 ENDPROC

16570 REM ## A key of the editor. A remark goes with the next one.
16580 DEF PROCEDITOR(K)
16590  IF EDIT = 2 THEN PROCDROPKEY(K): ENDPROC
16600  IF SM > 0 THEN NM = 0: PROCTIDY
16610  IF K = KF1 THEN PROCSENDIT: ENDPROC
16620  IF K = 27 AND FNBLANK THEN PROCDROPPED: ENDPROC
16630  IF K = 27 THEN EDIT = 2: PROCREMARK("Drop this message?"): PROCTIDY: PROCKEYS("Y Drop   N Go on writing"): ENDPROC
16640  IF K = KUP THEN PROCGOTO(EX, EY - 1)
16650  IF K = KDOWN THEN PROCGOTO(EX, EY + 1)
16660  IF K = KHOME THEN PROCGOTO(0, EY)
16670  IF K = KLEFT THEN IF EX > 0 THEN PROCGOTO(EX - 1, EY) ELSE IF EY > ABS(DM > 0) THEN PROCGOTO(EW, EY - 1)
16680  IF K = KRIGHT THEN IF EX < LEN(EL$(EY)) THEN PROCGOTO(EX + 1, EY) ELSE IF EY < EMOST THEN PROCGOTO(0, EY + 1)
16690  IF K = 13 THEN PROCNEWLINE
16700  IF K = 8 OR K = 127 THEN PROCRUBOUT
16710  IF (K AND 127) >= 32 AND K <> 127 THEN PROCINSERT(CHR$(K))
16720 ENDPROC

16730 REM ## A character at the cursor. A word that does not fit goes to the front of
16740 REM the next line, or to a line of its own when that has no room. A line of
16745 REM one long word goes on in a line of its own, but takes nothing inside.
16750 DEF PROCINSERT(K$)
16760  LOCAL A$, B$, P, Q
16770  A$ = LEFT$(EL$(EY), EX) + K$ + MID$(EL$(EY), EX + 1)
16780  IF EY = 0 AND LEN(A$) > 70 THEN ENDPROC
16790  IF LEN(A$) <= EW THEN EL$(EY) = A$: EX += 1: PROCPAPERROW(EY): ENDPROC
16800  IF EY = EMOST THEN PROCNOROOM: ENDPROC
16810  P = RINSTR(A$, " ", EW + 1): Q = P + 1
16820  IF P < 2 THEN P = EW + 1: Q = P: IF EX < EW THEN ENDPROC
16830  B$ = MID$(A$, Q)
16840  IF Q > P AND EL$(EY + 1) <> "" AND LEN(B$) + LEN(EL$(EY + 1)) < EW THEN B$ += " " + EL$(EY + 1) ELSE IF FNNEWROW(EY + 1) = 0 THEN PROCNOROOM: ENDPROC
16850  EL$(EY) = LEFT$(A$, P - 1): EL$(EY + 1) = B$: EX += 1
16860  IF EX >= Q - 1 THEN EX = EX - Q + 1: EY += 1
16870  PROCREDRAW(MAX(EY - 1, 1))
16880 ENDPROC

16890 REM ##
16900 DEF PROCNOROOM: PROCREMARK("A message has up to " + STR$(EMOST) + " lines."): PROCTIDY: ENDPROC

16910 REM ## Makes line Y an empty one, with the others below it, or gives 0 when the
16920 REM last one is not empty
16930 DEF FNNEWROW(Y)
16940  LOCAL I
16950  IF EL$(EMOST) <> "" THEN = 0
16960  I = EMOST
16970  DO WHILE I > Y
16980   EL$(I) = EL$(I - 1): I -= 1
16990  LOOP
17000  EL$(Y) = ""
17010 = 1

17020 REM ## The lines from Y on, up to the one that a last line was moved from
17030 DEF PROCREDRAW(Y)
17035  LOCAL N
17037  N = MIN(MAX(FNLINES, EY) + 1, EMOST)
17040  DO WHILE Y <= N
17050   PROCPAPERROW(Y): Y += 1
17060  LOOP
17070 ENDPROC

17080 REM ## RETURN: what is behind the cursor goes to a new line
17090 DEF PROCNEWLINE
17100  LOCAL A$
17110  IF EY = 0 THEN PROCGOTO(0, 1): ENDPROC
17120  IF EY = EMOST THEN PROCNOROOM: ENDPROC
17130  IF FNNEWROW(EY + 1) = 0 THEN PROCNOROOM: ENDPROC
17140  A$ = EL$(EY)
17150  EL$(EY) = LEFT$(A$, EX): EL$(EY + 1) = MID$(A$, EX + 1)
17160  EX = 0: EY += 1
17170  PROCREDRAW(EY - 1)
17180 ENDPROC

17190 REM ## DEL. At the start of a line it goes to the end of the one above, if
17200 REM both fit in one, or else only the cursor does.
17210 DEF PROCRUBOUT
17220  LOCAL N, Y
17230  IF EX > 0 THEN EL$(EY) = LEFT$(EL$(EY), EX - 1) + MID$(EL$(EY), EX + 1): EX -= 1: PROCPAPERROW(EY): ENDPROC
17240  IF EY < 2 THEN ENDPROC
17250  N = LEN(EL$(EY - 1))
17260  IF N + LEN(EL$(EY)) > EW THEN PROCGOTO(N, EY - 1): ENDPROC
17270  EL$(EY - 1) += EL$(EY): Y = EY
17280  DO WHILE Y < EMOST
17290   EL$(Y) = EL$(Y + 1): Y += 1
17300  LOOP
17310  EL$(EMOST) = "": EX = N: EY -= 1
17320  PROCREDRAW(EY)
17330 ENDPROC

17340 REM ## The last line with text, or 0
17350 DEF FNLINES
17360  LOCAL I
17370  I = EMOST
17380  DO WHILE I > 0
17390   IF TRIM$(EL$(I)) <> "" THEN EXIT
17400   I -= 1
17410  LOOP
17420 = I

17430 REM ##
17440 DEF FNBLANK = FNLINES = 0 AND (DM > 0 OR TRIM$(EL$(0)) = "")

17450 REM ##
17460 DEF PROCDROPKEY(K)
17470  IF K <> 27 AND INSTR("YNyn", CHR$(K)) = 0 THEN ENDPROC
17480  NM = 0
17490  IF K = 89 OR K = 121 THEN PROCDROPPED ELSE PROCPAPER
17500 ENDPROC

17510 REM ##
17520 DEF PROCDROPPED: DRAFT = 0: EDIT = 0: VW = 2: PROCBACKTOLIST: ENDPROC

17530 REM ## F1. SS: how far the sending is: 1 on the way to the forum, 2 after P or
17540 REM A, 3 after the subject, 4 after the text, and 5 after an /A.
17550 DEF PROCSENDIT
17560  LOCAL A$
17570  A$ = TRIM$(EL$(0))
17580  IF DM = 0 AND (A$ = "" OR UPPER$(A$) = "/A") THEN PROCREMARK("The message needs a subject."): PROCTIDY: PROCGOTO(0, 0): ENDPROC
17590  IF FNLINES = 0 THEN PROCREMARK("The message has no text."): PROCTIDY: PROCGOTO(0, 1): ENDPROC
17600  IF CF <> DW THEN PROCASK("F " + STR$(DW)): SS = 1 ELSE PROCSENDP
17610 ENDPROC

17620 REM ##
17630 DEF PROCSENDP
17640  IF DM > 0 THEN PROCASK("A " + STR$(DM)) ELSE PROCASK("P")
17650  SS = 2
17660 ENDPROC

17670 REM ## The answer to a part of the message. What the BBS does not take stays in
17680 REM the editor, with its remark, SR of them, and its menu comes back with /A.
17690 DEF PROCSENT
17700  LOCAL N, S
17710  S = SS: SS = 0
17720  IF S = 1 AND ST = 2 AND CF = DW THEN PROCSENDP: ENDPROC
17730  IF S = 2 AND ST = 3 THEN PROCASK(TRIM$(EL$(0))): SS = 3: ENDPROC
17740  IF (S = 2 OR S = 3) AND ST = 4 THEN PROCSENDTEXT: ENDPROC
17750  IF S = 4 AND ST = 2 THEN DRAFT = 0: EDIT = 0: KQ$ = "": PROCMENU(CF): ENDPROC
17760  IF S < 5 AND (ST = 3 OR ST = 4) THEN N = MIN(NM, RMAX - 1): PROCASK("/A"): SS = 5: SR = N: NM = N: ENDPROC
17770  IF S = 5 THEN NM = SR
17780  IF NM = 0 THEN PROCREMARK("The BBS did not take the message.")
17790  KQ$ = "": PROCPAPER
17800 ENDPROC

17810 REM ##
17820 DEF PROCSENDTEXT
17830  LOCAL I, N
17840  N = FNLINES
17850  DO WHILE I < N
17860   I += 1: PROCPUT(" " + EL$(I))
17870  LOOP
17880  PROCASK("."): SS = 4
17890 ENDPROC

17900 REM ## The call is over, and tells of a message that is not posted
17910 DEF PROCKEPT
17920  EDIT = 0
17930  IF DRAFT THEN IF FNBLANK THEN DRAFT = 0
17940  IF DRAFT AND SS = 4 THEN PROCREMARK("Your message is kept, but it may be posted. Look before you send it.")
17950  IF DRAFT AND SS <> 4 THEN PROCREMARK("Your message is kept. After the next login, P goes on with it.")
17960  SS = 0
17970 ENDPROC

18000 REM ### The phone book, the BC lines NAME|HOST|PORT|USER of a file, and behind
18005 REM that, for SSH, |SSH or | and the key of the BBS once it is known, PK$. Lines
18010 REM that are no entries, BL$, are written back as they were. RO$: why the book
18020 REM is not written, as when it could not be read, or "".
18030 DEF PROCREADBOOK
18040  LOCAL A$, F$
18050  BC = 0: BX = 0: RO$ = "": FAIL = 0
18060  F$ = DIR$("", BOOK$)
18070  DCLOSE
18080  IF FAIL = 0 AND F$ = "" THEN ENDPROC
18090  IF FAIL = 0 THEN DOPEN#1, BOOK$
18100  DO WHILE FAIL = 0
18110   IF EOF(1) THEN EXIT
18120   LINE INPUT#1, A$
18130   IF FAIL = 0 AND A$ <> "" THEN PROCENTRY(A$)
18140  LOOP
18150  DCLOSE
18160  IF FAIL THEN RO$ = "Changes are not kept: " + E$
18170  IF RO$ <> "" THEN PROCREMARK(RO$)
18180  IF BX > 0 THEN PROCREMARK("Lines of " + BOOK$ + " that are no entries: " + STR$(BX))
18190 ENDPROC

18200 REM ## A line of the file
18210 DEF PROCENTRY(A$)
18220  LOCAL I, K$
18230  BAD = 0: PROCSPLIT(A$, 4)
18235  I = INSTR(FD$(4), "|")
18237  IF I > 0 THEN K$ = MID$(FD$(4), I + 1): FD$(4) = LEFT$(FD$(4), I - 1): IF K$ <> "SSH" AND (LEFT$(K$, 7) <> "SHA256:" OR LEN(K$) <> 50) THEN BAD = 1
18240  FOR I = 1 TO 4
18250   IF BAD = 0 THEN IF FNWRONG$(I, FD$(I)) <> "" THEN BAD = 1
18260  NEXT I
18270  IF BAD = 0 AND BC < BMOST THEN BC += 1: PN$(BC) = FD$(1): PH$(BC) = FD$(2): PP$(BC) = FD$(3): PU$(BC) = UPPER$(FD$(4)): PK$(BC) = K$: ENDPROC
18280  IF BX < BMOST THEN BX += 1: BL$(BX) = A$ ELSE RO$ = "Changes are not kept: " + BOOK$ + " has too many lines."
18290 ENDPROC

18300 REM ## What is wrong with A$ as the field I of an entry, or "". 5 is SSH's.
18310 DEF FNWRONG$(I, A$)
18320  IF INSTR(A$, "|") > 0 THEN = "It cannot have a |."
18330  IF LEN(A$) > FM(I) THEN = "It has up to " + STR$(FM(I)) + " characters."
18340  IF I = 4 THEN = ""
18345  IF I = 5 THEN IF A$ = "Y" OR A$ = "N" THEN = "" ELSE = "Y calls with SSH, and N with telnet, which sends your password in the clear."
18350  IF A$ = "" THEN = "It cannot be empty."
18360  IF I = 2 AND INSTR(A$, " ") > 0 THEN = "It is an IP address or a name, with no blanks."
18370  IF I <> 3 THEN = ""
18380  BAD = 0
18390  IF FNWHOLE(A$, 1, 65535) < 1 OR BAD THEN = "It is a number from 1 to 65535."
18400 = ""

18410 REM ##
18420 DEF PROCWRITEBOOK
18430  LOCAL I
18440  IF RO$ <> "" THEN PROCREMARK(RO$): ENDPROC
18450  FAIL = 0
18460  DOPEN#1, BOOK$, W
18470  DO WHILE I < BC AND FAIL = 0
18480   I += 1: PRINT#1, PN$(I); "|"; PH$(I); "|"; PP$(I); "|"; PU$(I); LEFT$("|", LEN(PK$(I))); PK$(I)
18490  LOOP
18500  I = 0
18510  DO WHILE I < BX AND FAIL = 0
18520   I += 1: PRINT#1, BL$(I)
18530  LOOP
18540  IF FAIL = 0 THEN DCLOSE#1
18550  IF FAIL THEN PROCREMARK("The phone book is not saved: " + E$)
18560  DCLOSE
18570 ENDPROC

18580 REM ## The first login with an entry that has no user name gives it one
18590 DEF PROCKEEPNAME
18600  IF CE = 0 OR US$ = "" THEN ENDPROC
18610  IF PU$(CE) <> "" THEN ENDPROC
18620  PU$(CE) = US$: IF RO$ = "" THEN PROCWRITEBOOK
18630 ENDPROC

18640 REM ## The page of the book, with the bar on entry BAR
18650 DEF PROCBOOK
18660  LOCAL I
18670  MODE = 0: BN$ = "Phone book": CF = 0: CE = 0
18680  BAR = MAX(MIN(BAR, BC), 1)
18690  PROCTITLE
18700  FRESH = 1: PROCTOP("  NAME                      ADDRESS                 VIA  PORT   USER")
18710  IF BC = 0 THEN PROCADD("  The phone book is empty. N adds a BBS.", 15)
18720  DO WHILE I < BC
18730   I += 1: PROCADD(FNENTRY$(I), 15)
18740  LOOP
18750  PROCBAR(1)
18760  PROCTIDY: PROCNOINPUT
18770  PROCKEYS("RETURN Call   N New   E Edit   D Delete   ESC Leave")
18780 ENDPROC

18790 REM ##
18800 DEF FNENTRY$(I) = "  " + FNFILL$(PN$(I), 24) + "  " + FNFILL$(PH$(I), 22) + "  " + MID$("telSSH", 1 + 3 * ABS(PK$(I) <> ""), 3) + "  " + FNFILL$(PP$(I), 5) + "  " + PU$(I)
18810 DEF FNFILL$(A$, W) = LEFT$(A$ + STRING$(W, " "), W)

18820 REM ## The bar on its entry, or that entry without it
18830 DEF PROCBAR(X)
18840  IF BC = 0 THEN ENDPROC
18850  IF X THEN PROCROW(3 + BAR, ">" + MID$(FNENTRY$(BAR), 2), 0, 3) ELSE PROCROW(3 + BAR, FNENTRY$(BAR), 15, 0)
18860 ENDPROC

18870 REM ##
18880 DEF PROCBOOKKEY(K)
18890  LOCAL K$
18900  K$ = UPPER$(CHR$(K))
18910  IF K = 27 AND DRAFT THEN MODE = 3: NM = 0: PROCREMARK("Your message is not posted. Leave and lose it?"): PROCTIDY: PROCKEYS("Y Leave   N Stay"): ENDPROC
18915  IF K = 27 THEN DONE = 1: ENDPROC
18920  IF K = KUP AND BAR > 1 THEN PROCBAR(0): BAR -= 1: PROCBAR(1)
18930  IF K = KDOWN AND BAR < BC THEN PROCBAR(0): BAR += 1: PROCBAR(1)
18940  IF K$ = "N" AND BC = BMOST THEN NM = 0: PROCREMARK("The phone book is full."): PROCTIDY: ENDPROC
18950  IF K$ = "N" THEN PROCFORM(BC + 1)
18960  IF BC = 0 THEN ENDPROC
18970  IF K$ = "E" THEN PROCFORM(BAR)
18980  IF K$ = "D" THEN MODE = 2: NM = 0: PROCREMARK("Delete " + PN$(BAR) + "?"): PROCTIDY: PROCKEYS("Y Delete   N Keep")
18990  IF K = 13 THEN CE = BAR: BN$ = PN$(BAR): HOST$ = PH$(BAR): PORT = VAL(PP$(BAR)): HKEY$ = PK$(BAR): PROCCALL
19000 ENDPROC

19001 REM ##
19002 DEF PROCLEAVEKEY(K)
19003  IF K = 89 OR K = 121 THEN DONE = 1: ENDPROC
19004  IF K = 27 OR K = 78 OR K = 110 THEN NM = 0: PROCBOOK
19005 ENDPROC

19010 REM ## The answer to D's question
19020 DEF PROCDELETEKEY(K)
19030  LOCAL I
19040  IF K <> 27 AND INSTR("YNyn", CHR$(K)) = 0 THEN ENDPROC
19050  NM = 0
19060  IF K <> 89 AND K <> 121 THEN PROCBOOK: ENDPROC
19070  I = BAR: BC -= 1
19080  DO WHILE I <= BC
19090   PN$(I) = PN$(I + 1): PH$(I) = PH$(I + 1): PP$(I) = PP$(I + 1): PU$(I) = PU$(I + 1): PK$(I) = PK$(I + 1): I += 1
19100  LOOP
19110  PROCWRITEBOOK
19120  PROCBOOK
19130 ENDPROC

19140 REM ## The form of the entry FE, a new one or one of the book. FQ: its field
19150 REM that is typed, of those in the order of FNFIELD, and FK$ the entry's PK$.
19160 DEF PROCFORM(I)
19170  MODE = 1: FE = I: FQ = 1: NM = 0
19180  FV$(1) = "": FV$(2) = "": FV$(3) = "2222": FV$(4) = "": FV$(5) = "Y": FK$ = "SSH"
19190  IF I <= BC THEN FV$(1) = PN$(I): FV$(2) = PH$(I): FV$(3) = PP$(I): FV$(4) = PU$(I): FK$ = PK$(I): FV$(5) = MID$("NY", 1 + ABS(FK$ <> ""), 1)
19200  PROCFIELDS
19210  PROCKEYS("RETURN Next   UP Back   ESC Drop")
19220 ENDPROC

19230 REM ##
19235 DEF FNFIELD(Q) = VAL(MID$("12534", Q, 1))
19240 DEF PROCFIELDS
19250  LOCAL I, J
19260  FRESH = 1
19270  IF FE > BC THEN PROCTOP(" A new BBS") ELSE PROCTOP(" Change " + PN$(FE))
19280  FOR I = 1 TO 5
19290   J = FNFIELD(I): PROCADD("  " + FNFILL$(FL$(J), 16) + FV$(J), 15 - 8 * ABS(I = FQ))
19300  NEXT I
19310  PROCADD("", 15): PROCADD("  With no user name, the BBS asks for it, and the first login puts it here.", 15)
19315  IF LEN(FK$) > 3 THEN PROCADD("", 15): PROCADD("  Its key: " + FK$, 15): PROCADD("  SSH set to N, and then to Y again, forgets it.", 15)
19320  PROCTIDY
19330  HIDE = 0: J = FNFIELD(FQ): PROCTYPE(FL$(J), FV$(J), FM(J))
19340 ENDPROC

19350 REM ##
19360 DEF PROCFORMKEY(K)
19370  LOCAL A$, J
19380  IF K = 27 THEN NM = 0: PROCBOOK: ENDPROC
19390  IF K <> 13 AND K <> KUP AND K <> KDOWN THEN PROCEDIT(K): ENDPROC
19400  NM = 0: J = FNFIELD(FQ): FV$(J) = TRIM$(IN$)
19410  IF J > 3 THEN FV$(J) = UPPER$(FV$(J))
19420  IF K = KUP THEN FQ = MAX(FQ - 1, 1): PROCFIELDS: ENDPROC
19430  A$ = FNWRONG$(J, FV$(J))
19440  IF A$ <> "" THEN PROCREMARK(A$): PROCFIELDS: ENDPROC
19445  IF J = 5 THEN PROCVIA
19450  IF FQ < 5 THEN FQ += 1: PROCFIELDS: ENDPROC
19460  IF K = KDOWN THEN PROCFIELDS: ENDPROC
19470  BC = MAX(BC, FE): BAR = FE
19480  PN$(FE) = FV$(1): PH$(FE) = FV$(2): PP$(FE) = FV$(3): PU$(FE) = FV$(4): PK$(FE) = FK$
19490  PROCWRITEBOOK
19500  PROCBOOK
19510 ENDPROC

19520 REM ## The answer to SSH, FV$(5), changes the port too, if it is the other's
19530 DEF PROCVIA
19540  IF FV$(5) = "N" THEN FK$ = "": IF FV$(3) = "2222" THEN FV$(3) = "2323"
19550  IF FV$(5) = "Y" AND FK$ = "" THEN FK$ = "SSH": IF FV$(3) = "2323" THEN FV$(3) = "2222"
19560 ENDPROC

20000 REM ### The network, on channel 1. HI: the BBS has answered @CLIENT, or -1
20010 REM once that is sent. RS$: a line that has begun, and SKIP: it is too long.
20020 REM CE: the entry of the phone book, or 0, and NAMED: its user name was sent.
20022 REM HKEY$: "" for telnet, or what the key has to be, or SSH when it is not known.
20024 REM KOK: 1 when it is right, before which nothing is read or sent. ASKING: 1 while
20026 REM the user is asked about the key NK$.
20030 DEF PROCCALL
20040  US$ = "": CF = 0: FT$ = "": MC = 0: NW = 0: ST = 1: KQ$ = "": NAMED = 0
20050  HI = 0: RS$ = "": SKIP = 0: TN% = 0: UL% = 0
20060  PROCTITLE: PROCNOINPUT
20070  FRESH = 1: PROCTOP(""): VW = 0: WANT = 0: BR = 0
20080  NM = 0: PROCREMARK("Calling " + HOST$ + "..."): PROCTIDY: NM = 0
20090  PROCKEYS("ESC End the call")
20100  LIVE = 1: QUIT = 0: BUSY = 1: BT = 0: FRESH = 1: FAIL = 0
20102  KOK = HKEY$ = ""
20104  IF HKEY$ <> "" AND NOSSH THEN PROCOVER("SSH needs NiceMon's file SSH.BIN in the folder NICE of the card, on this board."): ENDPROC
20106  REM The login of SSH is @, which is no name, so the BBS asks, once the key is right
20110  IF KOK THEN TCP OPEN#1, HOST$, PORT, RSIZE, 512 ELSE TCP OPEN#1, "@@" + HOST$, PORT, RSIZE, 512, SSH
20120  IF FAIL THEN PROCOVER(E$)
20130 ENDPROC

20200 REM ## The end of a call, for the reason A$, below the BBS's last remarks.
20205 REM Keys typed before it was seen are dropped, or a second ESC would leave.
20210 DEF PROCOVER(A$)
20215  LOCAL K$
20220  PROCHANGUP
20230  LIVE = 0: BUSY = 0: KQ$ = "": ASKING = 0
20235  LATE$ = ""
20237  DO
20238   GET K$
20239  LOOP UNTIL K$ = ""
20240  PROCREMARK(A$): PROCKEPT: PROCBOOK
20250 ENDPROC

20300 REM ## Closes the channel, for the next call, or resets it after a second
20310 DEF PROCHANGUP
20320  LOCAL T
20330  TCP CLOSE#1
20340  T = TI
20350  DO UNTIL TCPSTATE(1) <= 0 OR TI - T > 1000000: LOOP
20360  TCP CLOSE#1, 1
20370 ENDPROC

20400 REM ## What came, and the end of the call. The state is taken first, so that
20410 REM no byte that comes after the last read is lost.
20420 DEF PROCNET
20430  LOCAL A$, S
20435  FAIL = 0
20440  S = TCPSTATE(1)
20442  REM A failure of SSH is an error, and 6 its handshake
20444  IF S = 6 AND FAIL = 0 THEN ENDPROC
20446  IF KOK = 0 AND FAIL = 0 AND (S = 2 OR S = 3) THEN PROCCHECK(S): ENDPROC
20450  IF KOK AND FAIL = 0 THEN A$ = TCP$(1)
20460  IF A$ <> "" THEN PROCTAKE(A$): ENDPROC
20465  IF FAIL THEN PROCOVER(E$ + "."): ENDPROC
20470  IF S = 1 OR S = 2 THEN ENDPROC
20480  A$ = "The BBS ended the call."
20490  IF S = -53 THEN A$ = "No BBS answers at " + HOST$ + ", port " + STR$(PORT) + "."
20495  REM TCP SEND resets one that takes nothing for 10 s, which leaves state 0
20497  IF S = 0 THEN A$ = "The connection is lost."
20500  IF S = -54 THEN A$ = "The connection was reset."
20510  IF S = -55 THEN A$ = "No answer from " + HOST$ + "."
20520  PROCOVER(A$)
20530 ENDPROC

20540 REM ## The key of the BBS, when the connection of SSH is up, in state S
20542 DEF PROCCHECK(S)
20544  IF ASKING AND S = 2 THEN ENDPROC
20546  IF ASKING THEN PROCOVER("The BBS ended the call."): ENDPROC
20548  NK$ = TCPKEY$(1)
20550  IF NK$ = HKEY$ THEN KOK = 1: ENDPROC
20552  IF HKEY$ <> "SSH" THEN PROCANOTHER: ENDPROC
20554  NM = 0: PROCREMARK("This is the first call with SSH to this BBS. Its key is")
20556  PROCREMARK(NK$)
20558  PROCREMARK("Ask its sysop if that is right, as it could be another computer.")
20560  FRESH = 0: PROCTIDY: FRESH = 1
20562  PROCKEYS("Y It is right, keep it   N End the call")
20563  REM A key typed before the question was seen is no answer
20564  ASKING = 1: BUSY = 0: KQ$ = ""
20566 ENDPROC

20568 REM ##
20570 DEF PROCANOTHER
20572  NM = 0: PROCREMARK("The key is " + NK$)
20574  PROCREMARK("and not the phone book's. It may be another computer, so nothing was sent.")
20576  PROCOVER("If the BBS has a new key, set SSH to N and then to Y again, with E.")
20578 ENDPROC

20580 REM ## The answer to PROCCHECK's question
20582 DEF PROCTRUST(K)
20584  IF K = 27 OR K = 78 OR K = 110 THEN NM = 0: PROCOVER("The call is ended."): ENDPROC
20586  IF K <> 89 AND K <> 121 THEN ENDPROC
20588  ASKING = 0: KOK = 1: BUSY = 1: HKEY$ = NK$: NM = 0
20590  IF CE > 0 THEN PK$(CE) = NK$: IF RO$ = "" THEN PROCWRITEBOOK
20592  PROCTIDY: PROCKEYS("ESC End the call")
20594 ENDPROC

20600 REM ## Cuts what came into lines. No line of the BBS has over 200 characters.
20610 DEF PROCTAKE(A$)
20620  LOCAL B$, N, P, Q
20630  N = FNTEXT(POINTER(A$), LEN(A$))
20640  A$ = LEFT$(A$, N): P = 1
20650  DO WHILE P <= N AND LIVE
20660   Q = INSTR(A$, LF$, P)
20670   IF Q = 0 THEN B$ = MID$(A$, P) ELSE B$ = MID$(A$, P, Q - P)
20680   IF LEN(RS$) + LEN(B$) > 200 THEN SKIP = 1: RS$ = ""
20690   IF SKIP = 0 THEN RS$ += B$
20700   IF Q = 0 THEN EXIT
20710   B$ = RS$: RS$ = "": P = Q + 1
20720   IF SKIP = 0 AND B$ <> "" THEN PROCLINE(B$)
20730   SKIP = 0
20740  LOOP
20750  IF HI < 1 AND INSTR(RS$, "Your name:") > 0 THEN PROCHELLO
20760 ENDPROC

20800 REM ## A BBS before V0.7 takes the @CLIENT 1 for a name, and asks once more.
20810 DEF PROCHELLO
20820  RS$ = ""
20830  IF HI = -1 THEN NM = 0: PROCOVER("This BBS is too old for the client, which needs V0.7."): ENDPROC
20840  HI = -1: PROCPUT("@CLIENT 1")
20850 ENDPROC

20900 REM ## A whole line: a record, or a remark for the user
20910 DEF PROCLINE(A$)
20920  IF HI = 1 AND LEFT$(A$, 1) = "@" THEN PROCRECORD(A$): ENDPROC
20930  IF LEFT$(A$, 7) <> "@HELLO|" THEN PROCREMARK(A$): ENDPROC
20940  HI = 1: NM = 0
20950  IF MID$(A$, 8, 2) <> "1|" THEN PROCOVER("This BBS needs another version of the client.")
20960 ENDPROC

21000 REM ## In the string of XN% characters at XP%, one a word, leaves those of the
21010 REM text, in ISO 8859-1, and gives their count. UL% is the first byte of a
21020 REM letter in UTF-8, and TN% the place in an option of telnet, both of which
21030 REM may go on in the next string. Of the control characters only LF stays.
21040 REM It is compiled, and makes no string, which could move this one.
21050 DEF FNTEXT(XP%, XN%)
21060  XQ% = XP%
21070  FOR XI% = XP% TO XP% + XN% - 1
21080   XC% = PEEK(XI%): XK% = 0
21090   IF TN% > 0 THEN
21100    IF TN% = 1 AND XC% >= 251 AND XC% < 255 THEN TN% = 2 ELSE TN% = 0
21110   ELSE
21120    IF XC% >= 32 AND XC% < 127 OR XC% = 10 THEN XK% = XC%
21130    IF UL% > 0 AND XC% >= 128 AND XC% < 192 THEN XK% = XC% + 64 * (UL% - 194)
21140    IF XK% > 127 AND XK% < 160 THEN XK% = 0
21150    UL% = 0
21160    IF XC% = 194 OR XC% = 195 THEN UL% = XC%
21170    IF XC% = 255 THEN TN% = 1
21180   ENDIF
21190   IF XK% > 0 THEN POKE XQ%, XK%: XQ% += 1
21200  NEXT XI%
21210 = XQ% - XP%

21300 REM ## Sends A$ as a line, and waits for its answer
21310 DEF PROCASK(A$)
21320  PROCPUT(A$)
21330  BUSY = 1: BT = TI: FRESH = 1: NM = 0: WANT = 0
21340  PROCNOINPUT
21350 ENDPROC

21400 REM ## Sends A$ as a line, in UTF-8
21410 DEF PROCPUT(A$)
21420  LOCAL B$, C, I
21430  DO WHILE I < LEN(A$)
21440   I += 1: C = ASC(MID$(A$, I, 1))
21450   IF C < 128 THEN B$ += CHR$(C) ELSE B$ += CHR$(192 + C DIV 64) + CHR$(128 + C MOD 64)
21460  LOOP
21470  TCP SEND#1, B$ + NL$
21480 ENDPROC

22000 REM ### The error handler. A failure of the card or the network has a DS$, and
22010 REM who asked for it tells the user. Row 1 shows an error of the program.
22020 FAIL = 1
22030 IF ER = 4 OR ER = 5 OR ER = 112 OR ER = 113 THEN E$ = DS$: RESUME NEXT
22040 E$ = ERR$(ER) + " in " + STR$(EL)
22045 PROCROW(1, " " + E$, 10, 0)
22050 RESUME NEXT

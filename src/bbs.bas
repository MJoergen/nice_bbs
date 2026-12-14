10000 REM nice_bbs, a bulletin board system for the NICE platform (PLAN.md).
10010 REM It needs NiceMon V3.3.1 or later. RUN "BBS/BBS" starts it, and Q on
10020 REM the keyboard stops it.

10100 REM ## The settings. A line typed after a LOAD changes one for the run.
10110 VER$ = "V0.4"
10120 PORT = 2323
10130 REM The microseconds that a closing channel gets before it is reset
10140 TCLOSE = 5000000
10150 REM The callers at once, 1 to 3, each on a channel of its own, by which
10160 REM the arrays of the sessions are indexed
10170 NCH = 3
10180 REM The characters of a line of input, whose rest is dropped
10190 LMAX = 78
10200 NL$ = CHR$(13) + CHR$(10)
10210 REM The sysop's screen: 1 shows it, and 0 prints the log instead
10220 SCRN = 1
10230 REM The messages that the screen has rows for
10240 MROWS = 6
10250 REM The wall's file, the highest number of a message in a forum, and the
10260 REM most lines of a body. The forums' list, the most of them, 8 at most, and
10270 REM what their files start with: forum 2 is in F02.MSG, and forum 1 is the
10280 REM wall. The users' file, the most users, and the log file, or "" for none.
10290 USER$ = "USERS.TXT": UMAX = 100
10300 WALL$ = "WALL.MSG": NMAX = 1000: BMAX = 20: FORUM$ = "FORUMS.TXT": FMAX = 8: FPRE$ = "F"
10310 LOGF$ = "BBS.LOG"
10320 REM The iterations of a password's hash, the microseconds after a wrong
10330 REM one, the characters of a name, and the messages that L lists
10340 ITER = 300: PWAIT = 3000000: AMAX = 16: LISTN = 20
10350 REM The minutes without input after which a caller is logged off
10360 IDLE = 5

10400 REM ## UP: 1 while the channel has a caller. AD$: the caller's address.
10410 REM TC: when the close began. TL: when the last input came.
10420 REM SI$: when the caller came, or gave a name. LA$: the last command.
10430 REM TE: when the session ended, whose queue is still sent.
10440 REM NF: the channel that tells a caller that the board is full
10450 NF = NCH + 1
10460 DIM UP(NCH), AD$(NF), TC(NF), TL(NCH)
10470 DIM SI$(NCH), LA$(NCH)
10480 DIM TE(NCH)

10500 REM ## The input. IB$: bytes not looked at yet. LN$: the line so far.
10510 REM CR: 1 after a CR. TN: the state of the telnet filter. UL, UB: the
10520 REM bytes of a letter in UTF-8 still to come, and what its last one adds.
10530 DIM IB$(NCH), LN$(NCH), CR(NCH), TN(NCH), UL(NCH), UB(NCH)

10600 REM ## The output: row N of OQ$ is the queue, sent up to OH, filled up to OT.
10610 REM It holds one visit's: a page, telnet's answers, and the last words.
10620 OMAX = LISTN + BMAX + 10
10630 DIM OQ$(NCH, OMAX), OH(NCH), OT(NCH)

10700 REM ## The hash, at PROCHASH. KN: the iterations that row N still needs, and KT%
10710 REM what they give. The compiled function has the names that start with X.
10720 DIM SK%(63), SI%(7), SW%(63), SH%(7)
10730 DIM KN(NCH), KI%(NCH, 7), KO%(NCH, 7), KU%(NCH, 7), KT%(NCH, 7)

10800 REM ## The forums, with the state of each in the arrays from MP% on, as at
10810 REM PROCSCAN. FT$: their names, "" for none, and FCNT: how many have one. FM:
10820 REM the one that the store uses, which is CF of a caller, or SF of the sysop.
10830 REM MP%: the offset of each message plus 1, or 0, negative for a deleted one.
10840 DIM FT$(FMAX), MP%(FMAX, NMAX), MTOP(FMAX), MCNT(FMAX), MDEL(FMAX), WOK(FMAX), TORN(FMAX): FM = 1: FCNT = 1
10850 REM BN, BD$: the lines of a body, which channel N writes or reads, and in
10860 REM row 0 the sysop. HF$: the fields of a record.
10870 DIM BN(NCH), BD$(NCH, BMAX), HF$(5)

10900 REM ## The users: the name, the date of the registration, U or L for a locked
10910 REM one, the hash's iterations, salt, and hash, and the wrong passwords. The
10920 REM salt and hash are words, as a string takes a word for each character.
10930 DIM UN$(UMAX), UD$(UMAX), UF$(UMAX), UI(UMAX), US%(UMAX, 3), UH%(UMAX, 7), WR(UMAX): UCNT = 0

11000 REM ## The sessions. ST: what a line is, 1 the name, 2 a command, 3 a subject,
11010 REM 4 a line of a body, 0 nothing, as the session is over, and at a login 5
11020 REM to 9, at PROCYESNO. NA$: the name. UR: the user's number after the login.
11030 DIM ST(NCH), NA$(NCH), SU$(NCH), UR(NCH), PW$(NCH), SL$(NCH), TR(NCH), HJ(NCH), HW(NCH), CF(NCH)

11100 REM ## The log's latest lines: line K is in LG$(K MOD LGN). LT: the lines so
11110 REM far, LW: those in the file. WT: the wait from TW, the last write.
11120 LGN = 100: DIM LG$(LGN): LT = 0: LW = 0: WT = 1000000: TW = 0: LERR = 0: QUIET = 0
11130 REM More than EMAX errors in ETIME microseconds start the server again.
11140 REM EC: the errors since ET
11150 EMAX = 50: ETIME = 10000000: EC = 0: ET = 0

11200 REM ## The sysop's screen, whose state is at PROCKEY
11210 TODAY = 0: VW = 0: KM$ = "": KD$ = "": KT$ = "": KQ$ = "": KE = 0: PG = 0: PB = 0: VB = 0: CK$ = "": TS = 0: DONE = 0: UG = 0: PU = 0
11220 REM What has to be drawn again: the sessions, messages, log, bottom row
11230 RS = 1: RM = 1: RL = 1: RB = 1

11300 REM ## The start
11310 IF SCRN THEN CLS
11320 PRINT "NICE BBS "; VER$
11330 IF PEEK(0xFFFFFFB0) = 0 THEN DHCP
11340 IF PEEK(0xFFFFFFB0) = 0 THEN PRINT "The BBS needs an IP address": END
11350 TRAP 34000
11360 PROCSTARTHASH: PROCSTARTLOG: PROCFORUMS: PROCUSERS
11370 IF SCRN THEN PROCFRAME: GOTO 11420
11380 IF WOK(FM) THEN PRINT "Messages: "; MCNT(FM) ELSE PRINT "The messages cannot be read"
11390 PRINT "Port "; PORT; ", Q stops the server"

11400 REM ## The main loop: a key of the sysop, and a visit to every channel.
11410 REM BASIC looks for CTRL-C now and then only, so GET mostly takes it
11420 DO
11430  GET K$
11440  IF K$ <> "" THEN FM = SF: PROCKEY(K$)
11450  IF DONE THEN EXIT
11460  FOR N = 1 TO NCH: PROCCHAN(N): NEXT N
11470  PROCFULL
11480  IF SCRN THEN FM = SF: PROCDRAW
11490  IF PU > 0 THEN PROCRESET
11500  PROCSAVELOG(WT)
11510 LOOP
11520 TCP CLOSE
11530 PROCLOG(0, "stopped the server")
11540 PROCSAVELOG(0)
11550 IF SCRN THEN CLS: CURSOR ON
11560 PRINT "The server is stopped"
11570 END

12000 REM ### The sysop's list of users, when VW is 3, in the rows of the messages.
12010 REM UG: the users before the first row. PU: the user who gets a new
12020 REM password while its hash is made, PN$: that password, PS$: its salt.
12030 DEF PROCUSERKEY(K$)
12040  ON INSTR("NPQTKC", K$) GOTO 12060, 12080, 12100, 12110, 12110, 12110
12050 ENDPROC
12060 IF UG + MROWS < UCNT THEN UG = UG + MROWS: RS = 1
12070 ENDPROC
12080 UG = MAX(0, UG - MROWS): RS = 1
12090 ENDPROC
12100 PROCQUERYSTOP: ENDPROC
12110 KM$ = K$: KD$ = "": ENDPROC

12200 REM ##
12210 DEF PROCUSERROWS
12220  LOCAL K, S, S$
12230  DO WHILE K < UCNT
12240   K = K + 1
12250   IF UF$(K) = "L" THEN S = S + 1
12260  LOOP
12270  PROCROW(MR, FNPAD$(" USERS", 57) + STR$(UCNT) + " of " + STR$(UMAX) + ", locked " + STR$(S))
12280  FOR K = 1 TO MROWS
12290   S$ = ""
12300   IF UOK AND UG + K <= UCNT THEN S$ = FNUSERROW$(UG + K)
12310   IF UOK = 0 AND K = 1 THEN S$ = " The users cannot be read"
12320   PROCROW(MR + 2 + K, S$)
12330  NEXT K
12340 ENDPROC

12400 REM ##
12410 DEF FNUSERROW$(K)
12420  LOCAL A$, I
12430  FOR I = 1 TO NCH
12440   IF UP(I) AND ST(I) > 0 AND UR(I) = K THEN A$ = "on"
12450  NEXT I
12460  IF UF$(K) = "L" THEN A$ = "locked"
12470 = " " + STR$(K, 4) + "  " + FNPAD$(UN$(K), 17) + FNPAD$(LEFT$(UD$(K), 16), 18) + FNPAD$(A$, 9) + STR$(WR(K), 5)

12500 REM ## Whether there is no user K, after PROCUREADY, with the answer that tells
12510 REM so. An error in a function would go on behind the call, so it reads nothing.
12520 DEF FNNOUSER(K)
12530  IF FAIL THEN PROCUSERSFAIL: = 1
12540  IF K < 1 OR K > UCNT THEN KT$ = "There is no user " + STR$(K) + ".": = 1
12550 = 0

12600 REM ##
12610 DEF PROCUSERSFAIL
12620  KT$ = "The card failed. The users cannot be read or changed now.": RB = 1
12630 ENDPROC

12700 REM ## Locks user K, whose call ends, or unlocks them
12710 DEF PROCLOCK(K)
12720  LOCAL A$, I
12730  PROCUREADY
12740  IF FNNOUSER(K) THEN ENDPROC
12750  IF UF$(K) = "L" THEN A$ = "U" ELSE A$ = "L"
12760  PROCPUTUSER(UN$(K), UD$(K), A$, UI(K), FNUSALT$(K), FNUHASH$(K))
12770  IF FAIL THEN PROCUSERSFAIL: ENDPROC
12780  IF A$ = "L" THEN A$ = "locked" ELSE A$ = "unlocked"
12790  KT$ = UN$(K) + " is " + A$ + ".": RS = 1
12800  PROCLOG(0, A$ + " " + UN$(K))
12810  IF A$ = "unlocked" THEN ENDPROC
12820  FOR I = 1 TO NCH
12830   IF UP(I) AND ST(I) > 0 AND UR(I) = K THEN PROCSEND(I, NL$ + "The sysop has locked your account. Goodbye." + NL$): PROCEND(I)
12840  NEXT I
12850 ENDPROC

12900 REM ##
12910 DEF PROCQUERYRESET(K)
12920  PROCUREADY
12930  IF FNNOUSER(K) THEN ENDPROC
12940  KM$ = "Z": KM = K: KQ$ = "Give " + UN$(K) + " a new password"
12950 ENDPROC

13000 REM ## The keys wait until it is made, as the next one hides the password
13010 DEF PROCSTARTRESET(K)
13020  PU = K: PN$ = FNPASSWORD$: PS$ = FNSALT$
13030  KT$ = "A new password for " + UN$(K) + " is made ..."
13040  PROCHASH(0, PN$, PS$, ITER)
13050 ENDPROC

13100 REM ##
13110 DEF PROCRESET
13120  LOCAL K
13130  PROCSLICE(0)
13140  IF KN(0) > 0 THEN ENDPROC
13150  K = PU: PU = 0
13160  PROCPUTUSER(UN$(K), UD$(K), UF$(K), ITER, PS$, FNDIGEST$(0))
13170  IF FAIL THEN PN$ = "": PROCUSERSFAIL: ENDPROC
13180  KT$ = "The new password of " + UN$(K) + " is " + PN$ + " until the next key."
13190  PN$ = "": RB = 1
13200  PROCLOG(0, "gave " + UN$(K) + " a new password")
13210 ENDPROC

13300 REM ## The sysop's list of forums, when VW is 4
13310 DEF PROCFORUMKEY(K$)
13320  IF K$ = "Q" THEN PROCQUERYSTOP
13330  IF K$ = "S" OR K$ = "T" THEN KM$ = K$: KD$ = ""
13340 ENDPROC

13400 REM ##
13410 DEF PROCFORUMROWS
13420  LOCAL S$
13430  PROCROW(MR, FNPAD$(" FORUMS", 57) + STR$(FCNT) + " of " + STR$(FMAX))
13440  FOR FM = 1 TO FMAX
13450   IF WOK(FM) THEN S$ = STR$(MCNT(FM), 8) + STR$(MDEL(FM), 9) ELSE S$ = "       ?        ?"
13460   S$ = " " + STR$(FM, 4) + "  " + FNPAD$(FT$(FM), 32) + S$ + "  " + FNWALL$
13470   IF FT$(FM) = "" THEN S$ = " " + STR$(FM, 4)
13480   PROCROW(MR + 2 + FM, S$)
13490  NEXT FM
13500  FM = SF
13510 ENDPROC

13600 REM ## Shows the messages of forum F
13610 DEF PROCSHOWFORUM(F)
13620  LOCAL A$
13630  IF F > 0 AND F <= FMAX THEN A$ = FT$(F)
13640  IF A$ = "" THEN KT$ = "There is no forum " + STR$(F) + ".": ENDPROC
13650  SF = F: FM = F: PG = 0: VW = 0
13660  PROCFRAME
13670 ENDPROC

14000 REM ### The sysop's keys and screen. VW: what the rows from MR on show, 0 the
14010 REM messages of forum SF and the log, 1 a message, 2 the log alone, 3 the
14020 REM users and the log, 4 the forums and the log. KM$: the command whose
14030 REM number KD$ gathers, or the question, Y to delete message KM, Z for a new
14040 REM password of user KM, and X to stop.
14050 REM KT$: an answer. The main loop draws what a key changed.
14060 DEF PROCKEY(K$)
14070  LOCAL C
14080  IF K$ = CHR$(3) THEN DONE = 1: ENDPROC
14090  IF PU > 0 THEN ENDPROC
14100  K$ = UPPER$(K$): C = ASC(K$)
14110  IF SCRN = 0 THEN DONE = K$ = "Q": ENDPROC
14120  IF FNINESC(C) THEN ENDPROC
14130  KT$ = "": RB = 1
14140  IF VW = 1 THEN PROCMORE: ENDPROC
14150  IF KM$ <> "" THEN PROCGATHER(K$, C): ENDPROC
14160  IF INSTR("LUF", K$) > 0 THEN PROCSWITCH(INSTR("LUF", K$) + 1): ENDPROC
14170  IF VW = 3 THEN PROCUSERKEY(K$): ENDPROC
14180  IF VW = 4 THEN PROCFORUMKEY(K$): ENDPROC
14190  ON INSTR("NPQDRT", K$) GOTO 14210, 14220, 14230, 14240, 14240, 14240
14200 ENDPROC
14210 PROCOLDER: ENDPROC
14220 PROCNEWER: ENDPROC
14230 PROCQUERYSTOP: ENDPROC
14240 KM$ = K$: KD$ = ""
14250 ENDPROC

14300 REM ## Shows V in place of the messages, or them again
14310 DEF PROCSWITCH(V)
14320  IF VW = V THEN VW = 0 ELSE VW = V
14330 UG = 0: PROCFRAME: ENDPROC

14400 REM ## Whether the key is the rest of ESC [ A and so on, a cursor key
14410 DEF FNINESC(C)
14420  IF KE = 2 THEN
14430   IF C >= 64 THEN KE = 0
14440  = 1
14450 ENDIF
14460 IF KE = 1 AND C = 91 THEN KE = 2: = 1
14470 IF C = 27 THEN KE = 1 ELSE KE = 0
14480 = 0

14500 REM ## A key of a number or of the answer to a question
14510 DEF PROCGATHER(K$, C)
14520  LOCAL A$
14530  IF C = 27 THEN KM$ = "": ENDPROC
14540  IF INSTR("XYZ", KM$) > 0 THEN
14550   IF K$ = "N" THEN KM$ = ""
14560   IF K$ <> "Y" THEN ENDPROC
14570   A$ = KM$: KM$ = ""
14580   IF A$ = "X" THEN DONE = 1
14590   IF A$ = "Y" THEN PROCREMOVE(KM)
14600   IF A$ = "Z" THEN PROCSTARTRESET(KM)
14610  ENDPROC
14620 ENDIF
14630 IF C >= 48 AND C <= 57 AND LEN(KD$) < 5 THEN KD$ = KD$ + K$
14640 IF (C = 8 OR C = 127) AND KD$ <> "" THEN KD$ = LEFT$(KD$, LEN(KD$) - 1)
14650 IF C <> 13 AND C <> 10 THEN ENDPROC
14660 A$ = KM$: KM$ = ""
14670 IF KD$ = "" THEN ENDPROC
14680 ON INSTR("DRTKCS", A$) GOTO 14690, 14700, 14710, 14720, 14730, 14740
14690 PROCQUERYDELETE(VAL(KD$)): ENDPROC
14700 PROCVIEW(VAL(KD$)): ENDPROC
14710 PROCTHROW(VAL(KD$)): ENDPROC
14720 PROCLOCK(VAL(KD$)): ENDPROC
14730 PROCQUERYRESET(VAL(KD$)): ENDPROC
14740 PROCSHOWFORUM(VAL(KD$))
14750 ENDPROC

14800 REM ##
14810 DEF PROCQUERYSTOP
14820  LOCAL I, K
14830  FOR I = 1 TO NCH: K = K + UP(I): NEXT I
14840  IF K = 0 THEN DONE = 1 ELSE KM$ = "X": KQ$ = "Callers are on: " + STR$(K) + ". Stop the server"
14850 ENDPROC

14900 REM ##
14910 DEF PROCQUERYDELETE(M)
14920  PROCHEAD(M)
14930  IF FNNONE(M) THEN ENDPROC
14940  IF HD THEN KT$ = "Message " + STR$(M) + " is deleted already.": ENDPROC
14950  KM$ = "Y": KM = M
14960  KQ$ = ", by " + HA$
14970  KQ$ = "Delete message " + STR$(M) + ", " + CHR$(34) + LEFT$(HS$, 47 - LEN(KQ$)) + CHR$(34) + KQ$
14980 ENDPROC

15000 REM ##
15010 DEF PROCREMOVE(M)
15020  PROCDELETE(M)
15030  IF FNNONE(M) THEN ENDPROC
15040  PROCLOG(0, "deleted message " + FNNUMBER$(M))
15050 ENDPROC

15100 REM ## Whether the store gave no message M, with the answer that tells so
15110 DEF FNNONE(M)
15120  IF FAIL THEN KT$ = "The card failed. The messages cannot be read or changed now.": = 1
15130  IF HNO = 0 THEN KT$ = "There is no message " + STR$(M) + ".": = 1
15140 = 0

15200 REM ##
15210 DEF PROCTHROW(N)
15220  IF N < 1 OR N > NCH THEN KT$ = "There is no channel " + STR$(N) + ".": ENDPROC
15230  IF UP(N) = 0 THEN KT$ = "There is no caller on channel " + STR$(N) + ".": ENDPROC
15240  IF ST(N) = 0 THEN KT$ = "The caller on channel " + STR$(N) + " is leaving already.": ENDPROC
15250  PROCTHROWOUT(N)
15260 ENDPROC

15300 REM ## The messages' rows start at message PG, or at the latest when PG is 0,
15310 REM and end at PB
15320 DEF PROCOLDER
15330  LOCAL M
15340  M = FNBELOW(PB - 1)
15350  IF VW = 0 AND M > 0 THEN PG = M: RM = 1
15360 ENDPROC

15400 REM ##
15410 DEF PROCNEWER
15420  LOCAL K
15430  IF VW <> 0 OR PG = 0 THEN ENDPROC
15440  RM = 1
15450  DO WHILE K < MROWS AND PG < MTOP(FM)
15460   PG = PG + 1
15470   IF MP%(FM, PG) <> 0 THEN K = K + 1
15480  LOOP
15490  IF PG >= MTOP(FM) THEN PG = 0
15500 ENDPROC

15600 REM ## The highest message up to M, also a deleted one, or 0
15610 DEF FNBELOW(M)
15620  DO WHILE M > 0
15630   IF MP%(FM, M) <> 0 THEN = M
15640   M = M - 1
15650  LOOP
15660 = 0

15700 REM ## A message, in pages if it has more lines than the rows. V1$ and V2$
15710 REM keep its header, as the callers read others.
15720 DEF PROCVIEW(M)
15730  PROCFETCH(0, M)
15740  IF FNNONE(M) THEN ENDPROC
15750  V1$ = " MESSAGE " + STR$(M) + ", by " + HA$ + ", " + LEFT$(HT$, 16)
15760  V2$ = " Subject: " + HS$
15770  VW = 1: VB = 0
15780  PROCPAGE
15790 ENDPROC

15800 REM ##
15810 DEF PROCPAGE
15820  LOCAL R
15830  PROCROW(MR, V1$): PROCROW(MR + 1, LEFT$(V2$, 79))
15840  FOR R = MR + 2 TO 28
15850   VB = VB + 1
15860   IF VB <= BN(0) THEN PROCROW(R, " " + BD$(0, VB)) ELSE PROCROW(R, "")
15870  NEXT R
15880 ENDPROC

15900 REM ##
15910 DEF PROCMORE
15920  IF VB < BN(0) THEN PROCPAGE ELSE VW = 0: PROCFRAME
15930 ENDPROC

16000 REM ## The whole screen. GR: the row of the log's title.
16010 DEF PROCFRAME
16020  LOCAL R
16030  CURSOR OFF
16040  MR = 6 + NCH: GR = MR
16050  IF VW <> 2 THEN GR = MR + FNROWS + 4
16060  PROCROW(0, FNPAD$(" NICE BBS " + VER$, 26) + FNIP$ + " port " + STR$(PORT))
16070  PROCROW(1, "")
16080  PROCROW(3, " CH STATE      NAME             ADDRESS          SINCE     IDLE   LAST")
16090  PROCRULE(4): PROCROW(5 + NCH, "")
16100  IF VW <> 2 THEN
16110   IF VW = 0 THEN PROCROW(MR + 1, "   NO  DATE             AUTHOR           LINES  SUBJECT")
16120   IF VW = 3 THEN PROCROW(MR + 1, "   NO  NAME             REGISTERED        STATE    WRONG")
16130   IF VW = 4 THEN PROCROW(MR + 1, "   NO  NAME                            MESSAGES  DELETED  FILE")
16140   PROCRULE(MR + 2): PROCROW(GR - 1, "")
16150  ENDIF
16160  PROCROW(GR, " LOG"): PROCRULE(GR + 1)
16170  PROCRULE(29)
16180  IF VW = 0 OR VW = 2 THEN PROCROW(30, " D Delete  R Read  T Throw out  N/P Page  F Forums  U Users  L Log  Q Quit")
16190  IF VW = 3 THEN PROCROW(30, " K Lock/unlock  C Password  T Throw out  N/P Page  U Messages  L Log  Q Quit")
16200  IF VW = 4 THEN PROCROW(30, " S Show  T Throw out  F Messages  U Users  L Log  Q Quit")
16210  CK$ = "": TS = 0: RS = 1: RM = 1: RL = 1: RB = 1
16220 ENDPROC

16300 REM ##
16310 DEF FNROWS
16320  IF VW = 4 THEN = FMAX
16330 = MROWS

16400 REM ##
16410 DEF PROCRULE(R): CHAR 0, R, STRING$(80, "-"): ENDPROC
16420 DEF PROCROW(R, A$): CHAR 0, R, FNPAD$(A$, 80): ENDPROC

16500 REM ## Draws what changed. The clock is looked at 5 times a second.
16510 DEF PROCDRAW
16520  IF TI - TS > 200000 THEN PROCTICK
16530  IF RS THEN PROCSESSIONS
16540  IF RS AND VW = 4 THEN PROCFORUMROWS
16550  IF RS AND VW = 3 THEN PROCUSERROWS
16560  RS = 0
16570  IF RM AND VW = 0 THEN RM = 0: PROCMESSAGES
16580  IF RL AND VW <> 1 THEN RL = 0: PROCLOGROWS
16590  IF RB THEN RB = 0: PROCBOTTOM
16600 ENDPROC

16700 REM ##
16710 DEF PROCTICK
16720  LOCAL A$
16730  TS = TI: A$ = TIME$
16740  IF A$ = CK$ THEN ENDPROC
16750  IF LEFT$(A$, 10) <> LEFT$(CK$, 10) AND CK$ <> "" THEN TODAY = 0
16760  CK$ = A$: RS = 1
16770  CHAR 60, 0, A$
16780 ENDPROC

16800 REM ##
16810 DEF PROCSESSIONS
16820  LOCAL I, K, S$
16830  FOR I = 1 TO NCH
16840   S$ = " " + FNPAD$(STR$(I), 3)
16850   IF UP(I) THEN
16860    K = K + 1
16870    S$ = S$ + FNPAD$(FNSTATE$(I), 11) + FNPAD$(NA$(I), 17) + FNPAD$(AD$(I), 17)
16880    S$ = S$ + FNPAD$(SI$(I), 10) + FNPAD$(FNIDLE$(I), 7) + LEFT$(LA$(I), 13)
16890   ELSE
16900    S$ = S$ + "free"
16910   ENDIF
16920   PROCROW(4 + I, S$)
16930  NEXT I
16940  PROCROW(2, FNPAD$(" SESSIONS", 57) + "on " + STR$(K) + " of " + STR$(NCH) + ", today " + STR$(TODAY))
16950 ENDPROC

17000 REM ## Without the messages it does not try the card, which a command does
17010 DEF PROCMESSAGES
17020  LOCAL K, M, S$
17030  M = PG: PB = 0
17040  IF M = 0 THEN M = MTOP(FM)
17050  FOR K = 1 TO MROWS
17060   M = FNBELOW(M): S$ = ""
17070   IF WOK(FM) AND M > 0 THEN PROCHEAD(M): S$ = FNMESSAGE$: PB = M
17080   IF WOK(FM) = 0 AND K = 1 THEN S$ = " The messages cannot be read"
17090   PROCROW(MR + 2 + K, S$): M = M - 1
17100  NEXT K
17110  S$ = " MESSAGES"
17120  IF FCNT > 1 THEN S$ = S$ + " in " + FNFORUM$(FM)
17130  PROCROW(MR, FNPAD$(S$, 57) + STR$(MCNT(FM) + MDEL(FM)) + ", deleted " + STR$(MDEL(FM)))
17140 ENDPROC

17200 REM ##
17210 DEF FNMESSAGE$
17220  IF HNO = 0 THEN = " (this message cannot be read)"
17230  IF HD THEN HS$ = "(deleted)"
17240 = " " + STR$(HNO, 4) + "  " + FNPAD$(HT$, 16) + " " + FNPAD$(HA$, 17) + STR$(HL, 5) + "  " + LEFT$(HS$, 31)

17300 REM ##
17310 DEF PROCBOTTOM
17320  LOCAL A$
17330  A$ = KT$
17340  IF VW = 1 THEN A$ = "Any key goes back to the messages."
17350  IF VW = 1 AND VB < BN(0) THEN A$ = "Any key shows the rest of the message."
17360  IF KM$ <> "" THEN A$ = KQ$ + " (Y/N)? _"
17370  IF KM$ = "D" THEN A$ = "Delete message: " + KD$ + "_"
17380  IF KM$ = "K" THEN A$ = "Lock or unlock user: " + KD$ + "_"
17390  IF KM$ = "R" THEN A$ = "Read message: " + KD$ + "_"
17400  IF KM$ = "C" THEN A$ = "New password for user: " + KD$ + "_"
17410  IF KM$ = "T" THEN A$ = "Throw out channel: " + KD$ + "_"
17420  IF KM$ = "S" THEN A$ = "Show forum: " + KD$ + "_"
17430  PROCROW(31, " " + A$)
17440 ENDPROC

17500 REM ##
17510 DEF PROCLOGROWS
17520  LOCAL H, J, K
17530  H = 27 - GR: J = LT - H
17540  IF J < 0 THEN J = 0
17550  FOR K = 1 TO H
17560   IF J + K <= LT THEN PROCROW(GR + 1 + K, " " + MID$(LG$((J + K) MOD LGN), 12)) ELSE PROCROW(GR + 1 + K, "")
17570  NEXT K
17580 ENDPROC

18000 REM ### Connections: what channel N needs in its TCPSTATE
18010 DEF PROCCHAN(N)
18020  LOCAL S
18030  S = TCPSTATE(N)
18040  IF S = 0 THEN PROCLISTEN(N): ENDPROC
18050  REM State 1 is a caller whose handshake is not done
18060  IF S = 5 OR S = 1 THEN ENDPROC
18070  IF S = 4 THEN PROCCLOSING(N): ENDPROC
18080  REM A caller who hangs up at once is first seen in state 3, not 2
18090  IF S > 0 AND UP(N) = 0 THEN PROCOPEN(N)
18100  REM A handshake or a close that failed had no caller
18110  IF UP(N) = 0 THEN PROCCLOSE(N): ENDPROC
18120  IF S < 0 THEN PROCLOST(N, S): ENDPROC
18130  PROCFLUSH(N)
18140  REM A caller who does not take the last words loses them
18150  IF ST(N) = 0 THEN
18160   IF OT(N) = 0 OR TI - TE(N) > TCLOSE THEN PROCCLOSE(N)
18170  ENDPROC
18180 ENDIF
18190 REM Input waits until the output is sent, so the queue stays short
18200 GOT = 0
18210 IF OT(N) = 0 THEN PROCINPUT(N)
18220 IF ST(N) = 0 OR GOT THEN ENDPROC
18230 REM The peer closed, and no more bytes come, but it may still read
18240 IF S = 3 AND OT(N) = 0 THEN PROCLOG(N, "hung up"): PROCCLOSE(N): ENDPROC
18250 PROCIDLE(N)
18260 ENDPROC

18300 REM ## The connection is lost: the lines that came still count, as a post may
18310 REM end in one, but not behind a login. Nobody gets the answers.
18320 DEF PROCLOST(N, S)
18330  DO
18340   OH(N) = 0: OT(N) = 0: GOT = 0
18350   IF ST(N) > 0 AND ST(N) < 9 THEN PROCINPUT(N)
18360  LOOP WHILE GOT
18370  IF ST(N) > 0 THEN PROCLOG(N, "lost, error " + STR$(-S))
18380  PROCCLOSE(N)
18390 ENDPROC

18400 REM ## Before a channel with room listens, NF stops, as either may get a caller
18410 DEF PROCLISTEN(N)
18420  UP(N) = 0
18430  IF TCPSTATE(NF) = 5 THEN TCP CLOSE#NF: TC(NF) = TI
18440  TCP LISTEN#N, PORT
18450 ENDPROC

18500 REM ##
18510 DEF PROCOPEN(N)
18520  UP(N) = 1: AD$(N) = TCPIP$(N): TL(N) = TI
18530  SI$(N) = RIGHT$(TIME$, 8): LA$(N) = "": TODAY = TODAY + 1: RS = 1
18540  PROCLOG(N, "connected")
18550  PROCFRESH(N)
18560  PROCBANNER(N)
18570 ENDPROC

18600 REM ##
18610 DEF PROCCLOSE(N)
18620  UP(N) = 0: TC(N) = TI: RS = 1: OH(N) = 0: OT(N) = 0: PW$(N) = ""
18630  TCP CLOSE#N
18640 ENDPROC

18700 REM ## The session is over, and the channel closes when the queue is sent
18710 DEF PROCEND(N)
18720  ST(N) = 0: TE(N) = TI: RS = 1
18730 ENDPROC

18800 REM ## A peer that vanished would hold the channel for 2 minutes
18810 DEF PROCCLOSING(N)
18820  IF TI - TC(N) < TCLOSE THEN ENDPROC
18830  TCP CLOSE#N, 1
18840  PROCLOG(N, "gone, reset")
18850 ENDPROC

18900 REM ## An idle caller holds a channel that another one may want
18910 DEF PROCIDLE(N)
18920  IF TI - TL(N) < IDLE * 60000000 THEN ENDPROC
18930  PROCSEND(N, NL$ + "You were idle for too long. Goodbye." + NL$)
18940  PROCLOG(N, "idle for " + STR$(IDLE) + " minutes, logged off")
18950  PROCEND(N)
18960 ENDPROC

19000 REM ## For the sysop
19010 DEF PROCTHROWOUT(N)
19020  PROCSEND(N, NL$ + "The sysop has ended your call. Goodbye." + NL$)
19030  PROCLOG(N, "thrown out by the sysop")
19040  PROCEND(N)
19050 ENDPROC

19100 REM ## The channel NF. It listens while no other does, and has no session.
19110 DEF PROCFULL
19120  LOCAL A$, K, S
19130  S = TCPSTATE(NF)
19140  IF S = 5 OR S = 1 THEN ENDPROC
19150  IF S = 4 THEN PROCCLOSING(NF): ENDPROC
19160  IF S = 0 THEN
19170   IF FNROOM = 0 THEN TCP LISTEN#NF, PORT
19180  ENDPROC
19190 ENDIF
19200 IF S > 0 THEN
19210  AD$(NF) = TCPIP$(NF)
19220  A$ = STR$(NCH) + " callers"
19230  IF NCH = 1 THEN A$ = "1 caller"
19240  TCP SEND#NF, NL$ + "The board is full, with " + A$ + ". Please try again later." + NL$, K
19250  PROCLOG(NF, "turned away, the board is full")
19260 ENDIF
19270 TC(NF) = TI
19280 TCP CLOSE#NF
19290 ENDPROC

19300 REM ## Whether a channel for a session listens
19310 DEF FNROOM
19320  LOCAL I
19330  FOR I = 1 TO NCH
19340   IF TCPSTATE(I) = 5 THEN = 1
19350  NEXT I
19360 = 0

20000 REM ### The session. A routine that ends it calls PROCEND, and the connections'
20010 REM layer closes it. GNU telnet drops a byte of a typed letter until it
20020 REM has DO BINARY.
20030 DEF PROCBANNER(N)
20040  PROCRAW(N, CHR$(255) + CHR$(253) + CHR$(0))
20050  PROCSEND(N, NL$ + "NICE BBS " + VER$ + NL$)
20060  PROCSEND(N, "A bulletin board in BASIC on a MEGA65" + NL$ + NL$)
20070  ST(N) = 1: NA$(N) = "": UR(N) = 0: TR(N) = 0: HW(N) = 0: CF(N) = FNFIRST
20080  PROCPROMPT(N)
20090 ENDPROC

20100 REM ## One line at most in each visit, so that no caller holds the loop
20110 DEF PROCINPUT(N)
20120  LOCAL A$
20130  FM = CF(N)
20140  IF ST(N) = 9 THEN PROCWORK(N): ENDPROC
20150  PROCREAD(N)
20160  IF GOT THEN TL(N) = TI
20170  IF WHOLE = 0 THEN ENDPROC
20180  A$ = LN$(N): LN$(N) = ""
20190  PROCLINE(N, A$)
20200  RS = 1
20210  PROCPROMPT(N)
20220 ENDPROC

20300 REM ## A line of the caller, by the state of the session
20310 DEF PROCLINE(N, A$)
20320  ON ST(N) GOTO 20330, 20340, 20350, 20360, 20380, 20390, 20400, 20410
20330 PROCNAME(N, UPPER$(TRIM$(A$))): ENDPROC
20340 PROCCOMMAND(N, UPPER$(TRIM$(A$))): ENDPROC
20350 PROCSUBJECT(N, TRIM$(A$)): ENDPROC
20360 PROCBODY(N, A$)
20370 ENDPROC
20380 PROCYESNO(N, UPPER$(TRIM$(A$))): ENDPROC
20390 PROCPASSWORD(N, A$): ENDPROC
20400 PROCCHOOSE(N, A$): ENDPROC
20410 PROCAGAIN(N, A$)
20420 ENDPROC

20500 REM ## What the next line is asked with
20510 DEF PROCPROMPT(N)
20520  ON ST(N) GOTO 20540, 20550, 20560, 20570, 20590, 20600, 20600, 20630
20530 ENDPROC
20540 PROCSEND(N, "Your name: "): ENDPROC
20550 PROCSEND(N, NL$ + FNFORUM$(CF(N)) + "> "): ENDPROC
20560 PROCSEND(N, "Subject: "): ENDPROC
20570 IF BN(N) < BMAX THEN PROCSEND(N, STR$(BN(N) + 1, 2) + ": ") ELSE PROCSEND(N, ". or /A: ")
20580 ENDPROC
20590 PROCSEND(N, "There is no user " + NA$(N) + ". Register this name (Y/N)? "): ENDPROC
20600 PROCHIDE(N)
20610 IF UR(N) > 0 THEN PROCSEND(N, MID$("Old New ", 4 * ST(N) - 23, 4) + "password: ") ELSE PROCSEND(N, "Password: ")
20620 ENDPROC
20630 PROCHIDE(N): PROCSEND(N, "Again: ")
20640 ENDPROC

20700 REM ## The name, in capitals
20710 DEF PROCNAME(N, A$)
20720  IF A$ = "" THEN ENDPROC
20730  IF FNISNAME(A$) = 0 THEN
20740   PROCSEND(N, "A name has up to " + STR$(AMAX) + " letters, digits, blanks, and . - _ '" + NL$)
20750  ENDPROC
20760 ENDIF
20770 PROCUREADY
20780 IF FAIL THEN PROCNOUSERS(N): ENDPROC
20790 IF FNUSER(A$) > 0 THEN NA$(N) = A$: ST(N) = 6: ENDPROC
20800 IF UCNT < UMAX THEN NA$(N) = A$: ST(N) = 5: ENDPROC
20810 PROCSEND(N, "There is no user " + A$ + ", and no room for a new one." + NL$)
20820 ENDPROC

20900 REM ## The user K, whose password was right. An older call of K ends, as it
20910 REM most likely lost its connection.
20920 DEF PROCENTER(N, K)
20930  LOCAL I
20940  IF UF$(K) = "L" THEN PROCSEND(N, "This account is locked. Goodbye." + NL$): PROCLOG(N, "locked, " + NA$(N)): PROCEND(N): ENDPROC
20950  FOR I = 1 TO NCH
20960   IF I <> N AND UP(I) AND ST(I) > 0 AND UR(I) = K THEN PROCREPLACED(I)
20970  NEXT I
20980  UR(N) = K: ST(N) = 2: SI$(N) = RIGHT$(TIME$, 8): TR(N) = 0
20990  PROCLOG(N, "logged in as " + NA$(N))
21000  PROCSEND(N, "Welcome, " + NA$(N) + ". ")
21010  PROCREADY
21020  IF FAIL THEN PROCNOCARD(N) ELSE PROCSEND(N, FNCOUNT$ + " Type ? for help." + NL$)
21030  IF WR(K) = 1 THEN PROCSEND(N, "There was 1 wrong password since your last call." + NL$)
21040  IF WR(K) > 1 THEN PROCSEND(N, "There were " + STR$(WR(K)) + " wrong passwords since your last call." + NL$)
21050  WR(K) = 0
21060 ENDPROC

21100 REM ##
21110 DEF FNCOUNT$
21120  IF MCNT(FM) = 1 THEN = "There is 1 message."
21130 = "There are " + STR$(MCNT(FM)) + " messages."

21200 REM ##
21210 DEF PROCREPLACED(I)
21220  PROCSEND(I, NL$ + "You logged in from elsewhere, so this call ends. Goodbye." + NL$)
21230  PROCLOG(I, "ended, as " + NA$(I) + " logged in again")
21240  PROCEND(I)
21250 ENDPROC

21300 REM ## Whether A$, in capitals, is a name. No | is in it, for the store.
21310 DEF FNISNAME(A$)
21320  LOCAL C, I
21330  IF LEN(A$) > AMAX THEN = 0
21340  FOR I = 1 TO LEN(A$)
21350   C = ASC(MID$(A$, I, 1))
21360   IF C < 192 AND INSTR("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 .-_'", CHR$(C)) = 0 THEN = 0
21370   IF C = 215 OR C = 247 THEN = 0
21380  NEXT I
21390 = 1

21400 REM ##
21410 DEF PROCNOCARD(N)
21420  PROCSEND(N, "The messages cannot be read now." + NL$)
21430 ENDPROC

21500 REM ##
21510 DEF PROCNOUSERS(N): PROCSEND(N, "The users cannot be read now, so no one can log in." + NL$): ENDPROC

21600 REM ## The passwords. ST is 5 for the Y or N before a registration, 6 for the
21610 REM password of a login, 7 and 8 for a new one and the same again, and 9
21620 REM when no line is wanted: a hash is made, to check a password when HJ is 1
21630 REM or for a new one when it is 2, or a wait runs up to HW. With a UR the
21640 REM caller is logged in, and changes the password. TR: the wrong ones in a
21650 REM row. PW$: a new one until it came again. SL$: its salt.
21660 DEF PROCYESNO(N, A$)
21670  IF A$ = "N" OR A$ = "" THEN PROCNONAME(N): ENDPROC
21680  IF A$ <> "Y" THEN ENDPROC
21690  PROCADVICE(N, "drops the registration.")
21700 ENDPROC

21800 REM ##
21810 DEF PROCADVICE(N, A$)
21820  ST(N) = 7
21830  PROCSEND(N, "Choose a password of 8 to 64 characters. It is sent in the clear, so use one" + NL$)
21840  PROCSEND(N, "that you have nowhere else. /A " + A$ + NL$)
21850 ENDPROC

21900 REM ## Back to the name, or to the menu
21910 DEF PROCNONAME(N)
21920  IF UR(N) > 0 THEN ST(N) = 2: PROCSEND(N, "The password stays as it was." + NL$): ENDPROC
21930  ST(N) = 1: NA$(N) = ""
21940 ENDPROC

22000 REM ## telnet shows what is typed, but not after WILL ECHO, up to WONT ECHO
22010 DEF PROCHIDE(N): PROCRAW(N, CHR$(255) + CHR$(251) + CHR$(1)): ENDPROC
22020 DEF PROCUNHIDE(N): PROCRAW(N, CHR$(255) + CHR$(252) + CHR$(1) + NL$): ENDPROC
22030 DEF PROCPASSWORD(N, A$)
22040  LOCAL K
22050  PROCUNHIDE(N)
22060  IF A$ = "" THEN PROCNONAME(N): ENDPROC
22070  PROCUREADY
22080  IF FAIL = 0 THEN K = FNUSER(NA$(N))
22090  IF K = 0 THEN PROCNOUSERS(N): PROCNONAME(N): ENDPROC
22100  IF LEN(A$) > 64 THEN PROCWRONG(N, K): ENDPROC
22110  PROCHASH(N, A$, FNUSALT$(K), UI(K))
22120  HJ(N) = 1: ST(N) = 9
22130 ENDPROC

22200 REM ##
22210 DEF PROCCHOOSE(N, A$)
22220  PROCUNHIDE(N)
22230  IF UPPER$(A$) = "/A" THEN PROCNONAME(N): ENDPROC
22240  IF LEN(A$) < 8 OR LEN(A$) > 64 THEN PROCSEND(N, "A password has 8 to 64 characters." + NL$): ENDPROC
22250  PW$(N) = A$: ST(N) = 8
22260 ENDPROC

22300 REM ##
22310 DEF PROCAGAIN(N, A$)
22320  LOCAL P$
22330  P$ = PW$(N): PW$(N) = ""
22340  PROCUNHIDE(N)
22350  IF UPPER$(A$) = "/A" THEN PROCNONAME(N): ENDPROC
22360  IF A$ <> P$ THEN ST(N) = 7: PROCSEND(N, "The two are not the same." + NL$): ENDPROC
22370  SL$(N) = FNSALT$
22380  PROCHASH(N, P$, SL$(N), ITER)
22390  HJ(N) = 2: ST(N) = 9
22400 ENDPROC

22500 REM ## A part of the hash, or of the wait. GOT keeps the call of a caller who
22510 REM closed only their own side.
22520 DEF PROCWORK(N)
22530  GOT = 1
22540  IF HW(N) > TI THEN ENDPROC
22550  IF HW(N) > 0 THEN HW(N) = 0: ST(N) = 6: PROCPROMPT(N): ENDPROC
22560  PROCSLICE(N)
22570  IF KN(N) > 0 THEN ENDPROC
22580  IF HJ(N) = 1 THEN PROCCHECK(N, FNDIGEST$(N)) ELSE PROCNEWHASH(N, FNDIGEST$(N))
22590  RS = 1
22600  PROCPROMPT(N)
22610 ENDPROC

22700 REM ##
22710 DEF PROCCHECK(N, H$)
22720  LOCAL K
22730  PROCUREADY
22740  IF FAIL = 0 THEN K = FNUSER(NA$(N))
22750  IF K = 0 THEN PROCNOUSERS(N): PROCNONAME(N): ENDPROC
22760  IF H$ <> FNUHASH$(K) THEN PROCWRONG(N, K): ENDPROC
22770  IF UR(N) > 0 THEN TR(N) = 0: PROCADVICE(N, "keeps the old one.") ELSE PROCENTER(N, K)
22780 ENDPROC

22800 REM ##
22810 DEF PROCWRONG(N, K)
22820  WR(K) = WR(K) + 1: TR(N) = TR(N) + 1
22830  PROCLOG(N, "wrong password for " + NA$(N))
22840  IF TR(N) > 2 THEN PROCSEND(N, "That is not the password. Goodbye." + NL$): PROCEND(N): ENDPROC
22850  PROCSEND(N, "That is not the password." + NL$)
22860  HW(N) = TI + PWAIT: ST(N) = 9
22870 ENDPROC

22900 REM ##
22910 DEF PROCREGISTER(N, H$)
22920  PROCUREADY
22930  IF FAIL = 0 THEN IF FNUSER(NA$(N)) > 0 THEN PROCSEND(N, "The name " + NA$(N) + " was taken meanwhile." + NL$): PROCNONAME(N): ENDPROC
22940  PROCPUTUSER(NA$(N), TIME$, "U", ITER, SL$(N), H$)
22950  IF FAIL THEN PROCSEND(N, "The registration cannot be saved now." + NL$): PROCNONAME(N): ENDPROC
22960  WR(UNO) = 0: PROCLOG(N, "registered " + NA$(N))
22970  PROCENTER(N, UNO)
22980 ENDPROC

23000 REM ## The commands. C$ is in capitals.
23010 DEF PROCCOMMAND(N, C$)
23020  IF C$ = "" THEN ENDPROC
23030  LA$(N) = C$
23040  IF C$ = "?" THEN PROCHELP(N): ENDPROC
23050  IF C$ = "L" THEN PROCLIST(N): ENDPROC
23060  IF LEFT$(C$, 1) = "R" THEN PROCSHOW(N, FNWHOLE(TRIM$(MID$(C$, 2)))): ENDPROC
23070  IF LEFT$(C$, 1) = "F" THEN PROCFORUM(N, TRIM$(MID$(C$, 2))): ENDPROC
23080  IF C$ = "P" THEN PROCCOMPOSE(N): ENDPROC
23090  IF C$ = "Q" THEN PROCQUIT(N): ENDPROC
23100  IF C$ = "W" THEN PROCWHO(N): ENDPROC
23110  IF C$ = "C" THEN ST(N) = 6: ENDPROC
23120  PROCSEND(N, "There is no such command. Type ? for help." + NL$)
23130 ENDPROC

23200 REM ##
23210 DEF PROCHELP(N)
23220  PROCSEND(N, "L     List the latest " + STR$(LISTN) + " messages" + NL$)
23230  PROCSEND(N, "R n   Read message n" + NL$)
23240  PROCSEND(N, "P     Post a message" + NL$)
23250  PROCSEND(N, "F     List the forums" + NL$)
23260  PROCSEND(N, "F n   Go to forum n" + NL$)
23270  PROCSEND(N, "W     Who is on" + NL$)
23280  PROCSEND(N, "C     Change your password" + NL$)
23290  PROCSEND(N, "?     This help" + NL$)
23300  PROCSEND(N, "Q     Quit" + NL$)
23310 ENDPROC

23400 REM ##
23410 DEF PROCQUIT(N)
23420  PROCSEND(N, "Goodbye, " + NA$(N) + "." + NL$)
23430  PROCLOG(N, "quit")
23440  PROCEND(N)
23450 ENDPROC

23500 REM ## The latest messages, the last first, in rows of up to 79 characters
23510 DEF PROCLIST(N)
23520  LOCAL K, M
23530  PROCREADY
23540  IF FAIL THEN PROCNOCARD(N): ENDPROC
23550  IF MCNT(FM) = 0 THEN PROCSEND(N, "There are no messages yet. P posts one." + NL$): ENDPROC
23560  PROCSEND(N, "  No  Date              " + FNPAD$("Author", AMAX) + "  Subject" + NL$)
23570  M = MTOP(FM)
23580  DO WHILE M > 0 AND K < LISTN
23590   HNO = 0: FAIL = 0
23600   IF MP%(FM, M) > 0 THEN PROCHEAD(M)
23610   IF FAIL THEN PROCNOCARD(N): ENDPROC
23620   IF HNO > 0 THEN K = K + 1: PROCSEND(N, LEFT$(STR$(M, 4) + "  " + FNPAD$(HT$, 16) + "  " + FNPAD$(HA$, AMAX) + "  " + HS$, 79) + NL$)
23630   M = M - 1
23640  LOOP
23650 ENDPROC

23700 REM ## Message M, or -1 for what is no number
23710 DEF PROCSHOW(N, M)
23720  LOCAL K
23730  IF M < 0 THEN PROCSEND(N, "R needs the number of a message, as in R 1." + NL$): ENDPROC
23740  PROCFETCH(N, M)
23750  IF FAIL THEN PROCNOCARD(N): ENDPROC
23760  IF HNO = 0 THEN PROCSEND(N, "There is no message " + STR$(M) + "." + NL$): ENDPROC
23770  PROCLOG(N, "read message " + FNNUMBER$(M))
23780  PROCSEND(N, "Message " + STR$(M) + ", by " + HA$ + ", " + LEFT$(HT$, 16) + NL$)
23790  PROCSEND(N, "Subject: " + HS$ + NL$ + NL$)
23800  DO WHILE K < BN(N)
23810   K = K + 1: PROCSEND(N, BD$(N, K) + NL$)
23820  LOOP
23830 ENDPROC

23900 REM ## The hash of a new password, for a registration or a change
23910 DEF PROCNEWHASH(N, H$)
23920  LOCAL K
23930  IF UR(N) = 0 THEN PROCREGISTER(N, H$): ENDPROC
23940  PROCUREADY
23950  IF FAIL = 0 THEN K = FNUSER(NA$(N))
23960  IF K > 0 THEN PROCPUTUSER(NA$(N), UD$(K), UF$(K), ITER, SL$(N), H$)
23970  IF K = 0 OR FAIL THEN PROCSEND(N, "The password cannot be changed now." + NL$): PROCNONAME(N): ENDPROC
23980  ST(N) = 2: PROCLOG(N, "changed the password")
23990  PROCSEND(N, "The password is changed." + NL$)
24000 ENDPROC

24100 REM ## Who is on, without those who did not log in yet, and without addresses
24110 DEF PROCWHO(N)
24120  LOCAL I
24130  PROCSEND(N, FNPAD$("Name", AMAX) + "  Since     Idle   State" + NL$)
24140  FOR I = 1 TO NCH
24150   IF UP(I) AND ST(I) > 0 AND UR(I) > 0 THEN PROCSEND(N, FNPAD$(NA$(I), AMAX) + "  " + FNPAD$(SI$(I), 10) + FNPAD$(FNIDLE$(I), 7) + FNSTATE$(I) + NL$)
24160  NEXT I
24170 ENDPROC

24200 REM ## What the caller on channel I does, also for the sysop's screen
24210 DEF FNSTATE$(I)
24220  IF ST(I) > 4 THEN IF UR(I) > 0 THEN = "menu" ELSE = "name"
24230 = TRIM$(MID$("leavingname   menu   writingwriting", 7 * ST(I) + 1, 7))

24300 REM ## The minutes and seconds since the last input
24310 DEF FNIDLE$(I)
24320  LOCAL D
24330  D = INT((TI - TL(I)) / 1000000)
24340 = STR$(D DIV 60) + ":" + RIGHT$("0" + STR$(D MOD 60), 2)

24400 REM ## The number and name of forum F, or "" if there is no other
24410 DEF FNFORUM$(F)
24420  IF FCNT < 2 THEN = ""
24430 = STR$(F) + " " + FT$(F)

24500 REM ## A message's number for the log
24510 DEF FNNUMBER$(M)
24520  IF FCNT < 2 THEN = STR$(M)
24530 = STR$(FM) + "/" + STR$(M)

24600 REM ## The first forum that has a name
24610 DEF FNFIRST
24620  LOCAL F
24630  DO WHILE F < FMAX
24640   F = F + 1
24650   IF FT$(F) <> "" THEN = F
24660  LOOP
24670 = 1

24700 REM ## F, with the number A$ of a forum to go to
24710 DEF PROCFORUM(N, A$)
24720  LOCAL F
24730  IF A$ = "" THEN PROCFORUMLIST(N): ENDPROC
24740  F = FNWHOLE(A$)
24750  IF F < 0 THEN PROCSEND(N, "F needs the number of a forum, as in F 1." + NL$): ENDPROC
24760  IF F > 0 AND F <= FMAX THEN A$ = FT$(F) ELSE A$ = ""
24770  IF A$ = "" THEN PROCSEND(N, "There is no forum " + STR$(F) + "." + NL$): ENDPROC
24780  CF(N) = F: FM = F
24790  PROCREADY
24800  IF FAIL THEN PROCNOCARD(N) ELSE PROCSEND(N, A$ + ": " + FNCOUNT$ + NL$)
24810 ENDPROC

24900 REM ##
24910 DEF PROCFORUMLIST(N)
24920  LOCAL F, S$
24930  PROCSEND(N, "  No  Forum                           Messages" + NL$)
24940  FOR F = 1 TO FMAX
24950   IF WOK(F) THEN S$ = STR$(MCNT(F), 8) ELSE S$ = "       ?"
24960   IF FT$(F) <> "" THEN PROCSEND(N, STR$(F, 4) + "  " + FNPAD$(FT$(F), 32) + S$ + NL$)
24970  NEXT F
24980 ENDPROC

25000 REM ## A post. The card is tried first, before the caller writes the text.
25010 DEF PROCCOMPOSE(N)
25020  PROCREADY
25030  IF FAIL THEN PROCNOCARD(N): ENDPROC
25040  IF MTOP(FM) >= NMAX THEN PROCSEND(N, FT$(FM) + " is full." + NL$): ENDPROC
25050  ST(N) = 3
25060 ENDPROC

25100 REM ##
25110 DEF PROCSUBJECT(N, A$)
25120  IF A$ = "" OR UPPER$(A$) = "/A" THEN PROCDROP(N): ENDPROC
25130  SU$(N) = A$: BN(N) = 0: ST(N) = 4
25140  PROCSEND(N, "Up to " + STR$(BMAX) + " lines. A line with only . ends the message, /A drops it." + NL$)
25150 ENDPROC

25200 REM ##
25210 DEF PROCDROP(N)
25220  ST(N) = 2
25230  PROCSEND(N, "The message is dropped." + NL$)
25240 ENDPROC

25300 REM ## The last line that has room ends the message too. After a failure of
25310 REM the card the text is kept.
25320 DEF PROCBODY(N, A$)
25330  LOCAL C$
25340  C$ = UPPER$(TRIM$(A$))
25350  IF C$ = "/A" THEN PROCDROP(N): ENDPROC
25360  IF C$ <> "." THEN
25370   IF BN(N) >= BMAX THEN ENDPROC
25380   BN(N) = BN(N) + 1: BD$(N, BN(N)) = A$
25390   IF BN(N) < BMAX THEN ENDPROC
25400  ENDIF
25410  PROCPOST(N, NA$(N), SU$(N))
25420  IF FAIL THEN PROCSEND(N, "The message cannot be saved now. A . tries again, /A drops it." + NL$): ENDPROC
25430  ST(N) = 2
25440  PROCLOG(N, "posted message " + FNNUMBER$(HNO))
25450  PROCSEND(N, "Message " + STR$(HNO) + " is posted." + NL$)
25460 ENDPROC

26000 REM ### The terminal: the input of a new caller
26010 DEF PROCFRESH(N)
26020  IB$(N) = "": LN$(N) = "": CR(N) = 0: TN(N) = 0: UL(N) = 0
26030 ENDPROC

26100 REM ## Takes bytes up to the end of a line. GOT: there were some.
26110 REM WHOLE: 1 when LN$(N) is a whole line, which the caller of this empties.
26120 DEF PROCREAD(N)
26130  LOCAL A$, I
26140  WHOLE = 0
26150  IF IB$(N) = "" THEN IB$(N) = TCP$(N)
26160  A$ = IB$(N): GOT = LEN(A$) > 0
26170  DO WHILE I < LEN(A$) AND WHOLE = 0
26180   I = I + 1
26190   PROCTELNET(N, ASC(MID$(A$, I, 1)))
26200  LOOP
26210  IB$(N) = MID$(A$, I + 1)
26220 ENDPROC

26300 REM ## The telnet filter. TN: 0 text, 1 after IAC (255), 2 before the option
26310 REM of WILL, WONT, or DONT, 3 in a subnegotiation, 4 after IAC in it,
26320 REM 5 before the option of DO
26330 DEF PROCTELNET(N, C)
26340  ON TN(N) GOTO 26370, 26420, 26440, 26460, 26490
26350  IF C = 255 THEN TN(N) = 1 ELSE PROCDECODE(N, C)
26360 ENDPROC
26370 TN(N) = 0
26380 IF C = 250 THEN TN(N) = 3
26390 IF C > 250 AND C < 255 THEN TN(N) = 2
26400 IF C = 253 THEN TN(N) = 5
26410 ENDPROC
26420 TN(N) = 0
26430 ENDPROC
26440 IF C = 255 THEN TN(N) = 4
26450 ENDPROC
26460 IF C = 240 THEN TN(N) = 0 ELSE TN(N) = 3
26470 ENDPROC
26480 REM After a Ctrl-C, telnet shows nothing until DO TIMING-MARK has its WONT
26490 TN(N) = 0
26500 IF C = 6 THEN PROCRAW(N, CHR$(255) + CHR$(252) + CHR$(6))
26510 ENDPROC

26600 REM ## UTF-8 to ISO 8859-1. A character that has no code there is one ?, and
26610 REM a byte that is no UTF-8 is dropped.
26620 DEF PROCDECODE(N, C)
26630  IF C < 128 THEN UL(N) = 0: PROCEDIT(N, C): ENDPROC
26640  IF C < 192 THEN
26650   IF UL(N) = 0 THEN ENDPROC
26660   UL(N) = UL(N) - 1
26670   IF UL(N) > 0 THEN ENDPROC
26680   IF UB(N) < 0 THEN PROCEDIT(N, 63) ELSE PROCEDIT(N, C + UB(N))
26690  ENDPROC
26700 ENDIF
26710 UL(N) = 0: UB(N) = -1
26720 IF C = 194 THEN UL(N) = 1: UB(N) = 0
26730 IF C = 195 THEN UL(N) = 1: UB(N) = 64
26740 IF C >= 196 AND C < 224 THEN UL(N) = 1
26750 IF C >= 224 AND C < 240 THEN UL(N) = 2
26760 IF C >= 240 AND C < 245 THEN UL(N) = 3
26770 ENDPROC

26800 REM ## The line editor. A line ends in CR, LF, CR LF, or CR NUL.
26810 DEF PROCEDIT(N, C)
26820  LOCAL P
26830  P = CR(N): CR(N) = 0
26840  IF C = 13 THEN CR(N) = 1: WHOLE = 1: ENDPROC
26850  IF C = 10 THEN WHOLE = 1 - P: ENDPROC
26860  IF C = 8 OR C = 127 THEN
26870   IF LN$(N) <> "" THEN LN$(N) = LEFT$(LN$(N), LEN(LN$(N)) - 1)
26880  ENDPROC
26890 ENDIF
26900 REM The controls, also 128 to 159, could be escape sequences
26910 IF C < 32 OR C > 127 AND C < 160 THEN ENDPROC
26920 IF LEN(LN$(N)) < LMAX THEN LN$(N) = LN$(N) + CHR$(C)
26930 ENDPROC

27000 REM ## Adds the bytes of B$ to the queue, joined to its last string if they fit
27010 DEF PROCRAW(N, B$)
27020  IF OT(N) > OH(N) THEN
27030   IF LEN(OQ$(N, OT(N))) + LEN(B$) < 256 THEN OQ$(N, OT(N)) = OQ$(N, OT(N)) + B$: ENDPROC
27040  ENDIF
27050  OT(N) = OT(N) + 1: OQ$(N, OT(N)) = B$
27060 ENDPROC

27100 REM ## Sends what the channel takes now. The queue is empty when OT is 0.
27110 DEF PROCFLUSH(N)
27120  LOCAL A$, K
27130  DO WHILE OH(N) < OT(N)
27140   A$ = OQ$(N, OH(N) + 1)
27150   TCP SEND#N, A$, K
27160   IF K < LEN(A$) THEN OQ$(N, OH(N) + 1) = MID$(A$, K + 1): ENDPROC
27170   OH(N) = OH(N) + 1
27180  LOOP
27190  OH(N) = 0: OT(N) = 0
27200 ENDPROC

27300 REM ## Sends A$ in UTF-8, in parts that fit in a string with 2 bytes a letter
27310 DEF PROCSEND(N, A$)
27320  LOCAL B$, C, I, P
27330  IF A$ = "" THEN ENDPROC
27340  IF LEN(A$) > 127 THEN PROCSEND(N, LEFT$(A$, 127)): PROCSEND(N, MID$(A$, 128)): ENDPROC
27350  P = 1
27360  FOR I = 1 TO LEN(A$)
27370   C = ASC(MID$(A$, I, 1))
27380   IF C >= 160 THEN B$ = B$ + MID$(A$, P, I - P) + CHR$(192 + C DIV 64) + CHR$(128 + C MOD 64): P = I + 1
27390  NEXT I
27400  PROCRAW(N, B$ + MID$(A$, P))
27410 ENDPROC

28000 REM ### The store, of forum FM. FAIL is 1 after a procedure that the card did
28010 REM not let end. PROCSCAN reads the headers of its file into MP%. MTOP: the
28020 REM highest number, MDEL: the deleted ones, MCNT: the others, WOK: 1 when
28030 REM all were read, TORN: 1 when the file does not end in a LF
28040 DEF PROCSCAN
28050  LOCAL C, F$, H$, J, K, P, Q, S, D
28060  WOK(FM) = 0: MTOP(FM) = 0: MCNT(FM) = 0: MDEL(FM) = 0: TORN(FM) = 0: FAIL = 0: RM = 1
28070  FOR K = 1 TO NMAX: MP%(FM, K) = 0: NEXT K
28080  F$ = DIR$("", FNWALL$)
28090  DCLOSE
28100  IF FAIL THEN ENDPROC
28110  IF F$ = "" THEN WOK(FM) = 1: ENDPROC
28120  DOPEN#1, FNWALL$
28130  IF FAIL THEN ENDPROC
28140  S = LOF(1)
28150  REM Q: the last header, J: 1 when its bytes led to P
28160  DO WHILE P < S AND FAIL = 0
28170   SEEK#1, P
28180   LINE INPUT#1, H$
28190   PROCHEADER(H$)
28200   IF HNO > 0 THEN
28210    IF MP%(FM, HNO) > 0 THEN MCNT(FM) = MCNT(FM) - 1
28220    IF MP%(FM, HNO) < 0 THEN MDEL(FM) = MDEL(FM) - 1
28230    IF HD THEN MDEL(FM) = MDEL(FM) + 1: MP%(FM, HNO) = -P - 1 ELSE MCNT(FM) = MCNT(FM) + 1: MP%(FM, HNO) = P + 1
28240    IF HNO > MTOP(FM) THEN MTOP(FM) = HNO
28250    Q = P: P = P + LEN(H$) + 1 + HB: J = 1
28260   ELSE
28270    IF J = 0 THEN Q = P
28280    P = S + 1
28290   ENDIF
28300   IF P > S THEN
28310    IF D = 0 THEN PROCNOTE(FNWALL$ + " is damaged after message " + STR$(MTOP(FM)))
28320    D = 1: J = 0
28330    PROCFIND(Q + 1)
28340   ENDIF
28350  LOOP
28360  IF FAIL = 0 AND S > 0 THEN SEEK#1, S - 1: TORN(FM) = BGET(1) <> 10
28370  DCLOSE#1
28380  IF FAIL = 0 THEN WOK(FM) = 1
28390 ENDPROC

28400 REM ## Sets P to the next @ that starts a line, from byte F on, or to S. It
28410 REM goes by bytes, as lines do not tell whether they ended in CR LF.
28420 DEF PROCFIND(F)
28430  P = F: C = 0
28440  SEEK#1, P
28450  DO WHILE P < S AND FAIL = 0
28460   K = C: C = BGET(1)
28470   IF C = 64 AND K = 10 THEN ENDPROC
28480   P = P + 1
28490  LOOP
28500 ENDPROC

28600 REM ## Takes a header apart: HNO, its number, or 0 when it is none, HT$, the
28610 REM time, HA$, the author, HL and HB, the body's lines and bytes, and HS$
28620 REM HD: 1 for the record of a deleted message, which has no subject
28630 DEF PROCHEADER(H$)
28640  LOCAL I
28650  HNO = 0
28660  IF FNFIELDS(H$) = 0 THEN ENDPROC
28670  HT$ = HF$(2): HA$ = HF$(3): HS$ = HF$(0)
28680  HL = FNWHOLE(HF$(4)): HB = FNWHOLE(HF$(5)): I = FNWHOLE(HF$(1))
28690  IF HL = 0 AND HS$ = "" THEN HD = 1 ELSE HD = 0
28700  IF HL >= 0 AND HB >= 0 AND I <= NMAX AND I > 0 THEN HNO = I
28710 ENDPROC

28800 REM ## Whether A$ is a record, with its fields in HF$(1) to HF$(5), and the
28810 REM rest in HF$(0)
28820 DEF FNFIELDS(A$)
28830  LOCAL E, I, P
28840  IF LEFT$(A$, 3) <> "@1|" THEN = 0
28850  P = 4
28860  FOR I = 1 TO 5
28870   E = INSTR(A$, "|", P)
28880   IF E = 0 THEN = 0
28890   HF$(I) = MID$(A$, P, E - P): P = E + 1
28900  NEXT I
28910  HF$(0) = MID$(A$, P)
28920 = 1

29000 REM ## The whole number that A$ is, or -1
29010 DEF FNWHOLE(A$)
29020  LOCAL I
29030  IF A$ = "" OR LEN(A$) > 9 THEN = -1
29040  FOR I = 1 TO LEN(A$)
29050   IF INSTR("0123456789", MID$(A$, I, 1)) = 0 THEN = -1
29060  NEXT I
29070 = VAL(A$)

29100 REM ## The header of message M, also when it is deleted. HNO is 0 when there
29110 REM is none, or with FAIL.
29120 DEF PROCHEAD(M)
29130  PROCOPENAT(M)
29140  DCLOSE#1
29150 ENDPROC

29200 REM ## The header, and the body into BD$(N, 1) to BD$(N, BN(N)). A deleted
29210 REM message is none.
29220 DEF PROCFETCH(N, M)
29230  LOCAL A$
29240  BN(N) = 0
29250  PROCOPENAT(M)
29260  IF HNO > 0 THEN IF HD THEN HNO = 0
29270  IF HNO = 0 THEN DCLOSE#1: ENDPROC
29280  DO WHILE BN(N) < HL AND BN(N) < BMAX AND FAIL = 0
29290   IF EOF(1) THEN EXIT
29300   LINE INPUT#1, A$
29310   IF LEFT$(A$, 1) <> " " THEN EXIT
29320   BN(N) = BN(N) + 1: BD$(N, BN(N)) = MID$(A$, 2)
29330  LOOP
29340  DCLOSE#1
29350  IF FAIL THEN WOK(FM) = 0
29360 ENDPROC

29400 REM ## Leaves the file open after the header of message M
29410 DEF PROCOPENAT(M)
29420  LOCAL H$
29430  HNO = 0
29440  PROCREADY
29450  IF M < 1 OR M > MTOP(FM) THEN ENDPROC
29460  IF MP%(FM, M) = 0 THEN ENDPROC
29470  DOPEN#1, FNWALL$
29480  IF FAIL THEN WOK(FM) = 0: ENDPROC
29490  SEEK#1, ABS(MP%(FM, M)) - 1
29500  LINE INPUT#1, H$
29510  PROCHEADER(H$)
29520  REM Another message there: the file is not the one that was read
29530  IF HNO <> M THEN FAIL = 1
29540  IF FAIL THEN HNO = 0: WOK(FM) = 0
29550 ENDPROC

29600 REM ## Reads the wall again after a failure, or with another card
29610 DEF PROCREADY
29620  FAIL = 0
29630  IF WOK(FM) = 0 THEN PROCSCAN
29640 ENDPROC

29700 REM ## Appends a message with the body of BD$(N, 1) to BD$(N, BN(N)). A$, the
29710 REM author, has no |. HNO is its number, or 0 with FAIL.
29720 DEF PROCPOST(N, A$, S$)
29730  LOCAL B, K
29740  HNO = 0
29750  PROCREADY
29760  IF FAIL THEN ENDPROC
29770  IF MTOP(FM) >= NMAX THEN FAIL = 1: PROCNOTE(FNWALL$ + " is full"): ENDPROC
29780  DO WHILE K < BN(N)
29790   K = K + 1: B = B + LEN(BD$(N, K)) + 2
29800  LOOP
29810  PROCRECORD(N, "@1|" + STR$(MTOP(FM) + 1) + "|" + TIME$ + "|" + A$ + "|" + STR$(BN(N)) + "|" + STR$(B) + "|" + S$, BN(N))
29820  IF FAIL THEN ENDPROC
29830  MTOP(FM) = MTOP(FM) + 1: MCNT(FM) = MCNT(FM) + 1: MP%(FM, MTOP(FM)) = HP + 1: HNO = MTOP(FM)
29840 ENDPROC

29900 REM ## Appends the header H$ and L lines of row N at the offset HP
29910 DEF PROCRECORD(N, H$, L)
29920  LOCAL K
29930  RM = 1
29940  APPEND#1, FNWALL$
29950  IF FAIL THEN WOK(FM) = 0: ENDPROC
29960  IF TORN(FM) THEN PRINT#1
29970  TORN(FM) = 0: HP = LOF(1)
29980  PRINT#1, H$
29990  DO WHILE K < L AND FAIL = 0
30000   K = K + 1
30010   PRINT#1, " "; BD$(N, K)
30020  LOOP
30030  DCLOSE#1
30040  REM A part of it may be in the file, so the next use reads the file again
30050  IF FAIL THEN WOK(FM) = 0
30060 ENDPROC

30100 REM ## Deletes message M, by a record that has its date and author, and no
30110 REM text. HNO is 0 when there is none, or with FAIL.
30120 DEF PROCDELETE(M)
30130  PROCHEAD(M)
30140  IF HNO > 0 THEN IF HD THEN HNO = 0
30150  IF HNO = 0 THEN ENDPROC
30160  PROCRECORD(0, "@1|" + STR$(M) + "|" + HT$ + "|" + HA$ + "|0|0|", 0)
30170  IF FAIL THEN HNO = 0: ENDPROC
30180  MCNT(FM) = MCNT(FM) - 1: MDEL(FM) = MDEL(FM) + 1: MP%(FM, M) = -HP - 1
30190 ENDPROC

30200 REM ## Reads the forums' list, NUMBER|NAME, whose last line of a number counts,
30210 REM and then all their messages. Without the list there is only the wall.
30220 DEF PROCFORUMS
30230  LOCAL A$, D, F$, I, K
30240  FAIL = 0: FT$(1) = "The wall"
30250  F$ = DIR$("", FORUM$)
30260  DCLOSE
30270  IF FAIL = 0 AND F$ <> "" THEN DOPEN#1, FORUM$
30280  DO WHILE FAIL = 0 AND F$ <> ""
30290   IF EOF(1) THEN EXIT
30300   K = K + 1: I = 1
30310   LINE INPUT#1, A$
30320   IF FAIL = 0 THEN I = FNFORUM(A$)
30330   IF I = 0 AND D = 0 THEN D = 1: PROCNOTE(FORUM$ + " is damaged in line " + STR$(K))
30340  LOOP
30350  DCLOSE
30360  IF FAIL THEN PROCNOTE(FORUM$ + " cannot be read")
30370  K = 0
30380  FOR I = 1 TO FMAX
30390   IF FAIL THEN FT$(I) = ""
30400   IF FT$(I) <> "" THEN K = K + 1
30410  NEXT I
30420  IF K = 0 THEN FT$(1) = "The wall": K = 1
30430  FOR FM = FMAX TO 1 STEP -1
30440   IF FT$(FM) <> "" THEN PROCSCAN
30450  NEXT FM
30460  FCNT = K: FM = FNFIRST: SF = FM
30470 ENDPROC

30500 REM ## Takes a line of the list, and is 0 for a damaged one
30510 DEF FNFORUM(A$)
30520  LOCAL F, I
30530  IF TRIM$(A$) = "" THEN = 1
30540  F = FNWHOLE(LEFT$(A$, 1)): A$ = TRIM$(MID$(A$, 2))
30550  IF F < 1 OR F > FMAX OR LEFT$(A$, 1) <> "|" THEN = 0
30560  A$ = TRIM$(MID$(A$, 2))
30570  IF LEN(A$) > 30 THEN = 0
30580  DO WHILE I < LEN(A$)
30590   I = I + 1
30600   IF (ASC(MID$(A$, I, 1)) AND 127) < 32 THEN = 0
30610  LOOP
30620  FT$(F) = A$
30630 = 1

30700 REM ## The file of forum FM
30710 DEF FNWALL$
30720  IF FM = 1 THEN = WALL$
30730 = FPRE$ + "0" + STR$(FM) + ".MSG"

31000 REM ### The log: the time, the channel, the caller. N is 0 for the sysop.
31010 DEF PROCLOG(N, A$)
31020  IF N = 0 THEN PROCADD("-  " + FNPAD$("sysop", 15) + "  " + A$) ELSE PROCADD(STR$(N) + "  " + FNPAD$(AD$(N), 15) + "  " + A$)
31030  IF SCRN = 0 AND N > 0 THEN PRINT MID$(LG$(LT MOD LGN), 12)
31040 ENDPROC

31100 REM ## A remark of the server's own
31110 DEF PROCNOTE(A$)
31120  PROCADD("-  " + FNPAD$("board", 15) + "  " + A$)
31130  IF SCRN = 0 THEN PRINT A$
31140 ENDPROC

31200 REM ##
31210 DEF PROCADD(A$)
31220  LT = LT + 1: LG$(LT MOD LGN) = FNPAD$(TIME$, 19) + "  " + A$: RL = 1
31230 ENDPROC

31300 REM ##
31310 DEF PROCSTARTLOG: PROCADD("-  " + FNPAD$("board", 15) + "  started, " + VER$): ENDPROC

31400 REM ## A$ in K characters
31410 DEF FNPAD$(A$, K) = LEFT$(A$ + STRING$(K, " "), K)

31500 REM ## Writes the new lines to the log file, W microseconds after the last
31510 REM write or later. After a failure the next try is a minute later, and
31520 REM QUIET keeps the errors out of the log.
31530 DEF PROCSAVELOG(W)
31540  LOCAL K
31550  IF LW = LT OR LOGF$ = "" OR TI - TW < W THEN ENDPROC
31560  TW = TI: QUIET = 1: FAIL = 0: K = LW
31570  APPEND#1, LOGF$
31580  IF FAIL = 0 THEN
31590   IF LT - K > LGN THEN PRINT#1, "("; LT - K - LGN; " lines are lost)": K = LT - LGN
31600   DO WHILE K < LT AND FAIL = 0
31610    K = K + 1: PRINT#1, LG$(K MOD LGN)
31620   LOOP
31630   DCLOSE#1
31640  ENDIF
31650  QUIET = 0
31660  IF FAIL = 0 THEN LW = LT: LERR = 0: WT = 1000000: ENDPROC
31670  WT = 60000000
31680  IF LERR = 0 THEN LERR = 1: PROCNOTE(LOGF$ + " cannot be written")
31690 ENDPROC

31700 REM ## The board's IP address
31710 DEF FNIP$
31720  LOCAL A
31730  A = PEEK(0xFFFFFFB0)
31740 = STR$((A >> 24) AND 255) + "." + STR$((A >> 16) AND 255) + "." + STR$((A >> 8) AND 255) + "." + STR$(A AND 255)

32000 REM ### The users' store. UCNT: the users, UOK: 1 when all were read, UTORN: 1
32010 REM when the file does not end in a LF. UNO is the user of the last record,
32020 REM 0 for a bad one, and -1 for one too many. FAIL is as in the store. A
32030 REM file that cannot be read is not an empty one, or anyone could register
32040 REM a name that is taken.
32050 DEF PROCUSERS
32060  LOCAL A$, D, F$, K, S
32070  UOK = 0: UTORN = 0: FAIL = 0
32080  F$ = DIR$("", USER$)
32090  DCLOSE
32100  IF FAIL = 0 AND F$ = "" AND UCNT = 0 THEN UOK = 1: ENDPROC
32110  IF FAIL = 0 THEN DOPEN#1, USER$
32120  IF FAIL THEN PROCNOTE("The users cannot be read"): ENDPROC
32130  UCNT = 0
32140  DO WHILE FAIL = 0
32150   IF EOF(1) THEN EXIT
32160   K = K + 1
32170   LINE INPUT#1, A$
32180   IF FAIL = 0 THEN PROCUSER(A$)
32190   IF UNO < 1 AND D = 0 THEN D = 1: PROCNOTE(USER$ + FNWRONG$(K))
32200  LOOP
32210  S = LOF(1)
32220  IF FAIL = 0 AND S > 0 THEN SEEK#1, S - 1: UTORN = BGET(1) <> 10
32230  DCLOSE#1
32240  IF FAIL THEN PROCNOTE("The users cannot be read") ELSE UOK = 1
32250 ENDPROC

32300 REM ##
32310 DEF FNWRONG$(K)
32320  IF UNO < 0 THEN = " has more than " + STR$(UMAX) + " users"
32330 = " is damaged in line " + STR$(K)

32400 REM ## Takes a record: a new user, or a change of one
32410 DEF PROCUSER(A$)
32420  LOCAL I
32430  UNO = 0
32440  IF FNFIELDS(A$) = 0 THEN ENDPROC
32450  I = FNWHOLE(HF$(4))
32460  IF HF$(1) = "" OR I < 1 OR HF$(3) <> "U" AND HF$(3) <> "L" THEN ENDPROC
32470  IF FNHEX(HF$(5), 32) = 0 OR FNHEX(HF$(0), 64) = 0 THEN ENDPROC
32480  UNO = FNUSER(HF$(1))
32490  IF UNO = 0 AND UCNT >= UMAX THEN UNO = -1: ENDPROC
32500  IF UNO = 0 THEN UCNT = UCNT + 1: UNO = UCNT
32510  UN$(UNO) = HF$(1): UD$(UNO) = HF$(2): UF$(UNO) = HF$(3)
32520  UI(UNO) = I
32530  FOR I = 0 TO 3: US%(UNO, I) = FNWORD(MID$(HF$(5), 8 * I + 1, 8)): NEXT I
32540  FOR I = 0 TO 7: UH%(UNO, I) = FNWORD(MID$(HF$(0), 8 * I + 1, 8)): NEXT I
32550 ENDPROC

32600 REM ## The salt and the hash of user K in hex, as their record has them
32610 DEF FNUSALT$(K)
32620  LOCAL A$, I
32630  FOR I = 0 TO 3: A$ = A$ + HEX$(US%(K, I)): NEXT I
32640 = A$
32650 DEF FNUHASH$(K)
32660  LOCAL A$, I
32670  FOR I = 0 TO 7: A$ = A$ + HEX$(UH%(K, I)): NEXT I
32680 = A$

32700 REM ## Whether A$ is K hex digits, in capitals
32710 DEF FNHEX(A$, K)
32720  LOCAL I
32730  IF LEN(A$) <> K THEN = 0
32740  FOR I = 1 TO K STEP 8
32750   IF HEX$(FNWORD(MID$(A$, I, 8))) <> MID$(A$, I, 8) THEN = 0
32760  NEXT I
32770 = 1

32800 REM ## The number of the user A$, or 0. A FOR would run once with no users.
32810 DEF FNUSER(A$)
32820  LOCAL I
32830  DO WHILE I < UCNT
32840   I = I + 1
32850   IF UN$(I) = A$ THEN = I
32860  LOOP
32870 = 0

32900 REM ## Reads the users again after a failure
32910 DEF PROCUREADY
32920  FAIL = 0
32930  IF UOK = 0 THEN PROCUSERS
32940 ENDPROC

33000 REM ## Writes a record, for a new user A$ or a change. UNO is the user, or 0
33010 REM with FAIL. I, S$, and H$ are the hash's iterations and salt, and the hash.
33020 DEF PROCPUTUSER(A$, D$, F$, I, S$, H$)
33030  PROCUREADY
33040  UNO = 0
33050  IF FAIL THEN ENDPROC
33060  IF FNUSER(A$) = 0 AND UCNT >= UMAX THEN FAIL = 1: PROCNOTE(USER$ + " is full"): ENDPROC
33070  APPEND#1, USER$
33080  IF FAIL THEN UOK = 0: ENDPROC
33090  IF UTORN THEN PRINT#1
33100  UTORN = 0: A$ = "@1|" + A$ + "|" + D$ + "|" + F$ + "|" + STR$(I) + "|" + S$ + "|" + H$
33110  PRINT#1, A$
33120  DCLOSE#1
33130  REM A part of it may be in the file, so the next use reads the file again
33140  IF FAIL THEN UOK = 0: ENDPROC
33150  PROCUSER(A$)
33160 ENDPROC

33200 REM ## A word of the board's random numbers, or of RND where that reads 0
33210 DEF FNRANDOM
33220  LOCAL X
33230  X = PEEK(0xFFFFFF52)
33240  IF X = 0 THEN = INT(RND(1) * 2 ^ 32) - 2 ^ 31
33250 = X

33300 REM ##
33310 DEF FNSALT$
33320  LOCAL A$, K
33330  K = RND(0)
33340  FOR K = 1 TO 4: A$ = A$ + HEX$(FNRANDOM): NEXT K
33350 = A$

33400 REM ## 10 letters and digits, without those that look alike
33410 DEF FNPASSWORD$
33420  LOCAL A$, K
33430  K = RND(0)
33440  FOR K = 1 TO 10: A$ = A$ + MID$("abcdefghjkmnpqrstuvwxyz23456789", (FNRANDOM AND 0x7FFFFFFF) MOD 31 + 1, 1): NEXT K
33450 = A$

34000 REM ### The error handler. It never touches the card, as an error in it
34010 REM stops the program. A failure of the card or the network has a DS$.
34020 FAIL = 1
34030 IF ER = 4 OR ER = 5 OR ER = 112 OR ER = 113 THEN E$ = DS$ ELSE E$ = ERR$(ER)
34040 IF QUIET = 0 THEN PROCNOTE(E$ + " in " + STR$(EL))
34050 REM RUN drops the caller, and reads the card again
34060 IF TI - ET > ETIME THEN ET = TI: EC = 0
34070 EC = EC + 1
34080 IF EC > EMAX THEN PROCNOTE("Too many errors, the server starts again"): RUN
34090 RESUME NEXT

35000 REM ### The hash of a password: PBKDF2 with HMAC-SHA-256, of 32 bytes. Row N
35010 REM is a channel, or 0 for the sysop. PROCHASH starts it, with the password
35020 REM P$ of up to 64 characters, the salt S$ of 32 hex digits, and I
35030 REM iterations, and PROCSLICE goes on until KN(N) is 0. FNDIGEST$ is it.
35040 DEF PROCHASH(N, P$, S$, I)
35050  LOCAL J, K
35060  PROCPAD(P$, 0x36363636)
35070  FOR K = 0 TO 7: KI%(N, K) = SH%(K): NEXT K
35080  PROCPAD(P$, 0x5C5C5C5C)
35090  FOR K = 0 TO 7: KO%(N, K) = SH%(K): NEXT K
35100  REM The first iteration: the salt and the number 1, with the inner key
35110  FOR K = 0 TO 15: SW%(K) = 0: NEXT K
35120  FOR K = 0 TO 3: SW%(K) = FNWORD(MID$(S$, 8 * K + 1, 8)): NEXT K
35130  SW%(4) = 1: SW%(5) = 0x80000000: SW%(15) = 672
35140  FOR K = 0 TO 7: SH%(K) = KI%(N, K): NEXT K
35150  J = FNSHA(N, 0)
35160  REM and its digest, with the outer key
35170  FOR K = 0 TO 7: SW%(K) = SH%(K): SH%(K) = KO%(N, K): NEXT K
35180  PROCPADDING
35190  J = FNSHA(N, 0)
35200  FOR K = 0 TO 7: KU%(N, K) = SH%(K): KT%(N, K) = SH%(K): NEXT K
35210  KN(N) = I - 1
35220 ENDPROC

35300 REM ## Iterations for up to about 10 ms, and one at least
35310 DEF PROCSLICE(N)
35320  LOCAL J, T
35330  T = TI: PROCPADDING
35340  DO WHILE KN(N) > 0 AND TI - T < 8000
35350   J = FNSHA(N, 1): KN(N) = KN(N) - 1
35360  LOOP
35370 ENDPROC

35400 REM ##
35410 DEF FNDIGEST$(N)
35420  LOCAL A$, K
35430  FOR K = 0 TO 7: A$ = A$ + HEX$(KT%(N, K)): NEXT K
35440 = A$

35500 REM ## The state after the password's block, each byte of it XOR X's
35510 DEF PROCPAD(P$, X)
35520  LOCAL J, K
35530  P$ = P$ + STRING$(64 - LEN(P$), CHR$(0))
35540  FOR K = 0 TO 15
35550   J = 4 * K + 1
35560   SW%(K) = X XOR (ASC(MID$(P$, J, 1)) << 24 OR ASC(MID$(P$, J + 1, 1)) << 16 OR ASC(MID$(P$, J + 2, 1)) << 8 OR ASC(MID$(P$, J + 3, 1)))
35570  NEXT K
35580  FOR K = 0 TO 7: SH%(K) = SI%(K): NEXT K
35590  J = FNSHA(0, 0)
35600 ENDPROC

35700 REM ## The rest of a block after a digest: the end, and the bits with the key's
35710 DEF PROCPADDING
35720  LOCAL K
35730  SW%(8) = 0x80000000: SW%(15) = 768
35740  FOR K = 9 TO 14: SW%(K) = 0: NEXT K
35750 ENDPROC

35800 REM ## The word of 8 hex digits
35810 DEF FNWORD(A$)
35820  LOCAL X
35830  X = VAL("0x" + A$)
35840  IF X >= 2 ^ 31 THEN X = X - 2 ^ 32
35850 = X

35900 REM ## SHA-256's constants. COMPILE came with V3.4: without it the same lines
35910 REM run, at about a tenth of the speed, and COMPILE is a Syntax error, 11.
35920 DEF PROCSTARTHASH
35930  LOCAL A$, K
35940  RESTORE 36590
35950  FOR K = 0 TO 7: READ A$: SI%(K) = FNWORD(A$): NEXT K
35960  FOR K = 0 TO 63: READ A$: SK%(K) = FNWORD(A$): NEXT K
35970  QUIET = 1: FAIL = 0
35980  COMPILE FNSHA
35990  QUIET = 0
36000  IF FAIL THEN IF ER <> 11 THEN PROCNOTE("The hash is slow: " + ERR$(ER))
36010  FAIL = 0: EC = 0
36020 ENDPROC

36100 REM ## SHA-256 of the block SW%(0) to SW%(15), from the state SH% to the next.
36110 REM With XM% = 1 it is an iteration of row XN%: it takes KU% with the inner
36120 REM key, then that digest with the outer one, which is the new KU%, and
36130 REM adds it to KT%. It calls nothing and has no LOCAL, for COMPILE.
36140 REM SHA-256 adds modulo 2^32, which BASIC does not: a sum too large for a
36150 REM word is an error in a variable with %. So XQ has the whole sum, and less
36160 REM the nearest multiple of 2^32, 4294967296, it is a word with its sign.
36170 DEF FNSHA(XN%, XM%)
36180  XP% = XM%
36190  IF XM% = 1 THEN
36200   FOR XI% = 0 TO 7: SW%(XI%) = KU%(XN%, XI%): SH%(XI%) = KI%(XN%, XI%): NEXT XI%
36210  ENDIF
36220  DO
36230   FOR XI% = 16 TO 63
36240    XA% = SW%(XI% - 15): XE% = SW%(XI% - 2)
36250    XS% = (XA% >> 7 OR XA% << 25) XOR (XA% >> 18 OR XA% << 14) XOR XA% >> 3
36260    XT% = (XE% >> 17 OR XE% << 15) XOR (XE% >> 19 OR XE% << 13) XOR XE% >> 10
36270    XQ = SW%(XI% - 16) + XS% + SW%(XI% - 7) + XT%
36280    SW%(XI%) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
36290   NEXT XI%
36300   XA% = SH%(0): XB% = SH%(1): XC% = SH%(2): XD% = SH%(3)
36310   XE% = SH%(4): XF% = SH%(5): XG% = SH%(6): XH% = SH%(7)
36320   FOR XI% = 0 TO 63
36330    XS% = (XE% >> 6 OR XE% << 26) XOR (XE% >> 11 OR XE% << 21) XOR (XE% >> 25 OR XE% << 7)
36340    XQ = XH% + XS% + (XG% XOR XE% AND (XF% XOR XG%)) + SK%(XI%) + SW%(XI%)
36350    XS% = (XA% >> 2 OR XA% << 30) XOR (XA% >> 13 OR XA% << 19) XOR (XA% >> 22 OR XA% << 10)
36360    XR = XQ + XS% + (XA% AND XB% OR XC% AND (XA% OR XB%))
36370    XQ = XQ + XD%
36380    XH% = XG%: XG% = XF%: XF% = XE%: XE% = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
36390    XD% = XC%: XC% = XB%: XB% = XA%: XA% = XR - INT(XR / 4294967296 + 0.5) * 4294967296
36400   NEXT XI%
36410   XQ = SH%(0) + XA%: SH%(0) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
36420   XQ = SH%(1) + XB%: SH%(1) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
36430   XQ = SH%(2) + XC%: SH%(2) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
36440   XQ = SH%(3) + XD%: SH%(3) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
36450   XQ = SH%(4) + XE%: SH%(4) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
36460   XQ = SH%(5) + XF%: SH%(5) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
36470   XQ = SH%(6) + XG%: SH%(6) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
36480   XQ = SH%(7) + XH%: SH%(7) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
36490   IF XP% = 0 THEN EXIT
36500   REM The inner digest: its block again with the outer key
36510   XP% = 0
36520   FOR XI% = 0 TO 7: SW%(XI%) = SH%(XI%): SH%(XI%) = KO%(XN%, XI%): NEXT XI%
36530  LOOP
36540  IF XM% = 1 THEN
36550   FOR XI% = 0 TO 7: KU%(XN%, XI%) = SH%(XI%): KT%(XN%, XI%) = KT%(XN%, XI%) XOR SH%(XI%): NEXT XI%
36560  ENDIF
36570 = 0
36580 REM The first state, and the constants of the 64 rounds
36590 DATA 6A09E667, BB67AE85, 3C6EF372, A54FF53A, 510E527F, 9B05688C, 1F83D9AB, 5BE0CD19
36600 DATA 428A2F98, 71374491, B5C0FBCF, E9B5DBA5, 3956C25B, 59F111F1, 923F82A4, AB1C5ED5
36610 DATA D807AA98, 12835B01, 243185BE, 550C7DC3, 72BE5D74, 80DEB1FE, 9BDC06A7, C19BF174
36620 DATA E49B69C1, EFBE4786, 0FC19DC6, 240CA1CC, 2DE92C6F, 4A7484AA, 5CB0A9DC, 76F988DA
36630 DATA 983E5152, A831C66D, B00327C8, BF597FC7, C6E00BF3, D5A79147, 06CA6351, 14292967
36640 DATA 27B70A85, 2E1B2138, 4D2C6DFC, 53380D13, 650A7354, 766A0ABB, 81C2C92E, 92722C85
36650 DATA A2BFE8A1, A81A664B, C24B8B70, C76C51A3, D192E819, D6990624, F40E3585, 106AA070
36660 DATA 19A4C116, 1E376C08, 2748774C, 34B0BCB5, 391C0CB3, 4ED8AA4A, 5B9CCA4F, 682E6FF3
36670 DATA 748F82EE, 78A5636F, 84C87814, 8CC70208, 90BEFFFA, A4506CEB, BEF9A3F7, C67178F2

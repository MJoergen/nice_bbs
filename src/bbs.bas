10000 REM nice_bbs, a bulletin board system for the NICE platform (PLAN.md).
10010 REM It needs NiceMon V3.3.1 or later. RUN "/BBS/BBS" starts it, and Q on
10020 REM the keyboard stops it.

10100 REM ## The settings. A line typed after a LOAD changes one for the run.
10110 VER$ = "V0.5"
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
10280 REM wall. The users' file, the most users, the file of the messages that they
10285 REM have seen, and the log file, or "" for none.
10290 USER$ = "USERS.TXT": UMAX = 100: SEEN$ = "SEEN.TXT"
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
10870 DIM BN(NCH), BD$(NCH, BMAX), HF$(6)

10900 REM ## The users: the name, the date of the registration, U or L for a locked
10910 REM one, the hash's iterations, salt, and hash, and the wrong passwords. The
10920 REM salt and hash are words, as a string takes a word for each character.
10930 DIM UN$(UMAX), UD$(UMAX), UF$(UMAX), UI(UMAX), US%(UMAX, 3), UH%(UMAX, 7), WR(UMAX): UCNT = 0

11000 REM ## The sessions. ST: what a line is, 1 the name, 2 a command, 3 a subject,
11010 REM 4 a line of a body, 0 nothing, as the session is over, and at a login 5
11020 REM to 9, at PROCYESNO. NA$: the name. UR: the user's number after the login.
11030 DIM ST(NCH), NA$(NCH), SU$(NCH), UR(NCH), PW$(NCH), SL$(NCH), TR(NCH), HJ(NCH), HW(NCH), CF(NCH), LP(NCH)
11035 REM LR: the message read last, RE: the one that the post being written answers
11036 DIM LR(NCH), RE(NCH)
11037 REM SN%(K, F): 1 more than the mark of user K in forum F, the last message that
11038 REM counts as seen, or 0 for none. SC: 1 when a call moved a mark.
11039 DIM SN%(UMAX, FMAX), SC(NCH)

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
11350 TRAP 36000
11360 PROCSTARTHASH: PROCSTARTLOG: PROCFORUMS: PROCUSERS: PROCSEENS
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
11515 FOR N = 1 TO NCH: PROCPUTSEEN(N): NEXT N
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
13330  IF INSTR("STE", K$) > 0 THEN KM$ = K$: KD$ = ""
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

13700 REM ## Asks for the name of forum F, in KD$, while KM$ is N. An empty one hides
13710 REM the forum, after a Y while KM$ is H. KM: its number.
13720 DEF PROCEDITFORUM(F)
13730  IF F < 1 OR F > FMAX THEN KT$ = "A forum has a number from 1 to " + STR$(FMAX) + ".": ENDPROC
13740  PROCFREADY
13750  IF FAIL THEN PROCFORUMSFAIL: ENDPROC
13760  KM$ = "N": KM = F: KD$ = FT$(F)
13770 ENDPROC

13800 REM ##
13810 DEF PROCFORUMSFAIL
13820  KT$ = "The card failed. The forums cannot be changed now."
13830 ENDPROC

13900 REM ## A key of the name. A cursor key starts with ESC too, but has [ behind it
13910 REM at once, and is dropped.
13920 DEF PROCNAMEKEY(K$, C)
13930  IF C = 27 THEN
13940   GET K$
13950   IF K$ = "[" THEN KE = 2 ELSE KM$ = "": KE = 0
13960  ENDPROC
13970 ENDIF
13980 IF (C = 8 OR C = 127) AND KD$ <> "" THEN KD$ = LEFT$(KD$, LEN(KD$) - 1)
13990 IF (C AND 127) >= 32 AND C <> 127 AND LEN(KD$) < 30 THEN KD$ = KD$ + K$
14000 IF C = 13 OR C = 10 THEN KM$ = "": PROCNAMED(KM, TRIM$(KD$))
14010 ENDPROC

14100 REM ##
14110 DEF PROCNAMED(F, A$)
14120  IF A$ = FT$(F) THEN ENDPROC
14130  IF A$ <> "" THEN PROCNAMEFORUM(F, A$): ENDPROC
14140  IF FCNT < 2 THEN KT$ = "The last forum cannot be hidden.": ENDPROC
14150  KM$ = "H": KQ$ = "Hide forum " + FNFORUM$(F)
14160 ENDPROC

14200 REM ##
14210 DEF PROCNAMEFORUM(F, A$)
14220  PROCPUTFORUM(F, A$)
14230  IF FAIL THEN PROCFORUMSFAIL: ENDPROC
14240  IF A$ = "" THEN KT$ = "is hidden" ELSE KT$ = "is now " + A$
14250  PROCLOG(0, "forum " + STR$(F) + " " + KT$)
14260  KT$ = "Forum " + STR$(F) + " " + KT$ + ".": RS = 1
14270  IF FT$(SF) = "" THEN SF = FNFIRST: PG = 0
14280 ENDPROC

15000 REM ### The sysop's keys and screen. VW: what the rows from MR on show, 0 the
15010 REM messages of forum SF and the log, 1 a message, 2 the log alone, 3 the
15020 REM users and the log, 4 the forums and the log. KM$: the command whose
15030 REM number KD$ gathers, or the question, Y to delete message KM, Z for a new
15040 REM password of user KM, and X to stop.
15050 REM KT$: an answer. The main loop draws what a key changed.
15060 DEF PROCKEY(K$)
15070  LOCAL A$, C
15080  IF K$ = CHR$(3) THEN DONE = 1: ENDPROC
15090  IF PU > 0 THEN ENDPROC
15100  A$ = K$: K$ = UPPER$(K$): C = ASC(K$)
15110  IF SCRN = 0 THEN DONE = K$ = "Q": ENDPROC
15120  IF FNINESC(C) THEN ENDPROC
15130  KT$ = "": RB = 1
15140  IF VW = 1 THEN PROCMORE: ENDPROC
15150  IF KM$ = "N" THEN PROCNAMEKEY(A$, C): ENDPROC
15160  IF KM$ <> "" THEN PROCGATHER(K$, C): ENDPROC
15170  IF INSTR("LUF", K$) > 0 THEN PROCSWITCH(INSTR("LUF", K$) + 1): ENDPROC
15180  IF VW = 3 THEN PROCUSERKEY(K$): ENDPROC
15190  IF VW = 4 THEN PROCFORUMKEY(K$): ENDPROC
15200  ON INSTR("NPQDRT", K$) GOTO 15220, 15230, 15240, 15250, 15250, 15250
15210 ENDPROC
15220 PROCOLDER: ENDPROC
15230 PROCNEWER: ENDPROC
15240 PROCQUERYSTOP: ENDPROC
15250 KM$ = K$: KD$ = ""
15260 ENDPROC

15300 REM ## Shows V in place of the messages, or them again
15310 DEF PROCSWITCH(V)
15320  IF VW = V THEN VW = 0 ELSE VW = V
15330 UG = 0: PROCFRAME: ENDPROC

15400 REM ## Whether the key is the rest of ESC [ A and so on, a cursor key
15410 DEF FNINESC(C)
15420  IF KE = 2 THEN
15430   IF C >= 64 THEN KE = 0
15440  = 1
15450 ENDIF
15460 IF KE = 1 AND C = 91 THEN KE = 2: = 1
15470 IF C = 27 THEN KE = 1 ELSE KE = 0
15480 = 0

15500 REM ## A key of a number or of the answer to a question
15510 DEF PROCGATHER(K$, C)
15520  LOCAL A$
15530  IF C = 27 THEN KM$ = "": ENDPROC
15540  IF INSTR("XYZH", KM$) > 0 THEN
15550   IF K$ = "N" THEN KM$ = ""
15560   IF K$ <> "Y" THEN ENDPROC
15570   A$ = KM$: KM$ = ""
15580   IF A$ = "X" THEN DONE = 1
15590   IF A$ = "Y" THEN PROCREMOVE(KM)
15600   IF A$ = "Z" THEN PROCSTARTRESET(KM)
15610   IF A$ = "H" THEN PROCNAMEFORUM(KM, "")
15620  ENDPROC
15630 ENDIF
15640 IF C >= 48 AND C <= 57 AND LEN(KD$) < 5 THEN KD$ = KD$ + K$
15650 IF (C = 8 OR C = 127) AND KD$ <> "" THEN KD$ = LEFT$(KD$, LEN(KD$) - 1)
15660 IF C <> 13 AND C <> 10 THEN ENDPROC
15670 A$ = KM$: KM$ = ""
15680 IF KD$ = "" THEN ENDPROC
15690 ON INSTR("DRTKCSE", A$) GOTO 15700, 15710, 15720, 15730, 15740, 15750, 15760
15700 PROCQUERYDELETE(VAL(KD$)): ENDPROC
15710 PROCVIEW(VAL(KD$)): ENDPROC
15720 PROCTHROW(VAL(KD$)): ENDPROC
15730 PROCLOCK(VAL(KD$)): ENDPROC
15740 PROCQUERYRESET(VAL(KD$)): ENDPROC
15750 PROCSHOWFORUM(VAL(KD$)): ENDPROC
15760 PROCEDITFORUM(VAL(KD$))
15770 ENDPROC

15800 REM ##
15810 DEF PROCQUERYSTOP
15820  LOCAL I, K
15830  FOR I = 1 TO NCH: K = K + UP(I): NEXT I
15840  IF K = 0 THEN DONE = 1 ELSE KM$ = "X": KQ$ = "Callers are on: " + STR$(K) + ". Stop the server"
15850 ENDPROC

15900 REM ##
15910 DEF PROCQUERYDELETE(M)
15920  PROCHEAD(M)
15930  IF FNNONE(M) THEN ENDPROC
15940  IF HD THEN KT$ = "Message " + STR$(M) + " is deleted already.": ENDPROC
15950  KM$ = "Y": KM = M
15960  KQ$ = ", by " + HA$
15970  KQ$ = "Delete message " + STR$(M) + ", " + CHR$(34) + LEFT$(HS$, 47 - LEN(KQ$)) + CHR$(34) + KQ$
15980 ENDPROC

16000 REM ##
16010 DEF PROCREMOVE(M)
16020  PROCDELETE(M)
16030  IF FNNONE(M) THEN ENDPROC
16040  PROCLOG(0, "deleted message " + FNNUMBER$(M))
16050 ENDPROC

16100 REM ## Whether the store gave no message M, with the answer that tells so
16110 DEF FNNONE(M)
16120  IF FAIL THEN KT$ = "The card failed. The messages cannot be read or changed now.": = 1
16130  IF HNO = 0 THEN KT$ = "There is no message " + STR$(M) + ".": = 1
16140 = 0

16200 REM ##
16210 DEF PROCTHROW(N)
16220  IF N < 1 OR N > NCH THEN KT$ = "There is no channel " + STR$(N) + ".": ENDPROC
16230  IF UP(N) = 0 THEN KT$ = "There is no caller on channel " + STR$(N) + ".": ENDPROC
16240  IF ST(N) = 0 THEN KT$ = "The caller on channel " + STR$(N) + " is leaving already.": ENDPROC
16250  PROCTHROWOUT(N)
16260 ENDPROC

16300 REM ## The messages' rows start at message PG, or at the latest when PG is 0,
16310 REM and end at PB
16320 DEF PROCOLDER
16330  LOCAL M
16340  M = FNBELOW(PB - 1)
16350  IF VW = 0 AND M > 0 THEN PG = M: RM = 1
16360 ENDPROC

16400 REM ##
16410 DEF PROCNEWER
16420  LOCAL K
16430  IF VW <> 0 OR PG = 0 THEN ENDPROC
16440  RM = 1
16450  DO WHILE K < MROWS AND PG < MTOP(FM)
16460   PG = PG + 1
16470   IF MP%(FM, PG) <> 0 THEN K = K + 1
16480  LOOP
16490  IF PG >= MTOP(FM) THEN PG = 0
16500 ENDPROC

16600 REM ## The highest message up to M, also a deleted one, or 0
16610 DEF FNBELOW(M)
16620  DO WHILE M > 0
16630   IF MP%(FM, M) <> 0 THEN = M
16640   M = M - 1
16650  LOOP
16660 = 0

16700 REM ## A message, in pages if it has more lines than the rows. V1$ and V2$
16710 REM keep its header, as the callers read others.
16720 DEF PROCVIEW(M)
16730  PROCFETCH(0, M)
16740  IF FNNONE(M) THEN ENDPROC
16750  V1$ = " MESSAGE " + STR$(M) + ", by " + HA$ + ", " + LEFT$(HT$, 16)
16755  IF HR > 0 THEN V1$ = V1$ + ", a reply to " + STR$(HR)
16760  V2$ = " Subject: " + HS$
16770  VW = 1: VB = 0
16780  PROCPAGE
16790 ENDPROC

16800 REM ##
16810 DEF PROCPAGE
16820  LOCAL R
16830  PROCROW(MR, V1$): PROCROW(MR + 1, LEFT$(V2$, 79))
16840  FOR R = MR + 2 TO 28
16850   VB = VB + 1
16860   IF VB <= BN(0) THEN PROCROW(R, " " + BD$(0, VB)) ELSE PROCROW(R, "")
16870  NEXT R
16880 ENDPROC

16900 REM ##
16910 DEF PROCMORE
16920  IF VB < BN(0) THEN PROCPAGE ELSE VW = 0: PROCFRAME
16930 ENDPROC

17000 REM ## The whole screen. GR: the row of the log's title.
17010 DEF PROCFRAME
17020  LOCAL R
17030  CURSOR OFF
17040  MR = 6 + NCH: GR = MR
17050  IF VW <> 2 THEN GR = MR + FNROWS + 4
17060  PROCROW(0, FNPAD$(" NICE BBS " + VER$, 26) + FNIP$ + " port " + STR$(PORT))
17070  PROCROW(1, "")
17080  PROCROW(3, " CH STATE      NAME             ADDRESS          SINCE     IDLE   LAST")
17090  PROCRULE(4): PROCROW(5 + NCH, "")
17100  IF VW <> 2 THEN
17110   IF VW = 0 THEN PROCROW(MR + 1, "   NO  DATE             AUTHOR           LINES  SUBJECT")
17120   IF VW = 3 THEN PROCROW(MR + 1, "   NO  NAME             REGISTERED        STATE    WRONG")
17130   IF VW = 4 THEN PROCROW(MR + 1, "   NO  NAME                            MESSAGES  DELETED  FILE")
17140   PROCRULE(MR + 2): PROCROW(GR - 1, "")
17150  ENDIF
17160  PROCROW(GR, " LOG"): PROCRULE(GR + 1)
17170  PROCRULE(29)
17180  IF VW = 0 OR VW = 2 THEN PROCROW(30, " D Delete  R Read  T Throw out  N/P Page  F Forums  U Users  L Log  Q Quit")
17190  IF VW = 3 THEN PROCROW(30, " K Lock/unlock  C Password  T Throw out  N/P Page  U Messages  L Log  Q Quit")
17200  IF VW = 4 THEN PROCROW(30, " S Show  E Name  T Throw out  F Messages  U Users  L Log  Q Quit")
17210  CK$ = "": TS = 0: RS = 1: RM = 1: RL = 1: RB = 1
17220 ENDPROC

17300 REM ##
17310 DEF FNROWS
17320  IF VW = 4 THEN = FMAX
17330 = MROWS

17400 REM ##
17410 DEF PROCRULE(R): CHAR 0, R, STRING$(80, "-"): ENDPROC
17420 DEF PROCROW(R, A$): CHAR 0, R, FNPAD$(A$, 80): ENDPROC

17500 REM ## Draws what changed. The clock is looked at 5 times a second.
17510 DEF PROCDRAW
17520  IF TI - TS > 200000 THEN PROCTICK
17530  IF RS THEN PROCSESSIONS
17540  IF RS AND VW = 4 THEN PROCFORUMROWS
17550  IF RS AND VW = 3 THEN PROCUSERROWS
17560  RS = 0
17570  IF RM AND VW = 0 THEN RM = 0: PROCMESSAGES
17580  IF RL AND VW <> 1 THEN RL = 0: PROCLOGROWS
17590  IF RB THEN RB = 0: PROCBOTTOM
17600 ENDPROC

17700 REM ##
17710 DEF PROCTICK
17720  LOCAL A$
17730  TS = TI: A$ = TIME$
17740  IF A$ = CK$ THEN ENDPROC
17750  IF LEFT$(A$, 10) <> LEFT$(CK$, 10) AND CK$ <> "" THEN TODAY = 0
17760  CK$ = A$: RS = 1
17770  CHAR 60, 0, A$
17780 ENDPROC

17800 REM ##
17810 DEF PROCSESSIONS
17820  LOCAL I, K, S$
17830  FOR I = 1 TO NCH
17840   S$ = " " + FNPAD$(STR$(I), 3)
17850   IF UP(I) THEN
17860    K = K + 1
17870    S$ = S$ + FNPAD$(FNSTATE$(I), 11) + FNPAD$(NA$(I), 17) + FNPAD$(AD$(I), 17)
17880    S$ = S$ + FNPAD$(SI$(I), 10) + FNPAD$(FNIDLE$(I), 7) + LEFT$(LA$(I), 13)
17890   ELSE
17900    S$ = S$ + "free"
17910   ENDIF
17920   PROCROW(4 + I, S$)
17930  NEXT I
17940  PROCROW(2, FNPAD$(" SESSIONS", 57) + "on " + STR$(K) + " of " + STR$(NCH) + ", today " + STR$(TODAY))
17950 ENDPROC

18000 REM ## Without the messages it does not try the card, which a command does
18010 DEF PROCMESSAGES
18020  LOCAL K, M, S$
18030  M = PG: PB = 0
18040  IF M = 0 THEN M = MTOP(FM)
18050  FOR K = 1 TO MROWS
18060   M = FNBELOW(M): S$ = ""
18070   IF WOK(FM) AND M > 0 THEN PROCHEAD(M): S$ = FNMESSAGE$: PB = M
18080   IF WOK(FM) = 0 AND K = 1 THEN S$ = " The messages cannot be read"
18090   PROCROW(MR + 2 + K, S$): M = M - 1
18100  NEXT K
18110  S$ = " MESSAGES"
18120  IF FCNT > 1 THEN S$ = S$ + " in " + FNFORUM$(FM)
18130  PROCROW(MR, FNPAD$(S$, 57) + STR$(MCNT(FM) + MDEL(FM)) + ", deleted " + STR$(MDEL(FM)))
18140 ENDPROC

18200 REM ##
18210 DEF FNMESSAGE$
18220  IF HNO = 0 THEN = " (this message cannot be read)"
18230  IF HD THEN HS$ = "(deleted)"
18240 = " " + STR$(HNO, 4) + "  " + FNPAD$(HT$, 16) + " " + FNPAD$(HA$, 17) + STR$(HL, 5) + "  " + LEFT$(HS$, 31)

18300 REM ##
18310 DEF PROCBOTTOM
18320  LOCAL A$
18330  A$ = KT$
18340  IF VW = 1 THEN A$ = "Any key goes back to the messages."
18350  IF VW = 1 AND VB < BN(0) THEN A$ = "Any key shows the rest of the message."
18360  IF KM$ <> "" THEN A$ = KQ$ + " (Y/N)? _"
18370  IF KM$ = "D" THEN A$ = "Delete message: " + KD$ + "_"
18380  IF KM$ = "K" THEN A$ = "Lock or unlock user: " + KD$ + "_"
18390  IF KM$ = "R" THEN A$ = "Read message: " + KD$ + "_"
18400  IF KM$ = "C" THEN A$ = "New password for user: " + KD$ + "_"
18410  IF KM$ = "T" THEN A$ = "Throw out channel: " + KD$ + "_"
18420  IF KM$ = "S" THEN A$ = "Show forum: " + KD$ + "_"
18430  IF KM$ = "E" THEN A$ = "Name of forum number: " + KD$ + "_"
18440  IF KM$ = "N" THEN A$ = "Name of forum " + STR$(KM) + ": " + KD$ + "_"
18450  PROCROW(31, " " + A$)
18460 ENDPROC

18500 REM ##
18510 DEF PROCLOGROWS
18520  LOCAL H, J, K
18530  H = 27 - GR: J = LT - H
18540  IF J < 0 THEN J = 0
18550  FOR K = 1 TO H
18560   IF J + K <= LT THEN PROCROW(GR + 1 + K, " " + MID$(LG$((J + K) MOD LGN), 12)) ELSE PROCROW(GR + 1 + K, "")
18570  NEXT K
18580 ENDPROC

19000 REM ### Connections: what channel N needs in its TCPSTATE
19010 DEF PROCCHAN(N)
19020  LOCAL S
19030  S = TCPSTATE(N)
19040  IF S = 0 THEN PROCLISTEN(N): ENDPROC
19050  REM State 1 is a caller whose handshake is not done
19060  IF S = 5 OR S = 1 THEN ENDPROC
19070  IF S = 4 THEN PROCCLOSING(N): ENDPROC
19080  REM A caller who hangs up at once is first seen in state 3, not 2
19090  IF S > 0 AND UP(N) = 0 THEN PROCOPEN(N)
19100  REM A handshake or a close that failed had no caller
19110  IF UP(N) = 0 THEN PROCCLOSE(N): ENDPROC
19120  IF S < 0 THEN PROCLOST(N, S): ENDPROC
19130  PROCFLUSH(N)
19140  REM A caller who does not take the last words loses them
19150  IF ST(N) = 0 THEN
19160   IF OT(N) = 0 OR TI - TE(N) > TCLOSE THEN PROCCLOSE(N)
19170  ENDPROC
19180 ENDIF
19190 REM Input waits until the output is sent, so the queue stays short
19200 GOT = 0
19210 IF OT(N) = 0 THEN PROCINPUT(N)
19220 IF ST(N) = 0 OR GOT THEN ENDPROC
19230 REM The peer closed, and no more bytes come, but it may still read
19240 IF S = 3 AND OT(N) = 0 THEN PROCLOG(N, "hung up"): PROCCLOSE(N): ENDPROC
19250 PROCIDLE(N)
19260 ENDPROC

19300 REM ## The connection is lost: the lines that came still count, as a post may
19310 REM end in one, but not behind a login. Nobody gets the answers.
19320 DEF PROCLOST(N, S)
19330  DO
19340   OH(N) = 0: OT(N) = 0: GOT = 0
19350   IF ST(N) > 0 AND ST(N) < 9 THEN PROCINPUT(N)
19360  LOOP WHILE GOT
19370  IF ST(N) > 0 THEN PROCLOG(N, "lost, error " + STR$(-S))
19380  PROCCLOSE(N)
19390 ENDPROC

19400 REM ## Before a channel with room listens, NF stops, as either may get a caller
19410 DEF PROCLISTEN(N)
19420  UP(N) = 0
19430  IF TCPSTATE(NF) = 5 THEN TCP CLOSE#NF: TC(NF) = TI
19440  TCP LISTEN#N, PORT
19450 ENDPROC

19500 REM ##
19510 DEF PROCOPEN(N)
19520  UP(N) = 1: AD$(N) = TCPIP$(N): TL(N) = TI
19530  SI$(N) = RIGHT$(TIME$, 8): LA$(N) = "": TODAY = TODAY + 1: RS = 1
19540  PROCLOG(N, "connected")
19550  PROCFRESH(N)
19560  PROCBANNER(N)
19570 ENDPROC

19600 REM ##
19610 DEF PROCCLOSE(N)
19615  PROCPUTSEEN(N)
19620  UP(N) = 0: TC(N) = TI: RS = 1: OH(N) = 0: OT(N) = 0: PW$(N) = ""
19630  TCP CLOSE#N
19640 ENDPROC

19700 REM ## The session is over, and the channel closes when the queue is sent
19710 DEF PROCEND(N)
19720  ST(N) = 0: TE(N) = TI: RS = 1
19730 ENDPROC

19800 REM ## A peer that vanished would hold the channel for 2 minutes
19810 DEF PROCCLOSING(N)
19820  IF TI - TC(N) < TCLOSE THEN ENDPROC
19830  TCP CLOSE#N, 1
19840  PROCLOG(N, "gone, reset")
19850 ENDPROC

19900 REM ## An idle caller holds a channel that another one may want
19910 DEF PROCIDLE(N)
19920  IF TI - TL(N) < IDLE * 60000000 THEN ENDPROC
19930  PROCSEND(N, NL$ + "You were idle for too long. Goodbye." + NL$)
19940  PROCLOG(N, "idle for " + STR$(IDLE) + " minutes, logged off")
19950  PROCEND(N)
19960 ENDPROC

20000 REM ## For the sysop
20010 DEF PROCTHROWOUT(N)
20020  PROCSEND(N, NL$ + "The sysop has ended your call. Goodbye." + NL$)
20030  PROCLOG(N, "thrown out by the sysop")
20040  PROCEND(N)
20050 ENDPROC

20100 REM ## The channel NF. It listens while no other does, and has no session.
20110 DEF PROCFULL
20120  LOCAL A$, K, S
20130  S = TCPSTATE(NF)
20140  IF S = 5 OR S = 1 THEN ENDPROC
20150  IF S = 4 THEN PROCCLOSING(NF): ENDPROC
20160  IF S = 0 THEN
20170   IF FNROOM = 0 THEN TCP LISTEN#NF, PORT
20180  ENDPROC
20190 ENDIF
20200 IF S > 0 THEN
20210  AD$(NF) = TCPIP$(NF)
20220  A$ = STR$(NCH) + " callers"
20230  IF NCH = 1 THEN A$ = "1 caller"
20240  TCP SEND#NF, NL$ + "The board is full, with " + A$ + ". Please try again later." + NL$, K
20250  PROCLOG(NF, "turned away, the board is full")
20260 ENDIF
20270 TC(NF) = TI
20280 TCP CLOSE#NF
20290 ENDPROC

20300 REM ## Whether a channel for a session listens
20310 DEF FNROOM
20320  LOCAL I
20330  FOR I = 1 TO NCH
20340   IF TCPSTATE(I) = 5 THEN = 1
20350  NEXT I
20360 = 0

21000 REM ### The session. A routine that ends it calls PROCEND, and the connections'
21010 REM layer closes it. GNU telnet drops a byte of a typed letter until it
21020 REM has DO BINARY.
21030 DEF PROCBANNER(N)
21040  PROCRAW(N, CHR$(255) + CHR$(253) + CHR$(0))
21050  PROCSEND(N, NL$ + "NICE BBS " + VER$ + NL$)
21060  PROCSEND(N, "A bulletin board in BASIC on a MEGA65" + NL$ + NL$)
21070  ST(N) = 1: NA$(N) = "": UR(N) = 0: TR(N) = 0: HW(N) = 0: CF(N) = FNFIRST: LR(N) = 0: RE(N) = 0
21080  PROCPROMPT(N)
21090 ENDPROC

21100 REM ## One line at most in each visit, so that no caller holds the loop
21110 DEF PROCINPUT(N)
21120  LOCAL A$
21130  FM = CF(N)
21140  IF ST(N) = 9 THEN PROCWORK(N): ENDPROC
21150  PROCREAD(N)
21160  IF GOT THEN TL(N) = TI
21170  IF WHOLE = 0 THEN ENDPROC
21180  A$ = LN$(N): LN$(N) = ""
21190  PROCLINE(N, A$)
21200  RS = 1
21210  PROCPROMPT(N)
21220 ENDPROC

21300 REM ## A line of the caller, by the state of the session
21310 DEF PROCLINE(N, A$)
21320  ON ST(N) GOTO 21330, 21340, 21350, 21360, 21380, 21390, 21400, 21410
21330 PROCNAME(N, UPPER$(TRIM$(A$))): ENDPROC
21340 PROCCOMMAND(N, UPPER$(TRIM$(A$))): ENDPROC
21350 PROCSUBJECT(N, TRIM$(A$)): ENDPROC
21360 PROCBODY(N, A$)
21370 ENDPROC
21380 PROCYESNO(N, UPPER$(TRIM$(A$))): ENDPROC
21390 PROCPASSWORD(N, A$): ENDPROC
21400 PROCCHOOSE(N, A$): ENDPROC
21410 PROCAGAIN(N, A$)
21420 ENDPROC

21500 REM ## What the next line is asked with
21510 DEF PROCPROMPT(N)
21520  ON ST(N) GOTO 21540, 21550, 21560, 21570, 21590, 21600, 21600, 21630
21530 ENDPROC
21540 PROCSEND(N, "Your name: "): ENDPROC
21550 PROCHIDDEN(N): PROCSEND(N, NL$ + FNFORUM$(CF(N)) + "> "): ENDPROC
21560 PROCSEND(N, "Subject: "): ENDPROC
21570 IF BN(N) < BMAX THEN PROCSEND(N, STR$(BN(N) + 1, 2) + ": ") ELSE PROCSEND(N, ". or /A: ")
21580 ENDPROC
21590 PROCSEND(N, "There is no user " + NA$(N) + ". Register this name (Y/N)? "): ENDPROC
21600 PROCHIDE(N)
21610 IF UR(N) > 0 THEN PROCSEND(N, MID$("Old New ", 4 * ST(N) - 23, 4) + "password: ") ELSE PROCSEND(N, "Password: ")
21620 ENDPROC
21630 PROCHIDE(N): PROCSEND(N, "Again: ")
21640 ENDPROC

21700 REM ## The name, in capitals
21710 DEF PROCNAME(N, A$)
21720  IF A$ = "" THEN ENDPROC
21730  IF FNISNAME(A$) = 0 THEN
21740   PROCSEND(N, "A name has up to " + STR$(AMAX) + " letters, digits, blanks, and . - _ '" + NL$)
21750  ENDPROC
21760 ENDIF
21770 PROCUREADY
21780 IF FAIL THEN PROCNOUSERS(N): ENDPROC
21790 IF FNUSER(A$) > 0 THEN NA$(N) = A$: ST(N) = 6: ENDPROC
21800 IF UCNT < UMAX THEN NA$(N) = A$: ST(N) = 5: ENDPROC
21810 PROCSEND(N, "There is no user " + A$ + ", and no room for a new one." + NL$)
21820 ENDPROC

21900 REM ## The user K, whose password was right. An older call of K ends, as it
21910 REM most likely lost its connection.
21920 DEF PROCENTER(N, K)
21930  LOCAL I
21940  IF UF$(K) = "L" THEN PROCSEND(N, "This account is locked. Goodbye." + NL$): PROCLOG(N, "locked, " + NA$(N)): PROCEND(N): ENDPROC
21950  FOR I = 1 TO NCH
21960   IF I <> N AND UP(I) AND ST(I) > 0 AND UR(I) = K THEN PROCREPLACED(I)
21970  NEXT I
21980  UR(N) = K: ST(N) = 2: SI$(N) = RIGHT$(TIME$, 8): TR(N) = 0
21990  PROCLOG(N, "logged in as " + NA$(N))
22000  CF(N) = FNFIRST: FM = CF(N): LP(N) = 0: LR(N) = 0
22010  PROCSEND(N, "Welcome, " + NA$(N) + ". ")
22020  PROCREADY
22030  IF FAIL THEN PROCNOCARD(N) ELSE PROCSEND(N, FNCOUNT$(K) + " Type ? for help." + NL$): PROCOTHERS(N)
22040  IF WR(K) = 1 THEN PROCSEND(N, "There was 1 wrong password since your last call." + NL$)
22050  IF WR(K) > 1 THEN PROCSEND(N, "There were " + STR$(WR(K)) + " wrong passwords since your last call." + NL$)
22060  WR(K) = 0
22070 ENDPROC

22100 REM ##
22110 DEF FNCOUNT$(K)
22115  LOCAL C
22117  C = FNNEW(K, FM)
22120  IF MCNT(FM) = 1 AND C = 1 THEN = "There is 1 message, and it is new."
22125  IF MCNT(FM) = 1 THEN = "There is 1 message."
22127  IF C > 0 THEN = "There are " + STR$(MCNT(FM)) + " messages, " + FNNEW$(C) + " of them new."
22130 = "There are " + STR$(MCNT(FM)) + " messages."

22200 REM ##
22210 DEF PROCREPLACED(I)
22220  PROCSEND(I, NL$ + "You logged in from elsewhere, so this call ends. Goodbye." + NL$)
22230  PROCLOG(I, "ended, as " + NA$(I) + " logged in again")
22240  PROCEND(I)
22250 ENDPROC

22300 REM ## Whether A$, in capitals, is a name. No | is in it, for the store.
22310 DEF FNISNAME(A$)
22320  LOCAL C, I
22330  IF LEN(A$) > AMAX THEN = 0
22340  FOR I = 1 TO LEN(A$)
22350   C = ASC(MID$(A$, I, 1))
22360   IF C < 192 AND INSTR("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 .-_'", CHR$(C)) = 0 THEN = 0
22370   IF C = 215 OR C = 247 THEN = 0
22380  NEXT I
22390 = 1

22400 REM ##
22410 DEF PROCNOCARD(N)
22420  PROCSEND(N, "The messages cannot be read now." + NL$)
22430 ENDPROC

22500 REM ##
22510 DEF PROCNOUSERS(N): PROCSEND(N, "The users cannot be read now, so no one can log in." + NL$): ENDPROC

22600 REM ## The passwords. ST is 5 for the Y or N before a registration, 6 for the
22610 REM password of a login, 7 and 8 for a new one and the same again, and 9
22620 REM when no line is wanted: a hash is made, to check a password when HJ is 1
22630 REM or for a new one when it is 2, or a wait runs up to HW. With a UR the
22640 REM caller is logged in, and changes the password. TR: the wrong ones in a
22650 REM row. PW$: a new one until it came again. SL$: its salt.
22660 DEF PROCYESNO(N, A$)
22670  IF A$ = "N" OR A$ = "" THEN PROCNONAME(N): ENDPROC
22680  IF A$ <> "Y" THEN ENDPROC
22690  PROCADVICE(N, "drops the registration.")
22700 ENDPROC

22800 REM ##
22810 DEF PROCADVICE(N, A$)
22820  ST(N) = 7
22830  PROCSEND(N, "Choose a password of 8 to 64 characters. It is sent in the clear, so use one" + NL$)
22840  PROCSEND(N, "that you have nowhere else. /A " + A$ + NL$)
22850 ENDPROC

22900 REM ## Back to the name, or to the menu
22910 DEF PROCNONAME(N)
22920  IF UR(N) > 0 THEN ST(N) = 2: PROCSEND(N, "The password stays as it was." + NL$): ENDPROC
22930  ST(N) = 1: NA$(N) = ""
22940 ENDPROC

23000 REM ## telnet shows what is typed, but not after WILL ECHO, up to WONT ECHO
23010 DEF PROCHIDE(N): PROCRAW(N, CHR$(255) + CHR$(251) + CHR$(1)): ENDPROC
23020 DEF PROCUNHIDE(N): PROCRAW(N, CHR$(255) + CHR$(252) + CHR$(1) + NL$): ENDPROC
23030 DEF PROCPASSWORD(N, A$)
23040  LOCAL K
23050  PROCUNHIDE(N)
23060  IF A$ = "" THEN PROCNONAME(N): ENDPROC
23070  PROCUREADY
23080  IF FAIL = 0 THEN K = FNUSER(NA$(N))
23090  IF K = 0 THEN PROCNOUSERS(N): PROCNONAME(N): ENDPROC
23100  IF LEN(A$) > 64 THEN PROCWRONG(N, K): ENDPROC
23110  PROCHASH(N, A$, FNUSALT$(K), UI(K))
23120  HJ(N) = 1: ST(N) = 9
23130 ENDPROC

23200 REM ##
23210 DEF PROCCHOOSE(N, A$)
23220  PROCUNHIDE(N)
23230  IF UPPER$(A$) = "/A" THEN PROCNONAME(N): ENDPROC
23240  IF LEN(A$) < 8 OR LEN(A$) > 64 THEN PROCSEND(N, "A password has 8 to 64 characters." + NL$): ENDPROC
23250  PW$(N) = A$: ST(N) = 8
23260 ENDPROC

23300 REM ##
23310 DEF PROCAGAIN(N, A$)
23320  LOCAL P$
23330  P$ = PW$(N): PW$(N) = ""
23340  PROCUNHIDE(N)
23350  IF UPPER$(A$) = "/A" THEN PROCNONAME(N): ENDPROC
23360  IF A$ <> P$ THEN ST(N) = 7: PROCSEND(N, "The two are not the same." + NL$): ENDPROC
23370  SL$(N) = FNSALT$
23380  PROCHASH(N, P$, SL$(N), ITER)
23390  HJ(N) = 2: ST(N) = 9
23400 ENDPROC

23500 REM ## A part of the hash, or of the wait. GOT keeps the call of a caller who
23510 REM closed only their own side.
23520 DEF PROCWORK(N)
23530  GOT = 1
23540  IF HW(N) > TI THEN ENDPROC
23550  IF HW(N) > 0 THEN HW(N) = 0: ST(N) = 6: PROCPROMPT(N): ENDPROC
23560  PROCSLICE(N)
23570  IF KN(N) > 0 THEN ENDPROC
23580  IF HJ(N) = 1 THEN PROCCHECK(N, FNDIGEST$(N)) ELSE PROCNEWHASH(N, FNDIGEST$(N))
23590  RS = 1
23600  PROCPROMPT(N)
23610 ENDPROC

23700 REM ##
23710 DEF PROCCHECK(N, H$)
23720  LOCAL K
23730  PROCUREADY
23740  IF FAIL = 0 THEN K = FNUSER(NA$(N))
23750  IF K = 0 THEN PROCNOUSERS(N): PROCNONAME(N): ENDPROC
23760  IF H$ <> FNUHASH$(K) THEN PROCWRONG(N, K): ENDPROC
23770  IF UR(N) > 0 THEN TR(N) = 0: PROCADVICE(N, "keeps the old one.") ELSE PROCENTER(N, K)
23780 ENDPROC

23800 REM ##
23810 DEF PROCWRONG(N, K)
23820  WR(K) = WR(K) + 1: TR(N) = TR(N) + 1
23830  PROCLOG(N, "wrong password for " + NA$(N))
23840  IF TR(N) > 2 THEN PROCSEND(N, "That is not the password. Goodbye." + NL$): PROCEND(N): ENDPROC
23850  PROCSEND(N, "That is not the password." + NL$)
23860  HW(N) = TI + PWAIT: ST(N) = 9
23870 ENDPROC

23900 REM ##
23910 DEF PROCREGISTER(N, H$)
23920  PROCUREADY
23930  IF FAIL = 0 THEN IF FNUSER(NA$(N)) > 0 THEN PROCSEND(N, "The name " + NA$(N) + " was taken meanwhile." + NL$): PROCNONAME(N): ENDPROC
23940  PROCPUTUSER(NA$(N), TIME$, "U", ITER, SL$(N), H$)
23950  IF FAIL THEN PROCSEND(N, "The registration cannot be saved now." + NL$): PROCNONAME(N): ENDPROC
23960  WR(UNO) = 0: PROCLOG(N, "registered " + NA$(N))
23970  PROCENTER(N, UNO)
23980 ENDPROC

24000 REM ## The commands. C$ is in capitals.
24002 REM LP(N): the message that an empty line goes on with, right after a list
24010 DEF PROCCOMMAND(N, C$)
24012  LOCAL M
24014  M = LP(N): LP(N) = 0
24020  IF FT$(CF(N)) = "" THEN PROCHIDDEN(N): ENDPROC
24025  IF C$ = "" AND M > 0 THEN PROCLIST(N, M)
24030  IF C$ = "" THEN ENDPROC
24040  LA$(N) = C$
24050  IF C$ = "?" THEN PROCHELP(N): ENDPROC
24060  IF C$ = "L" THEN PROCLIST(N, NMAX): ENDPROC
24065  IF LEFT$(C$, 1) = "L" THEN PROCLIST(N, FNWHOLE(TRIM$(MID$(C$, 2)))): ENDPROC
24070  IF LEFT$(C$, 1) = "R" THEN PROCSHOW(N, FNWHOLE(TRIM$(MID$(C$, 2)))): ENDPROC
24080  IF LEFT$(C$, 1) = "F" THEN PROCFORUM(N, TRIM$(MID$(C$, 2))): ENDPROC
24090  IF C$ = "P" THEN PROCCOMPOSE(N): ENDPROC
24092  IF C$ = "N" THEN PROCNEXT(N): ENDPROC
24093  IF LEFT$(C$, 1) = "N" AND TRIM$(MID$(C$, 2)) = "*" THEN PROCSEENALL(N): ENDPROC
24095  IF LEFT$(C$, 1) = "A" THEN PROCANSWER(N, TRIM$(MID$(C$, 2))): ENDPROC
24100  IF C$ = "Q" THEN PROCQUIT(N): ENDPROC
24110  IF C$ = "W" THEN PROCWHO(N): ENDPROC
24120  IF C$ = "C" THEN ST(N) = 6: ENDPROC
24130  PROCSEND(N, "There is no such command. Type ? for help." + NL$)
24140 ENDPROC

24200 REM ##
24210 DEF PROCHELP(N)
24220  PROCSEND(N, "L     List the latest " + STR$(LISTN) + " messages" + NL$)
24225  PROCSEND(N, "L n   List from message n down" + NL$)
24230  PROCSEND(N, "R n   Read message n" + NL$)
24240  PROCSEND(N, "P     Post a message" + NL$)
24242  PROCSEND(N, "A     Answer the message read last" + NL$)
24244  PROCSEND(N, "A n   Answer message n" + NL$)
24246  PROCSEND(N, "N     Read the next new message" + NL$)
24248  PROCSEND(N, "N *   Mark all messages here as seen" + NL$)
24250  PROCSEND(N, "F     List the forums" + NL$)
24260  PROCSEND(N, "F n   Go to forum n" + NL$)
24270  PROCSEND(N, "W     Who is on" + NL$)
24280  PROCSEND(N, "C     Change your password" + NL$)
24290  PROCSEND(N, "?     This help" + NL$)
24300  PROCSEND(N, "Q     Quit" + NL$)
24310 ENDPROC

24400 REM ##
24410 DEF PROCQUIT(N)
24420  PROCSEND(N, "Goodbye, " + NA$(N) + "." + NL$)
24430  PROCLOG(N, "quit")
24440  PROCEND(N)
24450 ENDPROC

24500 REM ## The messages from M down, or -1 for what is no number, in rows of up to
24505 REM 79 characters
24510 DEF PROCLIST(N, M)
24520  LOCAL K, T
24525  IF M < 0 THEN PROCSEND(N, "L needs the number of a message, as in L 17." + NL$): ENDPROC
24530  PROCREADY
24540  IF FAIL THEN PROCNOCARD(N): ENDPROC
24550  IF MCNT(FM) = 0 THEN PROCSEND(N, "There are no messages yet. P posts one." + NL$): ENDPROC

24570  T = M: M = MIN(M, MTOP(FM))
24580  DO WHILE M > 0 AND K < LISTN
24590   HNO = 0: FAIL = 0
24600   IF MP%(FM, M) > 0 THEN PROCHEAD(M)
24610   IF FAIL THEN PROCNOCARD(N): ENDPROC
24615   IF HNO > 0 THEN K = K + 1
24617   IF HNO > 0 AND K = 1 THEN PROCSEND(N, "  No  Date              " + FNPAD$("Author", AMAX) + "  Subject" + NL$)
24620   IF HNO > 0 THEN PROCSEND(N, LEFT$(STR$(M, 4) + "  " + FNPAD$(HT$, 16) + "  " + FNPAD$(HA$, AMAX) + "  " + HS$, 79) + NL$)
24630   M = M - 1
24640  LOOP
24641  IF K = 0 THEN PROCSEND(N, "There are no messages from " + STR$(T) + " down." + NL$)
24642  REM The next one that is there
24643  DO WHILE M > 0
24644   IF MP%(FM, M) > 0 THEN EXIT
24645   M = M - 1
24646  LOOP
24647  LP(N) = M
24648  IF M > 0 THEN PROCSEND(N, "RETURN lists older ones." + NL$)
24650 ENDPROC

24700 REM ## Message M, or -1 for what is no number
24710 DEF PROCSHOW(N, M)
24720  LOCAL K
24730  IF M < 0 THEN PROCSEND(N, "R needs the number of a message, as in R 1." + NL$): ENDPROC
24740  PROCFETCH(N, M)
24750  IF FAIL THEN PROCNOCARD(N): ENDPROC
24760  IF HNO = 0 THEN PROCSEND(N, "There is no message " + STR$(M) + "." + NL$): ENDPROC
24770  PROCLOG(N, "read message " + FNNUMBER$(M)): LR(N) = M
24780  PROCSEND(N, "Message " + STR$(M) + ", by " + HA$ + ", " + LEFT$(HT$, 16) + NL$)
24790  PROCSEND(N, "Subject: " + HS$ + NL$)
24792  IF HR > 0 THEN PROCREPLYTO(N, HR)
24794  PROCSEND(N, NL$)
24800  DO WHILE K < BN(N)
24810   K = K + 1: PROCSEND(N, BD$(N, K) + NL$)
24820  LOOP
24830 ENDPROC

24840 REM ## The line of a reply that tells what it answers. The body stays in BD$.
24841 DEF PROCREPLYTO(N, M)
24842  LOCAL A$
24843  A$ = "Reply to message " + STR$(M)
24844  PROCHEAD(M)
24845  IF HNO > 0 AND HD = 0 THEN A$ = A$ + ", by " + HA$
24846  FAIL = 0
24847  PROCSEND(N, A$ + NL$)
24848 ENDPROC

24850 REM ## N: the next new message, here or in the next forum that has one, which
24851 REM moves the mark to it
24852 DEF PROCNEXT(N)
24853  LOCAL F, I, M
24854  PROCREADY
24855  IF FAIL THEN PROCNOCARD(N): ENDPROC
24856  M = FNNEXT(UR(N), FM): F = FM
24857  DO WHILE M = 0 AND I < FMAX - 1
24858   I = I + 1: F = (FM + I - 1) MOD FMAX + 1
24859   IF FT$(F) <> "" THEN M = FNNEXT(UR(N), F)
24860  LOOP
24861  IF M = 0 THEN PROCSEND(N, "There are no new messages." + NL$): ENDPROC
24862  IF F <> FM THEN
24863   PROCSEND(N, "There are no new messages in " + FT$(FM) + ". On to " + FNFORUM$(F) + "." + NL$ + NL$)
24864   CF(N) = F: FM = F: LP(N) = 0
24865  ENDIF
24866  LR(N) = 0
24867  PROCSHOW(N, M)
24868  IF LR(N) = M THEN PROCMARK(N, FM, M)
24869 ENDPROC

24870 REM ## N *
24871 DEF PROCSEENALL(N)
24872  PROCREADY
24873  IF FAIL THEN PROCNOCARD(N): ENDPROC
24874  PROCMARK(N, FM, MTOP(FM))
24875  PROCSEND(N, "All messages in " + FT$(FM) + " are marked as seen." + NL$)
24876 ENDPROC

24880 REM ## The new messages in the other forums, at the login
24881 DEF PROCOTHERS(N)
24882  LOCAL C, F
24883  FOR F = 1 TO FMAX
24884   IF F <> FM AND FT$(F) <> "" THEN C = MIN(100, C + FNNEW(UR(N), F))
24885  NEXT F
24886  IF C = 1 THEN PROCSEND(N, "There is 1 new message in another forum. F lists the forums." + NL$)
24887  IF C > 1 THEN PROCSEND(N, "There are " + FNNEW$(C) + " new messages in other forums. F lists the forums." + NL$)
24888 ENDPROC

24900 REM ## The hash of a new password, for a registration or a change
24910 DEF PROCNEWHASH(N, H$)
24920  LOCAL K
24930  IF UR(N) = 0 THEN PROCREGISTER(N, H$): ENDPROC
24940  PROCUREADY
24950  IF FAIL = 0 THEN K = FNUSER(NA$(N))
24960  IF K > 0 THEN PROCPUTUSER(NA$(N), UD$(K), UF$(K), ITER, SL$(N), H$)
24970  IF K = 0 OR FAIL THEN PROCSEND(N, "The password cannot be changed now." + NL$): PROCNONAME(N): ENDPROC
24980  ST(N) = 2: PROCLOG(N, "changed the password")
24990  PROCSEND(N, "The password is changed." + NL$)
25000 ENDPROC

25100 REM ## Who is on, without those who did not log in yet, and without addresses
25110 DEF PROCWHO(N)
25120  LOCAL I
25130  PROCSEND(N, FNPAD$("Name", AMAX) + "  Since     Idle   State" + NL$)
25140  FOR I = 1 TO NCH
25150   IF UP(I) AND ST(I) > 0 AND UR(I) > 0 THEN PROCSEND(N, FNPAD$(NA$(I), AMAX) + "  " + FNPAD$(SI$(I), 10) + FNPAD$(FNIDLE$(I), 7) + FNSTATE$(I) + NL$)
25160  NEXT I
25170 ENDPROC

25200 REM ## What the caller on channel I does, also for the sysop's screen
25210 DEF FNSTATE$(I)
25220  IF ST(I) > 4 THEN IF UR(I) > 0 THEN = "menu" ELSE = "name"
25230 = TRIM$(MID$("leavingname   menu   writingwriting", 7 * ST(I) + 1, 7))

25300 REM ## The minutes and seconds since the last input
25310 DEF FNIDLE$(I)
25320  LOCAL D
25330  D = INT((TI - TL(I)) / 1000000)
25340 = STR$(D DIV 60) + ":" + RIGHT$("0" + STR$(D MOD 60), 2)

25400 REM ## The number and name of forum F, or "" if there is no other
25410 DEF FNFORUM$(F)
25420  IF FCNT < 2 THEN = ""
25430 = STR$(F) + " " + FT$(F)

25500 REM ## A message's number for the log
25510 DEF FNNUMBER$(M)
25520  IF FCNT < 2 THEN = STR$(M)
25530 = STR$(FM) + "/" + STR$(M)

25600 REM ## The first forum that has a name
25610 DEF FNFIRST
25620  LOCAL F
25630  DO WHILE F < FMAX
25640   F = F + 1
25650   IF FT$(F) <> "" THEN = F
25660  LOOP
25670 = 1

25700 REM ## A caller whose forum the sysop has hidden goes on in the first one
25710 DEF PROCHIDDEN(N)
25720  IF FT$(CF(N)) <> "" THEN ENDPROC
25730  CF(N) = FNFIRST: LR(N) = 0
25740  PROCSEND(N, "The sysop has hidden this forum. You are in " + FT$(CF(N)) + " now." + NL$)
25750 ENDPROC

25800 REM ## F, with the number A$ of a forum to go to
25810 DEF PROCFORUM(N, A$)
25820  LOCAL F
25830  IF A$ = "" THEN PROCFORUMLIST(N): ENDPROC
25840  F = FNWHOLE(A$)
25850  IF F < 0 THEN PROCSEND(N, "F needs the number of a forum, as in F 1." + NL$): ENDPROC
25860  IF F > 0 AND F <= FMAX THEN A$ = FT$(F) ELSE A$ = ""
25870  IF A$ = "" THEN PROCSEND(N, "There is no forum " + STR$(F) + "." + NL$): ENDPROC
25880  CF(N) = F: FM = F: LR(N) = 0
25890  PROCREADY
25900  IF FAIL THEN PROCNOCARD(N) ELSE PROCSEND(N, A$ + ": " + FNCOUNT$(UR(N)) + NL$)
25910 ENDPROC

26000 REM ##
26010 DEF PROCFORUMLIST(N)
26020  LOCAL F, S$
26030  PROCSEND(N, "  No  Forum                           Messages   New" + NL$)
26040  FOR F = 1 TO FMAX
26050   IF WOK(F) THEN S$ = STR$(MCNT(F), 8) ELSE S$ = "       ?"
26055   IF WOK(F) THEN S$ = S$ + RIGHT$("     " + FNNEW$(FNNEW(UR(N), F)), 6) ELSE S$ = S$ + "     ?"
26060   IF FT$(F) <> "" THEN PROCSEND(N, STR$(F, 4) + "  " + FNPAD$(FT$(F), 32) + S$ + NL$)
26070  NEXT F
26080 ENDPROC

26100 REM ## A post. The card is tried first, before the caller writes the text.
26110 DEF PROCCOMPOSE(N)
26120  PROCREADY
26130  IF FAIL THEN PROCNOCARD(N): ENDPROC
26140  IF MTOP(FM) >= NMAX THEN PROCSEND(N, FT$(FM) + " is full." + NL$): ENDPROC
26150  ST(N) = 3
26160 ENDPROC

26170 REM ## A reply to message A$, or with "" to the one read last. Its subject is
26171 REM the old one behind Re:, which is not put there twice.
26172 DEF PROCANSWER(N, A$)
26173  LOCAL M
26174  IF A$ = "" THEN M = LR(N) ELSE M = FNWHOLE(A$)
26175  IF A$ = "" AND M = 0 THEN PROCSEND(N, "No message was read yet. A n answers message n." + NL$): ENDPROC
26176  IF M < 0 THEN PROCSEND(N, "A needs the number of a message, as in A 17." + NL$): ENDPROC
26177  PROCHEAD(M)
26178  IF FAIL THEN PROCNOCARD(N): ENDPROC
26179  IF HNO > 0 THEN IF HD THEN HNO = 0
26180  IF HNO = 0 THEN PROCSEND(N, "There is no message " + STR$(M) + "." + NL$): ENDPROC
26181  IF MTOP(FM) >= NMAX THEN PROCSEND(N, FT$(FM) + " is full." + NL$): ENDPROC
26182  IF UPPER$(LEFT$(HS$, 4)) <> "RE: " THEN HS$ = "Re: " + HS$
26183  HS$ = LEFT$(HS$, 78)
26184  PROCSEND(N, "Answer to message " + STR$(M) + ": " + HS$ + NL$)
26185  PROCSUBJECT(N, HS$): RE(N) = M
26186 ENDPROC

26200 REM ##
26210 DEF PROCSUBJECT(N, A$)
26220  IF A$ = "" OR UPPER$(A$) = "/A" THEN PROCDROP(N): ENDPROC
26230  SU$(N) = A$: BN(N) = 0: ST(N) = 4: RE(N) = 0
26240  PROCSEND(N, "Up to " + STR$(BMAX) + " lines. A line with only . ends the message, /A drops it." + NL$)
26250 ENDPROC

26300 REM ##
26310 DEF PROCDROP(N)
26320  ST(N) = 2
26330  PROCSEND(N, "The message is dropped." + NL$)
26340 ENDPROC

26400 REM ## The last line that has room ends the message too. After a failure of
26410 REM the card the text is kept.
26420 DEF PROCBODY(N, A$)
26430  LOCAL C$, S
26440  C$ = UPPER$(TRIM$(A$))
26450  IF C$ = "/A" THEN PROCDROP(N): ENDPROC
26460  IF C$ <> "." THEN
26470   IF BN(N) >= BMAX THEN ENDPROC
26480   BN(N) = BN(N) + 1: BD$(N, BN(N)) = A$
26490   IF BN(N) < BMAX THEN ENDPROC
26500  ENDIF
26505  REM A post of one's own counts as seen when nothing was new before it
26507  S = FNNEXT(UR(N), FM)
26510  PROCPOST(N, NA$(N), SU$(N))
26520  IF FAIL THEN PROCSEND(N, "The message cannot be saved now. A . tries again, /A drops it." + NL$): ENDPROC
26530  ST(N) = 2
26540  A$ = "posted message " + FNNUMBER$(HNO)
26545  IF RE(N) > 0 THEN A$ = A$ + ", a reply to " + STR$(RE(N))
26547  PROCLOG(N, A$)
26548  IF S = 0 THEN PROCMARK(N, FM, HNO)
26550  PROCSEND(N, "Message " + STR$(HNO) + " is posted." + NL$)
26560 ENDPROC

27000 REM ### The terminal: the input of a new caller
27010 DEF PROCFRESH(N)
27020  IB$(N) = "": LN$(N) = "": CR(N) = 0: TN(N) = 0: UL(N) = 0
27030 ENDPROC

27100 REM ## Takes bytes up to the end of a line. GOT: there were some.
27110 REM WHOLE: 1 when LN$(N) is a whole line, which the caller of this empties.
27120 DEF PROCREAD(N)
27130  LOCAL A$, I
27140  WHOLE = 0
27150  IF IB$(N) = "" THEN IB$(N) = TCP$(N)
27160  A$ = IB$(N): GOT = LEN(A$) > 0
27170  DO WHILE I < LEN(A$) AND WHOLE = 0
27180   I = I + 1
27190   PROCTELNET(N, ASC(MID$(A$, I, 1)))
27200  LOOP
27210  IB$(N) = MID$(A$, I + 1)
27220 ENDPROC

27300 REM ## The telnet filter. TN: 0 text, 1 after IAC (255), 2 before the option
27310 REM of WILL, WONT, or DONT, 3 in a subnegotiation, 4 after IAC in it,
27320 REM 5 before the option of DO
27330 DEF PROCTELNET(N, C)
27340  ON TN(N) GOTO 27370, 27420, 27440, 27460, 27490
27350  IF C = 255 THEN TN(N) = 1 ELSE PROCDECODE(N, C)
27360 ENDPROC
27370 TN(N) = 0
27380 IF C = 250 THEN TN(N) = 3
27390 IF C > 250 AND C < 255 THEN TN(N) = 2
27400 IF C = 253 THEN TN(N) = 5
27410 ENDPROC
27420 TN(N) = 0
27430 ENDPROC
27440 IF C = 255 THEN TN(N) = 4
27450 ENDPROC
27460 IF C = 240 THEN TN(N) = 0 ELSE TN(N) = 3
27470 ENDPROC
27480 REM After a Ctrl-C, telnet shows nothing until DO TIMING-MARK has its WONT
27490 TN(N) = 0
27500 IF C = 6 THEN PROCRAW(N, CHR$(255) + CHR$(252) + CHR$(6))
27510 ENDPROC

27600 REM ## UTF-8 to ISO 8859-1. A character that has no code there is one ?, and
27610 REM a byte that is no UTF-8 is dropped.
27620 DEF PROCDECODE(N, C)
27630  IF C < 128 THEN UL(N) = 0: PROCEDIT(N, C): ENDPROC
27640  IF C < 192 THEN
27650   IF UL(N) = 0 THEN ENDPROC
27660   UL(N) = UL(N) - 1
27670   IF UL(N) > 0 THEN ENDPROC
27680   IF UB(N) < 0 THEN PROCEDIT(N, 63) ELSE PROCEDIT(N, C + UB(N))
27690  ENDPROC
27700 ENDIF
27710 UL(N) = 0: UB(N) = -1
27720 IF C = 194 THEN UL(N) = 1: UB(N) = 0
27730 IF C = 195 THEN UL(N) = 1: UB(N) = 64
27740 IF C >= 196 AND C < 224 THEN UL(N) = 1
27750 IF C >= 224 AND C < 240 THEN UL(N) = 2
27760 IF C >= 240 AND C < 245 THEN UL(N) = 3
27770 ENDPROC

27800 REM ## The line editor. A line ends in CR, LF, CR LF, or CR NUL.
27810 DEF PROCEDIT(N, C)
27820  LOCAL P
27830  P = CR(N): CR(N) = 0
27840  IF C = 13 THEN CR(N) = 1: WHOLE = 1: ENDPROC
27850  IF C = 10 THEN WHOLE = 1 - P: ENDPROC
27860  IF C = 8 OR C = 127 THEN
27870   IF LN$(N) <> "" THEN LN$(N) = LEFT$(LN$(N), LEN(LN$(N)) - 1)
27880  ENDPROC
27890 ENDIF
27900 REM The controls, also 128 to 159, could be escape sequences
27910 IF C < 32 OR C > 127 AND C < 160 THEN ENDPROC
27920 IF LEN(LN$(N)) < LMAX THEN LN$(N) = LN$(N) + CHR$(C)
27930 ENDPROC

28000 REM ## Adds the bytes of B$ to the queue, joined to its last string if they fit
28010 DEF PROCRAW(N, B$)
28020  IF OT(N) > OH(N) THEN
28030   IF LEN(OQ$(N, OT(N))) + LEN(B$) < 256 THEN OQ$(N, OT(N)) = OQ$(N, OT(N)) + B$: ENDPROC
28040  ENDIF
28050  OT(N) = OT(N) + 1: OQ$(N, OT(N)) = B$
28060 ENDPROC

28100 REM ## Sends what the channel takes now. The queue is empty when OT is 0.
28110 DEF PROCFLUSH(N)
28120  LOCAL A$, K
28130  DO WHILE OH(N) < OT(N)
28140   A$ = OQ$(N, OH(N) + 1)
28150   TCP SEND#N, A$, K
28160   IF K < LEN(A$) THEN OQ$(N, OH(N) + 1) = MID$(A$, K + 1): ENDPROC
28170   OH(N) = OH(N) + 1
28180  LOOP
28190  OH(N) = 0: OT(N) = 0
28200 ENDPROC

28300 REM ## Sends A$ in UTF-8, in parts that fit in a string with 2 bytes a letter
28310 DEF PROCSEND(N, A$)
28320  LOCAL B$, C, I, P
28330  IF A$ = "" THEN ENDPROC
28340  IF LEN(A$) > 127 THEN PROCSEND(N, LEFT$(A$, 127)): PROCSEND(N, MID$(A$, 128)): ENDPROC
28350  P = 1
28360  FOR I = 1 TO LEN(A$)
28370   C = ASC(MID$(A$, I, 1))
28380   IF C >= 160 THEN B$ = B$ + MID$(A$, P, I - P) + CHR$(192 + C DIV 64) + CHR$(128 + C MOD 64): P = I + 1
28390  NEXT I
28400  PROCRAW(N, B$ + MID$(A$, P))
28410 ENDPROC

29000 REM ### The store, of forum FM. FAIL is 1 after a procedure that the card did
29010 REM not let end. PROCSCAN reads the headers of its file into MP%. MTOP: the
29020 REM highest number, MDEL: the deleted ones, MCNT: the others, WOK: 1 when
29030 REM all were read, TORN: 1 when the file does not end in a LF
29040 DEF PROCSCAN
29050  LOCAL C, F$, H$, J, K, P, Q, S, D
29060  WOK(FM) = 0: MTOP(FM) = 0: MCNT(FM) = 0: MDEL(FM) = 0: TORN(FM) = 0: FAIL = 0: RM = 1
29070  FOR K = 1 TO NMAX: MP%(FM, K) = 0: NEXT K
29080  F$ = DIR$("", FNWALL$)
29090  DCLOSE
29100  IF FAIL THEN ENDPROC
29110  IF F$ = "" THEN WOK(FM) = 1: ENDPROC
29120  DOPEN#1, FNWALL$
29130  IF FAIL THEN ENDPROC
29140  S = LOF(1)
29150  REM Q: the last header, J: 1 when its bytes led to P
29160  DO WHILE P < S AND FAIL = 0
29170   SEEK#1, P
29180   LINE INPUT#1, H$
29190   PROCHEADER(H$)
29200   IF HNO > 0 THEN
29210    IF MP%(FM, HNO) > 0 THEN MCNT(FM) = MCNT(FM) - 1
29220    IF MP%(FM, HNO) < 0 THEN MDEL(FM) = MDEL(FM) - 1
29230    IF HD THEN MDEL(FM) = MDEL(FM) + 1: MP%(FM, HNO) = -P - 1 ELSE MCNT(FM) = MCNT(FM) + 1: MP%(FM, HNO) = P + 1
29240    IF HNO > MTOP(FM) THEN MTOP(FM) = HNO
29250    Q = P: P = P + LEN(H$) + 1 + HB: J = 1
29260   ELSE
29270    IF J = 0 THEN Q = P
29280    P = S + 1
29290   ENDIF
29300   IF P > S THEN
29310    IF D = 0 THEN PROCNOTE(FNWALL$ + " is damaged after message " + STR$(MTOP(FM)))
29320    D = 1: J = 0
29330    PROCFIND(Q + 1)
29340   ENDIF
29350  LOOP
29360  IF FAIL = 0 AND S > 0 THEN SEEK#1, S - 1: TORN(FM) = BGET(1) <> 10
29370  DCLOSE#1
29380  IF FAIL = 0 THEN WOK(FM) = 1
29390 ENDPROC

29400 REM ## Sets P to the next @ that starts a line, from byte F on, or to S. It
29410 REM goes by bytes, as lines do not tell whether they ended in CR LF.
29420 DEF PROCFIND(F)
29430  P = F: C = 0
29440  SEEK#1, P
29450  DO WHILE P < S AND FAIL = 0
29460   K = C: C = BGET(1)
29470   IF C = 64 AND K = 10 THEN ENDPROC
29480   P = P + 1
29490  LOOP
29500 ENDPROC

29600 REM ## Takes a header apart: HNO, its number, or 0 when it is none, HT$, the
29610 REM time, HA$, the author, HL and HB, the body's lines and bytes, and HS$
29620 REM HD: 1 for the record of a deleted message, which has no subject. HR: the
29625 REM message that a reply, of the version 2, answers, or 0.
29630 DEF PROCHEADER(H$)
29640  LOCAL I
29650  HNO = 0: HR = 0
29660  IF FNFIELDS(H$, 2) = 0 THEN ENDPROC
29665  IF HV = 2 THEN HR = FNWHOLE(HF$(6)): IF HR < 1 OR HR > NMAX THEN ENDPROC
29670  HT$ = HF$(2): HA$ = HF$(3): HS$ = HF$(0)
29680  HL = FNWHOLE(HF$(4)): HB = FNWHOLE(HF$(5)): I = FNWHOLE(HF$(1))
29690  IF HL = 0 AND HS$ = "" THEN HD = 1 ELSE HD = 0
29700  IF HL >= 0 AND HB >= 0 AND I <= NMAX AND I > 0 THEN HNO = I
29710 ENDPROC

29800 REM ## Whether A$ is a record of a version HV up to V, with its fields in HF$(1)
29810 REM to HF$(5), and one more for each version after 1, and the rest in HF$(0)
29820 DEF FNFIELDS(A$, V)
29830  LOCAL E, I, P
29840  IF LEFT$(A$, 1) <> "@" OR MID$(A$, 3, 1) <> "|" THEN = 0
29842  HV = INSTR("12", MID$(A$, 2, 1))
29844  IF HV = 0 OR HV > V THEN = 0
29850  P = 4
29860  FOR I = 1 TO 4 + HV
29870   E = INSTR(A$, "|", P)
29880   IF E = 0 THEN = 0
29890   HF$(I) = MID$(A$, P, E - P): P = E + 1
29900  NEXT I
29910  HF$(0) = MID$(A$, P)
29920 = 1

30000 REM ## The whole number that A$ is, or -1
30010 DEF FNWHOLE(A$)
30020  LOCAL I
30030  IF A$ = "" OR LEN(A$) > 9 THEN = -1
30040  FOR I = 1 TO LEN(A$)
30050   IF INSTR("0123456789", MID$(A$, I, 1)) = 0 THEN = -1
30060  NEXT I
30070 = VAL(A$)

30100 REM ## The header of message M, also when it is deleted. HNO is 0 when there
30110 REM is none, or with FAIL.
30120 DEF PROCHEAD(M)
30130  PROCOPENAT(M)
30140  DCLOSE#1
30150 ENDPROC

30200 REM ## The header, and the body into BD$(N, 1) to BD$(N, BN(N)). A deleted
30210 REM message is none.
30220 DEF PROCFETCH(N, M)
30230  LOCAL A$
30240  BN(N) = 0
30250  PROCOPENAT(M)
30260  IF HNO > 0 THEN IF HD THEN HNO = 0
30270  IF HNO = 0 THEN DCLOSE#1: ENDPROC
30280  DO WHILE BN(N) < HL AND BN(N) < BMAX AND FAIL = 0
30290   IF EOF(1) THEN EXIT
30300   LINE INPUT#1, A$
30310   IF LEFT$(A$, 1) <> " " THEN EXIT
30320   BN(N) = BN(N) + 1: BD$(N, BN(N)) = MID$(A$, 2)
30330  LOOP
30340  DCLOSE#1
30350  IF FAIL THEN WOK(FM) = 0
30360 ENDPROC

30400 REM ## Leaves the file open after the header of message M
30410 DEF PROCOPENAT(M)
30420  LOCAL H$
30430  HNO = 0
30440  PROCREADY
30450  IF M < 1 OR M > MTOP(FM) THEN ENDPROC
30460  IF MP%(FM, M) = 0 THEN ENDPROC
30470  DOPEN#1, FNWALL$
30480  IF FAIL THEN WOK(FM) = 0: ENDPROC
30490  SEEK#1, ABS(MP%(FM, M)) - 1
30500  LINE INPUT#1, H$
30510  PROCHEADER(H$)
30520  REM Another message there: the file is not the one that was read
30530  IF HNO <> M THEN FAIL = 1
30540  IF FAIL THEN HNO = 0: WOK(FM) = 0
30550 ENDPROC

30600 REM ## Reads the wall again after a failure, or with another card
30610 DEF PROCREADY
30620  FAIL = 0
30630  IF WOK(FM) = 0 THEN PROCSCAN
30640 ENDPROC

30700 REM ## Appends a message with the body of BD$(N, 1) to BD$(N, BN(N)). A$, the
30710 REM author, has no |. HNO is its number, or 0 with FAIL. A reply to RE(N) has
30715 REM the header of the version 2, with that number behind the bytes.
30720 DEF PROCPOST(N, A$, S$)
30730  LOCAL B, K, V$
30735  V$ = "@1|": IF RE(N) > 0 THEN V$ = "@2|": S$ = STR$(RE(N)) + "|" + S$
30740  HNO = 0
30750  PROCREADY
30760  IF FAIL THEN ENDPROC
30770  IF MTOP(FM) >= NMAX THEN FAIL = 1: PROCNOTE(FNWALL$ + " is full"): ENDPROC
30780  DO WHILE K < BN(N)
30790   K = K + 1: B = B + LEN(BD$(N, K)) + 2
30800  LOOP
30810  PROCRECORD(N, V$ + STR$(MTOP(FM) + 1) + "|" + TIME$ + "|" + A$ + "|" + STR$(BN(N)) + "|" + STR$(B) + "|" + S$, BN(N))
30820  IF FAIL THEN ENDPROC
30830  MTOP(FM) = MTOP(FM) + 1: MCNT(FM) = MCNT(FM) + 1: MP%(FM, MTOP(FM)) = HP + 1: HNO = MTOP(FM)
30840 ENDPROC

30900 REM ## Appends the header H$ and L lines of row N at the offset HP
30910 DEF PROCRECORD(N, H$, L)
30920  LOCAL K
30930  RM = 1
30940  APPEND#1, FNWALL$
30950  IF FAIL THEN WOK(FM) = 0: ENDPROC
30960  IF TORN(FM) THEN PRINT#1
30970  TORN(FM) = 0: HP = LOF(1)
30980  PRINT#1, H$
30990  DO WHILE K < L AND FAIL = 0
31000   K = K + 1
31010   PRINT#1, " "; BD$(N, K)
31020  LOOP
31030  DCLOSE#1
31040  REM A part of it may be in the file, so the next use reads the file again
31050  IF FAIL THEN WOK(FM) = 0
31060 ENDPROC

31100 REM ## Deletes message M, by a record that has its date and author, and no
31110 REM text. HNO is 0 when there is none, or with FAIL.
31120 DEF PROCDELETE(M)
31130  PROCHEAD(M)
31140  IF HNO > 0 THEN IF HD THEN HNO = 0
31150  IF HNO = 0 THEN ENDPROC
31160  PROCRECORD(0, "@1|" + STR$(M) + "|" + HT$ + "|" + HA$ + "|0|0|", 0)
31170  IF FAIL THEN HNO = 0: ENDPROC
31180  MCNT(FM) = MCNT(FM) - 1: MDEL(FM) = MDEL(FM) + 1: MP%(FM, M) = -HP - 1
31190 ENDPROC

31200 REM ## Reads the forums' list, NUMBER|NAME, whose last line of a number counts,
31210 REM and then all their messages. Without the list there is only the wall.
31220 REM FOK: 1 when it was read, FTORN: 1 when it does not end in a LF.
31230 DEF PROCFORUMS
31240  LOCAL A$, D, F$, I, K, S
31250  FAIL = 0: FOK = 0: FTORN = 0: FT$(1) = "The wall"
31260  F$ = DIR$("", FORUM$)
31270  DCLOSE
31280  IF FAIL = 0 AND F$ <> "" THEN DOPEN#1, FORUM$
31290  DO WHILE FAIL = 0 AND F$ <> ""
31300   IF EOF(1) THEN EXIT
31310   K = K + 1: I = 1
31320   LINE INPUT#1, A$
31330   IF FAIL = 0 THEN I = FNFORUM(A$)
31340   IF I = 0 AND D = 0 THEN D = 1: PROCNOTE(FORUM$ + " is damaged in line " + STR$(K))
31350  LOOP
31360  IF FAIL = 0 AND F$ <> "" THEN S = LOF(1)
31370  IF FAIL = 0 AND S > 0 THEN SEEK#1, S - 1: FTORN = BGET(1) <> 10
31380  DCLOSE
31390  IF FAIL THEN PROCNOTE(FORUM$ + " cannot be read") ELSE FOK = 1
31400  K = 0
31410  FOR I = 1 TO FMAX
31420   IF FAIL THEN FT$(I) = ""
31430   IF FT$(I) <> "" THEN K = K + 1
31440  NEXT I
31450  IF K = 0 THEN FT$(1) = "The wall": K = 1
31460  FOR FM = FMAX TO 1 STEP -1
31470   IF FT$(FM) <> "" THEN PROCSCAN
31480  NEXT FM
31490  FCNT = K: FM = FNFIRST: SF = FM
31500 ENDPROC

31600 REM ## Reads the list again if that failed. Until then it is not written.
31610 DEF PROCFREADY
31620  IF FOK = 0 THEN PROCFORUMS
31630  IF FOK THEN FAIL = 0 ELSE FAIL = 1
31640 ENDPROC

31700 REM ## Names forum F, or hides it for "", with a new line of the list. A forum
31710 REM that comes back has its file read.
31720 DEF PROCPUTFORUM(F, A$)
31730  PROCFREADY
31740  IF FAIL = 0 THEN APPEND#1, FORUM$
31750  IF FAIL THEN ENDPROC
31760  IF FTORN THEN PRINT#1
31770  FTORN = 0
31780  PRINT#1, STR$(F); "|"; A$
31790  DCLOSE#1
31800  IF FAIL THEN FTORN = 1: ENDPROC
31810  IF A$ = "" THEN FT$(F) = "": FCNT = FCNT - 1: ENDPROC
31820  IF FT$(F) = "" THEN FCNT = FCNT + 1: FM = F: PROCSCAN: FM = SF: FAIL = 0
31830  FT$(F) = A$
31840 ENDPROC

31900 REM ## Takes a line of the list, and is 0 for a damaged one
31910 DEF FNFORUM(A$)
31920  LOCAL F, I
31930  IF TRIM$(A$) = "" THEN = 1
31940  F = FNWHOLE(LEFT$(A$, 1)): A$ = TRIM$(MID$(A$, 2))
31950  IF F < 1 OR F > FMAX OR LEFT$(A$, 1) <> "|" THEN = 0
31960  A$ = TRIM$(MID$(A$, 2))
31970  IF LEN(A$) > 30 THEN = 0
31980  DO WHILE I < LEN(A$)
31990   I = I + 1
32000   IF (ASC(MID$(A$, I, 1)) AND 127) < 32 THEN = 0
32010  LOOP
32020  FT$(F) = A$
32030 = 1

32100 REM ## The file of forum FM
32110 DEF FNWALL$
32120  IF FM = 1 THEN = WALL$
32130 = FPRE$ + "0" + STR$(FM) + ".MSG"

33000 REM ### The log: the time, the channel, the caller. N is 0 for the sysop.
33010 DEF PROCLOG(N, A$)
33020  IF N = 0 THEN PROCADD("-  " + FNPAD$("sysop", 15) + "  " + A$) ELSE PROCADD(STR$(N) + "  " + FNPAD$(AD$(N), 15) + "  " + A$)
33030  IF SCRN = 0 AND N > 0 THEN PRINT MID$(LG$(LT MOD LGN), 12)
33040 ENDPROC

33100 REM ## A remark of the server's own
33110 DEF PROCNOTE(A$)
33120  PROCADD("-  " + FNPAD$("board", 15) + "  " + A$)
33130  IF SCRN = 0 THEN PRINT A$
33140 ENDPROC

33200 REM ##
33210 DEF PROCADD(A$)
33220  LT = LT + 1: LG$(LT MOD LGN) = FNPAD$(TIME$, 19) + "  " + A$: RL = 1
33230 ENDPROC

33300 REM ##
33310 DEF PROCSTARTLOG: PROCADD("-  " + FNPAD$("board", 15) + "  started, " + VER$): ENDPROC

33400 REM ## A$ in K characters
33410 DEF FNPAD$(A$, K) = LEFT$(A$ + STRING$(K, " "), K)

33500 REM ## Writes the new lines to the log file, W microseconds after the last
33510 REM write or later. After a failure the next try is a minute later, and
33520 REM QUIET keeps the errors out of the log.
33530 DEF PROCSAVELOG(W)
33540  LOCAL K
33550  IF LW = LT OR LOGF$ = "" OR TI - TW < W THEN ENDPROC
33560  TW = TI: QUIET = 1: FAIL = 0: K = LW
33570  APPEND#1, LOGF$
33580  IF FAIL = 0 THEN
33590   IF LT - K > LGN THEN PRINT#1, "("; LT - K - LGN; " lines are lost)": K = LT - LGN
33600   DO WHILE K < LT AND FAIL = 0
33610    K = K + 1: PRINT#1, LG$(K MOD LGN)
33620   LOOP
33630   DCLOSE#1
33640  ENDIF
33650  QUIET = 0
33660  IF FAIL = 0 THEN LW = LT: LERR = 0: WT = 1000000: ENDPROC
33670  WT = 60000000
33680  IF LERR = 0 THEN LERR = 1: PROCNOTE(LOGF$ + " cannot be written")
33690 ENDPROC

33700 REM ## The board's IP address
33710 DEF FNIP$
33720  LOCAL A
33730  A = PEEK(0xFFFFFFB0)
33740 = STR$((A >> 24) AND 255) + "." + STR$((A >> 16) AND 255) + "." + STR$((A >> 8) AND 255) + "." + STR$(A AND 255)

34000 REM ### The users' store. UCNT: the users, UOK: 1 when all were read, UTORN: 1
34010 REM when the file does not end in a LF. UNO is the user of the last record,
34020 REM 0 for a bad one, and -1 for one too many. FAIL is as in the store. A
34030 REM file that cannot be read is not an empty one, or anyone could register
34040 REM a name that is taken.
34050 DEF PROCUSERS
34060  LOCAL A$, D, F$, K, S
34070  UOK = 0: UTORN = 0: FAIL = 0
34080  F$ = DIR$("", USER$)
34090  DCLOSE
34100  IF FAIL = 0 AND F$ = "" AND UCNT = 0 THEN UOK = 1: ENDPROC
34110  IF FAIL = 0 THEN DOPEN#1, USER$
34120  IF FAIL THEN PROCNOTE("The users cannot be read"): ENDPROC
34130  UCNT = 0
34140  DO WHILE FAIL = 0
34150   IF EOF(1) THEN EXIT
34160   K = K + 1
34170   LINE INPUT#1, A$
34180   IF FAIL = 0 THEN PROCUSER(A$)
34190   IF UNO < 1 AND D = 0 THEN D = 1: PROCNOTE(USER$ + FNWRONG$(K))
34200  LOOP
34210  S = LOF(1)
34220  IF FAIL = 0 AND S > 0 THEN SEEK#1, S - 1: UTORN = BGET(1) <> 10
34230  DCLOSE#1
34240  IF FAIL THEN PROCNOTE("The users cannot be read") ELSE UOK = 1
34250 ENDPROC

34300 REM ##
34310 DEF FNWRONG$(K)
34320  IF UNO < 0 THEN = " has more than " + STR$(UMAX) + " users"
34330 = " is damaged in line " + STR$(K)

34400 REM ## Takes a record: a new user, or a change of one
34410 DEF PROCUSER(A$)
34420  LOCAL I
34430  UNO = 0
34440  IF FNFIELDS(A$, 1) = 0 THEN ENDPROC
34450  I = FNWHOLE(HF$(4))
34460  IF HF$(1) = "" OR I < 1 OR HF$(3) <> "U" AND HF$(3) <> "L" THEN ENDPROC
34470  IF FNHEX(HF$(5), 32) = 0 OR FNHEX(HF$(0), 64) = 0 THEN ENDPROC
34480  UNO = FNUSER(HF$(1))
34490  IF UNO = 0 AND UCNT >= UMAX THEN UNO = -1: ENDPROC
34500  IF UNO = 0 THEN UCNT = UCNT + 1: UNO = UCNT
34510  UN$(UNO) = HF$(1): UD$(UNO) = HF$(2): UF$(UNO) = HF$(3)
34520  UI(UNO) = I
34530  FOR I = 0 TO 3: US%(UNO, I) = FNWORD(MID$(HF$(5), 8 * I + 1, 8)): NEXT I
34540  FOR I = 0 TO 7: UH%(UNO, I) = FNWORD(MID$(HF$(0), 8 * I + 1, 8)): NEXT I
34550 ENDPROC

34600 REM ## The salt and the hash of user K in hex, as their record has them
34610 DEF FNUSALT$(K)
34620  LOCAL A$, I
34630  FOR I = 0 TO 3: A$ = A$ + HEX$(US%(K, I)): NEXT I
34640 = A$
34650 DEF FNUHASH$(K)
34660  LOCAL A$, I
34670  FOR I = 0 TO 7: A$ = A$ + HEX$(UH%(K, I)): NEXT I
34680 = A$

34700 REM ## Whether A$ is K hex digits, in capitals
34710 DEF FNHEX(A$, K)
34720  LOCAL I
34730  IF LEN(A$) <> K THEN = 0
34740  FOR I = 1 TO K STEP 8
34750   IF HEX$(FNWORD(MID$(A$, I, 8))) <> MID$(A$, I, 8) THEN = 0
34760  NEXT I
34770 = 1

34800 REM ## The number of the user A$, or 0. A FOR would run once with no users.
34810 DEF FNUSER(A$)
34820  LOCAL I
34830  DO WHILE I < UCNT
34840   I = I + 1
34850   IF UN$(I) = A$ THEN = I
34860  LOOP
34870 = 0

34900 REM ## Reads the users again after a failure
34910 DEF PROCUREADY
34920  FAIL = 0
34930  IF UOK = 0 THEN PROCUSERS
34940 ENDPROC

35000 REM ## Writes a record, for a new user A$ or a change. UNO is the user, or 0
35010 REM with FAIL. I, S$, and H$ are the hash's iterations and salt, and the hash.
35020 DEF PROCPUTUSER(A$, D$, F$, I, S$, H$)
35030  PROCUREADY
35040  UNO = 0
35050  IF FAIL THEN ENDPROC
35060  IF FNUSER(A$) = 0 AND UCNT >= UMAX THEN FAIL = 1: PROCNOTE(USER$ + " is full"): ENDPROC
35070  APPEND#1, USER$
35080  IF FAIL THEN UOK = 0: ENDPROC
35090  IF UTORN THEN PRINT#1
35100  UTORN = 0: A$ = "@1|" + A$ + "|" + D$ + "|" + F$ + "|" + STR$(I) + "|" + S$ + "|" + H$
35110  PRINT#1, A$
35120  DCLOSE#1
35130  REM A part of it may be in the file, so the next use reads the file again
35140  IF FAIL THEN UOK = 0: ENDPROC
35150  PROCUSER(A$)
35160 ENDPROC

35200 REM ## A word of the board's random numbers, or of RND where that reads 0
35210 DEF FNRANDOM
35220  LOCAL X
35230  X = PEEK(0xFFFFFF52)
35240  IF X = 0 THEN = INT(RND(1) * 2 ^ 32) - 2 ^ 31
35250 = X

35300 REM ##
35310 DEF FNSALT$
35320  LOCAL A$, K
35330  K = RND(0)
35340  FOR K = 1 TO 4: A$ = A$ + HEX$(FNRANDOM): NEXT K
35350 = A$

35400 REM ## 10 letters and digits, without those that look alike
35410 DEF FNPASSWORD$
35420  LOCAL A$, K
35430  K = RND(0)
35440  FOR K = 1 TO 10: A$ = A$ + MID$("abcdefghjkmnpqrstuvwxyz23456789", (FNRANDOM AND 0x7FFFFFFF) MOD 31 + 1, 1): NEXT K
35450 = A$

35500 REM ## The mark of user K in forum F, the last message that counts as seen.
35505 REM Without one the latest LISTN messages are new, so a newcomer does not get
35510 REM thousands.
35515 DEF FNMARK(K, F)
35520  LOCAL C, M
35525  IF SN%(K, F) > 0 THEN = MIN(SN%(K, F) - 1, MTOP(F))
35530  M = MTOP(F)
35535  DO WHILE M > 0 AND C < LISTN
35540   IF MP%(F, M) > 0 THEN C = C + 1
35545   M = M - 1
35550  LOOP
35555 = M

35560 REM ## The new messages of user K in forum F, up to 100
35565 DEF FNNEW(K, F)
35570  LOCAL C, M
35575  M = FNMARK(K, F)
35580  DO WHILE M < MTOP(F) AND C < 100
35585   M = M + 1
35590   IF MP%(F, M) > 0 THEN C = C + 1
35595  LOOP
35600 = C

35605 REM ##
35610 DEF FNNEW$(C)
35615  IF C > 99 THEN = "99+"
35620 = STR$(C)

35625 REM ## The first new message of user K in forum F, or 0
35630 DEF FNNEXT(K, F)
35635  LOCAL M
35640  M = FNMARK(K, F)
35645  DO WHILE M < MTOP(F)
35650   M = M + 1
35655   IF MP%(F, M) > 0 THEN = M
35660  LOOP
35665 = 0

35670 REM ## Moves the mark of the caller on channel N
35675 DEF PROCMARK(N, F, M)
35680  SN%(UR(N), F) = M + 1: SC(N) = 1
35685 ENDPROC

35700 REM ## Reads the marks: records @1|NAME|TIME|1:17,2:4, of which the last of a
35702 REM name counts. SOK: 1 when they were read, as else none are written, so
35704 REM that the old ones are not lost. STORN: 1 when the file does not end in a LF.
35706 DEF PROCSEENS
35708  LOCAL A$, D, F$, K, S
35710  SOK = 0: STORN = 0: FAIL = 0
35712  IF UOK = 0 THEN PROCNOTE(SEEN$ + " is not read without the users"): ENDPROC
35714  F$ = DIR$("", SEEN$)
35716  DCLOSE
35718  IF FAIL = 0 AND F$ = "" THEN SOK = 1: ENDPROC
35720  IF FAIL = 0 THEN DOPEN#1, SEEN$
35722  DO WHILE FAIL = 0
35724   IF EOF(1) THEN EXIT
35726   K = K + 1
35728   LINE INPUT#1, A$
35730   IF FAIL = 0 THEN IF FNSEEN(A$) = 0 AND D = 0 THEN D = 1: PROCNOTE(SEEN$ + " is damaged in line " + STR$(K))
35732  LOOP
35734  S = LOF(1)
35736  IF FAIL = 0 AND S > 0 THEN SEEK#1, S - 1: STORN = BGET(1) <> 10
35738  DCLOSE#1
35740  IF FAIL THEN PROCNOTE(SEEN$ + " cannot be read") ELSE SOK = 1
35742 ENDPROC

35750 REM ## Takes a record, and is 0 for a damaged one. A name that is no user is
35752 REM skipped, and so is a forum that is not there.
35754 DEF FNSEEN(A$)
35756  LOCAL I, J, K
35758  IF TRIM$(A$) = "" THEN = 1
35760  IF LEFT$(A$, 3) <> "@1|" THEN = 0
35762  I = INSTR(A$, "|", 4): IF I = 0 THEN = 0
35764  J = INSTR(A$, "|", I + 1): IF J = 0 THEN = 0
35766  K = FNUSER(MID$(A$, 4, I - 4)): A$ = MID$(A$, J + 1)
35768  IF FNMARKS(A$, 0) = 0 THEN = 0
35770  IF K = 0 THEN = 1
35772  FOR I = 1 TO FMAX: SN%(K, I) = 0: NEXT I
35774 = FNMARKS(A$, K)

35780 REM ## Whether A$ is marks F:M,F:M, which go to user K if that is not 0
35782 DEF FNMARKS(A$, K)
35784  LOCAL E, F, M, P, Q
35786  P = 1
35788  DO WHILE P <= LEN(A$)
35790   E = INSTR(A$, ",", P): IF E = 0 THEN E = LEN(A$) + 1
35792   Q = INSTR(A$, ":", P): IF Q = 0 OR Q > E THEN = 0
35794   F = FNWHOLE(MID$(A$, P, Q - P)): M = FNWHOLE(MID$(A$, Q + 1, E - Q - 1))
35796   IF F < 1 OR F > FMAX OR M < 0 OR M > NMAX THEN = 0
35798   IF K > 0 THEN SN%(K, F) = M + 1
35800   P = E + 1
35802  LOOP
35804 = 1

35850 REM ## The marks of the call on channel N, at its end, if it moved one. A
35852 REM failure is a line of the log, and stops no one.
35854 DEF PROCPUTSEEN(N)
35856  LOCAL A$, F
35858  IF SC(N) = 0 OR UR(N) = 0 THEN ENDPROC
35860  SC(N) = 0
35862  IF SOK = 0 THEN ENDPROC
35864  FOR F = 1 TO FMAX
35866   IF SN%(UR(N), F) > 0 THEN A$ = A$ + "," + STR$(F) + ":" + STR$(SN%(UR(N), F) - 1)
35868  NEXT F
35870  FAIL = 0
35872  APPEND#1, SEEN$
35874  IF FAIL = 0 AND STORN THEN PRINT#1
35876  IF FAIL = 0 THEN PRINT#1, "@1|"; UN$(UR(N)); "|"; TIME$; "|"; MID$(A$, 2): STORN = 0
35878  DCLOSE#1
35880  IF FAIL THEN STORN = 1: PROCNOTE(SEEN$ + " cannot be written")
35882 ENDPROC

36000 REM ### The error handler. It never touches the card, as an error in it
36010 REM stops the program. A failure of the card or the network has a DS$.
36020 FAIL = 1
36030 IF ER = 4 OR ER = 5 OR ER = 112 OR ER = 113 THEN E$ = DS$ ELSE E$ = ERR$(ER)
36040 IF QUIET = 0 THEN PROCNOTE(E$ + " in " + STR$(EL))
36050 REM RUN drops the caller, and reads the card again
36060 IF TI - ET > ETIME THEN ET = TI: EC = 0
36070 EC = EC + 1
36080 IF EC > EMAX THEN PROCNOTE("Too many errors, the server starts again"): RUN
36090 RESUME NEXT

37000 REM ### The hash of a password: PBKDF2 with HMAC-SHA-256, of 32 bytes. Row N
37010 REM is a channel, or 0 for the sysop. PROCHASH starts it, with the password
37020 REM P$ of up to 64 characters, the salt S$ of 32 hex digits, and I
37030 REM iterations, and PROCSLICE goes on until KN(N) is 0. FNDIGEST$ is it.
37040 DEF PROCHASH(N, P$, S$, I)
37050  LOCAL J, K
37060  PROCPAD(P$, 0x36363636)
37070  FOR K = 0 TO 7: KI%(N, K) = SH%(K): NEXT K
37080  PROCPAD(P$, 0x5C5C5C5C)
37090  FOR K = 0 TO 7: KO%(N, K) = SH%(K): NEXT K
37100  REM The first iteration: the salt and the number 1, with the inner key
37110  FOR K = 0 TO 15: SW%(K) = 0: NEXT K
37120  FOR K = 0 TO 3: SW%(K) = FNWORD(MID$(S$, 8 * K + 1, 8)): NEXT K
37130  SW%(4) = 1: SW%(5) = 0x80000000: SW%(15) = 672
37140  FOR K = 0 TO 7: SH%(K) = KI%(N, K): NEXT K
37150  J = FNSHA(N, 0)
37160  REM and its digest, with the outer key
37170  FOR K = 0 TO 7: SW%(K) = SH%(K): SH%(K) = KO%(N, K): NEXT K
37180  PROCPADDING
37190  J = FNSHA(N, 0)
37200  FOR K = 0 TO 7: KU%(N, K) = SH%(K): KT%(N, K) = SH%(K): NEXT K
37210  KN(N) = I - 1
37220 ENDPROC

37300 REM ## Iterations for up to about 10 ms, and one at least
37310 DEF PROCSLICE(N)
37320  LOCAL J, T
37330  T = TI: PROCPADDING
37340  DO WHILE KN(N) > 0 AND TI - T < 8000
37350   J = FNSHA(N, 1): KN(N) = KN(N) - 1
37360  LOOP
37370 ENDPROC

37400 REM ##
37410 DEF FNDIGEST$(N)
37420  LOCAL A$, K
37430  FOR K = 0 TO 7: A$ = A$ + HEX$(KT%(N, K)): NEXT K
37440 = A$

37500 REM ## The state after the password's block, each byte of it XOR X's
37510 DEF PROCPAD(P$, X)
37520  LOCAL J, K
37530  P$ = P$ + STRING$(64 - LEN(P$), CHR$(0))
37540  FOR K = 0 TO 15
37550   J = 4 * K + 1
37560   SW%(K) = X XOR (ASC(MID$(P$, J, 1)) << 24 OR ASC(MID$(P$, J + 1, 1)) << 16 OR ASC(MID$(P$, J + 2, 1)) << 8 OR ASC(MID$(P$, J + 3, 1)))
37570  NEXT K
37580  FOR K = 0 TO 7: SH%(K) = SI%(K): NEXT K
37590  J = FNSHA(0, 0)
37600 ENDPROC

37700 REM ## The rest of a block after a digest: the end, and the bits with the key's
37710 DEF PROCPADDING
37720  LOCAL K
37730  SW%(8) = 0x80000000: SW%(15) = 768
37740  FOR K = 9 TO 14: SW%(K) = 0: NEXT K
37750 ENDPROC

37800 REM ## The word of 8 hex digits
37810 DEF FNWORD(A$)
37820  LOCAL X
37830  X = VAL("0x" + A$)
37840  IF X >= 2 ^ 31 THEN X = X - 2 ^ 32
37850 = X

37900 REM ## SHA-256's constants. COMPILE came with V3.4: without it the same lines
37910 REM run, at about a tenth of the speed, and COMPILE is a Syntax error, 11.
37920 DEF PROCSTARTHASH
37930  LOCAL A$, K
37940  RESTORE 38590
37950  FOR K = 0 TO 7: READ A$: SI%(K) = FNWORD(A$): NEXT K
37960  FOR K = 0 TO 63: READ A$: SK%(K) = FNWORD(A$): NEXT K
37970  QUIET = 1: FAIL = 0
37980  COMPILE FNSHA
37990  QUIET = 0
38000  IF FAIL THEN IF ER <> 11 THEN PROCNOTE("The hash is slow: " + ERR$(ER))
38010  FAIL = 0: EC = 0
38020 ENDPROC

38100 REM ## SHA-256 of the block SW%(0) to SW%(15), from the state SH% to the next.
38110 REM With XM% = 1 it is an iteration of row XN%: it takes KU% with the inner
38120 REM key, then that digest with the outer one, which is the new KU%, and
38130 REM adds it to KT%. It calls nothing and has no LOCAL, for COMPILE.
38140 REM SHA-256 adds modulo 2^32, which BASIC does not: a sum too large for a
38150 REM word is an error in a variable with %. So XQ has the whole sum, and less
38160 REM the nearest multiple of 2^32, 4294967296, it is a word with its sign.
38170 DEF FNSHA(XN%, XM%)
38180  XP% = XM%
38190  IF XM% = 1 THEN
38200   FOR XI% = 0 TO 7: SW%(XI%) = KU%(XN%, XI%): SH%(XI%) = KI%(XN%, XI%): NEXT XI%
38210  ENDIF
38220  DO
38230   FOR XI% = 16 TO 63
38240    XA% = SW%(XI% - 15): XE% = SW%(XI% - 2)
38250    XS% = (XA% >> 7 OR XA% << 25) XOR (XA% >> 18 OR XA% << 14) XOR XA% >> 3
38260    XT% = (XE% >> 17 OR XE% << 15) XOR (XE% >> 19 OR XE% << 13) XOR XE% >> 10
38270    XQ = SW%(XI% - 16) + XS% + SW%(XI% - 7) + XT%
38280    SW%(XI%) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
38290   NEXT XI%
38300   XA% = SH%(0): XB% = SH%(1): XC% = SH%(2): XD% = SH%(3)
38310   XE% = SH%(4): XF% = SH%(5): XG% = SH%(6): XH% = SH%(7)
38320   FOR XI% = 0 TO 63
38330    XS% = (XE% >> 6 OR XE% << 26) XOR (XE% >> 11 OR XE% << 21) XOR (XE% >> 25 OR XE% << 7)
38340    XQ = XH% + XS% + (XG% XOR XE% AND (XF% XOR XG%)) + SK%(XI%) + SW%(XI%)
38350    XS% = (XA% >> 2 OR XA% << 30) XOR (XA% >> 13 OR XA% << 19) XOR (XA% >> 22 OR XA% << 10)
38360    XR = XQ + XS% + (XA% AND XB% OR XC% AND (XA% OR XB%))
38370    XQ = XQ + XD%
38380    XH% = XG%: XG% = XF%: XF% = XE%: XE% = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
38390    XD% = XC%: XC% = XB%: XB% = XA%: XA% = XR - INT(XR / 4294967296 + 0.5) * 4294967296
38400   NEXT XI%
38410   XQ = SH%(0) + XA%: SH%(0) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
38420   XQ = SH%(1) + XB%: SH%(1) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
38430   XQ = SH%(2) + XC%: SH%(2) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
38440   XQ = SH%(3) + XD%: SH%(3) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
38450   XQ = SH%(4) + XE%: SH%(4) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
38460   XQ = SH%(5) + XF%: SH%(5) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
38470   XQ = SH%(6) + XG%: SH%(6) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
38480   XQ = SH%(7) + XH%: SH%(7) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
38490   IF XP% = 0 THEN EXIT
38500   REM The inner digest: its block again with the outer key
38510   XP% = 0
38520   FOR XI% = 0 TO 7: SW%(XI%) = SH%(XI%): SH%(XI%) = KO%(XN%, XI%): NEXT XI%
38530  LOOP
38540  IF XM% = 1 THEN
38550   FOR XI% = 0 TO 7: KU%(XN%, XI%) = SH%(XI%): KT%(XN%, XI%) = KT%(XN%, XI%) XOR SH%(XI%): NEXT XI%
38560  ENDIF
38570 = 0
38580 REM The first state, and the constants of the 64 rounds
38590 DATA 6A09E667, BB67AE85, 3C6EF372, A54FF53A, 510E527F, 9B05688C, 1F83D9AB, 5BE0CD19
38600 DATA 428A2F98, 71374491, B5C0FBCF, E9B5DBA5, 3956C25B, 59F111F1, 923F82A4, AB1C5ED5
38610 DATA D807AA98, 12835B01, 243185BE, 550C7DC3, 72BE5D74, 80DEB1FE, 9BDC06A7, C19BF174
38620 DATA E49B69C1, EFBE4786, 0FC19DC6, 240CA1CC, 2DE92C6F, 4A7484AA, 5CB0A9DC, 76F988DA
38630 DATA 983E5152, A831C66D, B00327C8, BF597FC7, C6E00BF3, D5A79147, 06CA6351, 14292967
38640 DATA 27B70A85, 2E1B2138, 4D2C6DFC, 53380D13, 650A7354, 766A0ABB, 81C2C92E, 92722C85
38650 DATA A2BFE8A1, A81A664B, C24B8B70, C76C51A3, D192E819, D6990624, F40E3585, 106AA070
38660 DATA 19A4C116, 1E376C08, 2748774C, 34B0BCB5, 391C0CB3, 4ED8AA4A, 5B9CCA4F, 682E6FF3
38670 DATA 748F82EE, 78A5636F, 84C87814, 8CC70208, 90BEFFFA, A4506CEB, BEF9A3F7, C67178F2

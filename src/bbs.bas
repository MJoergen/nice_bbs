10000 REM nice_bbs, a bulletin board system for the NICE platform (PLAN.md).
10010 REM It needs NiceMon V3.4 or later. RUN "/BBS/BBS" starts it, and Q on the
10020 REM keyboard stops it.

10100 REM ## The settings. A line typed after a LOAD changes one for the run.
10110 VER$ = "V0.5"
10120 PORT = 2323
10130 REM A line of the banner, or "" for none, which a board on the LAN may have
10140 WARN$ = "Telnet sends your password in the clear: use one that you have nowhere else."
10150 REM The microseconds that a closing channel gets before it is reset
10160 TCLOSE = 5000000
10170 REM The callers at once, 1 to 3, each on a channel of its own, by which
10180 REM the arrays of the sessions are indexed
10190 NCH = 3
10200 REM The characters of a line of input, whose rest is dropped
10210 LMAX = 78
10220 NL$ = CHR$(13) + CHR$(10)
10230 REM The sysop's screen: 1 shows it, and 0 prints the log instead
10240 SCRN = 1
10250 REM The messages that the screen has rows for
10260 MROWS = 6
10270 REM The wall's file, the highest number of a message in a forum, and the
10280 REM most lines of a body. The forums' list, the most of them, 8 at most, and
10290 REM what their files start with: forum 2 is in F02.MSG, and forum 1 is the
10300 REM wall. The users' file, the most users, the file of the messages that they
10310 REM have seen, and the log file, or "" for none.
10320 USER$ = "USERS.TXT": UMAX = 100: SEEN$ = "SEEN.TXT"
10330 WALL$ = "WALL.MSG": NMAX = 1000: BMAX = 20: FORUM$ = "FORUMS.TXT": FMAX = 8: FPRE$ = "F"
10340 LOGF$ = "BBS.LOG"
10350 REM The iterations of a password's hash, the microseconds after a wrong
10360 REM one, the characters of a name, and the messages that L lists
10370 ITER = 1000: PWAIT = 3000000: AMAX = 16: LISTN = 20
10380 REM The limits of an address: the rows of the table of addresses, its
10390 REM sessions at once, and its connections in a minute. The seconds that a
10400 REM caller has to log in.
10410 TMAX = 32: ASES = 2: ACON = 6: LOGIN = 60
10420 REM The minutes without input after which a caller is logged off
10430 IDLE = 5

10500 REM ## UP: 1 while the channel has a caller. AD$: the caller's address.
10510 REM TC: when the close began. TL: when the last input came. TB: when
10520 REM the caller came.
10530 REM SI$: when the caller came, or gave a name. LA$: the last command.
10540 REM TE: when the session ended, whose queue is still sent.
10550 REM NF: the channel that tells a caller that the board is full
10560 NF = NCH + 1
10570 DIM UP(NCH), AD$(NF), TC(NF), TL(NCH), TB(NCH)
10580 DIM SI$(NCH), LA$(NCH)
10590 DIM TE(NCH)

10600 REM ## The input. IB$: bytes not looked at yet. LN$: the line so far.
10610 REM CR: 1 after a CR. TN: the state of the telnet filter. UL, UB: the
10620 REM bytes of a letter in UTF-8 still to come, and what its last one adds.
10630 DIM IB$(NCH), LN$(NCH), CR(NCH), TN(NCH), UL(NCH), UB(NCH)

10700 REM ## The output: row N of OQ$ is the queue, sent up to OH, filled up to OT.
10710 REM It holds one visit's: a page, telnet's answers, and the last words.
10720 OMAX = LISTN + BMAX + 10
10730 DIM OQ$(NCH, OMAX), OH(NCH), OT(NCH)

10800 REM ## The hash, at PROCHASH. KN: the iterations that row N still needs, and KT%
10810 REM what they give. The compiled function has the names that start with X.
10820 DIM SK%(63), SI%(7), SW%(63), SH%(7)
10830 DIM KN(NCH), KI%(NCH, 7), KO%(NCH, 7), KU%(NCH, 7), KT%(NCH, 7)

10900 REM ## The forums, with the state of each in the arrays from MP% on, as at
10910 REM PROCSCAN. FT$: their names, "" for none, and FCNT: how many have one. FM:
10920 REM the one that the store uses, which is CF of a caller, or SF of the sysop.
10930 REM MP%: the offset of each message plus 1, or 0, negative for a deleted one.
10940 DIM FT$(FMAX), MP%(FMAX, NMAX), MTOP(FMAX), MCNT(FMAX), MDEL(FMAX), WOK(FMAX), TORN(FMAX): FM = 1: FCNT = 1
10950 REM BN, BD$: the lines of a body, which channel N writes or reads, and in
10960 REM row 0 the sysop. HF$: the fields of a record.
10970 DIM BN(NCH), BD$(NCH, BMAX), HF$(6)

11000 REM ## The users: the name, the date of the registration, U or L for a locked
11010 REM one, the hash's iterations, salt, and hash, and the wrong passwords. The
11020 REM salt and hash are words, as a string takes a word for each character.
11030 DIM UN$(UMAX), UD$(UMAX), UF$(UMAX), UI(UMAX), US%(UMAX, 3), UH%(UMAX, 7), WR(UMAX): UCNT = 0

11100 REM ## The table of addresses, at FNMANY
11110 DIM AT$(TMAX), AL(TMAX), AW(TMAX), AC(TMAX), AR(TMAX): AROW = 1

11200 REM ## The sessions. ST: what a line is, 1 the name, 2 a command, 3 a subject,
11210 REM 4 a line of a body, 0 nothing, as the session is over, and at a login 5
11220 REM to 9, at PROCYESNO. NA$: the name. UR: the user's number after the login.
11230 DIM ST(NCH), NA$(NCH), SU$(NCH), UR(NCH), PW$(NCH), SL$(NCH), TR(NCH), HJ(NCH), HW(NCH), CF(NCH), LP(NCH)
11240 REM LR: the message read last, RE: the one that the post being written answers
11250 DIM LR(NCH), RE(NCH)
11260 REM SN%(K, F): 1 more than the mark of user K in forum F, the last message that
11270 REM counts as seen, or 0 for none. SC: 1 when a call moved a mark.
11280 DIM SN%(UMAX, FMAX), SC(NCH)

11300 REM ## The log's latest lines: line K is in LG$(K MOD LGN). LT: the lines so
11310 REM far, LW: those in the file. WT: the wait from TW, the last write.
11320 LGN = 100: DIM LG$(LGN): LT = 0: LW = 0: WT = 1000000: TW = 0: LERR = 0: QUIET = 0
11330 REM More than EMAX errors in ETIME microseconds start the server again.
11340 REM EC: the errors since ET
11350 EMAX = 50: ETIME = 10000000: EC = 0: ET = 0

11400 REM ## The sysop's screen, whose state is at PROCKEY
11410 TODAY = 0: VW = 0: KM$ = "": KD$ = "": KT$ = "": KQ$ = "": KE = 0: PG = 0: PB = 0: VB = 0: CK$ = "": TS = 0: DONE = 0: UG = 0: PU = 0
11420 REM What has to be drawn again: the sessions, messages, log, bottom row
11430 RS = 1: RM = 1: RL = 1: RB = 1

11500 REM ## The start
11510 IF SCRN THEN CLS
11520 PRINT "NICE BBS "; VER$
11530 IF PEEK(0xFFFFFFB0) = 0 THEN DHCP
11540 IF PEEK(0xFFFFFFB0) = 0 THEN PRINT "The BBS needs an IP address": END
11550 TRAP 38000
11560 PROCSTARTHASH: PROCSTARTLOG: PROCFORUMS: PROCUSERS: PROCSEENS
11570 IF SCRN THEN PROCFRAME: GOTO 11620
11580 IF WOK(FM) THEN PRINT "Messages: "; MCNT(FM) ELSE PRINT "The messages cannot be read"
11590 PRINT "Port "; PORT; ", Q stops the server"

11600 REM ## The main loop: a key of the sysop, and a visit to every channel.
11610 REM BASIC looks for CTRL-C now and then only, so GET mostly takes it
11620 DO
11630  GET K$
11640  IF K$ <> "" THEN FM = SF: PROCKEY(K$)
11650  IF DONE THEN EXIT
11660  FOR N = 1 TO NCH: PROCCHAN(N): NEXT N
11670  PROCFULL
11680  IF SCRN THEN FM = SF: PROCDRAW
11690  IF PU > 0 THEN PROCRESET
11700  PROCSAVELOG(WT)
11710 LOOP
11720 FOR N = 1 TO NCH: PROCPUTSEEN(N): NEXT N
11730 TCP CLOSE
11740 PROCLOG(0, "stopped the server")
11750 PROCSAVELOG(0)
11760 IF SCRN THEN CLS: CURSOR ON
11770 PRINT "The server is stopped"
11780 END

12000 REM ### The sysop's list of users, when VW is 3, in the rows of the messages.
12010 REM UG: the users before the first row. PU: the user who gets a new
12020 REM password while its hash is made, PN$: that password, PS$: its salt.
12030 DEF PROCUSERKEY(K$)
12040  ON INSTR("NPQTKC", K$) GOTO 12060, 12080, 12100, 12110, 12110, 12110
12050 ENDPROC
12060 IF UG + MROWS < UCNT THEN UG += MROWS: RS = 1
12070 ENDPROC
12080 UG = MAX(0, UG - MROWS): RS = 1
12090 ENDPROC
12100 PROCQUERYSTOP: ENDPROC
12110 KM$ = K$: KD$ = "": ENDPROC

12200 REM ##
12210 DEF PROCUSERROWS
12220  LOCAL K, S, S$
12230  DO WHILE K < UCNT
12240   K += 1
12250   IF UF$(K) = "L" THEN S += 1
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
13990 IF (C AND 127) >= 32 AND C <> 127 AND LEN(KD$) < 30 THEN KD$ += K$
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
15640 IF C >= 48 AND C <= 57 AND LEN(KD$) < 5 THEN KD$ += K$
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
15830  FOR I = 1 TO NCH: K += UP(I): NEXT I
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
16460   PG += 1
16470   IF MP%(FM, PG) <> 0 THEN K += 1
16480  LOOP
16490  IF PG >= MTOP(FM) THEN PG = 0
16500 ENDPROC

16600 REM ## The highest message up to M, also a deleted one, or 0
16610 DEF FNBELOW(M)
16620  DO WHILE M > 0
16630   IF MP%(FM, M) <> 0 THEN = M
16640   M -= 1
16650  LOOP
16660 = 0

16700 REM ## A message, in pages if it has more lines than the rows. V1$ and V2$
16710 REM keep its header, as the callers read others.
16720 DEF PROCVIEW(M)
16730  PROCFETCH(0, M)
16740  IF FNNONE(M) THEN ENDPROC
16750  V1$ = " MESSAGE " + STR$(M) + ", by " + HA$ + ", " + LEFT$(HT$, 16)
16760  IF HR > 0 THEN V1$ += ", a reply to " + STR$(HR)
16770  V2$ = " Subject: " + HS$
16780  VW = 1: VB = 0
16790  PROCPAGE
16800 ENDPROC

16900 REM ##
16910 DEF PROCPAGE
16920  LOCAL R
16930  PROCROW(MR, V1$): PROCROW(MR + 1, LEFT$(V2$, 79))
16940  FOR R = MR + 2 TO 28
16950   VB += 1
16960   IF VB <= BN(0) THEN PROCROW(R, " " + BD$(0, VB)) ELSE PROCROW(R, "")
16970  NEXT R
16980 ENDPROC

17000 REM ##
17010 DEF PROCMORE
17020  IF VB < BN(0) THEN PROCPAGE ELSE VW = 0: PROCFRAME
17030 ENDPROC

17100 REM ## The whole screen. GR: the row of the log's title.
17110 DEF PROCFRAME
17120  LOCAL R
17130  CURSOR OFF
17140  MR = 6 + NCH: GR = MR
17150  IF VW <> 2 THEN GR = MR + FNROWS + 4
17160  PROCROW(0, FNPAD$(" NICE BBS " + VER$, 26) + FNIP$ + " port " + STR$(PORT))
17170  PROCROW(1, "")
17180  PROCROW(3, " CH STATE      NAME             ADDRESS          SINCE     IDLE   LAST")
17190  PROCRULE(4): PROCROW(5 + NCH, "")
17200  IF VW <> 2 THEN
17210   IF VW = 0 THEN PROCROW(MR + 1, "   NO  DATE             AUTHOR           LINES  SUBJECT")
17220   IF VW = 3 THEN PROCROW(MR + 1, "   NO  NAME             REGISTERED        STATE    WRONG")
17230   IF VW = 4 THEN PROCROW(MR + 1, "   NO  NAME                            MESSAGES  DELETED  FILE")
17240   PROCRULE(MR + 2): PROCROW(GR - 1, "")
17250  ENDIF
17260  PROCROW(GR, " LOG"): PROCRULE(GR + 1)
17270  PROCRULE(29)
17280  IF VW = 0 OR VW = 2 THEN PROCROW(30, " D Delete  R Read  T Throw out  N/P Page  F Forums  U Users  L Log  Q Quit")
17290  IF VW = 3 THEN PROCROW(30, " K Lock/unlock  C Password  T Throw out  N/P Page  U Messages  L Log  Q Quit")
17300  IF VW = 4 THEN PROCROW(30, " S Show  E Name  T Throw out  F Messages  U Users  L Log  Q Quit")
17310  CK$ = "": TS = 0: RS = 1: RM = 1: RL = 1: RB = 1: LD = -1
17320 ENDPROC

17400 REM ##
17410 DEF FNROWS
17420  IF VW = 4 THEN = FMAX
17430 = MROWS

17500 REM ##
17510 DEF PROCRULE(R): CHAR 0, R, STRING$(80, "-"): ENDPROC
17520 DEF PROCROW(R, A$): CHAR 0, R, FNPAD$(A$, 80): ENDPROC

17600 REM ## Draws what changed. The clock is looked at 5 times a second.
17610 DEF PROCDRAW
17620  IF TI - TS > 200000 THEN PROCTICK
17630  IF RS THEN PROCSESSIONS
17640  IF RS AND VW = 4 THEN PROCFORUMROWS
17650  IF RS AND VW = 3 THEN PROCUSERROWS
17660  RS = 0
17670  IF RM AND VW = 0 THEN RM = 0: PROCMESSAGES
17680  IF RL AND VW <> 1 THEN RL = 0: PROCLOGROWS
17690  IF RB THEN RB = 0: PROCBOTTOM
17700 ENDPROC

17800 REM ##
17810 DEF PROCTICK
17820  LOCAL A$
17830  TS = TI: A$ = TIME$
17840  IF A$ = CK$ THEN ENDPROC
17850  IF LEFT$(A$, 10) <> LEFT$(CK$, 10) AND CK$ <> "" THEN TODAY = 0
17860  CK$ = A$: RS = 1
17870  CHAR 60, 0, A$
17880 ENDPROC

17900 REM ##
17910 DEF PROCSESSIONS
17920  LOCAL I, K, S$
17930  FOR I = 1 TO NCH
17940   S$ = " " + FNPAD$(STR$(I), 3)
17950   IF UP(I) THEN
17960    K += 1
17970    S$ += FNPAD$(FNSTATE$(I), 11) + FNPAD$(NA$(I), 17) + FNPAD$(AD$(I), 17)
17980    S$ += FNPAD$(SI$(I), 10) + FNPAD$(FNIDLE$(I), 7) + LEFT$(LA$(I), 13)
17990   ELSE
18000    S$ += "free"
18010   ENDIF
18020   PROCROW(4 + I, S$)
18030  NEXT I
18040  PROCROW(2, FNPAD$(" SESSIONS", 57) + "on " + STR$(K) + " of " + STR$(NCH) + ", today " + STR$(TODAY))
18050 ENDPROC

18100 REM ## Without the messages it does not try the card, which a command does
18110 DEF PROCMESSAGES
18120  LOCAL K, M, S$
18130  M = PG: PB = 0
18140  IF M = 0 THEN M = MTOP(FM)
18150  FOR K = 1 TO MROWS
18160   M = FNBELOW(M): S$ = ""
18170   IF WOK(FM) AND M > 0 THEN PROCHEAD(M): S$ = FNMESSAGE$: PB = M
18180   IF WOK(FM) = 0 AND K = 1 THEN S$ = " The messages cannot be read"
18190   PROCROW(MR + 2 + K, S$): M -= 1
18200  NEXT K
18210  S$ = " MESSAGES"
18220  IF FCNT > 1 THEN S$ += " in " + FNFORUM$(FM)
18230  PROCROW(MR, FNPAD$(S$, 57) + STR$(MCNT(FM) + MDEL(FM)) + ", deleted " + STR$(MDEL(FM)))
18240 ENDPROC

18300 REM ##
18310 DEF FNMESSAGE$
18320  IF HNO = 0 THEN = " (this message cannot be read)"
18330  IF HD THEN HS$ = "(deleted)"
18340 = " " + STR$(HNO, 4) + "  " + FNPAD$(HT$, 16) + " " + FNPAD$(HA$, 17) + STR$(HL, 5) + "  " + LEFT$(HS$, 31)

18400 REM ##
18410 DEF PROCBOTTOM
18420  LOCAL A$
18430  A$ = KT$
18440  IF VW = 1 THEN A$ = "Any key goes back to the messages."
18450  IF VW = 1 AND VB < BN(0) THEN A$ = "Any key shows the rest of the message."
18460  IF KM$ <> "" THEN A$ = KQ$ + " (Y/N)? _"
18470  IF KM$ = "D" THEN A$ = "Delete message: " + KD$ + "_"
18480  IF KM$ = "K" THEN A$ = "Lock or unlock user: " + KD$ + "_"
18490  IF KM$ = "R" THEN A$ = "Read message: " + KD$ + "_"
18500  IF KM$ = "C" THEN A$ = "New password for user: " + KD$ + "_"
18510  IF KM$ = "T" THEN A$ = "Throw out channel: " + KD$ + "_"
18520  IF KM$ = "S" THEN A$ = "Show forum: " + KD$ + "_"
18530  IF KM$ = "E" THEN A$ = "Name of forum number: " + KD$ + "_"
18540  IF KM$ = "N" THEN A$ = "Name of forum " + STR$(KM) + ": " + KD$ + "_"
18550  PROCROW(31, " " + A$)
18560 ENDPROC

18600 REM ## The log's rows, from GR + 2 to 28. LD: the latest line that they show, or
18610 REM -1 when all are to be drawn. A few new lines scroll the full rows up.
18620 DEF PROCLOGROWS
18630  LOCAL H, J, K
18640  H = 27 - GR
18650  IF LD >= H AND LT - LD <= 3 THEN
18660   DO WHILE LD < LT
18670    LD += 1: SCROLL 0, GR + 2, 79, 28: PROCROW(28, " " + MID$(LG$(LD MOD LGN), 12))
18680   LOOP
18690  ELSE
18700   J = MAX(0, LT - H): LD = LT
18710   FOR K = 1 TO H
18720    IF J + K <= LT THEN PROCROW(GR + 1 + K, " " + MID$(LG$((J + K) MOD LGN), 12)) ELSE PROCROW(GR + 1 + K, "")
18730   NEXT K
18740  ENDIF
18750 ENDPROC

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
19520  LOCAL A$, I, K
19530  UP(N) = 1: AD$(N) = TCPIP$(N): TL(N) = TI: TB(N) = TI
19540  SI$(N) = RIGHT$(TIME$, 8): LA$(N) = "": RS = 1
19550  PROCFRESH(N)
19560  FOR I = 1 TO NCH
19570   IF I <> N AND UP(I) AND AD$(I) = AD$(N) THEN K += 1
19580  NEXT I
19590  IF FNMANY(AD$(N)) THEN A$ = "Too many connections from your address. Please try again in a minute."
19600  IF A$ = "" AND K >= ASES THEN A$ = "There are " + STR$(K) + " callers from your address already. Please try again later."
19610  IF A$ <> "" THEN PROCREFUSE(N, A$, K): ENDPROC
19620  TODAY += 1
19630  PROCLOG(N, "connected")
19640  PROCBANNER(N)
19650 ENDPROC

19700 REM ## A caller who gets the line A$ and no session. The log tells only of the
19710 REM first refusal of an address in a minute, so a flood of them is one line.
19720 DEF PROCREFUSE(N, A$, K)
19730  ST(N) = 0: NA$(N) = "": UR(N) = 0: TE(N) = TI
19740  PROCSEND(N, NL$ + A$ + NL$)
19750  IF FNTELL = 0 THEN ENDPROC
19760  IF K >= ASES THEN A$ = STR$(K) + " callers" ELSE A$ = "more than " + STR$(ACON) + " connections in a minute"
19770  PROCLOG(N, "refused, " + A$ + " from this address")
19780 ENDPROC

19800 REM ##
19810 DEF PROCCLOSE(N)
19820  PROCPUTSEEN(N)
19830  UP(N) = 0: TC(N) = TI: RS = 1: OH(N) = 0: OT(N) = 0: PW$(N) = ""
19840  TCP CLOSE#N
19850 ENDPROC

19900 REM ## The session is over, and the channel closes when the queue is sent
19910 DEF PROCEND(N)
19920  ST(N) = 0: TE(N) = TI: RS = 1
19930 ENDPROC

20000 REM ## A peer that vanished would hold the channel for 2 minutes
20010 DEF PROCCLOSING(N)
20020  IF TI - TC(N) < TCLOSE THEN ENDPROC
20030  TCP CLOSE#N, 1
20040  PROCLOG(N, "gone, reset")
20050 ENDPROC

20100 REM ## An idle caller holds a channel that another one may want, and so does
20110 REM one who does not log in, such as a scanner of ports. A hash waits.
20120 DEF PROCIDLE(N)
20130  IF UR(N) = 0 AND KN(N) = 0 AND TI - TB(N) >= LOGIN * 1000000 THEN
20140   PROCSEND(N, NL$ + "You did not log in in time. Goodbye." + NL$)
20150   PROCLOG(N, "no login in " + STR$(LOGIN) + " seconds, logged off")
20160   PROCEND(N)
20170  ENDPROC
20180 ENDIF
20190 IF TI - TL(N) < IDLE * 60000000 THEN ENDPROC
20200 PROCSEND(N, NL$ + "You were idle for too long. Goodbye." + NL$)
20210 PROCLOG(N, "idle for " + STR$(IDLE) + " minutes, logged off")
20220 PROCEND(N)
20230 ENDPROC

20300 REM ## For the sysop
20310 DEF PROCTHROWOUT(N)
20320  PROCSEND(N, NL$ + "The sysop has ended your call. Goodbye." + NL$)
20330  PROCLOG(N, "thrown out by the sysop")
20340  PROCEND(N)
20350 ENDPROC

20400 REM ## The channel NF. It listens while no other does, and has no session.
20410 DEF PROCFULL
20420  LOCAL A$, K, S
20430  S = TCPSTATE(NF)
20440  IF S = 5 OR S = 1 THEN ENDPROC
20450  IF S = 4 THEN PROCCLOSING(NF): ENDPROC
20460  IF S = 0 THEN
20470   IF FNROOM = 0 THEN TCP LISTEN#NF, PORT
20480  ENDPROC
20490 ENDIF
20500 IF S > 0 THEN
20510  AD$(NF) = TCPIP$(NF)
20520  K = FNMANY(AD$(NF))
20530  A$ = STR$(NCH) + " callers"
20540  IF NCH = 1 THEN A$ = "1 caller"
20550  TCP SEND#NF, NL$ + "The board is full, with " + A$ + ". Please try again later." + NL$, K
20560  IF FNTELL THEN PROCLOG(NF, "turned away, the board is full")
20570 ENDIF
20580 TC(NF) = TI
20590 TCP CLOSE#NF
20600 ENDPROC

20700 REM ## Whether a channel for a session listens
20710 DEF FNROOM
20720  LOCAL I
20730  FOR I = 1 TO NCH
20740   IF TCPSTATE(I) = 5 THEN = 1
20750  NEXT I
20760 = 0

21000 REM ### The session. A routine that ends it calls PROCEND, and the connections'
21010 REM layer closes it. GNU telnet drops a byte of a typed letter until it
21020 REM has DO BINARY.
21030 DEF PROCBANNER(N)
21040  PROCRAW(N, CHR$(255) + CHR$(253) + CHR$(0))
21050  PROCSEND(N, NL$ + "NICE BBS " + VER$ + NL$)
21060  PROCSEND(N, "A bulletin board in BASIC on a MEGA65" + NL$)
21070  IF WARN$ <> "" THEN PROCSEND(N, WARN$ + NL$)
21080  PROCSEND(N, NL$)
21090  ST(N) = 1: NA$(N) = "": UR(N) = 0: TR(N) = 0: HW(N) = 0: CF(N) = FNFIRST: LR(N) = 0: RE(N) = 0
21100  PROCPROMPT(N)
21110 ENDPROC

21200 REM ## One line at most in each visit, so that no caller holds the loop
21210 DEF PROCINPUT(N)
21220  LOCAL A$
21230  FM = CF(N)
21240  IF ST(N) = 9 THEN PROCWORK(N): ENDPROC
21250  PROCREAD(N)
21260  IF GOT THEN TL(N) = TI
21270  IF WHOLE = 0 THEN ENDPROC
21280  A$ = LN$(N): LN$(N) = ""
21290  PROCLINE(N, A$)
21300  RS = 1
21310  PROCPROMPT(N)
21320 ENDPROC

21400 REM ## A line of the caller, by the state of the session
21410 DEF PROCLINE(N, A$)
21420  ON ST(N) GOTO 21430, 21440, 21450, 21460, 21480, 21490, 21500, 21510
21430 PROCNAME(N, UPPER$(TRIM$(A$))): ENDPROC
21440 PROCCOMMAND(N, UPPER$(TRIM$(A$))): ENDPROC
21450 PROCSUBJECT(N, TRIM$(A$)): ENDPROC
21460 PROCBODY(N, A$)
21470 ENDPROC
21480 PROCYESNO(N, UPPER$(TRIM$(A$))): ENDPROC
21490 PROCPASSWORD(N, A$): ENDPROC
21500 PROCCHOOSE(N, A$): ENDPROC
21510 PROCAGAIN(N, A$)
21520 ENDPROC

21600 REM ## What the next line is asked with
21610 DEF PROCPROMPT(N)
21620  ON ST(N) GOTO 21640, 21650, 21660, 21670, 21690, 21700, 21700, 21730
21630 ENDPROC
21640 PROCSEND(N, "Your name: "): ENDPROC
21650 PROCHIDDEN(N): PROCSEND(N, NL$ + FNFORUM$(CF(N)) + "> "): ENDPROC
21660 PROCSEND(N, "Subject: "): ENDPROC
21670 IF BN(N) < BMAX THEN PROCSEND(N, STR$(BN(N) + 1, 2) + ": ") ELSE PROCSEND(N, ". or /A: ")
21680 ENDPROC
21690 PROCSEND(N, "There is no user " + NA$(N) + ". Register this name (Y/N)? "): ENDPROC
21700 PROCHIDE(N)
21710 IF UR(N) > 0 THEN PROCSEND(N, MID$("Old New ", 4 * ST(N) - 23, 4) + "password: ") ELSE PROCSEND(N, "Password: ")
21720 ENDPROC
21730 PROCHIDE(N): PROCSEND(N, "Again: ")
21740 ENDPROC

21800 REM ## The name, in capitals
21810 DEF PROCNAME(N, A$)
21820  IF A$ = "" THEN ENDPROC
21830  IF FNISNAME(A$) = 0 THEN
21840   PROCSEND(N, "A name has up to " + STR$(AMAX) + " letters, digits, blanks, and . - _ '" + NL$)
21850  ENDPROC
21860 ENDIF
21870 PROCUREADY
21880 IF FAIL THEN PROCNOUSERS(N): ENDPROC
21890 IF FNUSER(A$) > 0 THEN NA$(N) = A$: ST(N) = 6: ENDPROC
21900 IF UCNT < UMAX THEN NA$(N) = A$: ST(N) = 5: ENDPROC
21910 PROCSEND(N, "There is no user " + A$ + ", and no room for a new one." + NL$)
21920 ENDPROC

22000 REM ## The user K, whose password was right. An older call of K ends, as it
22010 REM most likely lost its connection.
22020 DEF PROCENTER(N, K)
22030  LOCAL I
22040  IF UF$(K) = "L" THEN PROCSEND(N, "This account is locked. Goodbye." + NL$): PROCLOG(N, "locked, " + NA$(N)): PROCEND(N): ENDPROC
22050  FOR I = 1 TO NCH
22060   IF I <> N AND UP(I) AND ST(I) > 0 AND UR(I) = K THEN PROCREPLACED(I)
22070  NEXT I
22080  UR(N) = K: ST(N) = 2: SI$(N) = RIGHT$(TIME$, 8): TR(N) = 0
22090  PROCLOG(N, "logged in as " + NA$(N))
22100  CF(N) = FNFIRST: FM = CF(N): LP(N) = 0: LR(N) = 0
22110  PROCSEND(N, "Welcome, " + NA$(N) + ". ")
22120  PROCREADY
22130  IF FAIL THEN PROCNOCARD(N) ELSE PROCSEND(N, FNCOUNT$(K) + " Type ? for help." + NL$): PROCOTHERS(N)
22140  IF WR(K) = 1 THEN PROCSEND(N, "There was 1 wrong password since your last call." + NL$)
22150  IF WR(K) > 1 THEN PROCSEND(N, "There were " + STR$(WR(K)) + " wrong passwords since your last call." + NL$)
22160  WR(K) = 0
22170 ENDPROC

22200 REM ##
22210 DEF FNCOUNT$(K)
22220  LOCAL C
22230  C = FNNEW(K, FM)
22240  IF MCNT(FM) = 1 AND C = 1 THEN = "There is 1 message, and it is new."
22250  IF MCNT(FM) = 1 THEN = "There is 1 message."
22260  IF C > 0 THEN = "There are " + STR$(MCNT(FM)) + " messages, " + FNNEW$(C) + " of them new."
22270 = "There are " + STR$(MCNT(FM)) + " messages."

22300 REM ##
22310 DEF PROCREPLACED(I)
22320  PROCSEND(I, NL$ + "You logged in from elsewhere, so this call ends. Goodbye." + NL$)
22330  PROCLOG(I, "ended, as " + NA$(I) + " logged in again")
22340  PROCEND(I)
22350 ENDPROC

22400 REM ## Whether A$, in capitals, is a name. No | is in it, for the store.
22410 DEF FNISNAME(A$)
22420  LOCAL C, I
22430  IF LEN(A$) > AMAX THEN = 0
22440  FOR I = 1 TO LEN(A$)
22450   C = ASC(MID$(A$, I, 1))
22460   IF C < 192 AND INSTR("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 .-_'", CHR$(C)) = 0 THEN = 0
22470   IF C = 215 OR C = 247 THEN = 0
22480  NEXT I
22490 = 1

22500 REM ##
22510 DEF PROCNOCARD(N)
22520  PROCSEND(N, "The messages cannot be read now." + NL$)
22530 ENDPROC

22600 REM ##
22610 DEF PROCNOUSERS(N): PROCSEND(N, "The users cannot be read now, so no one can log in." + NL$): ENDPROC

22700 REM ## The passwords. ST is 5 for the Y or N before a registration, 6 for the
22710 REM password of a login, 7 and 8 for a new one and the same again, and 9
22720 REM when no line is wanted: a hash is made, to check a password when HJ is 1
22730 REM or for a new one when it is 2, or a wait runs up to HW. With a UR the
22740 REM caller is logged in, and changes the password. TR: the wrong ones in a
22750 REM row. PW$: a new one until it came again. SL$: its salt.
22760 DEF PROCYESNO(N, A$)
22770  IF A$ = "N" OR A$ = "" THEN PROCNONAME(N): ENDPROC
22780  IF A$ <> "Y" THEN ENDPROC
22790  PROCADVICE(N, "drops the registration.")
22800 ENDPROC

22900 REM ##
22910 DEF PROCADVICE(N, A$)
22920  ST(N) = 7
22930  PROCSEND(N, "Choose a password of 8 to 64 characters. It is sent in the clear, so use one" + NL$)
22940  PROCSEND(N, "that you have nowhere else. /A " + A$ + NL$)
22950 ENDPROC

23000 REM ## Back to the name, or to the menu
23010 DEF PROCNONAME(N)
23020  IF UR(N) > 0 THEN ST(N) = 2: PROCSEND(N, "The password stays as it was." + NL$): ENDPROC
23030  ST(N) = 1: NA$(N) = ""
23040 ENDPROC

23100 REM ## telnet shows what is typed, but not after WILL ECHO, up to WONT ECHO
23110 DEF PROCHIDE(N): PROCRAW(N, CHR$(255) + CHR$(251) + CHR$(1)): ENDPROC
23120 DEF PROCUNHIDE(N): PROCRAW(N, CHR$(255) + CHR$(252) + CHR$(1) + NL$): ENDPROC
23130 DEF PROCPASSWORD(N, A$)
23140  LOCAL K
23150  PROCUNHIDE(N)
23160  IF A$ = "" THEN PROCNONAME(N): ENDPROC
23170  PROCUREADY
23180  IF FAIL = 0 THEN K = FNUSER(NA$(N))
23190  IF K = 0 THEN PROCNOUSERS(N): PROCNONAME(N): ENDPROC
23200  IF LEN(A$) > 64 THEN PROCWRONG(N, K): ENDPROC
23210  PROCHASH(N, A$, FNUSALT$(K), UI(K))
23220  HJ(N) = 1: ST(N) = 9
23230 ENDPROC

23300 REM ##
23310 DEF PROCCHOOSE(N, A$)
23320  PROCUNHIDE(N)
23330  IF UPPER$(A$) = "/A" THEN PROCNONAME(N): ENDPROC
23340  IF LEN(A$) < 8 OR LEN(A$) > 64 THEN PROCSEND(N, "A password has 8 to 64 characters." + NL$): ENDPROC
23350  PW$(N) = A$: ST(N) = 8
23360 ENDPROC

23400 REM ##
23410 DEF PROCAGAIN(N, A$)
23420  LOCAL P$
23430  P$ = PW$(N): PW$(N) = ""
23440  PROCUNHIDE(N)
23450  IF UPPER$(A$) = "/A" THEN PROCNONAME(N): ENDPROC
23460  IF A$ <> P$ THEN ST(N) = 7: PROCSEND(N, "The two are not the same." + NL$): ENDPROC
23470  SL$(N) = FNSALT$
23480  PROCHASH(N, P$, SL$(N), ITER)
23490  HJ(N) = 2: ST(N) = 9
23500 ENDPROC

23600 REM ## A part of the hash, or of the wait. GOT keeps the call of a caller who
23610 REM closed only their own side.
23620 DEF PROCWORK(N)
23630  GOT = 1
23640  IF HW(N) > TI THEN ENDPROC
23650  IF HW(N) > 0 THEN HW(N) = 0: ST(N) = 6: PROCPROMPT(N): ENDPROC
23660  PROCSLICE(N)
23670  IF KN(N) > 0 THEN ENDPROC
23680  IF HJ(N) = 1 THEN PROCCHECK(N, FNDIGEST$(N)) ELSE PROCNEWHASH(N, FNDIGEST$(N))
23690  RS = 1
23700  PROCPROMPT(N)
23710 ENDPROC

23800 REM ##
23810 DEF PROCCHECK(N, H$)
23820  LOCAL K
23830  PROCUREADY
23840  IF FAIL = 0 THEN K = FNUSER(NA$(N))
23850  IF K = 0 THEN PROCNOUSERS(N): PROCNONAME(N): ENDPROC
23860  IF H$ <> FNUHASH$(K) THEN PROCWRONG(N, K): ENDPROC
23870  IF UR(N) > 0 THEN TR(N) = 0: PROCADVICE(N, "keeps the old one.") ELSE PROCENTER(N, K)
23880 ENDPROC

23900 REM ##
23910 DEF PROCWRONG(N, K)
23920  WR(K) += 1: TR(N) += 1
23930  PROCLOG(N, "wrong password for " + NA$(N))
23940  IF TR(N) > 2 THEN PROCSEND(N, "That is not the password. Goodbye." + NL$): PROCEND(N): ENDPROC
23950  PROCSEND(N, "That is not the password." + NL$)
23960  HW(N) = TI + PWAIT: ST(N) = 9
23970 ENDPROC

24000 REM ##
24010 DEF PROCREGISTER(N, H$)
24020  PROCUREADY
24030  IF FAIL = 0 THEN IF FNUSER(NA$(N)) > 0 THEN PROCSEND(N, "The name " + NA$(N) + " was taken meanwhile." + NL$): PROCNONAME(N): ENDPROC
24040  PROCPUTUSER(NA$(N), TIME$, "U", ITER, SL$(N), H$)
24050  IF FAIL THEN PROCSEND(N, "The registration cannot be saved now." + NL$): PROCNONAME(N): ENDPROC
24060  WR(UNO) = 0: PROCLOG(N, "registered " + NA$(N))
24070  PROCENTER(N, UNO)
24080 ENDPROC

24100 REM ## The commands. C$ is in capitals.
24110 REM LP(N): the message that an empty line goes on with, right after a list
24120 DEF PROCCOMMAND(N, C$)
24130  LOCAL M
24140  M = LP(N): LP(N) = 0
24150  IF FT$(CF(N)) = "" THEN PROCHIDDEN(N): ENDPROC
24160  IF C$ = "" AND M > 0 THEN PROCLIST(N, M)
24170  IF C$ = "" THEN ENDPROC
24180  LA$(N) = C$
24190  IF C$ = "?" THEN PROCHELP(N): ENDPROC
24200  IF C$ = "L" THEN PROCLIST(N, NMAX): ENDPROC
24210  IF LEFT$(C$, 1) = "L" THEN PROCLIST(N, FNWHOLE(TRIM$(MID$(C$, 2)))): ENDPROC
24220  IF LEFT$(C$, 1) = "R" THEN PROCSHOW(N, FNWHOLE(TRIM$(MID$(C$, 2)))): ENDPROC
24230  IF LEFT$(C$, 1) = "F" THEN PROCFORUM(N, TRIM$(MID$(C$, 2))): ENDPROC
24240  IF C$ = "P" THEN PROCCOMPOSE(N): ENDPROC
24250  IF C$ = "N" THEN PROCNEXT(N): ENDPROC
24260  IF LEFT$(C$, 1) = "N" AND TRIM$(MID$(C$, 2)) = "*" THEN PROCSEENALL(N): ENDPROC
24270  IF LEFT$(C$, 1) = "A" THEN PROCANSWER(N, TRIM$(MID$(C$, 2))): ENDPROC
24280  IF C$ = "Q" THEN PROCQUIT(N): ENDPROC
24290  IF C$ = "W" THEN PROCWHO(N): ENDPROC
24300  IF C$ = "C" THEN ST(N) = 6: ENDPROC
24310  PROCSEND(N, "There is no such command. Type ? for help." + NL$)
24320 ENDPROC

24400 REM ##
24410 DEF PROCHELP(N)
24420  PROCSEND(N, "L     List the latest " + STR$(LISTN) + " messages" + NL$)
24430  PROCSEND(N, "L n   List from message n down" + NL$)
24440  PROCSEND(N, "R n   Read message n" + NL$)
24450  PROCSEND(N, "P     Post a message" + NL$)
24460  PROCSEND(N, "A     Answer the message read last" + NL$)
24470  PROCSEND(N, "A n   Answer message n" + NL$)
24480  PROCSEND(N, "N     Read the next new message" + NL$)
24490  PROCSEND(N, "N *   Mark all messages here as seen" + NL$)
24500  PROCSEND(N, "F     List the forums" + NL$)
24510  PROCSEND(N, "F n   Go to forum n" + NL$)
24520  PROCSEND(N, "W     Who is on" + NL$)
24530  PROCSEND(N, "C     Change your password" + NL$)
24540  PROCSEND(N, "?     This help" + NL$)
24550  PROCSEND(N, "Q     Quit" + NL$)
24560 ENDPROC

24600 REM ##
24610 DEF PROCQUIT(N)
24620  PROCSEND(N, "Goodbye, " + NA$(N) + "." + NL$)
24630  PROCLOG(N, "quit")
24640  PROCEND(N)
24650 ENDPROC

24700 REM ## The messages from M down, or -1 for what is no number, in rows of up to
24710 REM 79 characters
24720 DEF PROCLIST(N, M)
24730  LOCAL K, T
24740  IF M < 0 THEN PROCSEND(N, "L needs the number of a message, as in L 17." + NL$): ENDPROC
24750  PROCREADY
24760  IF FAIL THEN PROCNOCARD(N): ENDPROC
24770  IF MCNT(FM) = 0 THEN PROCSEND(N, "There are no messages yet. P posts one." + NL$): ENDPROC
24780  T = M: M = MIN(M, MTOP(FM))
24790  DO WHILE M > 0 AND K < LISTN
24800   HNO = 0: FAIL = 0
24810   IF MP%(FM, M) > 0 THEN PROCHEAD(M)
24820   IF FAIL THEN PROCNOCARD(N): ENDPROC
24830   IF HNO > 0 THEN K += 1
24840   IF HNO > 0 AND K = 1 THEN PROCSEND(N, "  No  Date              " + FNPAD$("Author", AMAX) + "  Subject" + NL$)
24850   IF HNO > 0 THEN PROCSEND(N, LEFT$(STR$(M, 4) + "  " + FNPAD$(HT$, 16) + "  " + FNPAD$(HA$, AMAX) + "  " + HS$, 79) + NL$)
24860   M -= 1
24870  LOOP
24880  IF K = 0 THEN PROCSEND(N, "There are no messages from " + STR$(T) + " down." + NL$)
24890  REM The next one that is there
24900  DO WHILE M > 0
24910   IF MP%(FM, M) > 0 THEN EXIT
24920   M -= 1
24930  LOOP
24940  LP(N) = M
24950  IF M > 0 THEN PROCSEND(N, "RETURN lists older ones." + NL$)
24960 ENDPROC

25000 REM ## Message M, or -1 for what is no number
25010 DEF PROCSHOW(N, M)
25020  LOCAL K
25030  IF M < 0 THEN PROCSEND(N, "R needs the number of a message, as in R 1." + NL$): ENDPROC
25040  PROCFETCH(N, M)
25050  IF FAIL THEN PROCNOCARD(N): ENDPROC
25060  IF HNO = 0 THEN PROCSEND(N, "There is no message " + STR$(M) + "." + NL$): ENDPROC
25070  PROCLOG(N, "read message " + FNNUMBER$(M)): LR(N) = M
25080  PROCSEND(N, "Message " + STR$(M) + ", by " + HA$ + ", " + LEFT$(HT$, 16) + NL$)
25090  PROCSEND(N, "Subject: " + HS$ + NL$)
25100  IF HR > 0 THEN PROCREPLYTO(N, HR)
25110  PROCSEND(N, NL$)
25120  DO WHILE K < BN(N)
25130   K += 1: PROCSEND(N, BD$(N, K) + NL$)
25140  LOOP
25150 ENDPROC

25200 REM ## The line of a reply that tells what it answers. The body stays in BD$.
25210 DEF PROCREPLYTO(N, M)
25220  LOCAL A$
25230  A$ = "Reply to message " + STR$(M)
25240  PROCHEAD(M)
25250  IF HNO > 0 AND HD = 0 THEN A$ += ", by " + HA$
25260  FAIL = 0
25270  PROCSEND(N, A$ + NL$)
25280 ENDPROC

25300 REM ## N: the next new message, here or in the next forum that has one, which
25310 REM moves the mark to it
25320 DEF PROCNEXT(N)
25330  LOCAL F, I, M
25340  PROCREADY
25350  IF FAIL THEN PROCNOCARD(N): ENDPROC
25360  M = FNNEXT(UR(N), FM): F = FM
25370  DO WHILE M = 0 AND I < FMAX - 1
25380   I += 1: F = (FM + I - 1) MOD FMAX + 1
25390   IF FT$(F) <> "" THEN M = FNNEXT(UR(N), F)
25400  LOOP
25410  IF M = 0 THEN PROCSEND(N, "There are no new messages." + NL$): ENDPROC
25420  IF F <> FM THEN
25430   PROCSEND(N, "There are no new messages in " + FT$(FM) + ". On to " + FNFORUM$(F) + "." + NL$ + NL$)
25440   CF(N) = F: FM = F: LP(N) = 0
25450  ENDIF
25460  LR(N) = 0
25470  PROCSHOW(N, M)
25480  IF LR(N) = M THEN PROCMARK(N, FM, M)
25490 ENDPROC

25500 REM ## N *
25510 DEF PROCSEENALL(N)
25520  PROCREADY
25530  IF FAIL THEN PROCNOCARD(N): ENDPROC
25540  PROCMARK(N, FM, MTOP(FM))
25550  PROCSEND(N, "All messages in " + FT$(FM) + " are marked as seen." + NL$)
25560 ENDPROC

25600 REM ## The new messages in the other forums, at the login
25610 DEF PROCOTHERS(N)
25620  LOCAL C, F
25630  FOR F = 1 TO FMAX
25640   IF F <> FM AND FT$(F) <> "" THEN C = MIN(100, C + FNNEW(UR(N), F))
25650  NEXT F
25660  IF C = 1 THEN PROCSEND(N, "There is 1 new message in another forum. F lists the forums." + NL$)
25670  IF C > 1 THEN PROCSEND(N, "There are " + FNNEW$(C) + " new messages in other forums. F lists the forums." + NL$)
25680 ENDPROC

25700 REM ## The hash of a new password, for a registration or a change
25710 DEF PROCNEWHASH(N, H$)
25720  LOCAL K
25730  IF UR(N) = 0 THEN PROCREGISTER(N, H$): ENDPROC
25740  PROCUREADY
25750  IF FAIL = 0 THEN K = FNUSER(NA$(N))
25760  IF K > 0 THEN PROCPUTUSER(NA$(N), UD$(K), UF$(K), ITER, SL$(N), H$)
25770  IF K = 0 OR FAIL THEN PROCSEND(N, "The password cannot be changed now." + NL$): PROCNONAME(N): ENDPROC
25780  ST(N) = 2: PROCLOG(N, "changed the password")
25790  PROCSEND(N, "The password is changed." + NL$)
25800 ENDPROC

25900 REM ## Who is on, without those who did not log in yet, and without addresses
25910 DEF PROCWHO(N)
25920  LOCAL I
25930  PROCSEND(N, FNPAD$("Name", AMAX) + "  Since     Idle   State" + NL$)
25940  FOR I = 1 TO NCH
25950   IF UP(I) AND ST(I) > 0 AND UR(I) > 0 THEN PROCSEND(N, FNPAD$(NA$(I), AMAX) + "  " + FNPAD$(SI$(I), 10) + FNPAD$(FNIDLE$(I), 7) + FNSTATE$(I) + NL$)
25960  NEXT I
25970 ENDPROC

26000 REM ## What the caller on channel I does, also for the sysop's screen
26010 DEF FNSTATE$(I)
26020  IF ST(I) > 4 THEN IF UR(I) > 0 THEN = "menu" ELSE = "name"
26030 = TRIM$(MID$("leavingname   menu   writingwriting", 7 * ST(I) + 1, 7))

26100 REM ## The minutes and seconds since the last input
26110 DEF FNIDLE$(I)
26120  LOCAL D
26130  D = INT((TI - TL(I)) / 1000000)
26140 = STR$(D DIV 60) + ":" + RIGHT$("0" + STR$(D MOD 60), 2)

26200 REM ## The number and name of forum F, or "" if there is no other
26210 DEF FNFORUM$(F)
26220  IF FCNT < 2 THEN = ""
26230 = STR$(F) + " " + FT$(F)

26300 REM ## A message's number for the log
26310 DEF FNNUMBER$(M)
26320  IF FCNT < 2 THEN = STR$(M)
26330 = STR$(FM) + "/" + STR$(M)

26400 REM ## The first forum that has a name
26410 DEF FNFIRST
26420  LOCAL F
26430  DO WHILE F < FMAX
26440   F += 1
26450   IF FT$(F) <> "" THEN = F
26460  LOOP
26470 = 1

26500 REM ## A caller whose forum the sysop has hidden goes on in the first one
26510 DEF PROCHIDDEN(N)
26520  IF FT$(CF(N)) <> "" THEN ENDPROC
26530  CF(N) = FNFIRST: LR(N) = 0
26540  PROCSEND(N, "The sysop has hidden this forum. You are in " + FT$(CF(N)) + " now." + NL$)
26550 ENDPROC

26600 REM ## F, with the number A$ of a forum to go to
26610 DEF PROCFORUM(N, A$)
26620  LOCAL F
26630  IF A$ = "" THEN PROCFORUMLIST(N): ENDPROC
26640  F = FNWHOLE(A$)
26650  IF F < 0 THEN PROCSEND(N, "F needs the number of a forum, as in F 1." + NL$): ENDPROC
26660  IF F > 0 AND F <= FMAX THEN A$ = FT$(F) ELSE A$ = ""
26670  IF A$ = "" THEN PROCSEND(N, "There is no forum " + STR$(F) + "." + NL$): ENDPROC
26680  CF(N) = F: FM = F: LR(N) = 0
26690  PROCREADY
26700  IF FAIL THEN PROCNOCARD(N) ELSE PROCSEND(N, A$ + ": " + FNCOUNT$(UR(N)) + NL$)
26710 ENDPROC

26800 REM ##
26810 DEF PROCFORUMLIST(N)
26820  LOCAL F, S$
26830  PROCSEND(N, "  No  Forum                           Messages   New" + NL$)
26840  FOR F = 1 TO FMAX
26850   IF WOK(F) THEN S$ = STR$(MCNT(F), 8) ELSE S$ = "       ?"
26860   IF WOK(F) THEN S$ += RIGHT$("     " + FNNEW$(FNNEW(UR(N), F)), 6) ELSE S$ += "     ?"
26870   IF FT$(F) <> "" THEN PROCSEND(N, STR$(F, 4) + "  " + FNPAD$(FT$(F), 32) + S$ + NL$)
26880  NEXT F
26890 ENDPROC

26900 REM ## A post. The card is tried first, before the caller writes the text.
26910 DEF PROCCOMPOSE(N)
26920  PROCREADY
26930  IF FAIL THEN PROCNOCARD(N): ENDPROC
26940  IF MTOP(FM) >= NMAX THEN PROCSEND(N, FT$(FM) + " is full." + NL$): ENDPROC
26950  ST(N) = 3
26960 ENDPROC

27000 REM ## A reply to message A$, or with "" to the one read last. Its subject is
27010 REM the old one behind Re:, which is not put there twice.
27020 DEF PROCANSWER(N, A$)
27030  LOCAL M
27040  IF A$ = "" THEN M = LR(N) ELSE M = FNWHOLE(A$)
27050  IF A$ = "" AND M = 0 THEN PROCSEND(N, "No message was read yet. A n answers message n." + NL$): ENDPROC
27060  IF M < 0 THEN PROCSEND(N, "A needs the number of a message, as in A 17." + NL$): ENDPROC
27070  PROCHEAD(M)
27080  IF FAIL THEN PROCNOCARD(N): ENDPROC
27090  IF HNO > 0 THEN IF HD THEN HNO = 0
27100  IF HNO = 0 THEN PROCSEND(N, "There is no message " + STR$(M) + "." + NL$): ENDPROC
27110  IF MTOP(FM) >= NMAX THEN PROCSEND(N, FT$(FM) + " is full." + NL$): ENDPROC
27120  IF UPPER$(LEFT$(HS$, 4)) <> "RE: " THEN HS$ = "Re: " + HS$
27130  HS$ = LEFT$(HS$, 78)
27140  PROCSEND(N, "Answer to message " + STR$(M) + ": " + HS$ + NL$)
27150  PROCSUBJECT(N, HS$): RE(N) = M
27160 ENDPROC

27200 REM ##
27210 DEF PROCSUBJECT(N, A$)
27220  IF A$ = "" OR UPPER$(A$) = "/A" THEN PROCDROP(N): ENDPROC
27230  SU$(N) = A$: BN(N) = 0: ST(N) = 4: RE(N) = 0
27240  PROCSEND(N, "Up to " + STR$(BMAX) + " lines. A line with only . ends the message, /A drops it." + NL$)
27250 ENDPROC

27300 REM ##
27310 DEF PROCDROP(N)
27320  ST(N) = 2
27330  PROCSEND(N, "The message is dropped." + NL$)
27340 ENDPROC

27400 REM ## The last line that has room ends the message too. After a failure of
27410 REM the card the text is kept.
27420 DEF PROCBODY(N, A$)
27430  LOCAL C$, S
27440  C$ = UPPER$(TRIM$(A$))
27450  IF C$ = "/A" THEN PROCDROP(N): ENDPROC
27460  IF C$ <> "." THEN
27470   IF BN(N) >= BMAX THEN ENDPROC
27480   BN(N) += 1: BD$(N, BN(N)) = A$
27490   IF BN(N) < BMAX THEN ENDPROC
27500  ENDIF
27510  REM A post of one's own counts as seen when nothing was new before it
27520  S = FNNEXT(UR(N), FM)
27530  PROCPOST(N, NA$(N), SU$(N))
27540  IF FAIL THEN PROCSEND(N, "The message cannot be saved now. A . tries again, /A drops it." + NL$): ENDPROC
27550  ST(N) = 2
27560  A$ = "posted message " + FNNUMBER$(HNO)
27570  IF RE(N) > 0 THEN A$ += ", a reply to " + STR$(RE(N))
27580  PROCLOG(N, A$)
27590  IF S = 0 THEN PROCMARK(N, FM, HNO)
27600  PROCSEND(N, "Message " + STR$(HNO) + " is posted." + NL$)
27610 ENDPROC

28000 REM ### The terminal: the input of a new caller
28010 DEF PROCFRESH(N)
28020  IB$(N) = "": LN$(N) = "": CR(N) = 0: TN(N) = 0: UL(N) = 0
28030 ENDPROC

28100 REM ## Takes bytes up to the end of a line. GOT: there were some.
28110 REM WHOLE: 1 when LN$(N) is a whole line, which the caller of this empties.
28120 DEF PROCREAD(N)
28130  LOCAL A$, I
28140  WHOLE = 0
28150  IF IB$(N) = "" THEN IB$(N) = TCP$(N)
28160  A$ = IB$(N): GOT = LEN(A$) > 0
28170  DO WHILE I < LEN(A$) AND WHOLE = 0
28180   I += 1
28190   PROCTELNET(N, ASC(MID$(A$, I, 1)))
28200  LOOP
28210  IB$(N) = MID$(A$, I + 1)
28220 ENDPROC

28300 REM ## The telnet filter. TN: 0 text, 1 after IAC (255), 2 before the option
28310 REM of WILL, WONT, or DONT, 3 in a subnegotiation, 4 after IAC in it,
28320 REM 5 before the option of DO
28330 DEF PROCTELNET(N, C)
28340  ON TN(N) GOTO 28370, 28420, 28440, 28460, 28490
28350  IF C = 255 THEN TN(N) = 1 ELSE PROCDECODE(N, C)
28360 ENDPROC
28370 TN(N) = 0
28380 IF C = 250 THEN TN(N) = 3
28390 IF C > 250 AND C < 255 THEN TN(N) = 2
28400 IF C = 253 THEN TN(N) = 5
28410 ENDPROC
28420 TN(N) = 0
28430 ENDPROC
28440 IF C = 255 THEN TN(N) = 4
28450 ENDPROC
28460 IF C = 240 THEN TN(N) = 0 ELSE TN(N) = 3
28470 ENDPROC
28480 REM After a Ctrl-C, telnet shows nothing until DO TIMING-MARK has its WONT
28490 TN(N) = 0
28500 IF C = 6 THEN PROCRAW(N, CHR$(255) + CHR$(252) + CHR$(6))
28510 ENDPROC

28600 REM ## UTF-8 to ISO 8859-1. A character that has no code there is one ?, and
28610 REM a byte that is no UTF-8 is dropped.
28620 DEF PROCDECODE(N, C)
28630  IF C < 128 THEN UL(N) = 0: PROCEDIT(N, C): ENDPROC
28640  IF C < 192 THEN
28650   IF UL(N) = 0 THEN ENDPROC
28660   UL(N) -= 1
28670   IF UL(N) > 0 THEN ENDPROC
28680   IF UB(N) < 0 THEN PROCEDIT(N, 63) ELSE PROCEDIT(N, C + UB(N))
28690  ENDPROC
28700 ENDIF
28710 UL(N) = 0: UB(N) = -1
28720 IF C = 194 THEN UL(N) = 1: UB(N) = 0
28730 IF C = 195 THEN UL(N) = 1: UB(N) = 64
28740 IF C >= 196 AND C < 224 THEN UL(N) = 1
28750 IF C >= 224 AND C < 240 THEN UL(N) = 2
28760 IF C >= 240 AND C < 245 THEN UL(N) = 3
28770 ENDPROC

28800 REM ## The line editor. A line ends in CR, LF, CR LF, or CR NUL.
28810 DEF PROCEDIT(N, C)
28820  LOCAL P
28830  P = CR(N): CR(N) = 0
28840  IF C = 13 THEN CR(N) = 1: WHOLE = 1: ENDPROC
28850  IF C = 10 THEN WHOLE = 1 - P: ENDPROC
28860  IF C = 8 OR C = 127 THEN
28870   IF LN$(N) <> "" THEN LN$(N) = LEFT$(LN$(N), LEN(LN$(N)) - 1)
28880  ENDPROC
28890 ENDIF
28900 REM The controls, also 128 to 159, could be escape sequences
28910 IF C < 32 OR C > 127 AND C < 160 THEN ENDPROC
28920 IF LEN(LN$(N)) < LMAX THEN LN$(N) += CHR$(C)
28930 ENDPROC

29000 REM ## Adds the bytes of B$ to the queue, joined to its last string if they fit
29010 DEF PROCRAW(N, B$)
29020  IF OT(N) > OH(N) THEN
29030   IF LEN(OQ$(N, OT(N))) + LEN(B$) < 256 THEN OQ$(N, OT(N)) += B$: ENDPROC
29040  ENDIF
29050  OT(N) += 1: OQ$(N, OT(N)) = B$
29060 ENDPROC

29100 REM ## Sends what the channel takes now. The queue is empty when OT is 0.
29110 DEF PROCFLUSH(N)
29120  LOCAL A$, K
29130  DO WHILE OH(N) < OT(N)
29140   A$ = OQ$(N, OH(N) + 1)
29150   TCP SEND#N, A$, K
29160   IF K < LEN(A$) THEN OQ$(N, OH(N) + 1) = MID$(A$, K + 1): ENDPROC
29170   OH(N) += 1
29180  LOOP
29190  OH(N) = 0: OT(N) = 0
29200 ENDPROC

29300 REM ## Sends A$ in UTF-8, in parts that fit in a string with 2 bytes a letter
29310 DEF PROCSEND(N, A$)
29320  LOCAL B$, C, I, P
29330  IF A$ = "" THEN ENDPROC
29340  IF LEN(A$) > 127 THEN PROCSEND(N, LEFT$(A$, 127)): PROCSEND(N, MID$(A$, 128)): ENDPROC
29350  P = 1
29360  FOR I = 1 TO LEN(A$)
29370   C = ASC(MID$(A$, I, 1))
29380   IF C >= 160 THEN B$ += MID$(A$, P, I - P) + CHR$(192 + C DIV 64) + CHR$(128 + C MOD 64): P = I + 1
29390  NEXT I
29400  PROCRAW(N, B$ + MID$(A$, P))
29410 ENDPROC

30000 REM ### The store, of forum FM. FAIL is 1 after a procedure that the card did
30010 REM not let end. PROCSCAN reads the headers of its file into MP%. MTOP: the
30020 REM highest number, MDEL: the deleted ones, MCNT: the others, WOK: 1 when
30030 REM all were read, TORN: 1 when the file does not end in a LF
30040 DEF PROCSCAN
30050  LOCAL C, F$, H$, J, K, P, Q, S, D
30060  WOK(FM) = 0: MTOP(FM) = 0: MCNT(FM) = 0: MDEL(FM) = 0: TORN(FM) = 0: FAIL = 0: RM = 1
30070  FOR K = 1 TO NMAX: MP%(FM, K) = 0: NEXT K
30080  F$ = DIR$("", FNWALL$)
30090  DCLOSE
30100  IF FAIL THEN ENDPROC
30110  IF F$ = "" THEN WOK(FM) = 1: ENDPROC
30120  DOPEN#1, FNWALL$
30130  IF FAIL THEN ENDPROC
30140  S = LOF(1)
30150  REM Q: the last header, J: 1 when its bytes led to P
30160  DO WHILE P < S AND FAIL = 0
30170   SEEK#1, P
30180   LINE INPUT#1, H$
30190   PROCHEADER(H$)
30200   IF HNO > 0 THEN
30210    IF MP%(FM, HNO) > 0 THEN MCNT(FM) -= 1
30220    IF MP%(FM, HNO) < 0 THEN MDEL(FM) -= 1
30230    IF HD THEN MDEL(FM) += 1: MP%(FM, HNO) = -P - 1 ELSE MCNT(FM) += 1: MP%(FM, HNO) = P + 1
30240    IF HNO > MTOP(FM) THEN MTOP(FM) = HNO
30250    Q = P: P += LEN(H$) + 1 + HB: J = 1
30260   ELSE
30270    IF J = 0 THEN Q = P
30280    P = S + 1
30290   ENDIF
30300   IF P > S THEN
30310    IF D = 0 THEN PROCNOTE(FNWALL$ + " is damaged after message " + STR$(MTOP(FM)))
30320    D = 1: J = 0
30330    PROCFIND(Q + 1)
30340   ENDIF
30350  LOOP
30360  IF FAIL = 0 AND S > 0 THEN SEEK#1, S - 1: TORN(FM) = BGET(1) <> 10
30370  DCLOSE#1
30380  IF FAIL = 0 THEN WOK(FM) = 1
30390 ENDPROC

30400 REM ## Sets P to the next @ that starts a line, from byte F on, or to S. It
30410 REM goes by bytes, as lines do not tell whether they ended in CR LF.
30420 DEF PROCFIND(F)
30430  P = F: C = 0
30440  SEEK#1, P
30450  DO WHILE P < S AND FAIL = 0
30460   K = C: C = BGET(1)
30470   IF C = 64 AND K = 10 THEN ENDPROC
30480   P += 1
30490  LOOP
30500 ENDPROC

30600 REM ## Takes a header apart: HNO, its number, or 0 when it is none, HT$, the
30610 REM time, HA$, the author, HL and HB, the body's lines and bytes, and HS$
30620 REM HD: 1 for the record of a deleted message, which has no subject. HR: the
30630 REM message that a reply, of the version 2, answers, or 0.
30640 DEF PROCHEADER(H$)
30650  LOCAL I
30660  HNO = 0: HR = 0
30670  IF FNFIELDS(H$, 2) = 0 THEN ENDPROC
30680  IF HV = 2 THEN HR = FNWHOLE(HF$(6)): IF HR < 1 OR HR > NMAX THEN ENDPROC
30690  HT$ = HF$(2): HA$ = HF$(3): HS$ = HF$(0)
30700  HL = FNWHOLE(HF$(4)): HB = FNWHOLE(HF$(5)): I = FNWHOLE(HF$(1))
30710  IF HL = 0 AND HS$ = "" THEN HD = 1 ELSE HD = 0
30720  IF HL >= 0 AND HB >= 0 AND I <= NMAX AND I > 0 THEN HNO = I
30730 ENDPROC

30800 REM ## Whether A$ is a record of a version HV up to V, with its fields in HF$(1)
30810 REM to HF$(5), and one more for each version after 1, and the rest in HF$(0)
30820 DEF FNFIELDS(A$, V)
30830  LOCAL E, I, P
30840  IF LEFT$(A$, 1) <> "@" OR MID$(A$, 3, 1) <> "|" THEN = 0
30850  HV = INSTR("12", MID$(A$, 2, 1))
30860  IF HV = 0 OR HV > V THEN = 0
30870  P = 4
30880  FOR I = 1 TO 4 + HV
30890   E = INSTR(A$, "|", P)
30900   IF E = 0 THEN = 0
30910   HF$(I) = MID$(A$, P, E - P): P = E + 1
30920  NEXT I
30930  HF$(0) = MID$(A$, P)
30940 = 1

31000 REM ## The whole number that A$ is, or -1
31010 DEF FNWHOLE(A$)
31020  LOCAL I
31030  IF A$ = "" OR LEN(A$) > 9 THEN = -1
31040  FOR I = 1 TO LEN(A$)
31050   IF INSTR("0123456789", MID$(A$, I, 1)) = 0 THEN = -1
31060  NEXT I
31070 = VAL(A$)

31100 REM ## The header of message M, also when it is deleted. HNO is 0 when there
31110 REM is none, or with FAIL.
31120 DEF PROCHEAD(M)
31130  PROCOPENAT(M)
31140  DCLOSE#1
31150 ENDPROC

31200 REM ## The header, and the body into BD$(N, 1) to BD$(N, BN(N)). A deleted
31210 REM message is none.
31220 DEF PROCFETCH(N, M)
31230  LOCAL A$
31240  BN(N) = 0
31250  PROCOPENAT(M)
31260  IF HNO > 0 THEN IF HD THEN HNO = 0
31270  IF HNO = 0 THEN DCLOSE#1: ENDPROC
31280  DO WHILE BN(N) < HL AND BN(N) < BMAX AND FAIL = 0
31290   IF EOF(1) THEN EXIT
31300   LINE INPUT#1, A$
31310   IF LEFT$(A$, 1) <> " " THEN EXIT
31320   BN(N) += 1: BD$(N, BN(N)) = MID$(A$, 2)
31330  LOOP
31340  DCLOSE#1
31350  IF FAIL THEN WOK(FM) = 0
31360 ENDPROC

31400 REM ## Leaves the file open after the header of message M
31410 DEF PROCOPENAT(M)
31420  LOCAL H$
31430  HNO = 0
31440  PROCREADY
31450  IF M < 1 OR M > MTOP(FM) THEN ENDPROC
31460  IF MP%(FM, M) = 0 THEN ENDPROC
31470  DOPEN#1, FNWALL$
31480  IF FAIL THEN WOK(FM) = 0: ENDPROC
31490  SEEK#1, ABS(MP%(FM, M)) - 1
31500  LINE INPUT#1, H$
31510  PROCHEADER(H$)
31520  REM Another message there: the file is not the one that was read
31530  IF HNO <> M THEN FAIL = 1
31540  IF FAIL THEN HNO = 0: WOK(FM) = 0
31550 ENDPROC

31600 REM ## Reads the wall again after a failure, or with another card
31610 DEF PROCREADY
31620  FAIL = 0
31630  IF WOK(FM) = 0 THEN PROCSCAN
31640 ENDPROC

31700 REM ## Appends a message with the body of BD$(N, 1) to BD$(N, BN(N)). A$, the
31710 REM author, has no |. HNO is its number, or 0 with FAIL. A reply to RE(N) has
31720 REM the header of the version 2, with that number behind the bytes.
31730 DEF PROCPOST(N, A$, S$)
31740  LOCAL B, K, V$
31750  V$ = "@1|": IF RE(N) > 0 THEN V$ = "@2|": S$ = STR$(RE(N)) + "|" + S$
31760  HNO = 0
31770  PROCREADY
31780  IF FAIL THEN ENDPROC
31790  IF MTOP(FM) >= NMAX THEN FAIL = 1: PROCNOTE(FNWALL$ + " is full"): ENDPROC
31800  DO WHILE K < BN(N)
31810   K += 1: B += LEN(BD$(N, K)) + 2
31820  LOOP
31830  PROCRECORD(N, V$ + STR$(MTOP(FM) + 1) + "|" + TIME$ + "|" + A$ + "|" + STR$(BN(N)) + "|" + STR$(B) + "|" + S$, BN(N))
31840  IF FAIL THEN ENDPROC
31850  MTOP(FM) += 1: MCNT(FM) += 1: MP%(FM, MTOP(FM)) = HP + 1: HNO = MTOP(FM)
31860 ENDPROC

31900 REM ## Appends the header H$ and L lines of row N at the offset HP
31910 DEF PROCRECORD(N, H$, L)
31920  LOCAL K
31930  RM = 1
31940  APPEND#1, FNWALL$
31950  IF FAIL THEN WOK(FM) = 0: ENDPROC
31960  IF TORN(FM) THEN PRINT#1
31970  TORN(FM) = 0: HP = LOF(1)
31980  PRINT#1, H$
31990  DO WHILE K < L AND FAIL = 0
32000   K += 1
32010   PRINT#1, " "; BD$(N, K)
32020  LOOP
32030  DCLOSE#1
32040  REM A part of it may be in the file, so the next use reads the file again
32050  IF FAIL THEN WOK(FM) = 0
32060 ENDPROC

32100 REM ## Deletes message M, by a record that has its date and author, and no
32110 REM text. HNO is 0 when there is none, or with FAIL.
32120 DEF PROCDELETE(M)
32130  PROCHEAD(M)
32140  IF HNO > 0 THEN IF HD THEN HNO = 0
32150  IF HNO = 0 THEN ENDPROC
32160  PROCRECORD(0, "@1|" + STR$(M) + "|" + HT$ + "|" + HA$ + "|0|0|", 0)
32170  IF FAIL THEN HNO = 0: ENDPROC
32180  MCNT(FM) -= 1: MDEL(FM) += 1: MP%(FM, M) = -HP - 1
32190 ENDPROC

32200 REM ## Reads the forums' list, NUMBER|NAME, whose last line of a number counts,
32210 REM and then all their messages. Without the list there is only the wall.
32220 REM FOK: 1 when it was read, FTORN: 1 when it does not end in a LF.
32230 DEF PROCFORUMS
32240  LOCAL A$, D, F$, I, K, S
32250  FAIL = 0: FOK = 0: FTORN = 0: FT$(1) = "The wall"
32260  F$ = DIR$("", FORUM$)
32270  DCLOSE
32280  IF FAIL = 0 AND F$ <> "" THEN DOPEN#1, FORUM$
32290  DO WHILE FAIL = 0 AND F$ <> ""
32300   IF EOF(1) THEN EXIT
32310   K += 1: I = 1
32320   LINE INPUT#1, A$
32330   IF FAIL = 0 THEN I = FNFORUM(A$)
32340   IF I = 0 AND D = 0 THEN D = 1: PROCNOTE(FORUM$ + " is damaged in line " + STR$(K))
32350  LOOP
32360  IF FAIL = 0 AND F$ <> "" THEN S = LOF(1)
32370  IF FAIL = 0 AND S > 0 THEN SEEK#1, S - 1: FTORN = BGET(1) <> 10
32380  DCLOSE
32390  IF FAIL THEN PROCNOTE(FORUM$ + " cannot be read") ELSE FOK = 1
32400  K = 0
32410  FOR I = 1 TO FMAX
32420   IF FAIL THEN FT$(I) = ""
32430   IF FT$(I) <> "" THEN K += 1
32440  NEXT I
32450  IF K = 0 THEN FT$(1) = "The wall": K = 1
32460  FOR FM = FMAX TO 1 STEP -1
32470   IF FT$(FM) <> "" THEN PROCSCAN
32480  NEXT FM
32490  FCNT = K: FM = FNFIRST: SF = FM
32500 ENDPROC

32600 REM ## Reads the list again if that failed. Until then it is not written.
32610 DEF PROCFREADY
32620  IF FOK = 0 THEN PROCFORUMS
32630  IF FOK THEN FAIL = 0 ELSE FAIL = 1
32640 ENDPROC

32700 REM ## Names forum F, or hides it for "", with a new line of the list. A forum
32710 REM that comes back has its file read.
32720 DEF PROCPUTFORUM(F, A$)
32730  PROCFREADY
32740  IF FAIL = 0 THEN APPEND#1, FORUM$
32750  IF FAIL THEN ENDPROC
32760  IF FTORN THEN PRINT#1
32770  FTORN = 0
32780  PRINT#1, STR$(F); "|"; A$
32790  DCLOSE#1
32800  IF FAIL THEN FTORN = 1: ENDPROC
32810  IF A$ = "" THEN FT$(F) = "": FCNT -= 1: ENDPROC
32820  IF FT$(F) = "" THEN FCNT += 1: FM = F: PROCSCAN: FM = SF: FAIL = 0
32830  FT$(F) = A$
32840 ENDPROC

32900 REM ## Takes a line of the list, and is 0 for a damaged one
32910 DEF FNFORUM(A$)
32920  LOCAL F, I
32930  IF TRIM$(A$) = "" THEN = 1
32940  F = FNWHOLE(LEFT$(A$, 1)): A$ = TRIM$(MID$(A$, 2))
32950  IF F < 1 OR F > FMAX OR LEFT$(A$, 1) <> "|" THEN = 0
32960  A$ = TRIM$(MID$(A$, 2))
32970  IF LEN(A$) > 30 THEN = 0
32980  DO WHILE I < LEN(A$)
32990   I += 1
33000   IF (ASC(MID$(A$, I, 1)) AND 127) < 32 THEN = 0
33010  LOOP
33020  FT$(F) = A$
33030 = 1

33100 REM ## The file of forum FM
33110 DEF FNWALL$
33120  IF FM = 1 THEN = WALL$
33130 = FPRE$ + "0" + STR$(FM) + ".MSG"

34000 REM ### The log: the time, the channel, the caller. N is 0 for the sysop.
34010 DEF PROCLOG(N, A$)
34020  IF N = 0 THEN PROCADD("-  " + FNPAD$("sysop", 15) + "  " + A$) ELSE PROCADD(STR$(N) + "  " + FNPAD$(AD$(N), 15) + "  " + A$)
34030  IF SCRN = 0 AND N > 0 THEN PRINT MID$(LG$(LT MOD LGN), 12)
34040 ENDPROC

34100 REM ## A remark of the server's own
34110 DEF PROCNOTE(A$)
34120  PROCADD("-  " + FNPAD$("board", 15) + "  " + A$)
34130  IF SCRN = 0 THEN PRINT A$
34140 ENDPROC

34200 REM ##
34210 DEF PROCADD(A$)
34220  LT += 1: LG$(LT MOD LGN) = FNPAD$(TIME$, 19) + "  " + A$: RL = 1
34230 ENDPROC

34300 REM ##
34310 DEF PROCSTARTLOG: PROCADD("-  " + FNPAD$("board", 15) + "  started, " + VER$): ENDPROC

34400 REM ## A$ in K characters
34410 DEF FNPAD$(A$, K) = LEFT$(A$ + STRING$(K, " "), K)

34500 REM ## Writes the new lines to the log file, W microseconds after the last
34510 REM write or later. After a failure the next try is a minute later, and
34520 REM QUIET keeps the errors out of the log.
34530 DEF PROCSAVELOG(W)
34540  LOCAL K
34550  IF LW = LT OR LOGF$ = "" OR TI - TW < W THEN ENDPROC
34560  TW = TI: QUIET = 1: FAIL = 0: K = LW
34570  APPEND#1, LOGF$
34580  IF FAIL = 0 THEN
34590   IF LT - K > LGN THEN PRINT#1, "("; LT - K - LGN; " lines are lost)": K = LT - LGN
34600   DO WHILE K < LT AND FAIL = 0
34610    K += 1: PRINT#1, LG$(K MOD LGN)
34620   LOOP
34630   DCLOSE#1
34640  ENDIF
34650  QUIET = 0
34660  IF FAIL = 0 THEN LW = LT: LERR = 0: WT = 1000000: ENDPROC
34670  WT = 60000000
34680  IF LERR = 0 THEN LERR = 1: PROCNOTE(LOGF$ + " cannot be written")
34690 ENDPROC

34700 REM ## The board's IP address
34710 DEF FNIP$
34720  LOCAL A
34730  A = PEEK(0xFFFFFFB0)
34740 = STR$((A >> 24) AND 255) + "." + STR$((A >> 16) AND 255) + "." + STR$((A >> 8) AND 255) + "." + STR$(A AND 255)

35000 REM ### The users' store. UCNT: the users, UOK: 1 when all were read, UTORN: 1
35010 REM when the file does not end in a LF. UNO is the user of the last record,
35020 REM 0 for a bad one, and -1 for one too many. FAIL is as in the store. A
35030 REM file that cannot be read is not an empty one, or anyone could register
35040 REM a name that is taken.
35050 DEF PROCUSERS
35060  LOCAL A$, D, F$, K, S
35070  UOK = 0: UTORN = 0: FAIL = 0
35080  F$ = DIR$("", USER$)
35090  DCLOSE
35100  IF FAIL = 0 AND F$ = "" AND UCNT = 0 THEN UOK = 1: ENDPROC
35110  IF FAIL = 0 THEN DOPEN#1, USER$
35120  IF FAIL THEN PROCNOTE("The users cannot be read"): ENDPROC
35130  UCNT = 0
35140  DO WHILE FAIL = 0
35150   IF EOF(1) THEN EXIT
35160   K += 1
35170   LINE INPUT#1, A$
35180   IF FAIL = 0 THEN PROCUSER(A$)
35190   IF UNO < 1 AND D = 0 THEN D = 1: PROCNOTE(USER$ + FNWRONG$(K))
35200  LOOP
35210  S = LOF(1)
35220  IF FAIL = 0 AND S > 0 THEN SEEK#1, S - 1: UTORN = BGET(1) <> 10
35230  DCLOSE#1
35240  IF FAIL THEN PROCNOTE("The users cannot be read") ELSE UOK = 1
35250 ENDPROC

35300 REM ##
35310 DEF FNWRONG$(K)
35320  IF UNO < 0 THEN = " has more than " + STR$(UMAX) + " users"
35330 = " is damaged in line " + STR$(K)

35400 REM ## Takes a record: a new user, or a change of one
35410 DEF PROCUSER(A$)
35420  LOCAL I
35430  UNO = 0
35440  IF FNFIELDS(A$, 1) = 0 THEN ENDPROC
35450  I = FNWHOLE(HF$(4))
35460  IF HF$(1) = "" OR I < 1 OR HF$(3) <> "U" AND HF$(3) <> "L" THEN ENDPROC
35470  IF FNHEX(HF$(5), 32) = 0 OR FNHEX(HF$(0), 64) = 0 THEN ENDPROC
35480  UNO = FNUSER(HF$(1))
35490  IF UNO = 0 AND UCNT >= UMAX THEN UNO = -1: ENDPROC
35500  IF UNO = 0 THEN UCNT += 1: UNO = UCNT
35510  UN$(UNO) = HF$(1): UD$(UNO) = HF$(2): UF$(UNO) = HF$(3)
35520  UI(UNO) = I
35530  FOR I = 0 TO 3: US%(UNO, I) = FNWORD(MID$(HF$(5), 8 * I + 1, 8)): NEXT I
35540  FOR I = 0 TO 7: UH%(UNO, I) = FNWORD(MID$(HF$(0), 8 * I + 1, 8)): NEXT I
35550 ENDPROC

35600 REM ## The salt and the hash of user K in hex, as their record has them
35610 DEF FNUSALT$(K)
35620  LOCAL A$, I
35630  FOR I = 0 TO 3: A$ += HEX$(US%(K, I)): NEXT I
35640 = A$
35650 DEF FNUHASH$(K)
35660  LOCAL A$, I
35670  FOR I = 0 TO 7: A$ += HEX$(UH%(K, I)): NEXT I
35680 = A$

35700 REM ## Whether A$ is K hex digits, in capitals
35710 DEF FNHEX(A$, K)
35720  LOCAL I
35730  IF LEN(A$) <> K THEN = 0
35740  FOR I = 1 TO K STEP 8
35750   IF HEX$(FNWORD(MID$(A$, I, 8))) <> MID$(A$, I, 8) THEN = 0
35760  NEXT I
35770 = 1

35800 REM ## The number of the user A$, or 0. A FOR would run once with no users.
35810 DEF FNUSER(A$)
35820  LOCAL I
35830  DO WHILE I < UCNT
35840   I += 1
35850   IF UN$(I) = A$ THEN = I
35860  LOOP
35870 = 0

35900 REM ## Reads the users again after a failure
35910 DEF PROCUREADY
35920  FAIL = 0
35930  IF UOK = 0 THEN PROCUSERS
35940 ENDPROC

36000 REM ## Writes a record, for a new user A$ or a change. UNO is the user, or 0
36010 REM with FAIL. I, S$, and H$ are the hash's iterations and salt, and the hash.
36020 DEF PROCPUTUSER(A$, D$, F$, I, S$, H$)
36030  PROCUREADY
36040  UNO = 0
36050  IF FAIL THEN ENDPROC
36060  IF FNUSER(A$) = 0 AND UCNT >= UMAX THEN FAIL = 1: PROCNOTE(USER$ + " is full"): ENDPROC
36070  APPEND#1, USER$
36080  IF FAIL THEN UOK = 0: ENDPROC
36090  IF UTORN THEN PRINT#1
36100  UTORN = 0: A$ = "@1|" + A$ + "|" + D$ + "|" + F$ + "|" + STR$(I) + "|" + S$ + "|" + H$
36110  PRINT#1, A$
36120  DCLOSE#1
36130  REM A part of it may be in the file, so the next use reads the file again
36140  IF FAIL THEN UOK = 0: ENDPROC
36150  PROCUSER(A$)
36160 ENDPROC

36200 REM ## 4 words of the board's random numbers, which are hard to guess
36210 DEF FNSALT$
36220  LOCAL A$, K
36230  FOR K = 1 TO 4: A$ += HEX$(PEEK(0xFFFFFF52)): NEXT K
36240 = A$

36300 REM ## 10 letters and digits, without those that look alike
36310 DEF FNPASSWORD$
36320  LOCAL A$, K
36330  FOR K = 1 TO 10: A$ += MID$("abcdefghjkmnpqrstuvwxyz23456789", (PEEK(0xFFFFFF52) AND 0x7FFFFFFF) MOD 31 + 1, 1): NEXT K
36340 = A$

36400 REM ## The mark of user K in forum F, the last message that counts as seen.
36410 REM Without one the latest LISTN messages are new, so a newcomer does not get
36420 REM thousands.
36430 DEF FNMARK(K, F)
36440  LOCAL C, M
36450  IF SN%(K, F) > 0 THEN = MIN(SN%(K, F) - 1, MTOP(F))
36460  M = MTOP(F)
36470  DO WHILE M > 0 AND C < LISTN
36480   IF MP%(F, M) > 0 THEN C += 1
36490   M -= 1
36500  LOOP
36510 = M

36600 REM ## The new messages of user K in forum F, up to 100
36610 DEF FNNEW(K, F)
36620  LOCAL C, M
36630  M = FNMARK(K, F)
36640  DO WHILE M < MTOP(F) AND C < 100
36650   M += 1
36660   IF MP%(F, M) > 0 THEN C += 1
36670  LOOP
36680 = C

36700 REM ##
36710 DEF FNNEW$(C)
36720  IF C > 99 THEN = "99+"
36730 = STR$(C)

36800 REM ## The first new message of user K in forum F, or 0
36810 DEF FNNEXT(K, F)
36820  LOCAL M
36830  M = FNMARK(K, F)
36840  DO WHILE M < MTOP(F)
36850   M += 1
36860   IF MP%(F, M) > 0 THEN = M
36870  LOOP
36880 = 0

36900 REM ## Moves the mark of the caller on channel N
36910 DEF PROCMARK(N, F, M)
36920  SN%(UR(N), F) = M + 1: SC(N) = 1
36930 ENDPROC

37000 REM ## Reads the marks: records @1|NAME|TIME|1:17,2:4, of which the last of a
37010 REM name counts. SOK: 1 when they were read, as else none are written, so
37020 REM that the old ones are not lost. STORN: 1 when the file does not end in a LF.
37030 DEF PROCSEENS
37040  LOCAL A$, D, F$, K, S
37050  SOK = 0: STORN = 0: FAIL = 0
37060  IF UOK = 0 THEN PROCNOTE(SEEN$ + " is not read without the users"): ENDPROC
37070  F$ = DIR$("", SEEN$)
37080  DCLOSE
37090  IF FAIL = 0 AND F$ = "" THEN SOK = 1: ENDPROC
37100  IF FAIL = 0 THEN DOPEN#1, SEEN$
37110  DO WHILE FAIL = 0
37120   IF EOF(1) THEN EXIT
37130   K += 1
37140   LINE INPUT#1, A$
37150   IF FAIL = 0 THEN IF FNSEEN(A$) = 0 AND D = 0 THEN D = 1: PROCNOTE(SEEN$ + " is damaged in line " + STR$(K))
37160  LOOP
37170  S = LOF(1)
37180  IF FAIL = 0 AND S > 0 THEN SEEK#1, S - 1: STORN = BGET(1) <> 10
37190  DCLOSE#1
37200  IF FAIL THEN PROCNOTE(SEEN$ + " cannot be read") ELSE SOK = 1
37210 ENDPROC

37300 REM ## Takes a record, and is 0 for a damaged one. A name that is no user is
37310 REM skipped, and so is a forum that is not there.
37320 DEF FNSEEN(A$)
37330  LOCAL I, J, K
37340  IF TRIM$(A$) = "" THEN = 1
37350  IF LEFT$(A$, 3) <> "@1|" THEN = 0
37360  I = INSTR(A$, "|", 4): IF I = 0 THEN = 0
37370  J = INSTR(A$, "|", I + 1): IF J = 0 THEN = 0
37380  K = FNUSER(MID$(A$, 4, I - 4)): A$ = MID$(A$, J + 1)
37390  IF FNMARKS(A$, 0) = 0 THEN = 0
37400  IF K = 0 THEN = 1
37410  FOR I = 1 TO FMAX: SN%(K, I) = 0: NEXT I
37420 = FNMARKS(A$, K)

37500 REM ## Whether A$ is marks F:M,F:M, which go to user K if that is not 0
37510 DEF FNMARKS(A$, K)
37520  LOCAL E, F, M, P, Q
37530  P = 1
37540  DO WHILE P <= LEN(A$)
37550   E = INSTR(A$, ",", P): IF E = 0 THEN E = LEN(A$) + 1
37560   Q = INSTR(A$, ":", P): IF Q = 0 OR Q > E THEN = 0
37570   F = FNWHOLE(MID$(A$, P, Q - P)): M = FNWHOLE(MID$(A$, Q + 1, E - Q - 1))
37580   IF F < 1 OR F > FMAX OR M < 0 OR M > NMAX THEN = 0
37590   IF K > 0 THEN SN%(K, F) = M + 1
37600   P = E + 1
37610  LOOP
37620 = 1

37700 REM ## The marks of the call on channel N, at its end, if it moved one. A
37710 REM failure is a line of the log, and stops no one.
37720 DEF PROCPUTSEEN(N)
37730  LOCAL A$, F
37740  IF SC(N) = 0 OR UR(N) = 0 THEN ENDPROC
37750  SC(N) = 0
37760  IF SOK = 0 THEN ENDPROC
37770  FOR F = 1 TO FMAX
37780   IF SN%(UR(N), F) > 0 THEN A$ += "," + STR$(F) + ":" + STR$(SN%(UR(N), F) - 1)
37790  NEXT F
37800  FAIL = 0
37810  APPEND#1, SEEN$
37820  IF FAIL = 0 AND STORN THEN PRINT#1
37830  IF FAIL = 0 THEN PRINT#1, "@1|"; UN$(UR(N)); "|"; TIME$; "|"; MID$(A$, 2): STORN = 0
37840  DCLOSE#1
37850  IF FAIL THEN STORN = 1: PROCNOTE(SEEN$ + " cannot be written")
37860 ENDPROC

38000 REM ### The error handler. It never touches the card, as an error in it
38010 REM stops the program. A failure of the card or the network has a DS$.
38020 FAIL = 1
38030 IF ER = 4 OR ER = 5 OR ER = 112 OR ER = 113 THEN E$ = DS$ ELSE E$ = ERR$(ER)
38040 IF QUIET = 0 THEN PROCNOTE(E$ + " in " + STR$(EL))
38050 REM RUN drops the caller, and reads the card again
38060 IF TI - ET > ETIME THEN ET = TI: EC = 0
38070 EC += 1
38080 IF EC > EMAX THEN PROCNOTE("Too many errors, the server starts again"): RUN
38090 RESUME NEXT

39000 REM ### The table of addresses, in memory only. AT$: an address, AL: when it
39010 REM last came, AW: when its minute began, AC: its connections in that
39020 REM minute, AR: 1 when the log has told of a refusal in it. A count is 0
39030 REM again when its window is over, so no timer runs through the table.
39040 REM FNMANY counts a connection of the address A$, whose row is then
39050 REM AROW, and is 1 when it has too many.
39060 DEF FNMANY(A$)
39070  AROW = FNAROW(A$): AL(AROW) = TI
39080  IF TI - AW(AROW) >= 60000000 THEN AW(AROW) = TI: AC(AROW) = 0: AR(AROW) = 0
39090  AC(AROW) += 1
39100  IF AC(AROW) > ACON THEN = 1
39110 = 0

39200 REM ## The row of the address A$: its own, or the oldest, which it takes
39210 DEF FNAROW(A$)
39220  LOCAL I, R
39230  R = 1
39240  FOR I = 2 TO TMAX
39250   IF AL(I) < AL(R) THEN R = I
39260  NEXT I
39270  FOR I = 1 TO TMAX
39280   IF AT$(I) = A$ THEN R = I
39290  NEXT I
39300  IF AT$(R) <> A$ THEN AT$(R) = A$: AW(R) = TI: AC(R) = 0: AR(R) = 0
39310 = R

39400 REM ## Whether the log is to tell of a refusal of the address in row AROW
39410 DEF FNTELL
39420  IF AR(AROW) THEN = 0
39430  AR(AROW) = 1
39440 = 1

40000 REM ### The hash of a password: PBKDF2 with HMAC-SHA-256, of 32 bytes. Row N
40010 REM is a channel, or 0 for the sysop. PROCHASH starts it, with the password
40020 REM P$ of up to 64 characters, the salt S$ of 32 hex digits, and I
40030 REM iterations, and PROCSLICE goes on until KN(N) is 0. FNDIGEST$ is it.
40040 DEF PROCHASH(N, P$, S$, I)
40050  LOCAL J, K
40060  PROCPAD(P$, 0x36363636)
40070  FOR K = 0 TO 7: KI%(N, K) = SH%(K): NEXT K
40080  PROCPAD(P$, 0x5C5C5C5C)
40090  FOR K = 0 TO 7: KO%(N, K) = SH%(K): NEXT K
40100  REM The first iteration: the salt and the number 1, with the inner key
40110  FOR K = 0 TO 15: SW%(K) = 0: NEXT K
40120  FOR K = 0 TO 3: SW%(K) = FNWORD(MID$(S$, 8 * K + 1, 8)): NEXT K
40130  SW%(4) = 1: SW%(5) = 0x80000000: SW%(15) = 672
40140  FOR K = 0 TO 7: SH%(K) = KI%(N, K): NEXT K
40150  J = FNSHA(N, 0)
40160  REM and its digest, with the outer key
40170  FOR K = 0 TO 7: SW%(K) = SH%(K): SH%(K) = KO%(N, K): NEXT K
40180  PROCPADDING
40190  J = FNSHA(N, 0)
40200  FOR K = 0 TO 7: KU%(N, K) = SH%(K): KT%(N, K) = SH%(K): NEXT K
40210  KN(N) = I - 1
40220 ENDPROC

40300 REM ## Iterations for up to about 10 ms, and one at least
40310 DEF PROCSLICE(N)
40320  LOCAL J, T
40330  T = TI: PROCPADDING
40340  DO WHILE KN(N) > 0 AND TI - T < 8000
40350   J = FNSHA(N, 1): KN(N) -= 1
40360  LOOP
40370 ENDPROC

40400 REM ##
40410 DEF FNDIGEST$(N)
40420  LOCAL A$, K
40430  FOR K = 0 TO 7: A$ += HEX$(KT%(N, K)): NEXT K
40440 = A$

40500 REM ## The state after the password's block, each byte of it XOR X's
40510 DEF PROCPAD(P$, X)
40520  LOCAL J, K
40530  P$ += STRING$(64 - LEN(P$), CHR$(0))
40540  FOR K = 0 TO 15
40550   J = 4 * K + 1
40560   SW%(K) = X XOR (ASC(MID$(P$, J, 1)) << 24 OR ASC(MID$(P$, J + 1, 1)) << 16 OR ASC(MID$(P$, J + 2, 1)) << 8 OR ASC(MID$(P$, J + 3, 1)))
40570  NEXT K
40580  FOR K = 0 TO 7: SH%(K) = SI%(K): NEXT K
40590  J = FNSHA(0, 0)
40600 ENDPROC

40700 REM ## The rest of a block after a digest: the end, and the bits with the key's
40710 DEF PROCPADDING
40720  LOCAL K
40730  SW%(8) = 0x80000000: SW%(15) = 768
40740  FOR K = 9 TO 14: SW%(K) = 0: NEXT K
40750 ENDPROC

40800 REM ## The word of 8 hex digits
40810 DEF FNWORD(A$)
40820  LOCAL X
40830  X = VAL("0x" + A$)
40840  IF X >= 2 ^ 31 THEN X -= 2 ^ 32
40850 = X

40900 REM ## SHA-256's constants, and its function compiled. A NiceMon before V3.4
40910 REM has no COMPILE, which is a Syntax error, 11, there.
40920 DEF PROCSTARTHASH
40930  LOCAL A$, K
40940  RESTORE 41510
40950  FOR K = 0 TO 7: READ A$: SI%(K) = FNWORD(A$): NEXT K
40960  FOR K = 0 TO 63: READ A$: SK%(K) = FNWORD(A$): NEXT K
40970  QUIET = 1: FAIL = 0
40980  COMPILE FNSHA
40990  QUIET = 0
41000  IF FAIL AND ER = 11 THEN PRINT "The BBS needs NiceMon V3.4 or later": END
41010  IF FAIL THEN PROCNOTE("The hash is slow: " + ERR$(ER))
41020  FAIL = 0: EC = 0
41030 ENDPROC

41100 REM ## SHA-256 of the block SW%(0) to SW%(15), from the state SH% to the next.
41110 REM With XM% = 1 it is an iteration of row XN%: it takes KU% with the inner
41120 REM key, then that digest with the outer one, which is the new KU%, and
41130 REM adds it to KT%. It calls nothing and has no LOCAL, for COMPILE, and all
41140 REM its variables have %, so that its code computes with the processor.
41150 DEF FNSHA(XN%, XM%)
41160  XP% = XM%
41170  IF XM% = 1 THEN
41180   FOR XI% = 0 TO 7: SW%(XI%) = KU%(XN%, XI%): SH%(XI%) = KI%(XN%, XI%): NEXT XI%
41190  ENDIF
41200  DO
41210   FOR XI% = 16 TO 63
41220    XA% = SW%(XI% - 15): XE% = SW%(XI% - 2)
41230    XS% = ROR(XA%, 7) XOR ROR(XA%, 18) XOR XA% >> 3
41240    XT% = ROR(XE%, 17) XOR ROR(XE%, 19) XOR XE% >> 10
41250    SW%(XI%) = WADD(WADD(SW%(XI% - 16), XS%), WADD(SW%(XI% - 7), XT%))
41260   NEXT XI%
41270   XA% = SH%(0): XB% = SH%(1): XC% = SH%(2): XD% = SH%(3)
41280   XE% = SH%(4): XF% = SH%(5): XG% = SH%(6): XH% = SH%(7)
41290   FOR XI% = 0 TO 63
41300    XS% = ROR(XE%, 6) XOR ROR(XE%, 11) XOR ROR(XE%, 25)
41310    XT% = WADD(WADD(XH%, XS%), WADD(XG% XOR XE% AND (XF% XOR XG%), WADD(SK%(XI%), SW%(XI%))))
41320    XS% = ROR(XA%, 2) XOR ROR(XA%, 13) XOR ROR(XA%, 22)
41330    XS% = WADD(XS%, XA% AND XB% OR XC% AND (XA% OR XB%))
41340    XH% = XG%: XG% = XF%: XF% = XE%: XE% = WADD(XD%, XT%)
41350    XD% = XC%: XC% = XB%: XB% = XA%: XA% = WADD(XT%, XS%)
41360   NEXT XI%
41370   SH%(0) = WADD(SH%(0), XA%): SH%(1) = WADD(SH%(1), XB%)
41380   SH%(2) = WADD(SH%(2), XC%): SH%(3) = WADD(SH%(3), XD%)
41390   SH%(4) = WADD(SH%(4), XE%): SH%(5) = WADD(SH%(5), XF%)
41400   SH%(6) = WADD(SH%(6), XG%): SH%(7) = WADD(SH%(7), XH%)
41410   IF XP% = 0 THEN EXIT
41420   REM The inner digest: its block again with the outer key
41430   XP% = 0
41440   FOR XI% = 0 TO 7: SW%(XI%) = SH%(XI%): SH%(XI%) = KO%(XN%, XI%): NEXT XI%
41450  LOOP
41460  IF XM% = 1 THEN
41470   FOR XI% = 0 TO 7: KU%(XN%, XI%) = SH%(XI%): KT%(XN%, XI%) = KT%(XN%, XI%) XOR SH%(XI%): NEXT XI%
41480  ENDIF
41490 = 0
41500 REM The first state, and the constants of the 64 rounds
41510 DATA 6A09E667, BB67AE85, 3C6EF372, A54FF53A, 510E527F, 9B05688C, 1F83D9AB, 5BE0CD19
41520 DATA 428A2F98, 71374491, B5C0FBCF, E9B5DBA5, 3956C25B, 59F111F1, 923F82A4, AB1C5ED5
41530 DATA D807AA98, 12835B01, 243185BE, 550C7DC3, 72BE5D74, 80DEB1FE, 9BDC06A7, C19BF174
41540 DATA E49B69C1, EFBE4786, 0FC19DC6, 240CA1CC, 2DE92C6F, 4A7484AA, 5CB0A9DC, 76F988DA
41550 DATA 983E5152, A831C66D, B00327C8, BF597FC7, C6E00BF3, D5A79147, 06CA6351, 14292967
41560 DATA 27B70A85, 2E1B2138, 4D2C6DFC, 53380D13, 650A7354, 766A0ABB, 81C2C92E, 92722C85
41570 DATA A2BFE8A1, A81A664B, C24B8B70, C76C51A3, D192E819, D6990624, F40E3585, 106AA070
41580 DATA 19A4C116, 1E376C08, 2748774C, 34B0BCB5, 391C0CB3, 4ED8AA4A, 5B9CCA4F, 682E6FF3
41590 DATA 748F82EE, 78A5636F, 84C87814, 8CC70208, 90BEFFFA, A4506CEB, BEF9A3F7, C67178F2

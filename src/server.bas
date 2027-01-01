10000 REM nice_bbs, a bulletin board system for the NICE platform (PLAN.md).
10010 REM It needs NiceMon V4.1 or later. RUN "/BBS/SERVER" starts it, and Q on the
10020 REM keyboard stops it.

10100 REM ## The settings. A line typed after a LOAD changes one for the run.
10110 VER$ = "V0.8"
10114 REM The port for telnet, and SPORT, the one for SSH, which needs the host key
10116 REM NICE/SSH/HOSTKEY on the card. 0 turns one off.
10120 PORT = 2323: SPORT = 2222
10130 REM A line of telnet's banner, or "" for none, which a board on the LAN may have
10140 WARN$ = "Telnet sends your password in the clear: use one that you have nowhere else."
10150 REM The microseconds that a closing channel gets before it is reset, and
10160 REM one of a caller who got no session. Those that a handshake gets.
10170 TCLOSE = 5000000: RCLOSE = 1000000: SYNWAIT = 3000000
10180 REM The callers at once, 1 to 3. There is one channel more than that, and any
10190 REM of them may have a caller. The arrays of the sessions are indexed by it.
10200 NCH = 3
10210 REM The characters of a line of input, whose rest is dropped
10220 LMAX = 78
10230 NL$ = CHR$(13) + CHR$(10)
10240 REM The sysop's screen: 1 shows it, and 0 prints the log instead
10250 SCRN = 1
10252 REM Its color, red, green, and blue from 0 to 15, with little blue, which is
10254 REM easy on the eyes
10256 INKR = 12: INKG = 12: INKB = 8
10260 REM The messages that the screen has rows for
10270 MROWS = 6
10280 REM The wall's file, the highest number of a message in a forum, and the
10290 REM most lines of a body. The forums' list, the most of them, 8 at most, and
10300 REM what their files start with: forum 2 is in F02.MSG, and forum 1 is the
10310 REM wall. The users' file, the most users, the file of the messages that they
10320 REM have seen, and the log file, or "" for none.
10330 USER$ = "USERS.TXT": UMAX = 100: SEEN$ = "SEEN.TXT"
10340 WALL$ = "WALL.MSG": NMAX = 1000: BMAX = 20: FORUM$ = "FORUMS.TXT": FMAX = 8: FPRE$ = "F"
10350 LOGF$ = "BBS.LOG"
10360 REM The iterations of a password's hash, the microseconds after a wrong
10370 REM one, the characters of a name, and the messages that L lists
10380 ITER = 1000: PWAIT = 3000000: AMAX = 16: LISTN = 20
10390 REM The limits of an address: the rows of the table of addresses, its
10400 REM sessions at once, and its connections in a minute. The seconds that a
10410 REM caller has to log in.
10420 TMAX = 32: ASES = 2: ACON = 6: LOGIN = 60
10430 REM The wrong passwords of an address in an hour, its registrations in a
10440 REM day, those of the board in a day, the posts of a user in an hour, and
10450 REM the names that no one can register, each between two |
10460 AWRONG = 10: AREG = 2: DREG = 10: UPOST = 10
10470 NOREG$ = "|SYSOP|ROOT|ADMIN|GUEST|"
10480 REM The minutes without input after which a caller is logged off
10490 IDLE = 5

10500 REM ## UP: 1 while the channel has a caller. AD$: the caller's address.
10510 REM TC: when the close began. TL: when the last input came. TB: when
10520 REM the caller came.
10530 REM SI$: when the caller came, or gave a name. LA$: the last command.
10540 REM TE: when the session ended, whose queue is still sent.
10550 REM NF: the channels, one of which may tell a caller that the board is full
10560 REM RF: 1 for a refused caller, who has no session. HS: when the handshake
10570 REM began, or 0. SV: the channel's TCPSTATE in this round. LI: 1 when it
10575 REM listens, or did for its caller, on SPORT, so with SSH, and 0 for PORT.
10576 REM FE$: the failure of SSH that ended the call on the channel, or "", which
10577 REM the error handler sets for VN, the channel that is looked at. KF: when the
10578 REM host key could not be read, and KB: 1 after the log has told so. OW: when
10579 REM the queue was empty last, or some of it went.
10580 NF = NCH + 1
10590 DIM UP(NF), AD$(NF), TC(NF), TL(NF), TB(NF), RF(NF), HS(NF), SV(NF), LI(NF), FE$(NF), OW(NF)
10595 VN = 0: KF = -5000000: KB = 0: E$ = ""
10600 DIM SI$(NF), LA$(NF)
10610 DIM TE(NF)

10700 REM ## The input. IB$: bytes not looked at yet. LN$: the line so far.
10710 REM CR: 1 after a CR. TN: the state of the telnet filter. UL, UB: the
10720 REM bytes of a letter in UTF-8 still to come, and what its last one adds.
10725 REM EC: 1 when the caller's telnet lets the BBS echo, EH: 1 while it echoes not.
10730 DIM IB$(NF), LN$(NF), CR(NF), TN(NF), UL(NF), UB(NF), EC(NF), EH(NF)

10800 REM ## The output: row N of OQ$ is the queue, sent up to OH, filled up to OT.
10810 REM It holds one visit's: a page, telnet's answers, and the last words.
10820 OMAX = LISTN + BMAX + 10
10830 DIM OQ$(NF, OMAX), OH(NF), OT(NF)

10900 REM ## The hash, at PROCHASH. KN: the iterations that row N still needs, and KT%
10910 REM what they give. The compiled function has the names that start with X.
10920 DIM SK%(63), SI%(7), SW%(63), SH%(7)
10930 DIM KN(NF), KI%(NF, 7), KO%(NF, 7), KU%(NF, 7), KT%(NF, 7)

11000 REM ## The forums, with the state of each in the arrays from MP% on, as at
11010 REM PROCSCAN. FT$: their names, "" for none, and FCNT: how many have one. FM:
11020 REM the one that the store uses, which is CF of a caller, or SF of the sysop.
11030 REM MP%: the offset of each message plus 1, or 0, negative for a deleted one.
11040 DIM FT$(FMAX), MP%(FMAX, NMAX), MTOP(FMAX), MCNT(FMAX), MDEL(FMAX), WOK(FMAX), TORN(FMAX): FM = 1: FCNT = 1
11050 REM BN, BD$: the lines of a body, which channel N writes or reads, and in
11060 REM row 0 the sysop. HF$: the fields of a record.
11070 DIM BN(NF), BD$(NF, BMAX), HF$(6)

11100 REM ## The users: the name, the date of the registration, U or L for a locked
11110 REM one, the hash's iterations, salt, and hash, and the wrong passwords. The
11120 REM salt and hash are words, as a string takes a word for each character.
11130 DIM UN$(UMAX), UD$(UMAX), UF$(UMAX), UI(UMAX), US%(UMAX, 3), UH%(UMAX, 7), WR(UMAX): UCNT = 0
11140 REM UQ: the posts of each in the hour from UW
11150 DIM UQ(UMAX), UW(UMAX)

11200 REM ## The table of addresses, at FNMANY
11210 DIM AT$(TMAX), AL(TMAX), AW(TMAX), AC(TMAX), AR(TMAX): AROW = 1
11220 DIM AP(TMAX), AX(TMAX), AQ(TMAX), AG$(TMAX), AE(TMAX): RG$ = "": RN = 0

11300 REM ## The sessions. ST: what a line is, 1 the name, 2 a command, 3 a subject,
11310 REM 4 a line of a body, 0 nothing, as the session is over, and at a login 5
11320 REM to 9, at PROCYESNO. NA$: the name. UR: the user's number after the login.
11330 DIM ST(NF), NA$(NF), SU$(NF), UR(NF), PW$(NF), SL$(NF), TR(NF), HJ(NF), HW(NF), CF(NF), LP(NF)
11340 REM LR: the message read last, RE: the one that the post being written answers
11350 DIM LR(NF), RE(NF)
11352 REM CM: 1 in the client mode, at PROCMODE. HUSH: 1 when a line gets no answer.
11354 DIM CM(NF): HUSH = 0
11360 REM SN%(K, F): 1 more than the mark of user K in forum F, the last message that
11370 REM counts as seen, or 0 for none. SC: 1 when a call moved a mark.
11380 DIM SN%(UMAX, FMAX), SC(NF)

11400 REM ## The log's latest lines: line K is in LG$(K MOD LGN). LT: the lines so
11410 REM far, LW: those in the file. WT: the wait from TW, the last write.
11420 LGN = 100: DIM LG$(LGN): LT = 0: LW = 0: WT = 1000000: TW = 0: LERR = 0: QUIET = 0
11430 REM More than EMAX errors in ETIME microseconds start the server again.
11440 REM EC: the errors since ET
11450 EMAX = 50: ETIME = 10000000: EC = 0: ET = 0

11500 REM ## The sysop's screen, whose state is at PROCKEY
11510 TODAY = 0: VW = 0: KM$ = "": KD$ = "": KT$ = "": KQ$ = "": KE = 0: PG = 0: PB = 0: VB = 0: CK$ = "": TS = 0: DONE = 0: UG = 0: PU = 0
11520 REM What has to be drawn again: the sessions, messages, log, bottom row
11530 RS = 1: RM = 1: RL = 1: RB = 1

11600 REM ## The start
11610 IF SCRN THEN FOREGROUND INKR, INKG, INKB: CLS
11620 PRINT "NICE BBS "; VER$
11630 IF PEEK(0xFFFFFFB0) = 0 THEN DHCP
11640 IF PEEK(0xFFFFFFB0) = 0 THEN PRINT "The BBS needs an IP address": END
11650 TRAP 39000
11658 PROCHOSTKEY
11659 IF PORT = 0 AND SPORT = 0 THEN PRINT "The BBS needs a PORT, or an SPORT and a host key": END
11660 PROCSTARTHASH: PROCSTARTLOG: PROCKEYNOTE: PROCFORUMS: PROCUSERS: PROCSEENS
11670 IF SCRN THEN PROCFRAME: GOTO 11720
11680 IF WOK(FM) THEN PRINT "Messages: "; MCNT(FM) ELSE PRINT "The messages cannot be read"
11690 PRINT "Port "; FNPORTS$; ", Q stops the server"

11700 REM ## The main loop: a key of the sysop, and a visit to every channel.
11710 REM BASIC looks for CTRL-C now and then only, so GET mostly takes it
11720 DO
11730  GET K$
11740  IF K$ <> "" THEN FM = SF: PROCKEY(K$)
11750  IF DONE THEN EXIT
11760  FOR N = 1 TO NF: PROCCHAN(N): NEXT N
11770  PROCPORTS
11780  IF SCRN THEN FM = SF: PROCDRAW
11790  IF PU > 0 THEN PROCRESET
11800  PROCSAVELOG(WT)
11810 LOOP
11820 FOR N = 1 TO NF: PROCPUTSEEN(N): NEXT N
11830 TCP CLOSE
11840 PROCLOG(0, "stopped the server")
11850 PROCSAVELOG(0)
11860 IF SCRN THEN FOREGROUND 1: CLS: CURSOR ON
11870 PRINT "The server is stopped"
11880 END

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
12430  FOR I = 1 TO NF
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
12820  FOR I = 1 TO NF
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
15830  FOR I = 1 TO NF: K += UP(I) * (1 - RF(I)): NEXT I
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
16220  IF N < 1 OR N > NF THEN KT$ = "There is no channel " + STR$(N) + ".": ENDPROC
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
17140  MR = 6 + NF: GR = MR
17150  IF VW <> 2 THEN GR = MR + FNROWS + 4
17160  PROCROW(0, FNPAD$(" NICE BBS " + VER$, 22) + FNIP$ + " port " + FNPORTS$)
17170  PROCROW(1, "")
17180  PROCROW(3, " CH VIA  STATE   NAME             ADDRESS         SINCE    IDLE   LAST")
17190  PROCRULE(4): PROCROW(5 + NF, "")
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
17920  LOCAL I, K, S$, V$
17930  FOR I = 1 TO NF
17940   S$ = " " + FNPAD$(STR$(I), 3)
17945   IF LI(I) THEN V$ = "SSH  " ELSE V$ = "tel  "
17950   IF UP(I) THEN
17960    IF RF(I) = 0 THEN K += 1
17970    S$ += V$ + FNPAD$(FNSTATE$(I), 8) + FNPAD$(NA$(I), 17) + FNPAD$(AD$(I), 16)
17980    S$ += FNPAD$(SI$(I), 9) + FNPAD$(FNIDLE$(I), 7) + LEFT$(LA$(I), 13)
17990   ELSE
17995    REM The handshake holds the channel, though it is no session yet
18000    IF SV(I) = 6 THEN S$ += V$ + FNPAD$("keys", 25) + AD$(I) ELSE S$ += "free"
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
19020  LOCAL P, S
19030  VN = N: P = SV(N)
19032  S = TCPSTATE(N): SV(N) = S
19034  IF FE$(N) <> "" THEN PROCBROKEN(N): ENDPROC
19040  IF S = 0 THEN UP(N) = 0: ENDPROC
19050  REM State 1 is a caller whose handshake is not done
19060  IF S = 1 THEN PROCHALF(N): ENDPROC
19070  HS(N) = 0
19080  IF S = 5 THEN ENDPROC
19082  REM State 6 is the handshake of SSH, which each look takes a step further
19084  IF S = 6 AND P <> 6 THEN PROCKNOCK(N)
19086  IF S = 6 THEN ENDPROC
19090  IF S = 4 THEN PROCCLOSING(N): ENDPROC
19100  REM A caller who hangs up at once is first seen in state 3, not 2, but with
19105  REM SSH that is one who left before the shell was open
19110  IF UP(N) = 0 AND (S = 2 OR S = 3 AND LI(N) = 0) THEN PROCOPEN(N)
19120  REM A handshake or a close that failed had no caller
19122  REM One who left in the handshake, as a program does that asks for a command
19124  IF P = 6 AND S = 3 THEN PROCLOG(N, "no call, hung up")
19126  IF P = 6 AND S < 0 THEN PROCLOG(N, "no call, " + FNWHY$(S))
19130  IF UP(N) = 0 THEN PROCCLOSE(N): ENDPROC
19140  IF S < 0 THEN PROCLOST(N, S): ENDPROC
19150  PROCFLUSH(N)
19160  REM A caller who does not take the last words loses them
19170  IF ST(N) = 0 THEN
19174   REM Who is to be reset, at PROCCLOSE, has a second for the last words
19180   IF OT(N) = 0 AND (LI(N) = 0 OR UR(N) > 0 OR S = 3 OR TI - TE(N) > RCLOSE) OR TI - TE(N) > FNHOLD(N) THEN PROCCLOSE(N)
19190  ENDPROC
19200 ENDIF
19210 REM Input waits until the output is sent, so the queue stays short
19220 GOT = 0
19230 IF OT(N) = 0 THEN PROCINPUT(N)
19240 IF ST(N) = 0 OR GOT THEN ENDPROC
19250 REM The peer closed, and no more bytes come, but it may still read
19255 REM With SSH the peer may be gone for good then, and the queue is stuck
19257 IF S = 3 AND OT(N) > 0 AND LI(N) AND TI - OW(N) > TCLOSE THEN PROCLOST(N, S): ENDPROC
19260 IF S = 3 AND OT(N) = 0 THEN PROCLOG(N, "hung up"): PROCCLOSE(N): ENDPROC
19270 PROCIDLE(N)
19280 ENDPROC

19300 REM ## The connection is lost: the lines that came still count, as a post may
19310 REM end in one, but not behind a login. Nobody gets the answers.
19320 DEF PROCLOST(N, S)
19330  DO
19340   PROCUNSENT(N): GOT = 0
19350   IF ST(N) > 0 AND ST(N) < 9 THEN PROCINPUT(N)
19360  LOOP WHILE GOT
19370  IF ST(N) > 0 THEN PROCLOG(N, "lost, " + FNWHY$(S))
19380  PROCCLOSE(N)
19390 ENDPROC

19392 REM ## Why the connection is lost, for the log
19393 DEF FNWHY$(S)
19394  IF S = 3 THEN = "closed by the caller"
19395  IF S = -54 THEN = "reset by the caller"
19396  IF S = -55 THEN = "no answer from the caller"
19397 = "error " + STR$(-S)

19398 REM ## SSH failed on channel N, in the handshake or later, which ended the call
19399 DEF PROCBROKEN(N)
19400  IF UP(N) = 0 THEN PROCLOG(N, "no call, " + FE$(N))
19401  IF UP(N) AND ST(N) > 0 THEN PROCLOG(N, "lost, " + FE$(N))
19402  PROCCLOSE(N): SV(N) = 4
19403 ENDPROC

19404 REM ## Which channels listen, and where: a free one on the port with fewer that
19405 REM do, SPORT first, but NF only on a port with no other. Then one may have to
19406 REM change ports in the next round: SPORT gets the last one, which tells that
19407 REM the board is full. A and B: how many listen on PORT and on SPORT, which
19408 REM rests for 5 seconds after the host key could not be read.
19409 DEF PROCPORTS
19410  LOCAL I, P, A, B
19411  FOR I = 1 TO NF
19412   IF SV(I) = 5 THEN A += 1 - LI(I): B += LI(I)
19413  NEXT I
19414  FOR I = 1 TO NF
19415   P = FNSSH AND (PORT = 0 OR B <= A)
19416   IF SV(I) = 0 AND (P OR PORT > 0) AND (I < NF OR P AND B = 0 OR P = 0 AND A = 0) THEN
19417    PROCLISTEN(I, P)
19418    IF SV(I) = 5 THEN A += 1 - LI(I): B += LI(I)
19419   ENDIF
19420  NEXT I
19421  IF PORT > 0 AND FNSSH THEN
19422   IF B = 0 AND A > 0 THEN PROCUNLISTEN(0): ENDPROC
19423   IF A = 0 AND B > 1 THEN PROCUNLISTEN(1): ENDPROC
19424  ENDIF
19425  REM NF is not needed any more when a lower one listens there too
19426  IF SV(NF) = 5 AND (LI(NF) = 1 AND B > 1 OR LI(NF) = 0 AND A > 1) THEN PROCUNLISTEN(LI(NF))
19427 ENDPROC

19428 REM ##
19429 DEF FNSSH = SPORT > 0 AND TI - KF >= 5000000
19430 DEF PROCLISTEN(N, P)
19431  LI(N) = ABS(P): HS(N) = 0: SV(N) = 5
19432  IF P = 0 THEN TCP LISTEN#N, PORT: ENDPROC
19433  REM It reads the host key from the card
19434  QUIET = 1: FAIL = 0
19435  TCP LISTEN#N, SPORT, SSH
19436  QUIET = 0
19437  IF FAIL THEN KF = TI: SV(N) = 0: TCP CLOSE#N, 1
19438  IF FAIL AND KB = 0 THEN PROCNOTE("the SSH host key cannot be read: " + E$)
19439  IF FAIL = 0 AND KB THEN PROCNOTE("the SSH host key is read again")
19440  KB = FAIL
19441 ENDPROC

19442 REM ## Closes the highest channel that listens on SPORT, for P = 1, or on PORT
19443 DEF PROCUNLISTEN(P)
19444  LOCAL I
19446  FOR I = NF TO 1 STEP -1
19448   VN = I
19449   IF SV(I) = 5 AND LI(I) = P THEN IF TCPSTATE(I) = 5 THEN TCP CLOSE#I, 1: ENDPROC
19450  NEXT I
19452 ENDPROC

19460 REM ## The ports, for the screen and the start
19462 DEF FNPORTS$
19464  IF PORT = 0 THEN = "SSH " + STR$(SPORT)
19466  IF SPORT = 0 THEN = STR$(PORT)
19468 = STR$(PORT) + ", SSH " + STR$(SPORT)

19469 REM ## HK$: the host key's fingerprint, or why there is none, and then no SSH
19470 DEF PROCHOSTKEY
19471  HK$ = "": QUIET = 1: FAIL = 0
19472  IF SPORT > 0 THEN HK$ = SSHKEY$
19473  QUIET = 0
19474  IF SPORT > 0 AND HK$ = "" THEN SPORT = 0: HK$ = "no SSH: " + E$
19475 ENDPROC

19476 REM ## In two lines, as the screen has no room for one
19477 DEF PROCKEYNOTE
19478  IF SPORT > 0 THEN PROCNOTE("the SSH host key is " + LEFT$(HK$, 7)): HK$ = MID$(HK$, 8)
19479  IF HK$ <> "" THEN PROCNOTE(HK$)
19480 ENDPROC

19500 REM ##
19510 DEF PROCOPEN(N)
19520  LOCAL A$, I, J, L$
19530  UP(N) = 1: AD$(N) = TCPIP$(N): AROW = FNAROW(AD$(N)): TL(N) = TI: TB(N) = TI: RF(N) = 0
19540  SI$(N) = RIGHT$(TIME$, 8): LA$(N) = "": RS = 1
19550  PROCFRESH(N)
19560  FOR I = 1 TO NF
19570   IF I <> N AND UP(I) AND RF(I) = 0 THEN J += 1
19580  NEXT I
19582  REM PROCKNOCK has looked at the limits of a caller of SSH, and counted the call
19584  IF LI(N) = 0 THEN L$ = FNLIMIT$(N)
19590  IF LEFT$(L$, 13) = "refused, more" THEN A$ = "Too many connections from your address. Please try again in a minute."
19600  REM One that the line has been sent to already is reset at once, as it would
19610  REM hold the channel while a flood of SYNs waits for it
19620  IF A$ <> "" AND FNSILENT THEN ST(N) = 0: NA$(N) = "": UR(N) = 0: RF(N) = 1: PROCCLOSE(N): TCP CLOSE#N, 1: ENDPROC
19630  IF A$ = "" AND L$ <> "" THEN A$ = "There are " + MID$(L$, 10, 1) + " callers from your address already. Please try again later."
19632  IF J >= NCH THEN
19634   A$ = STR$(J) + " callers": L$ = "turned away, the board is full"
19635   IF J = 1 THEN A$ = "1 caller"
19636   A$ = "The board is full, with " + A$ + ". Please try again later."
19638  ENDIF
19640  IF A$ <> "" THEN PROCREFUSE(N, A$, L$): ENDPROC
19650  TODAY += 1
19660  IF LI(N) THEN PROCLOG(N, "connected with SSH") ELSE PROCLOG(N, "connected")
19670  PROCBANNER(N)
19680 ENDPROC

19700 REM ## A caller who gets the line A$ and no session. The log tells, with L$,
19710 REM only of the first refusal of an address in a minute, so a flood is one line.
19720 DEF PROCREFUSE(N, A$, L$)
19730  ST(N) = 0: NA$(N) = "": UR(N) = 0: TE(N) = TI: RF(N) = 1
19740  PROCSEND(N, NL$ + A$ + NL$)
19750  IF FNTELL THEN PROCLOG(N, L$)
19760 ENDPROC

19770 REM ## Counts a call, and is why it is refused, for the log, or "" if it is not.
19772 REM The address has callers in sessions, and in the handshake of SSH.
19774 DEF FNLIMIT$(N)
19776  LOCAL I, K
19778  FOR I = 1 TO NF
19780   IF I <> N AND (UP(I) OR SV(I) = 6) AND AD$(I) = AD$(N) THEN K += 1
19782  NEXT I
19784  IF FNMANY(AD$(N)) THEN = "refused, more than " + STR$(ACON) + " connections in a minute from this address"
19786  IF K >= ASES THEN = "refused, " + STR$(K) + " callers from this address"
19788 = ""

19790 REM ## A caller of SSH before the handshake. One who is over a limit is reset
19791 REM now, with no text, which would cost the board the handshake's work.
19792 DEF PROCKNOCK(N)
19793  LOCAL L$
19794  RS = 1: AD$(N) = TCPIP$(N): L$ = FNLIMIT$(N)
19795  IF L$ = "" THEN ENDPROC
19796  IF FNTELL THEN PROCLOG(N, L$)
19797  PROCCLOSE(N): SV(N) = 4
19798 ENDPROC

19800 REM ##
19810 DEF PROCCLOSE(N)
19820  PROCPUTSEEN(N)
19821  REM The session's strings would hold their room until the next caller, and
19822  REM so would what was not sent
19823  PROCUNSENT(N)
19830  UP(N) = 0: TC(N) = TI: RS = 1: PW$(N) = ""
19834  PROCFRESH(N): SU$(N) = ""
19836  DO WHILE BN(N) > 0
19837   BD$(N, BN(N)) = "": BN(N) -= 1
19838  LOOP
19839  REM With SSH it waits for the caller, so only one who has logged in gets it
19840  IF LI(N) AND (UR(N) = 0 OR FE$(N) <> "") THEN TCP CLOSE#N, 1 ELSE TCP CLOSE#N
19845  UR(N) = 0: FE$(N) = ""
19850 ENDPROC

19860 REM ## Drops what was not sent
19870 DEF PROCUNSENT(N)
19875  DO WHILE OT(N) > OH(N)
19880   OQ$(N, OT(N)) = "": OT(N) -= 1
19885  LOOP
19890  OH(N) = 0: OT(N) = 0
19895 ENDPROC

19900 REM ## The session is over, and the channel closes when the queue is sent
19910 DEF PROCEND(N)
19920  ST(N) = 0: TE(N) = TI: RS = 1
19930 ENDPROC

20000 REM ## A peer that vanished would hold the channel for 2 minutes. One without
20010 REM a session gets less time, and no line in the log, as it may be a flood.
20020 DEF PROCCLOSING(N)
20030  IF TI - TC(N) < FNHOLD(N) THEN ENDPROC
20040  TCP CLOSE#N, 1
20050  IF RF(N) = 0 THEN PROCLOG(N, "gone, reset")
20060 ENDPROC

20100 REM ##
20110 DEF FNHOLD(N)
20120  IF RF(N) THEN = RCLOSE
20130 = TCLOSE

20200 REM ## A handshake that is not done in time is reset, as NiceMon would hold
20210 REM its channel for 45 s, so that a few SYNs would hold the board
20220 DEF PROCHALF(N)
20230  IF HS(N) = 0 THEN HS(N) = TI
20240  IF TI - HS(N) < SYNWAIT THEN ENDPROC
20250  TCP CLOSE#N, 1: HS(N) = 0
20260 ENDPROC

20300 REM ## An idle caller holds a channel that another one may want, and so does
20310 REM one who does not log in, such as a scanner of ports. A hash waits.
20320 DEF PROCIDLE(N)
20330  IF UR(N) = 0 AND KN(N) = 0 AND TI - TB(N) >= LOGIN * 1000000 THEN
20340   PROCSEND(N, NL$ + "You did not log in in time. Goodbye." + NL$)
20350   PROCLOG(N, "no login in " + STR$(LOGIN) + " seconds, logged off")
20360   PROCEND(N)
20370  ENDPROC
20380 ENDIF
20390 IF TI - TL(N) < IDLE * 60000000 THEN ENDPROC
20400 PROCSEND(N, NL$ + "You were idle for too long. Goodbye." + NL$)
20410 PROCLOG(N, "idle for " + STR$(IDLE) + " minutes, logged off")
20420 PROCEND(N)
20430 ENDPROC

20500 REM ## For the sysop
20510 DEF PROCTHROWOUT(N)
20520  PROCSEND(N, NL$ + "The sysop has ended your call. Goodbye." + NL$)
20530  PROCLOG(N, "thrown out by the sysop")
20540  PROCEND(N)
20550 ENDPROC

21000 REM ### The session. A routine that ends it calls PROCEND, and the connections'
21010 REM layer closes it. GNU telnet drops a byte of a typed letter until it
21020 REM has DO BINARY. WILL ECHO and WILL SGA offer the echo of the BBS.
21030 DEF PROCBANNER(N)
21040  IF LI(N) = 0 THEN PROCRAW(N, CHR$(255) + CHR$(253) + CHR$(0) + CHR$(255) + CHR$(251) + CHR$(1) + CHR$(255) + CHR$(251) + CHR$(3))
21050  PROCSEND(N, NL$ + "NICE BBS " + VER$ + NL$)
21060  PROCSEND(N, "A bulletin board in BASIC on a MEGA65" + NL$)
21070  IF WARN$ <> "" AND LI(N) = 0 THEN PROCSEND(N, WARN$ + NL$)
21080  PROCSEND(N, NL$)
21090  ST(N) = 1: NA$(N) = "": UR(N) = 0: TR(N) = 0: HW(N) = 0: CF(N) = FNFIRST: LR(N) = 0: RE(N) = 0
21095  IF LI(N) THEN PROCSSHNAME(N)
21100  PROCPROMPT(N)
21110 ENDPROC

21120 REM ## A caller with SSH has given a name already, which is the answer to the
21122 REM first question if it can be one. ssh shows nothing that is typed.
21124 DEF PROCSSHNAME(N)
21126  LOCAL A$, I
21128  A$ = TCPUSER$(N)
21130  DO WHILE I < LEN(A$)
21132   I += 1: PROCDECODE(N, ASC(MID$(A$, I, 1)))
21134  LOOP
21136  A$ = UPPER$(TRIM$(LN$(N)))
21138  LN$(N) = "": CR(N) = 0: UL(N) = 0: EC(N) = 1
21140  IF A$ <> "" THEN IF FNISNAME(A$) THEN PROCNAME(N, A$)
21142 ENDPROC

21200 REM ## One line at most in each visit, so that no caller holds the loop
21210 DEF PROCINPUT(N)
21220  LOCAL A$
21230  FM = CF(N)
21240  IF ST(N) = 9 THEN PROCWORK(N): ENDPROC
21250  PROCREAD(N)
21260  IF GOT THEN TL(N) = TI
21270  IF WHOLE = 0 THEN ENDPROC
21280  A$ = LN$(N): LN$(N) = ""
21285  IF CM(N) AND ST(N) <> 4 THEN A$ = LEFT$(A$, LMAX)
21290  PROCLINE(N, A$)
21300  RS = 1
21310  IF HUSH THEN HUSH = 0 ELSE PROCPROMPT(N)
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
21615  IF CM(N) THEN PROCSTATE(N): ENDPROC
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
21820  LOCAL B$
21830  IF A$ = "" THEN ENDPROC
21835  IF LEFT$(A$, 8) = "@CLIENT " THEN IF FNWHOLE(MID$(A$, 9)) > 0 THEN PROCMODE(N): ENDPROC
21840  IF FNISNAME(A$) = 0 THEN
21850   PROCSEND(N, "A name has up to " + STR$(AMAX) + " letters, digits, blanks, and . - _ '" + NL$)
21860  ENDPROC
21870 ENDIF
21880 PROCUREADY
21890 IF FAIL THEN PROCNOUSERS(N): ENDPROC
21900 IF FNUSER(A$) > 0 THEN
21910  IF FNBARRED(AD$(N)) THEN PROCBARRED(N): ENDPROC
21920 NA$(N) = A$: ST(N) = 6: ENDPROC
21930 ENDIF
21940 B$ = FNNOREG$(N, A$)
21950 IF B$ = "" THEN NA$(N) = A$: ST(N) = 5: ENDPROC
21960 PROCSEND(N, "There is no user " + A$ + ", " + B$ + NL$)
21970 ENDPROC

22000 REM ## "" when the caller N may register the name A$, or why not
22010 DEF FNNOREG$(N, A$)
22020  IF UCNT >= UMAX THEN = "and no room for a new one."
22030  IF INSTR(NOREG$, "|" + A$ + "|") THEN = "and that name cannot be registered."
22040  IF FNDAYFULL THEN = "and no more users can register today." + NL$ + "Please try again tomorrow."
22050  IF FNAREGS(AD$(N)) >= AREG THEN = "and your address can register no more" + NL$ + "users today. Please try again tomorrow."
22060 = ""

22100 REM ## The user K, whose password was right. An older call of K ends, as it
22110 REM most likely lost its connection.
22120 DEF PROCENTER(N, K)
22130  LOCAL I
22140  IF UF$(K) = "L" THEN PROCSEND(N, "This account is locked. Goodbye." + NL$): PROCLOG(N, "locked, " + NA$(N)): PROCEND(N): ENDPROC
22150  FOR I = 1 TO NF
22160   IF I <> N AND UP(I) AND ST(I) > 0 AND UR(I) = K THEN PROCREPLACED(I)
22170  NEXT I
22180  UR(N) = K: ST(N) = 2: SI$(N) = RIGHT$(TIME$, 8): TR(N) = 0
22190  PROCLOG(N, "logged in as " + NA$(N))
22200  CF(N) = FNFIRST: FM = CF(N): LP(N) = 0: LR(N) = 0
22210  PROCSEND(N, "Welcome, " + NA$(N) + ". ")
22220  PROCREADY
22230  IF FAIL THEN PROCNOCARD(N) ELSE PROCSEND(N, FNCOUNT$(K) + LEFT$(" Type ? for help.", 17 * (1 - CM(N))) + NL$): PROCOTHERS(N)
22240  IF WR(K) = 1 THEN PROCSEND(N, "There was 1 wrong password since your last call." + NL$)
22250  IF WR(K) > 1 THEN PROCSEND(N, "There were " + STR$(WR(K)) + " wrong passwords since your last call." + NL$)
22260  WR(K) = 0
22270 ENDPROC

22300 REM ##
22310 DEF FNCOUNT$(K)
22320  LOCAL C
22330  C = FNNEW(K, FM)
22340  IF MCNT(FM) = 1 AND C = 1 THEN = "There is 1 message, and it is new."
22350  IF MCNT(FM) = 1 THEN = "There is 1 message."
22360  IF C > 0 THEN = "There are " + STR$(MCNT(FM)) + " messages, " + FNNEW$(C) + " of them new."
22370 = "There are " + STR$(MCNT(FM)) + " messages."

22400 REM ##
22410 DEF PROCREPLACED(I)
22420  PROCSEND(I, NL$ + "You logged in from elsewhere, so this call ends. Goodbye." + NL$)
22430  PROCLOG(I, "ended, as " + NA$(I) + " logged in again")
22440  PROCEND(I)
22450 ENDPROC

22500 REM ## Whether A$, in capitals, is a name. No | is in it, for the store.
22510 DEF FNISNAME(A$)
22520  LOCAL C, I
22530  IF LEN(A$) > AMAX THEN = 0
22540  FOR I = 1 TO LEN(A$)
22550   C = ASC(MID$(A$, I, 1))
22560   IF C < 192 AND INSTR("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 .-_'", CHR$(C)) = 0 THEN = 0
22570   IF C = 215 OR C = 247 THEN = 0
22580  NEXT I
22590 = 1

22600 REM ##
22610 DEF PROCNOCARD(N)
22620  PROCSEND(N, "The messages cannot be read now." + NL$)
22630 ENDPROC

22700 REM ##
22710 DEF PROCNOUSERS(N): PROCSEND(N, "The users cannot be read now, so no one can log in." + NL$): ENDPROC

22800 REM ## The passwords. ST is 5 for the Y or N before a registration, 6 for the
22810 REM password of a login, 7 and 8 for a new one and the same again, and 9
22820 REM when no line is wanted: a hash is made, to check a password when HJ is 1
22830 REM or for a new one when it is 2, or a wait runs up to HW. With a UR the
22840 REM caller is logged in, and changes the password. TR: the wrong ones in a
22850 REM row. PW$: a new one until it came again. SL$: its salt.
22860 DEF PROCYESNO(N, A$)
22870  IF A$ = "N" OR A$ = "" THEN PROCNONAME(N): ENDPROC
22880  IF A$ <> "Y" THEN ENDPROC
22890  PROCADVICE(N, "drops the registration.")
22900 ENDPROC

23000 REM ##
23010 DEF PROCADVICE(N, A$)
23020  ST(N) = 7
23025  IF LI(N) THEN PROCSEND(N, "Choose a password of 8 to 64 characters. /A " + A$ + NL$): ENDPROC
23030  PROCSEND(N, "Choose a password of 8 to 64 characters. It is sent in the clear, so use one" + NL$)
23040  PROCSEND(N, "that you have nowhere else. /A " + A$ + NL$)
23050 ENDPROC

23100 REM ## Back to the name, or to the menu
23110 DEF PROCNONAME(N)
23120  IF UR(N) > 0 THEN ST(N) = 2: PROCSEND(N, "The password stays as it was." + NL$): ENDPROC
23130  ST(N) = 1: NA$(N) = ""
23140 ENDPROC

23200 REM ## A password is not shown. The BBS's echo stops, or else telnet's own,
23202 REM which stops after WILL ECHO, up to WONT ECHO.
23204 DEF PROCHIDE(N)
23205  IF CM(N) THEN ENDPROC
23206  IF EC(N) THEN EH(N) = 1 ELSE PROCRAW(N, CHR$(255) + CHR$(251) + CHR$(1))
23208 ENDPROC
23210 DEF PROCUNHIDE(N)
23212  IF CM(N) THEN ENDPROC
23215  IF EC(N) THEN EH(N) = 0 ELSE PROCRAW(N, CHR$(255) + CHR$(252) + CHR$(1) + NL$)
23220 ENDPROC
23230 DEF PROCPASSWORD(N, A$)
23240  LOCAL K
23250  PROCUNHIDE(N)
23260  IF A$ = "" THEN PROCNONAME(N): ENDPROC
23270  PROCUREADY
23280  IF FAIL = 0 THEN K = FNUSER(NA$(N))
23290  IF K = 0 THEN PROCNOUSERS(N): PROCNONAME(N): ENDPROC
23300  IF LEN(A$) > 64 THEN PROCWRONG(N, K): ENDPROC
23310  PROCHASH(N, A$, FNUSALT$(K), UI(K))
23320  HJ(N) = 1: ST(N) = 9
23330 ENDPROC

23400 REM ##
23410 DEF PROCCHOOSE(N, A$)
23420  PROCUNHIDE(N)
23430  IF UPPER$(A$) = "/A" THEN PROCNONAME(N): ENDPROC
23440  IF LEN(A$) < 8 OR LEN(A$) > 64 THEN PROCSEND(N, "A password has 8 to 64 characters." + NL$): ENDPROC
23450  PW$(N) = A$: ST(N) = 8
23460 ENDPROC

23500 REM ##
23510 DEF PROCAGAIN(N, A$)
23520  LOCAL P$
23530  P$ = PW$(N): PW$(N) = ""
23540  PROCUNHIDE(N)
23550  IF UPPER$(A$) = "/A" THEN PROCNONAME(N): ENDPROC
23560  IF A$ <> P$ THEN ST(N) = 7: PROCSEND(N, "The two are not the same." + NL$): ENDPROC
23570  SL$(N) = FNSALT$
23580  PROCHASH(N, P$, SL$(N), ITER)
23590  HJ(N) = 2: ST(N) = 9
23600 ENDPROC

23700 REM ## A part of the hash, or of the wait. GOT keeps the call of a caller who
23710 REM closed only their own side.
23720 DEF PROCWORK(N)
23730  GOT = 1
23740  IF HW(N) > TI THEN ENDPROC
23750  IF HW(N) > 0 THEN HW(N) = 0: ST(N) = 6: PROCPROMPT(N): ENDPROC
23760  PROCSLICE(N)
23770  IF KN(N) > 0 THEN ENDPROC
23780  IF HJ(N) = 1 THEN PROCCHECK(N, FNDIGEST$(N)) ELSE PROCNEWHASH(N, FNDIGEST$(N))
23790  RS = 1
23800  PROCPROMPT(N)
23810 ENDPROC

23900 REM ##
23910 DEF PROCCHECK(N, H$)
23920  LOCAL K
23930  PROCUREADY
23940  IF FAIL = 0 THEN K = FNUSER(NA$(N))
23950  IF K = 0 THEN PROCNOUSERS(N): PROCNONAME(N): ENDPROC
23960  IF H$ <> FNUHASH$(K) THEN PROCWRONG(N, K): ENDPROC
23970  IF UR(N) > 0 THEN TR(N) = 0: PROCADVICE(N, "keeps the old one.") ELSE PROCENTER(N, K)
23980 ENDPROC

24000 REM ##
24010 DEF PROCWRONG(N, K)
24020  WR(K) += 1: TR(N) += 1
24030  PROCLOG(N, "wrong password for " + NA$(N))
24040  PROCADDWRONG(AD$(N))
24050  IF FNBARRED(AD$(N)) THEN PROCSEND(N, "That is not the password." + NL$): PROCBARRED(N): ENDPROC
24060  IF TR(N) > 2 THEN PROCSEND(N, "That is not the password. Goodbye." + NL$): PROCEND(N): ENDPROC
24070  PROCSEND(N, "That is not the password." + NL$)
24080  HW(N) = TI + PWAIT: ST(N) = 9
24090 ENDPROC

24100 REM ## The address of N had too many wrong passwords in its hour
24110 DEF PROCBARRED(N)
24120  PROCSEND(N, "There were too many wrong passwords from your address." + NL$ + "Please try again later." + NL$)
24130  IF FNTELLWRONG THEN PROCLOG(N, "refused, " + STR$(AWRONG) + " wrong passwords in an hour from this address")
24140  PROCEND(N)
24150 ENDPROC

24200 REM ## A limit of the day may have been reached since the question
24210 DEF PROCREGISTER(N, H$)
24220  PROCUREADY
24230  IF FAIL = 0 THEN IF FNUSER(NA$(N)) > 0 THEN PROCSEND(N, "The name " + NA$(N) + " was taken meanwhile." + NL$): PROCNONAME(N): ENDPROC
24240  IF FNNOREG$(N, NA$(N)) <> "" THEN PROCSEND(N, "No more users can register today." + NL$): PROCNONAME(N): ENDPROC
24250  PROCPUTUSER(NA$(N), TIME$, "U", ITER, SL$(N), H$)
24260  IF FAIL THEN PROCSEND(N, "The registration cannot be saved now." + NL$): PROCNONAME(N): ENDPROC
24270  WR(UNO) = 0: PROCLOG(N, "registered " + NA$(N))
24280  RN += 1: PROCADDREG(AD$(N))
24290  PROCENTER(N, UNO)
24300 ENDPROC

24400 REM ## The commands. C$ is in capitals.
24410 REM LP(N): the message that an empty line goes on with, right after a list
24420 DEF PROCCOMMAND(N, C$)
24430  LOCAL M
24440  M = LP(N): LP(N) = 0
24450  IF FT$(CF(N)) = "" THEN PROCHIDDEN(N): ENDPROC
24460  IF C$ = "" AND M > 0 THEN PROCLIST(N, M)
24470  IF C$ = "" THEN ENDPROC
24480  LA$(N) = C$
24490  IF C$ = "?" THEN PROCHELP(N): ENDPROC
24500  IF C$ = "L" THEN PROCLIST(N, NMAX): ENDPROC
24510  IF LEFT$(C$, 1) = "L" THEN PROCLIST(N, FNWHOLE(TRIM$(MID$(C$, 2)))): ENDPROC
24520  IF LEFT$(C$, 1) = "R" THEN PROCSHOW(N, FNWHOLE(TRIM$(MID$(C$, 2)))): ENDPROC
24530  IF LEFT$(C$, 1) = "F" THEN PROCFORUM(N, TRIM$(MID$(C$, 2))): ENDPROC
24540  IF C$ = "P" THEN PROCCOMPOSE(N): ENDPROC
24550  IF C$ = "N" THEN PROCNEXT(N): ENDPROC
24560  IF LEFT$(C$, 1) = "N" AND TRIM$(MID$(C$, 2)) = "*" THEN PROCSEENALL(N): ENDPROC
24570  IF LEFT$(C$, 1) = "A" THEN PROCANSWER(N, TRIM$(MID$(C$, 2))): ENDPROC
24580  IF C$ = "Q" THEN PROCQUIT(N): ENDPROC
24590  IF C$ = "W" THEN PROCWHO(N): ENDPROC
24600  IF C$ = "C" THEN ST(N) = 6: ENDPROC
24610  PROCSEND(N, "There is no such command. Type ? for help." + NL$)
24620 ENDPROC

24700 REM ##
24710 DEF PROCHELP(N)
24720  PROCSEND(N, "L     List the latest " + STR$(LISTN) + " messages" + NL$)
24730  PROCSEND(N, "L n   List from message n down" + NL$)
24740  PROCSEND(N, "R n   Read message n" + NL$)
24750  PROCSEND(N, "P     Post a message" + NL$)
24760  PROCSEND(N, "A     Answer the message read last" + NL$)
24770  PROCSEND(N, "A n   Answer message n" + NL$)
24780  PROCSEND(N, "N     Read the next new message" + NL$)
24790  PROCSEND(N, "N *   Mark all messages here as seen" + NL$)
24800  PROCSEND(N, "F     List the forums" + NL$)
24810  PROCSEND(N, "F n   Go to forum n" + NL$)
24820  PROCSEND(N, "W     Who is on" + NL$)
24830  PROCSEND(N, "C     Change your password" + NL$)
24840  PROCSEND(N, "?     This help" + NL$)
24850  PROCSEND(N, "Q     Quit" + NL$)
24860 ENDPROC

24900 REM ##
24910 DEF PROCQUIT(N)
24920  PROCSEND(N, "Goodbye, " + NA$(N) + "." + NL$)
24930  PROCLOG(N, "quit")
24940  PROCEND(N)
24950 ENDPROC

25000 REM ## The messages from M down, or -1 for what is no number, in rows of up to
25010 REM 79 characters
25020 DEF PROCLIST(N, M)
25030  LOCAL K, T
25040  IF M < 0 THEN PROCSEND(N, "L needs the number of a message, as in L 17." + NL$): ENDPROC
25050  PROCREADY
25060  IF FAIL THEN PROCNOCARD(N): ENDPROC
25070  IF MCNT(FM) = 0 THEN PROCSEND(N, "There are no messages yet. P posts one." + NL$): ENDPROC
25080  T = M: M = MIN(M, MTOP(FM))
25090  DO WHILE M > 0 AND K < LISTN
25100   HNO = 0: FAIL = 0
25110   IF MP%(FM, M) > 0 THEN PROCHEAD(M)
25120   IF FAIL THEN PROCNOCARD(N): ENDPROC
25130   IF HNO > 0 THEN K += 1
25135   IF CM(N) THEN PROCMESSAGE(N, M): GOTO 25160
25140   IF HNO > 0 AND K = 1 THEN PROCSEND(N, "  No  Date              " + FNPAD$("Author", AMAX) + "  Subject" + NL$)
25150   IF HNO > 0 THEN PROCSEND(N, LEFT$(STR$(M, 4) + "  " + FNPAD$(HT$, 16) + "  " + FNPAD$(HA$, AMAX) + "  " + HS$, 79) + NL$)
25160   M -= 1
25170  LOOP
25180  IF K = 0 THEN PROCSEND(N, "There are no messages from " + STR$(T) + " down." + NL$)
25190  REM The next one that is there
25200  DO WHILE M > 0
25210   IF MP%(FM, M) > 0 THEN EXIT
25220   M -= 1
25230  LOOP
25240  LP(N) = M
25245  IF CM(N) THEN PROCSEND(N, "@O|" + STR$(M) + NL$): ENDPROC
25250  IF M > 0 THEN PROCSEND(N, "RETURN lists older ones." + NL$)
25260 ENDPROC

25300 REM ## Message M, or -1 for what is no number
25310 DEF PROCSHOW(N, M)
25320  LOCAL K
25330  IF M < 0 THEN PROCSEND(N, "R needs the number of a message, as in R 1." + NL$): ENDPROC
25340  PROCFETCH(N, M)
25350  IF FAIL THEN PROCNOCARD(N): ENDPROC
25360  IF HNO = 0 THEN PROCSEND(N, "There is no message " + STR$(M) + "." + NL$): ENDPROC
25370  PROCLOG(N, "read message " + FNNUMBER$(M)): LR(N) = M
25375  IF CM(N) THEN PROCWHOLE(N, M): ENDPROC
25380  PROCSEND(N, "Message " + STR$(M) + ", by " + HA$ + ", " + LEFT$(HT$, 16) + NL$)
25390  PROCSEND(N, "Subject: " + HS$ + NL$)
25400  IF HR > 0 THEN PROCREPLYTO(N, HR)
25410  PROCSEND(N, NL$)
25420  DO WHILE K < BN(N)
25430   K += 1: PROCSEND(N, BD$(N, K) + NL$)
25440  LOOP
25450 ENDPROC

25500 REM ## The line of a reply that tells what it answers. The body stays in BD$.
25510 DEF PROCREPLYTO(N, M)
25520  LOCAL A$
25530  A$ = "Reply to message " + STR$(M)
25540  PROCHEAD(M)
25550  IF HNO > 0 AND HD = 0 THEN A$ += ", by " + HA$
25560  FAIL = 0
25570  PROCSEND(N, A$ + NL$)
25580 ENDPROC

25600 REM ## N: the next new message, here or in the next forum that has one, which
25610 REM moves the mark to it
25620 DEF PROCNEXT(N)
25630  LOCAL F, I, M
25640  PROCREADY
25650  IF FAIL THEN PROCNOCARD(N): ENDPROC
25660  M = FNNEXT(UR(N), FM): F = FM
25670  DO WHILE M = 0 AND I < FMAX - 1
25680   I += 1: F = (FM + I - 1) MOD FMAX + 1
25690   IF FT$(F) <> "" THEN M = FNNEXT(UR(N), F)
25700  LOOP
25710  IF M = 0 THEN PROCSEND(N, "There are no new messages." + NL$): ENDPROC
25720  IF F <> FM THEN
25730   PROCSEND(N, "There are no new messages in " + FT$(FM) + ". On to " + FNFORUM$(F) + "." + NL$ + NL$)
25740   CF(N) = F: FM = F: LP(N) = 0
25750  ENDIF
25760  LR(N) = 0
25770  PROCSHOW(N, M)
25780  IF LR(N) = M THEN PROCMARK(N, FM, M)
25790 ENDPROC

25800 REM ## N *
25810 DEF PROCSEENALL(N)
25820  PROCREADY
25830  IF FAIL THEN PROCNOCARD(N): ENDPROC
25840  PROCMARK(N, FM, MTOP(FM))
25850  PROCSEND(N, "All messages in " + FT$(FM) + " are marked as seen." + NL$)
25860 ENDPROC

25900 REM ## The new messages in the other forums, at the login
25910 DEF PROCOTHERS(N)
25920  LOCAL C, F
25930  FOR F = 1 TO FMAX
25940   IF F <> FM AND FT$(F) <> "" THEN C = MIN(100, C + FNNEW(UR(N), F))
25950  NEXT F
25960  IF C = 1 THEN PROCSEND(N, "There is 1 new message in another forum. F lists the forums." + NL$)
25970  IF C > 1 THEN PROCSEND(N, "There are " + FNNEW$(C) + " new messages in other forums. F lists the forums." + NL$)
25980 ENDPROC

26000 REM ## The hash of a new password, for a registration or a change
26010 DEF PROCNEWHASH(N, H$)
26020  LOCAL K
26030  IF UR(N) = 0 THEN PROCREGISTER(N, H$): ENDPROC
26040  PROCUREADY
26050  IF FAIL = 0 THEN K = FNUSER(NA$(N))
26060  IF K > 0 THEN PROCPUTUSER(NA$(N), UD$(K), UF$(K), ITER, SL$(N), H$)
26070  IF K = 0 OR FAIL THEN PROCSEND(N, "The password cannot be changed now." + NL$): PROCNONAME(N): ENDPROC
26080  ST(N) = 2: PROCLOG(N, "changed the password")
26090  PROCSEND(N, "The password is changed." + NL$)
26100 ENDPROC

26200 REM ## Who is on, without those who did not log in yet, and without addresses
26210 DEF PROCWHO(N)
26220  LOCAL I
26225  IF CM(N) THEN GOTO 26240
26230  PROCSEND(N, FNPAD$("Name", AMAX) + "  Since     Idle   State" + NL$)
26240  FOR I = 1 TO NF
26250   IF UP(I) AND ST(I) > 0 AND UR(I) > 0 THEN IF CM(N) THEN PROCCALLER(N, I) ELSE PROCSEND(N, FNPAD$(NA$(I), AMAX) + "  " + FNPAD$(SI$(I), 10) + FNPAD$(FNIDLE$(I), 7) + FNSTATE$(I) + NL$)
26260  NEXT I
26270 ENDPROC

26300 REM ## What the caller on channel I does, also for the sysop's screen
26310 DEF FNSTATE$(I)
26320  IF ST(I) > 4 THEN IF UR(I) > 0 THEN = "menu" ELSE = "name"
26330 = TRIM$(MID$("leavingname   menu   writingwriting", 7 * ST(I) + 1, 7))

26400 REM ## The minutes and seconds since the last input
26410 DEF FNIDLE$(I)
26420  LOCAL D
26430  D = INT((TI - TL(I)) / 1000000)
26440 = STR$(D DIV 60) + ":" + RIGHT$("0" + STR$(D MOD 60), 2)

26500 REM ## The number and name of forum F, or "" if there is no other
26510 DEF FNFORUM$(F)
26520  IF FCNT < 2 THEN = ""
26530 = STR$(F) + " " + FT$(F)

26600 REM ## A message's number for the log
26610 DEF FNNUMBER$(M)
26620  IF FCNT < 2 THEN = STR$(M)
26630 = STR$(FM) + "/" + STR$(M)

26700 REM ## The first forum that has a name
26710 DEF FNFIRST
26720  LOCAL F
26730  DO WHILE F < FMAX
26740   F += 1
26750   IF FT$(F) <> "" THEN = F
26760  LOOP
26770 = 1

26800 REM ## A caller whose forum the sysop has hidden goes on in the first one
26810 DEF PROCHIDDEN(N)
26820  IF FT$(CF(N)) <> "" THEN ENDPROC
26830  CF(N) = FNFIRST: LR(N) = 0
26840  PROCSEND(N, "The sysop has hidden this forum. You are in " + FT$(CF(N)) + " now." + NL$)
26850 ENDPROC

26900 REM ## F, with the number A$ of a forum to go to
26910 DEF PROCFORUM(N, A$)
26920  LOCAL F
26930  IF A$ = "" THEN PROCFORUMLIST(N): ENDPROC
26940  F = FNWHOLE(A$)
26950  IF F < 0 THEN PROCSEND(N, "F needs the number of a forum, as in F 1." + NL$): ENDPROC
26960  IF F > 0 AND F <= FMAX THEN A$ = FT$(F) ELSE A$ = ""
26970  IF A$ = "" THEN PROCSEND(N, "There is no forum " + STR$(F) + "." + NL$): ENDPROC
26980  CF(N) = F: FM = F: LR(N) = 0
26990  PROCREADY
27000  IF FAIL THEN PROCNOCARD(N) ELSE IF CM(N) = 0 THEN PROCSEND(N, A$ + ": " + FNCOUNT$(UR(N)) + NL$)
27010 ENDPROC

27100 REM ##
27110 DEF PROCFORUMLIST(N)
27120  LOCAL F, S$
27125  IF CM(N) THEN PROCFORUMRECS(N): ENDPROC
27130  PROCSEND(N, "  No  Forum                           Messages   New" + NL$)
27140  FOR F = 1 TO FMAX
27150   IF WOK(F) THEN S$ = STR$(MCNT(F), 8) ELSE S$ = "       ?"
27160   IF WOK(F) THEN S$ += RIGHT$("     " + FNNEW$(FNNEW(UR(N), F)), 6) ELSE S$ += "     ?"
27170   IF FT$(F) <> "" THEN PROCSEND(N, STR$(F, 4) + "  " + FNPAD$(FT$(F), 32) + S$ + NL$)
27180  NEXT F
27190 ENDPROC

27200 REM ## A post. The card is tried first, before the caller writes the text.
27210 DEF PROCCOMPOSE(N)
27220  IF FNMANYPOSTS(N) THEN ENDPROC
27230  PROCREADY
27240  IF FAIL THEN PROCNOCARD(N): ENDPROC
27250  IF MTOP(FM) >= NMAX THEN PROCSEND(N, LEFT$("Forum ", 6 * CM(N)) + FT$(FM) + " is full." + NL$): ENDPROC
27260  ST(N) = 3
27270 ENDPROC

27300 REM ## A reply to message A$, or with "" to the one read last. Its subject is
27310 REM the old one behind Re:, which is not put there twice.
27320 DEF PROCANSWER(N, A$)
27330  LOCAL M
27340  IF FNMANYPOSTS(N) THEN ENDPROC
27350  IF A$ = "" THEN M = LR(N) ELSE M = FNWHOLE(A$)
27360  IF A$ = "" AND M = 0 THEN PROCSEND(N, "No message was read yet. A n answers message n." + NL$): ENDPROC
27370  IF M < 0 THEN PROCSEND(N, "A needs the number of a message, as in A 17." + NL$): ENDPROC
27380  PROCHEAD(M)
27390  IF FAIL THEN PROCNOCARD(N): ENDPROC
27400  IF HNO > 0 THEN IF HD THEN HNO = 0
27410  IF HNO = 0 THEN PROCSEND(N, "There is no message " + STR$(M) + "." + NL$): ENDPROC
27420  IF MTOP(FM) >= NMAX THEN PROCSEND(N, LEFT$("Forum ", 6 * CM(N)) + FT$(FM) + " is full." + NL$): ENDPROC
27430  IF UPPER$(LEFT$(HS$, 4)) <> "RE: " THEN HS$ = "Re: " + HS$
27440  HS$ = LEFT$(HS$, 78)
27450  PROCSEND(N, "Answer to message " + STR$(M) + ": " + HS$ + NL$)
27460  PROCSUBJECT(N, HS$): RE(N) = M
27470 ENDPROC

27500 REM ## Whether the user of N has posted UPOST messages in the hour from UW,
27510 REM and is told so
27520 DEF FNMANYPOSTS(N)
27530  IF TI - UW(UR(N)) >= 3600000000 THEN UQ(UR(N)) = 0
27540  IF UQ(UR(N)) < UPOST THEN = 0
27550  PROCSEND(N, "You may post " + STR$(UPOST) + " messages in an hour. Please try again later." + NL$)
27560 = 1

27600 REM ##
27610 DEF PROCSUBJECT(N, A$)
27620  IF A$ = "" OR UPPER$(A$) = "/A" THEN PROCDROP(N): ENDPROC
27630  SU$(N) = A$: BN(N) = 0: ST(N) = 4: RE(N) = 0
27640  IF CM(N) = 0 THEN PROCSEND(N, "Up to " + STR$(BMAX) + " lines. A line with only . ends the message, /A drops it." + NL$)
27650 ENDPROC

27700 REM ##
27710 DEF PROCDROP(N)
27720  ST(N) = 2
27730  PROCSEND(N, "The message is dropped." + NL$)
27740 ENDPROC

27800 REM ## The last line that has room ends the message too. After a failure of
27810 REM the card the text is kept.
27820 DEF PROCBODY(N, A$)
27830  LOCAL C$, S
27840  C$ = UPPER$(TRIM$(A$))
27841  IF CM(N) THEN
27842   IF LEFT$(A$, 1) = " " THEN A$ = MID$(A$, 2): C$ = "": HUSH = 1
27844   IF HUSH = 0 AND C$ <> "." AND C$ <> "/A" THEN PROCSEND(N, "A line of a body starts with a blank." + NL$): ENDPROC
27846  ENDIF
27850  IF C$ = "/A" THEN PROCDROP(N): ENDPROC
27860  IF C$ <> "." THEN
27870   IF BN(N) >= BMAX THEN ENDPROC
27880   BN(N) += 1: BD$(N, BN(N)) = A$
27890   IF BN(N) < BMAX OR CM(N) THEN ENDPROC
27900  ENDIF
27910  REM A post of one's own counts as seen when nothing was new before it
27920  S = FNNEXT(UR(N), FM)
27930  PROCPOST(N, NA$(N), SU$(N))
27940  IF FAIL THEN PROCSEND(N, "The message cannot be saved now. A . tries again, /A drops it." + NL$): ENDPROC
27950  ST(N) = 2
27960  A$ = "posted message " + FNNUMBER$(HNO)
27970  IF RE(N) > 0 THEN A$ += ", a reply to " + STR$(RE(N))
27980  PROCLOG(N, A$)
27990  IF S = 0 THEN PROCMARK(N, FM, HNO)
28000  S = UR(N): IF UQ(S) = 0 OR TI - UW(S) >= 3600000000 THEN UW(S) = TI: UQ(S) = 0
28010  UQ(S) += 1
28020  PROCSEND(N, "Message " + STR$(HNO) + " is posted." + NL$)
28030 ENDPROC

28100 REM ## The client mode, which the line @CLIENT 1 at the name asks for. The
28110 REM answers are then records for a program, lines that start with @, and the
28120 REM last one of an answer is @P. Other lines are remarks for its user. No
28130 REM remark starts with a text of a user or of the sysop, which may have an @.
28140 DEF PROCMODE(N)
28150  CM(N) = 1: EC(N) = 0: EH(N) = 0
28160  PROCSEND(N, NL$ + "@HELLO|1|" + VER$ + "|" + STR$(LMAX) + "|" + STR$(BMAX) + "|" + STR$(LISTN) + NL$)
28170 ENDPROC

28200 REM ## In place of a prompt: the state, and the forum after the login
28210 DEF PROCSTATE(N)
28220  LOCAL A$, F
28230  IF ST(N) < 1 OR ST(N) > 8 THEN ENDPROC
28240  IF ST(N) = 2 THEN PROCHIDDEN(N)
28250  F = CF(N): A$ = "0|0|0|"
28260  IF UR(N) > 0 THEN A$ = STR$(F) + "|" + FNCOUNTS$(N, F) + "|" + FT$(F)
28270  PROCSEND(N, "@P|" + STR$(ST(N)) + "|" + A$ + NL$)
28280 ENDPROC

28300 REM ## The messages of forum F and the new ones, 100 for more than 99, or -1
28310 DEF FNCOUNTS$(N, F)
28320  IF WOK(F) = 0 THEN = "-1|-1"
28330 = STR$(MCNT(F)) + "|" + STR$(FNNEW(UR(N), F))

28400 REM ##
28410 DEF PROCFORUMRECS(N)
28420  LOCAL F
28430  FOR F = 1 TO FMAX
28440   IF FT$(F) <> "" THEN PROCSEND(N, "@F|" + STR$(F) + "|" + FNCOUNTS$(N, F) + "|" + FT$(F) + NL$)
28450  NEXT F
28460 ENDPROC

28500 REM ## Message M of a list, whose header was read, or none with an HNO of 0
28510 DEF PROCMESSAGE(N, M)
28520  IF HNO = 0 THEN ENDPROC
28530  PROCSEND(N, "@M|" + STR$(M) + "|" + LEFT$(HT$, 16) + "|" + HA$ + "|" + STR$(ABS(M > FNMARK(UR(N), FM))) + "|" + HS$ + NL$)
28540 ENDPROC

28600 REM ## Message M, which was read, with the message that it answers, or 0, and
28610 REM the author of that one, or none if it is deleted
28620 DEF PROCWHOLE(N, M)
28630  LOCAL A$, B$, K
28640  A$ = "@R|" + STR$(M) + "|" + LEFT$(HT$, 16) + "|" + HA$ + "|" + STR$(HR) + "|"
28650  B$ = "|" + HS$
28660  IF HR > 0 THEN PROCHEAD(HR): IF HNO > 0 AND HD = 0 THEN A$ += HA$
28670  FAIL = 0
28680  PROCSEND(N, A$ + B$ + NL$)
28690  DO WHILE K < BN(N)
28700   K += 1: PROCSEND(N, "@T| " + BD$(N, K) + NL$)
28710  LOOP
28720 ENDPROC

28800 REM ##
28810 DEF PROCCALLER(N, I): PROCSEND(N, "@W|" + NA$(I) + "|" + SI$(I) + "|" + FNIDLE$(I) + "|" + FNSTATE$(I) + NL$): ENDPROC

29000 REM ### The terminal: the input of a new caller
29010 DEF PROCFRESH(N)
29020  IB$(N) = "": LN$(N) = "": CR(N) = 0: TN(N) = 0: UL(N) = 0: EC(N) = 0: EH(N) = 0: CM(N) = 0
29030 ENDPROC

29100 REM ## Takes bytes up to the end of a line. GOT: there were some.
29110 REM WHOLE: 1 when LN$(N) is a whole line, which the caller of this empties.
29120 DEF PROCREAD(N)
29130  LOCAL A$, I
29140  WHOLE = 0
29150  IF IB$(N) = "" THEN IB$(N) = TCP$(N)
29160  A$ = IB$(N): GOT = LEN(A$) > 0
29170  DO WHILE I < LEN(A$) AND WHOLE = 0
29180   I += 1
29190   PROCTELNET(N, ASC(MID$(A$, I, 1)))
29200  LOOP
29205  IF WHOLE AND EC(N) THEN PROCRAW(N, NL$)
29210  IB$(N) = MID$(A$, I + 1)
29220 ENDPROC

29300 REM ## The telnet filter. TN: 0 text, 1 after IAC (255), 2 before the option
29310 REM of WILL, WONT, or DONT, 3 in a subnegotiation, 4 after IAC in it,
29320 REM 5 before the option of DO, 6 before the option of DONT
29325 REM SSH has none of it.
29330 DEF PROCTELNET(N, C)
29340  ON TN(N) GOTO 29370, 29420, 29440, 29460, 29490, 29530
29350  IF C = 255 AND LI(N) = 0 THEN TN(N) = 1 ELSE PROCDECODE(N, C)
29360 ENDPROC
29370 TN(N) = 0
29380 IF C = 250 THEN TN(N) = 3
29390 IF C > 250 AND C < 255 THEN TN(N) = 2
29400 IF C = 253 THEN TN(N) = 5
29405 IF C = 254 THEN TN(N) = 6
29410 ENDPROC
29420 TN(N) = 0
29430 ENDPROC
29440 IF C = 255 THEN TN(N) = 4
29450 ENDPROC
29460 IF C = 240 THEN TN(N) = 0 ELSE TN(N) = 3
29470 ENDPROC
29480 REM After a Ctrl-C, telnet shows nothing until DO TIMING-MARK has its WONT
29490 TN(N) = 0
29500 IF C = 6 THEN PROCRAW(N, CHR$(255) + CHR$(252) + CHR$(6))
29505 IF C = 1 AND CM(N) = 0 THEN EC(N) = 1
29510 ENDPROC
29520 REM DONT ECHO: telnet shows what is typed itself
29530 TN(N) = 0
29540 IF C = 1 THEN EC(N) = 0: EH(N) = 0
29550 ENDPROC

29600 REM ## UTF-8 to ISO 8859-1. A character that has no code there is one ?, and
29610 REM a byte that is no UTF-8 is dropped.
29620 DEF PROCDECODE(N, C)
29630  IF C < 128 THEN UL(N) = 0: PROCEDIT(N, C): ENDPROC
29640  IF C < 192 THEN
29650   IF UL(N) = 0 THEN ENDPROC
29660   UL(N) -= 1
29670   IF UL(N) > 0 THEN ENDPROC
29680   IF UB(N) < 0 THEN PROCEDIT(N, 63) ELSE PROCEDIT(N, C + UB(N))
29690  ENDPROC
29700 ENDIF
29710 UL(N) = 0: UB(N) = -1
29720 IF C = 194 THEN UL(N) = 1: UB(N) = 0
29730 IF C = 195 THEN UL(N) = 1: UB(N) = 64
29740 IF C >= 196 AND C < 224 THEN UL(N) = 1
29750 IF C >= 224 AND C < 240 THEN UL(N) = 2
29760 IF C >= 240 AND C < 245 THEN UL(N) = 3
29770 ENDPROC

29800 REM ## The line editor. A line ends in CR, LF, CR LF, or CR NUL.
29810 DEF PROCEDIT(N, C)
29820  LOCAL P
29830  P = CR(N): CR(N) = 0
29840  IF C = 13 THEN CR(N) = 1: WHOLE = 1: ENDPROC
29850  IF C = 10 THEN WHOLE = 1 - P: ENDPROC
29860  IF C = 8 OR C = 127 THEN
29870   IF LN$(N) = "" THEN ENDPROC
29872   LN$(N) = LEFT$(LN$(N), LEN(LN$(N)) - 1)
29874   IF EC(N) AND EH(N) = 0 THEN PROCRAW(N, CHR$(8) + " " + CHR$(8))
29880  ENDPROC
29890 ENDIF
29900 REM The controls, also 128 to 159, could be escape sequences
29910 IF C < 32 OR C > 127 AND C < 160 THEN ENDPROC
29920 IF LEN(LN$(N)) >= LMAX + CM(N) THEN ENDPROC
29925 LN$(N) += CHR$(C)
29927 IF EC(N) AND EH(N) = 0 THEN PROCSEND(N, CHR$(C))
29930 ENDPROC

30000 REM ## Adds the bytes of B$ to the queue, joined to its last string if they fit
30010 DEF PROCRAW(N, B$)
30020  IF OT(N) > OH(N) THEN
30030   IF LEN(OQ$(N, OT(N))) + LEN(B$) < 256 THEN OQ$(N, OT(N)) += B$: ENDPROC
30040  ENDIF
30050  OT(N) += 1: OQ$(N, OT(N)) = B$
30060 ENDPROC

30100 REM ## Sends what the channel takes now. The queue is empty when OT is 0.
30110 DEF PROCFLUSH(N)
30120  LOCAL A$, K
30130  DO WHILE OH(N) < OT(N)
30140   A$ = OQ$(N, OH(N) + 1)
30150   TCP SEND#N, A$, K
30155   IF K > 0 THEN OW(N) = TI
30160   IF K < LEN(A$) THEN OQ$(N, OH(N) + 1) = MID$(A$, K + 1): ENDPROC
30170   OQ$(N, OH(N) + 1) = "": OH(N) += 1
30180  LOOP
30190  OH(N) = 0: OT(N) = 0: OW(N) = TI
30200 ENDPROC

30300 REM ## Sends A$ in UTF-8, in parts that fit in a string with 2 bytes a letter
30310 DEF PROCSEND(N, A$)
30320  LOCAL B$, C, I, P
30330  IF A$ = "" THEN ENDPROC
30340  IF LEN(A$) > 127 THEN PROCSEND(N, LEFT$(A$, 127)): PROCSEND(N, MID$(A$, 128)): ENDPROC
30350  P = 1
30360  FOR I = 1 TO LEN(A$)
30370   C = ASC(MID$(A$, I, 1))
30380   IF C >= 160 THEN B$ += MID$(A$, P, I - P) + CHR$(192 + C DIV 64) + CHR$(128 + C MOD 64): P = I + 1
30390  NEXT I
30400  PROCRAW(N, B$ + MID$(A$, P))
30410 ENDPROC

31000 REM ### The store, of forum FM. FAIL is 1 after a procedure that the card did
31010 REM not let end. PROCSCAN reads the headers of its file into MP%. MTOP: the
31020 REM highest number, MDEL: the deleted ones, MCNT: the others, WOK: 1 when
31030 REM all were read, TORN: 1 when the file does not end in a LF
31040 DEF PROCSCAN
31050  LOCAL C, F$, H$, J, K, P, Q, S, D
31060  WOK(FM) = 0: MTOP(FM) = 0: MCNT(FM) = 0: MDEL(FM) = 0: TORN(FM) = 0: FAIL = 0: RM = 1
31070  FOR K = 1 TO NMAX: MP%(FM, K) = 0: NEXT K
31080  F$ = DIR$("", FNWALL$)
31090  DCLOSE
31100  IF FAIL THEN ENDPROC
31110  IF F$ = "" THEN WOK(FM) = 1: ENDPROC
31120  DOPEN#1, FNWALL$
31130  IF FAIL THEN ENDPROC
31140  S = LOF(1)
31150  REM Q: the last header, J: 1 when its bytes led to P
31160  DO WHILE P < S AND FAIL = 0
31170   SEEK#1, P
31180   LINE INPUT#1, H$
31190   PROCHEADER(H$)
31200   IF HNO > 0 THEN
31210    IF MP%(FM, HNO) > 0 THEN MCNT(FM) -= 1
31220    IF MP%(FM, HNO) < 0 THEN MDEL(FM) -= 1
31230    IF HD THEN MDEL(FM) += 1: MP%(FM, HNO) = -P - 1 ELSE MCNT(FM) += 1: MP%(FM, HNO) = P + 1
31240    IF HNO > MTOP(FM) THEN MTOP(FM) = HNO
31250    Q = P: P += LEN(H$) + 1 + HB: J = 1
31260   ELSE
31270    IF J = 0 THEN Q = P
31280    P = S + 1
31290   ENDIF
31300   IF P > S THEN
31310    IF D = 0 THEN PROCNOTE(FNWALL$ + " is damaged after message " + STR$(MTOP(FM)))
31320    D = 1: J = 0
31330    PROCFIND(Q + 1)
31340   ENDIF
31350  LOOP
31360  IF FAIL = 0 AND S > 0 THEN SEEK#1, S - 1: TORN(FM) = BGET(1) <> 10
31370  DCLOSE#1
31380  IF FAIL = 0 THEN WOK(FM) = 1
31390 ENDPROC

31400 REM ## Sets P to the next @ that starts a line, from byte F on, or to S. It
31410 REM goes by bytes, as lines do not tell whether they ended in CR LF.
31420 DEF PROCFIND(F)
31430  P = F: C = 0
31440  SEEK#1, P
31450  DO WHILE P < S AND FAIL = 0
31460   K = C: C = BGET(1)
31470   IF C = 64 AND K = 10 THEN ENDPROC
31480   P += 1
31490  LOOP
31500 ENDPROC

31600 REM ## Takes a header apart: HNO, its number, or 0 when it is none, HT$, the
31610 REM time, HA$, the author, HL and HB, the body's lines and bytes, and HS$
31620 REM HD: 1 for the record of a deleted message, which has no subject. HR: the
31630 REM message that a reply, of the version 2, answers, or 0.
31640 DEF PROCHEADER(H$)
31650  LOCAL I
31660  HNO = 0: HR = 0
31670  IF FNFIELDS(H$, 2) = 0 THEN ENDPROC
31680  IF HV = 2 THEN HR = FNWHOLE(HF$(6)): IF HR < 1 OR HR > NMAX THEN ENDPROC
31690  HT$ = HF$(2): HA$ = HF$(3): HS$ = HF$(0)
31700  HL = FNWHOLE(HF$(4)): HB = FNWHOLE(HF$(5)): I = FNWHOLE(HF$(1))
31710  IF HL = 0 AND HS$ = "" THEN HD = 1 ELSE HD = 0
31720  IF HL >= 0 AND HB >= 0 AND I <= NMAX AND I > 0 THEN HNO = I
31730 ENDPROC

31800 REM ## Whether A$ is a record of a version HV up to V, with its fields in HF$(1)
31810 REM to HF$(5), and one more for each version after 1, and the rest in HF$(0)
31820 DEF FNFIELDS(A$, V)
31830  LOCAL E, I, P
31840  IF LEFT$(A$, 1) <> "@" OR MID$(A$, 3, 1) <> "|" THEN = 0
31850  HV = INSTR("12", MID$(A$, 2, 1))
31860  IF HV = 0 OR HV > V THEN = 0
31870  P = 4
31880  FOR I = 1 TO 4 + HV
31890   E = INSTR(A$, "|", P)
31900   IF E = 0 THEN = 0
31910   HF$(I) = MID$(A$, P, E - P): P = E + 1
31920  NEXT I
31930  HF$(0) = MID$(A$, P)
31940 = 1

32000 REM ## The whole number that A$ is, or -1
32010 DEF FNWHOLE(A$)
32020  LOCAL I
32030  IF A$ = "" OR LEN(A$) > 9 THEN = -1
32040  FOR I = 1 TO LEN(A$)
32050   IF INSTR("0123456789", MID$(A$, I, 1)) = 0 THEN = -1
32060  NEXT I
32070 = VAL(A$)

32100 REM ## The header of message M, also when it is deleted. HNO is 0 when there
32110 REM is none, or with FAIL.
32120 DEF PROCHEAD(M)
32130  PROCOPENAT(M)
32140  DCLOSE#1
32150 ENDPROC

32200 REM ## The header, and the body into BD$(N, 1) to BD$(N, BN(N)). A deleted
32210 REM message is none.
32220 DEF PROCFETCH(N, M)
32230  LOCAL A$
32240  BN(N) = 0
32250  PROCOPENAT(M)
32260  IF HNO > 0 THEN IF HD THEN HNO = 0
32270  IF HNO = 0 THEN DCLOSE#1: ENDPROC
32280  DO WHILE BN(N) < HL AND BN(N) < BMAX AND FAIL = 0
32290   IF EOF(1) THEN EXIT
32300   LINE INPUT#1, A$
32310   IF LEFT$(A$, 1) <> " " THEN EXIT
32320   BN(N) += 1: BD$(N, BN(N)) = MID$(A$, 2)
32330  LOOP
32340  DCLOSE#1
32350  IF FAIL THEN WOK(FM) = 0
32360 ENDPROC

32400 REM ## Leaves the file open after the header of message M
32410 DEF PROCOPENAT(M)
32420  LOCAL H$
32430  HNO = 0
32440  PROCREADY
32450  IF M < 1 OR M > MTOP(FM) THEN ENDPROC
32460  IF MP%(FM, M) = 0 THEN ENDPROC
32470  DOPEN#1, FNWALL$
32480  IF FAIL THEN WOK(FM) = 0: ENDPROC
32490  SEEK#1, ABS(MP%(FM, M)) - 1
32500  LINE INPUT#1, H$
32510  PROCHEADER(H$)
32520  REM Another message there: the file is not the one that was read
32530  IF HNO <> M THEN FAIL = 1
32540  IF FAIL THEN HNO = 0: WOK(FM) = 0
32550 ENDPROC

32600 REM ## Reads the wall again after a failure, or with another card
32610 DEF PROCREADY
32620  FAIL = 0
32630  IF WOK(FM) = 0 THEN PROCSCAN
32640 ENDPROC

32700 REM ## Appends a message with the body of BD$(N, 1) to BD$(N, BN(N)). A$, the
32710 REM author, has no |. HNO is its number, or 0 with FAIL. A reply to RE(N) has
32720 REM the header of the version 2, with that number behind the bytes.
32730 DEF PROCPOST(N, A$, S$)
32740  LOCAL B, K, V$
32750  V$ = "@1|": IF RE(N) > 0 THEN V$ = "@2|": S$ = STR$(RE(N)) + "|" + S$
32760  HNO = 0
32770  PROCREADY
32780  IF FAIL THEN ENDPROC
32790  IF MTOP(FM) >= NMAX THEN FAIL = 1: PROCNOTE(FNWALL$ + " is full"): ENDPROC
32800  DO WHILE K < BN(N)
32810   K += 1: B += LEN(BD$(N, K)) + 2
32820  LOOP
32830  PROCRECORD(N, V$ + STR$(MTOP(FM) + 1) + "|" + TIME$ + "|" + A$ + "|" + STR$(BN(N)) + "|" + STR$(B) + "|" + S$, BN(N))
32840  IF FAIL THEN ENDPROC
32850  MTOP(FM) += 1: MCNT(FM) += 1: MP%(FM, MTOP(FM)) = HP + 1: HNO = MTOP(FM)
32860 ENDPROC

32900 REM ## Appends the header H$ and L lines of row N at the offset HP
32910 DEF PROCRECORD(N, H$, L)
32920  LOCAL K
32930  RM = 1
32940  APPEND#1, FNWALL$
32950  IF FAIL THEN WOK(FM) = 0: ENDPROC
32960  IF TORN(FM) THEN PRINT#1
32970  TORN(FM) = 0: HP = LOF(1)
32980  PRINT#1, H$
32990  DO WHILE K < L AND FAIL = 0
33000   K += 1
33010   PRINT#1, " "; BD$(N, K)
33020  LOOP
33030  DCLOSE#1
33040  REM A part of it may be in the file, so the next use reads the file again
33050  IF FAIL THEN WOK(FM) = 0
33060 ENDPROC

33100 REM ## Deletes message M, by a record that has its date and author, and no
33110 REM text. HNO is 0 when there is none, or with FAIL.
33120 DEF PROCDELETE(M)
33130  PROCHEAD(M)
33140  IF HNO > 0 THEN IF HD THEN HNO = 0
33150  IF HNO = 0 THEN ENDPROC
33160  PROCRECORD(0, "@1|" + STR$(M) + "|" + HT$ + "|" + HA$ + "|0|0|", 0)
33170  IF FAIL THEN HNO = 0: ENDPROC
33180  MCNT(FM) -= 1: MDEL(FM) += 1: MP%(FM, M) = -HP - 1
33190 ENDPROC

33200 REM ## Reads the forums' list, NUMBER|NAME, whose last line of a number counts,
33210 REM and then all their messages. Without the list there is only the wall.
33220 REM FOK: 1 when it was read, FTORN: 1 when it does not end in a LF.
33230 DEF PROCFORUMS
33240  LOCAL A$, D, F$, I, K, S
33250  FAIL = 0: FOK = 0: FTORN = 0: FT$(1) = "The wall"
33260  F$ = DIR$("", FORUM$)
33270  DCLOSE
33280  IF FAIL = 0 AND F$ <> "" THEN DOPEN#1, FORUM$
33290  DO WHILE FAIL = 0 AND F$ <> ""
33300   IF EOF(1) THEN EXIT
33310   K += 1: I = 1
33320   LINE INPUT#1, A$
33330   IF FAIL = 0 THEN I = FNFORUM(A$)
33340   IF I = 0 AND D = 0 THEN D = 1: PROCNOTE(FORUM$ + " is damaged in line " + STR$(K))
33350  LOOP
33360  IF FAIL = 0 AND F$ <> "" THEN S = LOF(1)
33370  IF FAIL = 0 AND S > 0 THEN SEEK#1, S - 1: FTORN = BGET(1) <> 10
33380  DCLOSE
33390  IF FAIL THEN PROCNOTE(FORUM$ + " cannot be read") ELSE FOK = 1
33400  K = 0
33410  FOR I = 1 TO FMAX
33420   IF FAIL THEN FT$(I) = ""
33430   IF FT$(I) <> "" THEN K += 1
33440  NEXT I
33450  IF K = 0 THEN FT$(1) = "The wall": K = 1
33460  FOR FM = FMAX TO 1 STEP -1
33470   IF FT$(FM) <> "" THEN PROCSCAN
33480  NEXT FM
33490  FCNT = K: FM = FNFIRST: SF = FM
33500 ENDPROC

33600 REM ## Reads the list again if that failed. Until then it is not written.
33610 DEF PROCFREADY
33620  IF FOK = 0 THEN PROCFORUMS
33630  IF FOK THEN FAIL = 0 ELSE FAIL = 1
33640 ENDPROC

33700 REM ## Names forum F, or hides it for "", with a new line of the list. A forum
33710 REM that comes back has its file read.
33720 DEF PROCPUTFORUM(F, A$)
33730  PROCFREADY
33740  IF FAIL = 0 THEN APPEND#1, FORUM$
33750  IF FAIL THEN ENDPROC
33760  IF FTORN THEN PRINT#1
33770  FTORN = 0
33780  PRINT#1, STR$(F); "|"; A$
33790  DCLOSE#1
33800  IF FAIL THEN FTORN = 1: ENDPROC
33810  IF A$ = "" THEN FT$(F) = "": FCNT -= 1: ENDPROC
33820  IF FT$(F) = "" THEN FCNT += 1: FM = F: PROCSCAN: FM = SF: FAIL = 0
33830  FT$(F) = A$
33840 ENDPROC

33900 REM ## Takes a line of the list, and is 0 for a damaged one
33910 DEF FNFORUM(A$)
33920  LOCAL F, I
33930  IF TRIM$(A$) = "" THEN = 1
33940  F = FNWHOLE(LEFT$(A$, 1)): A$ = TRIM$(MID$(A$, 2))
33950  IF F < 1 OR F > FMAX OR LEFT$(A$, 1) <> "|" THEN = 0
33960  A$ = TRIM$(MID$(A$, 2))
33970  IF LEN(A$) > 30 THEN = 0
33980  DO WHILE I < LEN(A$)
33990   I += 1
34000   IF (ASC(MID$(A$, I, 1)) AND 127) < 32 THEN = 0
34010  LOOP
34020  FT$(F) = A$
34030 = 1

34100 REM ## The file of forum FM
34110 DEF FNWALL$
34120  IF FM = 1 THEN = WALL$
34130 = FPRE$ + "0" + STR$(FM) + ".MSG"

35000 REM ### The log: the time, the channel, the caller. N is 0 for the sysop.
35010 DEF PROCLOG(N, A$)
35020  IF N = 0 THEN PROCADD("-  " + FNPAD$("sysop", 15) + "  " + A$) ELSE PROCADD(STR$(N) + "  " + FNPAD$(AD$(N), 15) + "  " + A$)
35030  IF SCRN = 0 AND N > 0 THEN PRINT MID$(LG$(LT MOD LGN), 12)
35040 ENDPROC

35100 REM ## A remark of the server's own
35110 DEF PROCNOTE(A$)
35120  PROCADD("-  " + FNPAD$("board", 15) + "  " + A$)
35130  IF SCRN = 0 THEN PRINT A$
35140 ENDPROC

35200 REM ##
35210 DEF PROCADD(A$)
35220  LT += 1: LG$(LT MOD LGN) = FNPAD$(TIME$, 19) + "  " + A$: RL = 1
35230 ENDPROC

35300 REM ##
35310 DEF PROCSTARTLOG: PROCADD("-  " + FNPAD$("board", 15) + "  started, " + VER$): ENDPROC

35400 REM ## A$ in K characters
35410 DEF FNPAD$(A$, K) = LEFT$(A$ + STRING$(K, " "), K)

35500 REM ## Writes the new lines to the log file, W microseconds after the last
35510 REM write or later. After a failure the next try is a minute later, and
35520 REM QUIET keeps the errors out of the log.
35530 DEF PROCSAVELOG(W)
35540  LOCAL K
35550  IF LW = LT OR LOGF$ = "" OR TI - TW < W THEN ENDPROC
35560  TW = TI: QUIET = 1: FAIL = 0: K = LW
35570  APPEND#1, LOGF$
35580  IF FAIL = 0 THEN
35590   IF LT - K > LGN THEN PRINT#1, "("; LT - K - LGN; " lines are lost)": K = LT - LGN
35600   DO WHILE K < LT AND FAIL = 0
35610    K += 1: PRINT#1, LG$(K MOD LGN)
35620   LOOP
35630   DCLOSE#1
35640  ENDIF
35650  QUIET = 0
35660  IF FAIL = 0 THEN LW = LT: LERR = 0: WT = 1000000: ENDPROC
35670  WT = 60000000
35680  IF LERR = 0 THEN LERR = 1: PROCNOTE(LOGF$ + " cannot be written")
35690 ENDPROC

35700 REM ## The board's IP address
35710 DEF FNIP$
35720  LOCAL A
35730  A = PEEK(0xFFFFFFB0)
35740 = STR$((A >> 24) AND 255) + "." + STR$((A >> 16) AND 255) + "." + STR$((A >> 8) AND 255) + "." + STR$(A AND 255)

36000 REM ### The users' store. UCNT: the users, UOK: 1 when all were read, UTORN: 1
36010 REM when the file does not end in a LF. UNO is the user of the last record,
36020 REM 0 for a bad one, and -1 for one too many. FAIL is as in the store. A
36030 REM file that cannot be read is not an empty one, or anyone could register
36040 REM a name that is taken.
36050 DEF PROCUSERS
36060  LOCAL A$, D, F$, K, S
36070  UOK = 0: UTORN = 0: FAIL = 0
36080  F$ = DIR$("", USER$)
36090  DCLOSE
36100  IF FAIL = 0 AND F$ = "" AND UCNT = 0 THEN UOK = 1: ENDPROC
36110  IF FAIL = 0 THEN DOPEN#1, USER$
36120  IF FAIL THEN PROCNOTE("The users cannot be read"): ENDPROC
36130  UCNT = 0
36140  DO WHILE FAIL = 0
36150   IF EOF(1) THEN EXIT
36160   K += 1
36170   LINE INPUT#1, A$
36180   IF FAIL = 0 THEN PROCUSER(A$)
36190   IF UNO < 1 AND D = 0 THEN D = 1: PROCNOTE(USER$ + FNWRONG$(K))
36200  LOOP
36210  S = LOF(1)
36220  IF FAIL = 0 AND S > 0 THEN SEEK#1, S - 1: UTORN = BGET(1) <> 10
36230  DCLOSE#1
36240  IF FAIL THEN PROCNOTE("The users cannot be read") ELSE UOK = 1
36250 ENDPROC

36300 REM ##
36310 DEF FNWRONG$(K)
36320  IF UNO < 0 THEN = " has more than " + STR$(UMAX) + " users"
36330 = " is damaged in line " + STR$(K)

36400 REM ## Takes a record: a new user, or a change of one
36410 DEF PROCUSER(A$)
36420  LOCAL I
36430  UNO = 0
36440  IF FNFIELDS(A$, 1) = 0 THEN ENDPROC
36450  I = FNWHOLE(HF$(4))
36460  IF HF$(1) = "" OR I < 1 OR HF$(3) <> "U" AND HF$(3) <> "L" THEN ENDPROC
36470  IF FNHEX(HF$(5), 32) = 0 OR FNHEX(HF$(0), 64) = 0 THEN ENDPROC
36480  UNO = FNUSER(HF$(1))
36490  IF UNO = 0 AND UCNT >= UMAX THEN UNO = -1: ENDPROC
36500  IF UNO = 0 THEN UCNT += 1: UNO = UCNT
36510  UN$(UNO) = HF$(1): UD$(UNO) = HF$(2): UF$(UNO) = HF$(3)
36520  UI(UNO) = I
36530  FOR I = 0 TO 3: US%(UNO, I) = FNWORD(MID$(HF$(5), 8 * I + 1, 8)): NEXT I
36540  FOR I = 0 TO 7: UH%(UNO, I) = FNWORD(MID$(HF$(0), 8 * I + 1, 8)): NEXT I
36550 ENDPROC

36600 REM ## The salt and the hash of user K in hex, as their record has them
36610 DEF FNUSALT$(K)
36620  LOCAL A$, I
36630  FOR I = 0 TO 3: A$ += HEX$(US%(K, I)): NEXT I
36640 = A$
36650 DEF FNUHASH$(K)
36660  LOCAL A$, I
36670  FOR I = 0 TO 7: A$ += HEX$(UH%(K, I)): NEXT I
36680 = A$

36700 REM ## Whether A$ is K hex digits, in capitals
36710 DEF FNHEX(A$, K)
36720  LOCAL I
36730  IF LEN(A$) <> K THEN = 0
36740  FOR I = 1 TO K STEP 8
36750   IF HEX$(FNWORD(MID$(A$, I, 8))) <> MID$(A$, I, 8) THEN = 0
36760  NEXT I
36770 = 1

36800 REM ## The number of the user A$, or 0. A FOR would run once with no users.
36810 DEF FNUSER(A$)
36820  LOCAL I
36830  DO WHILE I < UCNT
36840   I += 1
36850   IF UN$(I) = A$ THEN = I
36860  LOOP
36870 = 0

36900 REM ## Reads the users again after a failure
36910 DEF PROCUREADY
36920  FAIL = 0
36930  IF UOK = 0 THEN PROCUSERS
36940 ENDPROC

37000 REM ## Writes a record, for a new user A$ or a change. UNO is the user, or 0
37010 REM with FAIL. I, S$, and H$ are the hash's iterations and salt, and the hash.
37020 DEF PROCPUTUSER(A$, D$, F$, I, S$, H$)
37030  PROCUREADY
37040  UNO = 0
37050  IF FAIL THEN ENDPROC
37060  IF FNUSER(A$) = 0 AND UCNT >= UMAX THEN FAIL = 1: PROCNOTE(USER$ + " is full"): ENDPROC
37070  APPEND#1, USER$
37080  IF FAIL THEN UOK = 0: ENDPROC
37090  IF UTORN THEN PRINT#1
37100  UTORN = 0: A$ = "@1|" + A$ + "|" + D$ + "|" + F$ + "|" + STR$(I) + "|" + S$ + "|" + H$
37110  PRINT#1, A$
37120  DCLOSE#1
37130  REM A part of it may be in the file, so the next use reads the file again
37140  IF FAIL THEN UOK = 0: ENDPROC
37150  PROCUSER(A$)
37160 ENDPROC

37200 REM ## 4 words of the board's random numbers, which are hard to guess
37210 DEF FNSALT$
37220  LOCAL A$, K
37230  FOR K = 1 TO 4: A$ += HEX$(PEEK(0xFFFFFF52)): NEXT K
37240 = A$

37300 REM ## 10 letters and digits, without those that look alike
37310 DEF FNPASSWORD$
37320  LOCAL A$, K
37330  FOR K = 1 TO 10: A$ += MID$("abcdefghjkmnpqrstuvwxyz23456789", (PEEK(0xFFFFFF52) AND 0x7FFFFFFF) MOD 31 + 1, 1): NEXT K
37340 = A$

37400 REM ## The mark of user K in forum F, the last message that counts as seen.
37410 REM Without one the latest LISTN messages are new, so a newcomer does not get
37420 REM thousands.
37430 DEF FNMARK(K, F)
37440  LOCAL C, M
37450  IF SN%(K, F) > 0 THEN = MIN(SN%(K, F) - 1, MTOP(F))
37460  M = MTOP(F)
37470  DO WHILE M > 0 AND C < LISTN
37480   IF MP%(F, M) > 0 THEN C += 1
37490   M -= 1
37500  LOOP
37510 = M

37600 REM ## The new messages of user K in forum F, up to 100
37610 DEF FNNEW(K, F)
37620  LOCAL C, M
37630  M = FNMARK(K, F)
37640  DO WHILE M < MTOP(F) AND C < 100
37650   M += 1
37660   IF MP%(F, M) > 0 THEN C += 1
37670  LOOP
37680 = C

37700 REM ##
37710 DEF FNNEW$(C)
37720  IF C > 99 THEN = "99+"
37730 = STR$(C)

37800 REM ## The first new message of user K in forum F, or 0
37810 DEF FNNEXT(K, F)
37820  LOCAL M
37830  M = FNMARK(K, F)
37840  DO WHILE M < MTOP(F)
37850   M += 1
37860   IF MP%(F, M) > 0 THEN = M
37870  LOOP
37880 = 0

37900 REM ## Moves the mark of the caller on channel N
37910 DEF PROCMARK(N, F, M)
37920  SN%(UR(N), F) = M + 1: SC(N) = 1
37930 ENDPROC

38000 REM ## Reads the marks: records @1|NAME|TIME|1:17,2:4, of which the last of a
38010 REM name counts. SOK: 1 when they were read, as else none are written, so
38020 REM that the old ones are not lost. STORN: 1 when the file does not end in a LF.
38030 DEF PROCSEENS
38040  LOCAL A$, D, F$, K, S
38050  SOK = 0: STORN = 0: FAIL = 0
38060  IF UOK = 0 THEN PROCNOTE(SEEN$ + " is not read without the users"): ENDPROC
38070  F$ = DIR$("", SEEN$)
38080  DCLOSE
38090  IF FAIL = 0 AND F$ = "" THEN SOK = 1: ENDPROC
38100  IF FAIL = 0 THEN DOPEN#1, SEEN$
38110  DO WHILE FAIL = 0
38120   IF EOF(1) THEN EXIT
38130   K += 1
38140   LINE INPUT#1, A$
38150   IF FAIL = 0 THEN IF FNSEEN(A$) = 0 AND D = 0 THEN D = 1: PROCNOTE(SEEN$ + " is damaged in line " + STR$(K))
38160  LOOP
38170  S = LOF(1)
38180  IF FAIL = 0 AND S > 0 THEN SEEK#1, S - 1: STORN = BGET(1) <> 10
38190  DCLOSE#1
38200  IF FAIL THEN PROCNOTE(SEEN$ + " cannot be read") ELSE SOK = 1
38210 ENDPROC

38300 REM ## Takes a record, and is 0 for a damaged one. A name that is no user is
38310 REM skipped, and so is a forum that is not there.
38320 DEF FNSEEN(A$)
38330  LOCAL I, J, K
38340  IF TRIM$(A$) = "" THEN = 1
38350  IF LEFT$(A$, 3) <> "@1|" THEN = 0
38360  I = INSTR(A$, "|", 4): IF I = 0 THEN = 0
38370  J = INSTR(A$, "|", I + 1): IF J = 0 THEN = 0
38380  K = FNUSER(MID$(A$, 4, I - 4)): A$ = MID$(A$, J + 1)
38390  IF FNMARKS(A$, 0) = 0 THEN = 0
38400  IF K = 0 THEN = 1
38410  FOR I = 1 TO FMAX: SN%(K, I) = 0: NEXT I
38420 = FNMARKS(A$, K)

38500 REM ## Whether A$ is marks F:M,F:M, which go to user K if that is not 0
38510 DEF FNMARKS(A$, K)
38520  LOCAL E, F, M, P, Q
38530  P = 1
38540  DO WHILE P <= LEN(A$)
38550   E = INSTR(A$, ",", P): IF E = 0 THEN E = LEN(A$) + 1
38560   Q = INSTR(A$, ":", P): IF Q = 0 OR Q > E THEN = 0
38570   F = FNWHOLE(MID$(A$, P, Q - P)): M = FNWHOLE(MID$(A$, Q + 1, E - Q - 1))
38580   IF F < 1 OR F > FMAX OR M < 0 OR M > NMAX THEN = 0
38590   IF K > 0 THEN SN%(K, F) = M + 1
38600   P = E + 1
38610  LOOP
38620 = 1

38700 REM ## The marks of the call on channel N, at its end, if it moved one. A
38710 REM failure is a line of the log, and stops no one.
38720 DEF PROCPUTSEEN(N)
38730  LOCAL A$, F
38740  IF SC(N) = 0 OR UR(N) = 0 THEN ENDPROC
38750  SC(N) = 0
38760  IF SOK = 0 THEN ENDPROC
38770  FOR F = 1 TO FMAX
38780   IF SN%(UR(N), F) > 0 THEN A$ += "," + STR$(F) + ":" + STR$(SN%(UR(N), F) - 1)
38790  NEXT F
38800  FAIL = 0
38810  APPEND#1, SEEN$
38820  IF FAIL = 0 AND STORN THEN PRINT#1
38830  IF FAIL = 0 THEN PRINT#1, "@1|"; UN$(UR(N)); "|"; TIME$; "|"; MID$(A$, 2): STORN = 0
38840  DCLOSE#1
38850  IF FAIL THEN STORN = 1: PROCNOTE(SEEN$ + " cannot be written")
38860 ENDPROC

39000 REM ### The error handler. It never touches the card, as an error in it
39010 REM stops the program. A failure of the card or the network has a DS$.
39012 REM A failure of SSH ends the call on channel VN, and is no error of the BBS
39014 IF ER = 113 THEN IF DS >= 82 AND DS <= 88 THEN FE$(VN) = DS$: RESUME NEXT
39020 FAIL = 1
39030 IF ER = 4 OR ER = 5 OR ER = 112 OR ER = 113 THEN E$ = DS$ ELSE E$ = ERR$(ER)
39040 IF QUIET = 0 THEN PROCNOTE(E$ + " in " + STR$(EL))
39050 REM RUN drops the caller, and reads the card again
39060 IF TI - ET > ETIME THEN ET = TI: EC = 0
39070 EC += 1
39080 IF EC > EMAX THEN PROCNOTE("Too many errors, the server starts again"): RUN
39090 RESUME NEXT

40000 REM ### The table of addresses, in memory only. AT$: an address, AL: when it
40010 REM last came, AW: when its minute began, AC: its connections in that
40020 REM minute, AR: 1 when the log has told of a refusal in it. A count is 0
40030 REM again when its window is over, so no timer runs through the table.
40040 REM FNMANY counts a connection of the address A$, whose row is then
40050 REM AROW, and is 1 when it has too many.
40060 DEF FNMANY(A$)
40070  AROW = FNAROW(A$): AL(AROW) = TI
40080  IF TI - AW(AROW) >= 60000000 THEN AW(AROW) = TI: AC(AROW) = 0: AR(AROW) = 0
40090  AC(AROW) += 1
40100  IF AC(AROW) > ACON THEN = 1
40110 = 0

40200 REM ## The row of the address A$: its own, or the oldest, which it takes
40210 DEF FNAROW(A$)
40220  LOCAL I, R
40230  R = 1
40240  FOR I = 2 TO TMAX
40250   IF AL(I) < AL(R) THEN R = I
40260  NEXT I
40270  FOR I = 1 TO TMAX
40280   IF AT$(I) = A$ THEN R = I
40290  NEXT I
40300  IF AT$(R) <> A$ THEN AT$(R) = A$: AW(R) = TI: AC(R) = 0: AR(R) = 0
40310 = R

40400 REM ## Whether the address in row AROW had more connections in its minute
40410 REM than ACON and the one that was told so
40420 DEF FNSILENT
40430  IF AC(AROW) > ACON + 1 THEN = 1
40440 = 0

40500 REM ## Whether the log is to tell of a refusal of the address in row AROW
40510 DEF FNTELL
40520  IF AR(AROW) THEN = 0
40530  AR(AROW) = 1
40540 = 1

40600 REM ## The wrong passwords of an address: AX in the hour from AP, and AQ is 1
40610 REM when the log has told that they are too many. FNBARRED is 1 then.
40620 DEF FNBARRED(A$)
40630  AROW = FNAROW(A$)
40640  IF TI - AP(AROW) >= 3600000000 THEN AX(AROW) = 0
40650  IF AX(AROW) >= AWRONG THEN = 1
40660 = 0

40700 REM ##
40710 DEF PROCADDWRONG(A$)
40720  AROW = FNAROW(A$)
40730  IF AX(AROW) = 0 OR TI - AP(AROW) >= 3600000000 THEN AP(AROW) = TI: AX(AROW) = 0: AQ(AROW) = 0
40740  AX(AROW) += 1
40750 ENDPROC

40800 REM ## Whether the log is to tell that the address in row AROW is barred
40810 DEF FNTELLWRONG
40820  IF AQ(AROW) THEN = 0
40830  AQ(AROW) = 1
40840 = 1

40900 REM ## The registrations of an address on the date in AG$, AE of them, and
40910 REM those of the board, RN on the date RG$
40920 DEF FNAREGS(A$)
40930  AROW = FNAROW(A$)
40940  IF AG$(AROW) <> LEFT$(TIME$, 10) THEN AG$(AROW) = LEFT$(TIME$, 10): AE(AROW) = 0
40950 = AE(AROW)

41000 REM ##
41010 DEF PROCADDREG(A$)
41020  LOCAL K
41030  K = FNAREGS(A$): AE(AROW) = K + 1
41040 ENDPROC

41100 REM ## Whether the board has had DREG registrations today
41110 DEF FNDAYFULL
41120  IF RG$ <> LEFT$(TIME$, 10) THEN RG$ = LEFT$(TIME$, 10): RN = 0
41130 = RN >= DREG

42000 REM ### The hash of a password: PBKDF2 with HMAC-SHA-256, of 32 bytes. Row N
42010 REM is a channel, or 0 for the sysop. PROCHASH starts it, with the password
42020 REM P$ of up to 64 characters, the salt S$ of 32 hex digits, and I
42030 REM iterations, and PROCSLICE goes on until KN(N) is 0. FNDIGEST$ is it.
42040 DEF PROCHASH(N, P$, S$, I)
42050  LOCAL J, K
42060  PROCPAD(P$, 0x36363636)
42070  FOR K = 0 TO 7: KI%(N, K) = SH%(K): NEXT K
42080  PROCPAD(P$, 0x5C5C5C5C)
42090  FOR K = 0 TO 7: KO%(N, K) = SH%(K): NEXT K
42100  REM The first iteration: the salt and the number 1, with the inner key
42110  FOR K = 0 TO 15: SW%(K) = 0: NEXT K
42120  FOR K = 0 TO 3: SW%(K) = FNWORD(MID$(S$, 8 * K + 1, 8)): NEXT K
42130  SW%(4) = 1: SW%(5) = 0x80000000: SW%(15) = 672
42140  FOR K = 0 TO 7: SH%(K) = KI%(N, K): NEXT K
42150  J = FNSHA(N, 0)
42160  REM and its digest, with the outer key
42170  FOR K = 0 TO 7: SW%(K) = SH%(K): SH%(K) = KO%(N, K): NEXT K
42180  PROCPADDING
42190  J = FNSHA(N, 0)
42200  FOR K = 0 TO 7: KU%(N, K) = SH%(K): KT%(N, K) = SH%(K): NEXT K
42210  KN(N) = I - 1
42220 ENDPROC

42300 REM ## Iterations for up to about 10 ms, and one at least
42310 DEF PROCSLICE(N)
42320  LOCAL J, T
42330  T = TI: PROCPADDING
42340  DO WHILE KN(N) > 0 AND TI - T < 8000
42350   J = FNSHA(N, 1): KN(N) -= 1
42360  LOOP
42370 ENDPROC

42400 REM ##
42410 DEF FNDIGEST$(N)
42420  LOCAL A$, K
42430  FOR K = 0 TO 7: A$ += HEX$(KT%(N, K)): NEXT K
42440 = A$

42500 REM ## The state after the password's block, each byte of it XOR X's
42510 DEF PROCPAD(P$, X)
42520  LOCAL J, K
42530  P$ += STRING$(64 - LEN(P$), CHR$(0))
42540  FOR K = 0 TO 15
42550   J = 4 * K + 1
42560   SW%(K) = X XOR (ASC(MID$(P$, J, 1)) << 24 OR ASC(MID$(P$, J + 1, 1)) << 16 OR ASC(MID$(P$, J + 2, 1)) << 8 OR ASC(MID$(P$, J + 3, 1)))
42570  NEXT K
42580  FOR K = 0 TO 7: SH%(K) = SI%(K): NEXT K
42590  J = FNSHA(0, 0)
42600 ENDPROC

42700 REM ## The rest of a block after a digest: the end, and the bits with the key's
42710 DEF PROCPADDING
42720  LOCAL K
42730  SW%(8) = 0x80000000: SW%(15) = 768
42740  FOR K = 9 TO 14: SW%(K) = 0: NEXT K
42750 ENDPROC

42800 REM ## The word of 8 hex digits
42810 DEF FNWORD(A$)
42820  LOCAL X
42830  X = VAL("0x" + A$)
42840  IF X >= 2 ^ 31 THEN X -= 2 ^ 32
42850 = X

42900 REM ## SHA-256's constants, and its function compiled. A NiceMon before V3.4
42910 REM has no COMPILE, which is a Syntax error, 11, there.
42920 DEF PROCSTARTHASH
42930  LOCAL A$, K
42940  RESTORE 43510
42950  FOR K = 0 TO 7: READ A$: SI%(K) = FNWORD(A$): NEXT K
42960  FOR K = 0 TO 63: READ A$: SK%(K) = FNWORD(A$): NEXT K
42970  QUIET = 1: FAIL = 0
42980  COMPILE FNSHA
42990  QUIET = 0
43000  IF FAIL AND ER = 11 THEN PRINT "The BBS needs NiceMon V3.4 or later": END
43010  IF FAIL THEN PROCNOTE("The hash is slow: " + ERR$(ER))
43020  FAIL = 0: EC = 0
43030 ENDPROC

43100 REM ## SHA-256 of the block SW%(0) to SW%(15), from the state SH% to the next.
43110 REM With XM% = 1 it is an iteration of row XN%: it takes KU% with the inner
43120 REM key, then that digest with the outer one, which is the new KU%, and
43130 REM adds it to KT%. It calls nothing and has no LOCAL, for COMPILE, and all
43140 REM its variables have %, so that its code computes with the processor.
43150 DEF FNSHA(XN%, XM%)
43160  XP% = XM%
43170  IF XM% = 1 THEN
43180   FOR XI% = 0 TO 7: SW%(XI%) = KU%(XN%, XI%): SH%(XI%) = KI%(XN%, XI%): NEXT XI%
43190  ENDIF
43200  DO
43210   FOR XI% = 16 TO 63
43220    XA% = SW%(XI% - 15): XE% = SW%(XI% - 2)
43230    XS% = ROR(XA%, 7) XOR ROR(XA%, 18) XOR XA% >> 3
43240    XT% = ROR(XE%, 17) XOR ROR(XE%, 19) XOR XE% >> 10
43250    SW%(XI%) = WADD(WADD(SW%(XI% - 16), XS%), WADD(SW%(XI% - 7), XT%))
43260   NEXT XI%
43270   XA% = SH%(0): XB% = SH%(1): XC% = SH%(2): XD% = SH%(3)
43280   XE% = SH%(4): XF% = SH%(5): XG% = SH%(6): XH% = SH%(7)
43290   FOR XI% = 0 TO 63
43300    XS% = ROR(XE%, 6) XOR ROR(XE%, 11) XOR ROR(XE%, 25)
43310    XT% = WADD(WADD(XH%, XS%), WADD(XG% XOR XE% AND (XF% XOR XG%), WADD(SK%(XI%), SW%(XI%))))
43320    XS% = ROR(XA%, 2) XOR ROR(XA%, 13) XOR ROR(XA%, 22)
43330    XS% = WADD(XS%, XA% AND XB% OR XC% AND (XA% OR XB%))
43340    XH% = XG%: XG% = XF%: XF% = XE%: XE% = WADD(XD%, XT%)
43350    XD% = XC%: XC% = XB%: XB% = XA%: XA% = WADD(XT%, XS%)
43360   NEXT XI%
43370   SH%(0) = WADD(SH%(0), XA%): SH%(1) = WADD(SH%(1), XB%)
43380   SH%(2) = WADD(SH%(2), XC%): SH%(3) = WADD(SH%(3), XD%)
43390   SH%(4) = WADD(SH%(4), XE%): SH%(5) = WADD(SH%(5), XF%)
43400   SH%(6) = WADD(SH%(6), XG%): SH%(7) = WADD(SH%(7), XH%)
43410   IF XP% = 0 THEN EXIT
43420   REM The inner digest: its block again with the outer key
43430   XP% = 0
43440   FOR XI% = 0 TO 7: SW%(XI%) = SH%(XI%): SH%(XI%) = KO%(XN%, XI%): NEXT XI%
43450  LOOP
43460  IF XM% = 1 THEN
43470   FOR XI% = 0 TO 7: KU%(XN%, XI%) = SH%(XI%): KT%(XN%, XI%) = KT%(XN%, XI%) XOR SH%(XI%): NEXT XI%
43480  ENDIF
43490 = 0
43500 REM The first state, and the constants of the 64 rounds
43510 DATA 6A09E667, BB67AE85, 3C6EF372, A54FF53A, 510E527F, 9B05688C, 1F83D9AB, 5BE0CD19
43520 DATA 428A2F98, 71374491, B5C0FBCF, E9B5DBA5, 3956C25B, 59F111F1, 923F82A4, AB1C5ED5
43530 DATA D807AA98, 12835B01, 243185BE, 550C7DC3, 72BE5D74, 80DEB1FE, 9BDC06A7, C19BF174
43540 DATA E49B69C1, EFBE4786, 0FC19DC6, 240CA1CC, 2DE92C6F, 4A7484AA, 5CB0A9DC, 76F988DA
43550 DATA 983E5152, A831C66D, B00327C8, BF597FC7, C6E00BF3, D5A79147, 06CA6351, 14292967
43560 DATA 27B70A85, 2E1B2138, 4D2C6DFC, 53380D13, 650A7354, 766A0ABB, 81C2C92E, 92722C85
43570 DATA A2BFE8A1, A81A664B, C24B8B70, C76C51A3, D192E819, D6990624, F40E3585, 106AA070
43580 DATA 19A4C116, 1E376C08, 2748774C, 34B0BCB5, 391C0CB3, 4ED8AA4A, 5B9CCA4F, 682E6FF3
43590 DATA 748F82EE, 78A5636F, 84C87814, 8CC70208, 90BEFFFA, A4506CEB, BEF9A3F7, C67178F2

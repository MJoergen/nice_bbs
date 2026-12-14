  10 REM nice_bbs, a bulletin board system for the NICE platform (PLAN.md).
  20 REM It needs NiceMon V3.3.1 or later. RUN "BBS/BBS" starts it, and Q on
  30 REM the keyboard stops it.
  40 REM The settings. A line typed after a LOAD changes one for the run.
 100 VER$ = "V0.4"
 110 PORT = 2323
 120 REM The microseconds that a closing channel gets before it is reset
 130 TCLOSE = 5000000
 140 REM The callers at once, 1 to 3, each on a channel of its own, by which
 145 REM the arrays of the sessions are indexed
 150 NCH = 3
 160 REM The characters of a line of input, whose rest is dropped
 170 LMAX = 78
 180 NL$ = CHR$(13) + CHR$(10)
 181 REM The sysop's screen: 1 shows it, and 0 prints the log instead
 182 SCRN = 1
 183 REM The messages that the screen has rows for
 184 MROWS = 6
 185 REM The wall's file, the highest number of a message in a forum, and the
 186 REM most lines of a body. The forums' list, the most of them, 8 at most, and
 187 REM what their files start with: forum 2 is in F02.MSG, and forum 1 is the
 188 REM wall. The users' file, the most users, and the log file, or "" for none.
 189 USER$ = "USERS.TXT": UMAX = 100
 190 WALL$ = "WALL.MSG": NMAX = 1000: BMAX = 20: FORUM$ = "FORUMS.TXT": FMAX = 8: FPRE$ = "F"
 191 LOGF$ = "BBS.LOG"
 192 REM The iterations of a password's hash, the microseconds after a wrong
 193 REM one, the characters of a name, and the messages that L lists
 194 ITER = 300: PWAIT = 3000000: AMAX = 16: LISTN = 20
 196 REM The minutes without input after which a caller is logged off
 198 IDLE = 5
 200 REM UP: 1 while the channel has a caller. AD$: the caller's address.
 210 REM TC: when the close began. TL: when the last input came.
 212 REM SI$: when the caller came, or gave a name. LA$: the last command.
 214 REM TE: when the session ended, whose queue is still sent.
 216 REM NF: the channel that tells a caller that the board is full
 218 NF = NCH + 1
 220 DIM UP(NCH), AD$(NF), TC(NF), TL(NCH)
 221 DIM SI$(NCH), LA$(NCH)
 222 DIM TE(NCH)
 230 REM The input. IB$: bytes not looked at yet. LN$: the line so far.
 240 REM CR: 1 after a CR. TN: the state of the telnet filter. UL, UB: the
 250 REM bytes of a letter in UTF-8 still to come, and what its last one adds.
 260 DIM IB$(NCH), LN$(NCH), CR(NCH), TN(NCH), UL(NCH), UB(NCH)
 261 REM The output: row N of OQ$ is the queue, sent up to OH, filled up to OT.
 262 REM It holds one visit's: a page, telnet's answers, and the last words.
 263 OMAX = LISTN + BMAX + 10
 264 DIM OQ$(NCH, OMAX), OH(NCH), OT(NCH)
 265 REM The hash, at 9200. KN: the iterations that row N still needs, and KT%
 266 REM what they give. The compiled function has the names that start with X.
 267 DIM SK%(63), SI%(7), SW%(63), SH%(7)
 268 DIM KN(NCH), KI%(NCH, 7), KO%(NCH, 7), KU%(NCH, 7), KT%(NCH, 7)
 270 REM The forums, with the state of each in the arrays from MP% on, as 7000
 271 REM tells. FT$: their names, "" for none, and FCNT: how many have one. FM:
 272 REM the one that the store uses, which is CF of a caller, or SF of the sysop.
 273 REM MP%: the offset of each message plus 1, or 0, negative for a deleted one.
 274 DIM FT$(FMAX), MP%(FMAX, NMAX), MTOP(FMAX), MCNT(FMAX), MDEL(FMAX), WOK(FMAX), TORN(FMAX): FM = 1: FCNT = 1
 275 REM BN, BD$: the lines of a body, which channel N writes or reads, and in
 276 REM row 0 the sysop
 277 REM The users: the name, the date of the registration, U or L for a locked
 278 REM one, the hash's iterations, salt, and hash, and the wrong passwords
 279 DIM UN$(UMAX), UD$(UMAX), UF$(UMAX), UI(UMAX), US$(UMAX), UH$(UMAX), WR(UMAX): UCNT = 0
 280 DIM BN(NCH), BD$(NCH, BMAX), HF$(5)
 282 REM The sessions. ST: what a line is, 1 the name, 2 a command, 3 a subject,
 284 REM 4 a line of a body, 0 nothing, as the session is over, and at a login 5
 285 REM to 9, at 3740. NA$: the name. UR: the user's number after the login.
 286 DIM ST(NCH), NA$(NCH), SU$(NCH), UR(NCH), PW$(NCH), SL$(NCH), TR(NCH), HJ(NCH), HW(NCH), CF(NCH)
 287 REM The log's latest lines: line K is in LG$(K MOD LGN). LT: the lines so
 288 REM far, LW: those in the file. WT: the wait from TW, the last write.
 289 LGN = 100: DIM LG$(LGN): LT = 0: LW = 0: WT = 1000000: TW = 0: LERR = 0: QUIET = 0
 290 REM More than EMAX errors in ETIME microseconds start the server again.
 292 REM EC: the errors since ET
 294 EMAX = 50: ETIME = 10000000: EC = 0: ET = 0
 295 REM The sysop's screen, whose state is at 1000
 296 TODAY = 0: VW = 0: KM$ = "": KD$ = "": KT$ = "": KQ$ = "": KE = 0: PG = 0: PB = 0: VB = 0: CK$ = "": TS = 0: DONE = 0: UG = 0: PU = 0
 297 REM What has to be drawn again: the sessions, messages, log, bottom row
 298 RS = 1: RM = 1: RL = 1: RB = 1
 299 IF SCRN THEN CLS
 300 PRINT "NICE BBS "; VER$
 310 IF PEEK(0xFFFFFFB0) = 0 THEN DHCP
 320 IF PEEK(0xFFFFFFB0) = 0 THEN PRINT "The BBS needs an IP address": END
 325 TRAP 9000
 326 PROCSTARTHASH: PROCSTARTLOG: PROCFORUMS: PROCUSERS
 327 IF SCRN THEN PROCFRAME: GOTO 410
 328 IF WOK(FM) THEN PRINT "Messages: "; MCNT(FM) ELSE PRINT "The messages cannot be read"
 330 PRINT "Port "; PORT; ", Q stops the server"
 400 REM The main loop: a key of the sysop, and a visit to every channel.
 405 REM BASIC looks for CTRL-C now and then only, so GET mostly takes it
 410 DO
 420  GET K$
 430  IF K$ <> "" THEN FM = SF: PROCKEY(K$)
 435  IF DONE THEN EXIT
 440  FOR N = 1 TO NCH: PROCCHAN(N): NEXT N
 441  PROCFULL
 442  IF SCRN THEN FM = SF: PROCDRAW
 443  IF PU > 0 THEN PROCRESET
 444  PROCSAVELOG(WT)
 450 LOOP
 460 TCP CLOSE
 462 PROCLOG(0, "stopped the server")
 464 PROCSAVELOG(0)
 466 IF SCRN THEN CLS: CURSOR ON
 470 PRINT "The server is stopped"
 480 END
 500 REM The sysop's list of users, when VW is 3, in the rows of the messages.
 505 REM UG: the users before the first row. PU: the user who gets a new
 510 REM password while its hash is made, PN$: that password, PS$: its salt.
 515 DEF PROCUSERKEY(K$)
 520  ON INSTR("NPQTKC", K$) GOTO 530, 535, 545, 550, 550, 550
 525 ENDPROC
 530 IF UG + MROWS < UCNT THEN UG = UG + MROWS: RS = 1
 532 ENDPROC
 535 UG = MAX(0, UG - MROWS): RS = 1
 537 ENDPROC
 545 PROCQUERYSTOP: ENDPROC
 550 KM$ = K$: KD$ = "": ENDPROC
 570 DEF PROCUSERROWS
 575  LOCAL K, S, S$
 580  DO WHILE K < UCNT
 585   K = K + 1
 590   IF UF$(K) = "L" THEN S = S + 1
 595  LOOP
 600  PROCROW(MR, FNPAD$(" USERS", 57) + STR$(UCNT) + " of " + STR$(UMAX) + ", locked " + STR$(S))
 605  FOR K = 1 TO MROWS
 610   S$ = ""
 615   IF UOK AND UG + K <= UCNT THEN S$ = FNUSERROW$(UG + K)
 620   IF UOK = 0 AND K = 1 THEN S$ = " The users cannot be read"
 625   PROCROW(MR + 2 + K, S$)
 630  NEXT K
 635 ENDPROC
 640 DEF FNUSERROW$(K)
 645  LOCAL A$, I
 650  FOR I = 1 TO NCH
 655   IF UP(I) AND ST(I) > 0 AND UR(I) = K THEN A$ = "on"
 660  NEXT I
 665  IF UF$(K) = "L" THEN A$ = "locked"
 670 = " " + STR$(K, 4) + "  " + FNPAD$(UN$(K), 17) + FNPAD$(LEFT$(UD$(K), 16), 18) + FNPAD$(A$, 9) + STR$(WR(K), 5)
 675 REM Whether there is no user K, after PROCUREADY, with the answer that tells
 680 REM so. An error in a function would go on behind the call, so it reads nothing.
 685 DEF FNNOUSER(K)
 695  IF FAIL THEN PROCUSERSFAIL: = 1
 700  IF K < 1 OR K > UCNT THEN KT$ = "There is no user " + STR$(K) + ".": = 1
 705 = 0
 710 DEF PROCUSERSFAIL
 715  KT$ = "The card failed. The users cannot be read or changed now.": RB = 1
 720 ENDPROC
 730 REM Locks user K, whose call ends, or unlocks them
 735 DEF PROCLOCK(K)
 740  LOCAL A$, I
 743  PROCUREADY
 745  IF FNNOUSER(K) THEN ENDPROC
 750  IF UF$(K) = "L" THEN A$ = "U" ELSE A$ = "L"
 755  PROCPUTUSER(UN$(K), UD$(K), A$, UI(K), US$(K), UH$(K))
 760  IF FAIL THEN PROCUSERSFAIL: ENDPROC
 765  IF A$ = "L" THEN A$ = "locked" ELSE A$ = "unlocked"
 770  KT$ = UN$(K) + " is " + A$ + ".": RS = 1
 775  PROCLOG(0, A$ + " " + UN$(K))
 780  IF A$ = "unlocked" THEN ENDPROC
 785  FOR I = 1 TO NCH
 790   IF UP(I) AND ST(I) > 0 AND UR(I) = K THEN PROCSEND(I, NL$ + "The sysop has locked your account. Goodbye." + NL$): PROCEND(I)
 795  NEXT I
 800 ENDPROC
 810 DEF PROCQUERYRESET(K)
 813  PROCUREADY
 815  IF FNNOUSER(K) THEN ENDPROC
 820  KM$ = "Z": KM = K: KQ$ = "Give " + UN$(K) + " a new password"
 825 ENDPROC
 830 REM The keys wait until it is made, as the next one hides the password
 835 DEF PROCSTARTRESET(K)
 840  PU = K: PN$ = FNPASSWORD$: PS$ = FNSALT$
 845  KT$ = "A new password for " + UN$(K) + " is made ..."
 850  PROCHASH(0, PN$, PS$, ITER)
 855 ENDPROC
 860 DEF PROCRESET
 865  LOCAL K
 870  PROCSLICE(0)
 875  IF KN(0) > 0 THEN ENDPROC
 880  K = PU: PU = 0
 885  PROCPUTUSER(UN$(K), UD$(K), UF$(K), ITER, PS$, FNDIGEST$(0))
 890  IF FAIL THEN PN$ = "": PROCUSERSFAIL: ENDPROC
 895  KT$ = "The new password of " + UN$(K) + " is " + PN$ + " until the next key."
 900  PN$ = "": RB = 1
 905  PROCLOG(0, "gave " + UN$(K) + " a new password")
 910 ENDPROC
 920 REM The sysop's list of forums, when VW is 4
 922 DEF PROCFORUMKEY(K$)
 924  IF K$ = "Q" THEN PROCQUERYSTOP
 926  IF K$ = "S" OR K$ = "T" THEN KM$ = K$: KD$ = ""
 928 ENDPROC
 930 DEF PROCFORUMROWS
 932  LOCAL S$
 934  PROCROW(MR, FNPAD$(" FORUMS", 57) + STR$(FCNT) + " of " + STR$(FMAX))
 936  FOR FM = 1 TO FMAX
 938   IF WOK(FM) THEN S$ = STR$(MCNT(FM), 8) + STR$(MDEL(FM), 9) ELSE S$ = "       ?        ?"
 940   S$ = " " + STR$(FM, 4) + "  " + FNPAD$(FT$(FM), 32) + S$ + "  " + FNWALL$
 942   IF FT$(FM) = "" THEN S$ = " " + STR$(FM, 4)
 944   PROCROW(MR + 2 + FM, S$)
 946  NEXT FM
 948  FM = SF
 950 ENDPROC
 952 REM Shows the messages of forum F
 954 DEF PROCSHOWFORUM(F)
 956  LOCAL A$
 958  IF F > 0 AND F <= FMAX THEN A$ = FT$(F)
 960  IF A$ = "" THEN KT$ = "There is no forum " + STR$(F) + ".": ENDPROC
 962  SF = F: FM = F: PG = 0: VW = 0
 964  PROCFRAME
 966 ENDPROC
1000 REM The sysop's keys and screen. VW: what the rows from MR on show, 0 the
1005 REM messages of forum SF and the log, 1 a message, 2 the log alone, 3 the
1010 REM users and the log, 4 the forums and the log. KM$: the command whose
1012 REM number KD$ gathers, or the question, Y to delete message KM, Z for a new
1015 REM password of user KM, and X to stop.
1017 REM KT$: an answer. The main loop draws what a key changed.
1020 DEF PROCKEY(K$)
1025  LOCAL C
1030  IF K$ = CHR$(3) THEN DONE = 1: ENDPROC
1032  IF PU > 0 THEN ENDPROC
1035  K$ = UPPER$(K$): C = ASC(K$)
1040  IF SCRN = 0 THEN DONE = K$ = "Q": ENDPROC
1045  IF FNINESC(C) THEN ENDPROC
1050  KT$ = "": RB = 1
1055  IF VW = 1 THEN PROCMORE: ENDPROC
1060  IF KM$ <> "" THEN PROCGATHER(K$, C): ENDPROC
1061  IF INSTR("LUF", K$) > 0 THEN PROCSWITCH(INSTR("LUF", K$) + 1): ENDPROC
1062  IF VW = 3 THEN PROCUSERKEY(K$): ENDPROC
1063  IF VW = 4 THEN PROCFORUMKEY(K$): ENDPROC
1065  ON INSTR("NPQDRT", K$) GOTO 1075, 1080, 1090, 1095, 1095, 1095
1070 ENDPROC
1075 PROCOLDER: ENDPROC
1080 PROCNEWER: ENDPROC
1090 PROCQUERYSTOP: ENDPROC
1095 KM$ = K$: KD$ = ""
1100 ENDPROC
1101 REM Shows V in place of the messages, or them again
1102 DEF PROCSWITCH(V)
1103  IF VW = V THEN VW = 0 ELSE VW = V
1104 UG = 0: PROCFRAME: ENDPROC
1105 REM Whether the key is the rest of ESC [ A and so on, a cursor key
1110 DEF FNINESC(C)
1115  IF KE = 2 THEN
1120   IF C >= 64 THEN KE = 0
1125  = 1
1130 ENDIF
1135 IF KE = 1 AND C = 91 THEN KE = 2: = 1
1140 IF C = 27 THEN KE = 1 ELSE KE = 0
1145 = 0
1150 REM A key of a number or of the answer to a question
1155 DEF PROCGATHER(K$, C)
1160  LOCAL A$
1165  IF C = 27 THEN KM$ = "": ENDPROC
1170  IF INSTR("XYZ", KM$) > 0 THEN
1175   IF K$ = "N" THEN KM$ = ""
1180   IF K$ <> "Y" THEN ENDPROC
1185   A$ = KM$: KM$ = ""
1190   IF A$ = "X" THEN DONE = 1
1192   IF A$ = "Y" THEN PROCREMOVE(KM)
1194   IF A$ = "Z" THEN PROCSTARTRESET(KM)
1195  ENDPROC
1200 ENDIF
1205 IF C >= 48 AND C <= 57 AND LEN(KD$) < 5 THEN KD$ = KD$ + K$
1210 IF (C = 8 OR C = 127) AND KD$ <> "" THEN KD$ = LEFT$(KD$, LEN(KD$) - 1)
1215 IF C <> 13 AND C <> 10 THEN ENDPROC
1220 A$ = KM$: KM$ = ""
1225 IF KD$ = "" THEN ENDPROC
1230 ON INSTR("DRTKCS", A$) GOTO 1235, 1240, 1245, 1246, 1248, 1249
1235 PROCQUERYDELETE(VAL(KD$)): ENDPROC
1240 PROCVIEW(VAL(KD$)): ENDPROC
1245 PROCTHROW(VAL(KD$)): ENDPROC
1246 PROCLOCK(VAL(KD$)): ENDPROC
1248 PROCQUERYRESET(VAL(KD$)): ENDPROC
1249 PROCSHOWFORUM(VAL(KD$))
1250 ENDPROC
1255 DEF PROCQUERYSTOP
1260  LOCAL I, K
1265  FOR I = 1 TO NCH: K = K + UP(I): NEXT I
1270  IF K = 0 THEN DONE = 1 ELSE KM$ = "X": KQ$ = "Callers are on: " + STR$(K) + ". Stop the server"
1275 ENDPROC
1280 DEF PROCQUERYDELETE(M)
1285  PROCHEAD(M)
1290  IF FNNONE(M) THEN ENDPROC
1295  IF HD THEN KT$ = "Message " + STR$(M) + " is deleted already.": ENDPROC
1300  KM$ = "Y": KM = M
1305  KQ$ = ", by " + HA$
1310  KQ$ = "Delete message " + STR$(M) + ", " + CHR$(34) + LEFT$(HS$, 47 - LEN(KQ$)) + CHR$(34) + KQ$
1315 ENDPROC
1320 DEF PROCREMOVE(M)
1325  PROCDELETE(M)
1330  IF FNNONE(M) THEN ENDPROC
1335  PROCLOG(0, "deleted message " + FNNUMBER$(M))
1340 ENDPROC
1345 REM Whether the store gave no message M, with the answer that tells so
1350 DEF FNNONE(M)
1355  IF FAIL THEN KT$ = "The card failed. The messages cannot be read or changed now.": = 1
1360  IF HNO = 0 THEN KT$ = "There is no message " + STR$(M) + ".": = 1
1365 = 0
1370 DEF PROCTHROW(N)
1375  IF N < 1 OR N > NCH THEN KT$ = "There is no channel " + STR$(N) + ".": ENDPROC
1380  IF UP(N) = 0 THEN KT$ = "There is no caller on channel " + STR$(N) + ".": ENDPROC
1382  IF ST(N) = 0 THEN KT$ = "The caller on channel " + STR$(N) + " is leaving already.": ENDPROC
1385  PROCTHROWOUT(N)
1390 ENDPROC
1395 REM The messages' rows start at message PG, or at the latest when PG is 0,
1400 REM and end at PB
1405 DEF PROCOLDER
1410  LOCAL M
1415  M = FNBELOW(PB - 1)
1420  IF VW = 0 AND M > 0 THEN PG = M: RM = 1
1425 ENDPROC
1430 DEF PROCNEWER
1435  LOCAL K
1440  IF VW <> 0 OR PG = 0 THEN ENDPROC
1445  RM = 1
1450  DO WHILE K < MROWS AND PG < MTOP(FM)
1455   PG = PG + 1
1460   IF MP%(FM, PG) <> 0 THEN K = K + 1
1465  LOOP
1470  IF PG >= MTOP(FM) THEN PG = 0
1475 ENDPROC
1480 REM The highest message up to M, also a deleted one, or 0
1485 DEF FNBELOW(M)
1490  DO WHILE M > 0
1495   IF MP%(FM, M) <> 0 THEN = M
1500   M = M - 1
1505  LOOP
1510 = 0
1515 REM A message, in pages if it has more lines than the rows. V1$ and V2$
1520 REM keep its header, as the callers read others.
1525 DEF PROCVIEW(M)
1530  PROCFETCH(0, M)
1535  IF FNNONE(M) THEN ENDPROC
1540  V1$ = " MESSAGE " + STR$(M) + ", by " + HA$ + ", " + LEFT$(HT$, 16)
1545  V2$ = " Subject: " + HS$
1550  VW = 1: VB = 0
1555  PROCPAGE
1560 ENDPROC
1565 DEF PROCPAGE
1570  LOCAL R
1575  PROCROW(MR, V1$): PROCROW(MR + 1, LEFT$(V2$, 79))
1580  FOR R = MR + 2 TO 28
1585   VB = VB + 1
1590   IF VB <= BN(0) THEN PROCROW(R, " " + BD$(0, VB)) ELSE PROCROW(R, "")
1595  NEXT R
1600 ENDPROC
1605 DEF PROCMORE
1610  IF VB < BN(0) THEN PROCPAGE ELSE VW = 0: PROCFRAME
1615 ENDPROC
1620 REM The whole screen. GR: the row of the log's title.
1625 DEF PROCFRAME
1630  LOCAL R
1635  CURSOR OFF
1640  MR = 6 + NCH: GR = MR
1645  IF VW <> 2 THEN GR = MR + FNROWS + 4
1650  PROCROW(0, FNPAD$(" NICE BBS " + VER$, 26) + FNIP$ + " port " + STR$(PORT))
1655  PROCROW(1, "")
1660  PROCROW(3, " CH STATE      NAME             ADDRESS          SINCE     IDLE   LAST")
1665  PROCRULE(4): PROCROW(5 + NCH, "")
1670  IF VW <> 2 THEN
1675   IF VW = 0 THEN PROCROW(MR + 1, "   NO  DATE             AUTHOR           LINES  SUBJECT")
1677   IF VW = 3 THEN PROCROW(MR + 1, "   NO  NAME             REGISTERED        STATE    WRONG")
1678   IF VW = 4 THEN PROCROW(MR + 1, "   NO  NAME                            MESSAGES  DELETED  FILE")
1680   PROCRULE(MR + 2): PROCROW(GR - 1, "")
1685  ENDIF
1690  PROCROW(GR, " LOG"): PROCRULE(GR + 1)
1695  PROCRULE(29)
1699  IF VW = 0 OR VW = 2 THEN PROCROW(30, " D Delete  R Read  T Throw out  N/P Page  F Forums  U Users  L Log  Q Quit")
1700  IF VW = 3 THEN PROCROW(30, " K Lock/unlock  C Password  T Throw out  N/P Page  U Messages  L Log  Q Quit")
1702  IF VW = 4 THEN PROCROW(30, " S Show  T Throw out  F Messages  U Users  L Log  Q Quit")
1705  CK$ = "": TS = 0: RS = 1: RM = 1: RL = 1: RB = 1
1710 ENDPROC
1712 DEF FNROWS
1713  IF VW = 4 THEN = FMAX
1714 = MROWS
1715 DEF PROCRULE(R): CHAR 0, R, STRING$(80, "-"): ENDPROC
1720 DEF PROCROW(R, A$): CHAR 0, R, FNPAD$(A$, 80): ENDPROC
1725 REM Draws what changed. The clock is looked at 5 times a second.
1730 DEF PROCDRAW
1735  IF TI - TS > 200000 THEN PROCTICK
1740  IF RS THEN PROCSESSIONS
1741  IF RS AND VW = 4 THEN PROCFORUMROWS
1742  IF RS AND VW = 3 THEN PROCUSERROWS
1743  RS = 0
1745  IF RM AND VW = 0 THEN RM = 0: PROCMESSAGES
1750  IF RL AND VW <> 1 THEN RL = 0: PROCLOGROWS
1755  IF RB THEN RB = 0: PROCBOTTOM
1760 ENDPROC
1765 DEF PROCTICK
1770  LOCAL A$
1775  TS = TI: A$ = TIME$
1780  IF A$ = CK$ THEN ENDPROC
1785  IF LEFT$(A$, 10) <> LEFT$(CK$, 10) AND CK$ <> "" THEN TODAY = 0
1790  CK$ = A$: RS = 1
1795  CHAR 60, 0, A$
1800 ENDPROC
1805 DEF PROCSESSIONS
1810  LOCAL I, K, S$
1815  FOR I = 1 TO NCH
1820   S$ = " " + FNPAD$(STR$(I), 3)
1825   IF UP(I) THEN
1830    K = K + 1
1835    S$ = S$ + FNPAD$(FNSTATE$(I), 11) + FNPAD$(NA$(I), 17) + FNPAD$(AD$(I), 17)
1840    S$ = S$ + FNPAD$(SI$(I), 10) + FNPAD$(FNIDLE$(I), 7) + LEFT$(LA$(I), 13)
1845   ELSE
1850    S$ = S$ + "free"
1855   ENDIF
1860   PROCROW(4 + I, S$)
1865  NEXT I
1870  PROCROW(2, FNPAD$(" SESSIONS", 57) + "on " + STR$(K) + " of " + STR$(NCH) + ", today " + STR$(TODAY))
1875 ENDPROC
1880 REM Without the messages it does not try the card, which a command does
1885 DEF PROCMESSAGES
1890  LOCAL K, M, S$
1895  M = PG: PB = 0
1900  IF M = 0 THEN M = MTOP(FM)
1905  FOR K = 1 TO MROWS
1910   M = FNBELOW(M): S$ = ""
1915   IF WOK(FM) AND M > 0 THEN PROCHEAD(M): S$ = FNMESSAGE$: PB = M
1920   IF WOK(FM) = 0 AND K = 1 THEN S$ = " The messages cannot be read"
1925   PROCROW(MR + 2 + K, S$): M = M - 1
1930  NEXT K
1932  S$ = " MESSAGES"
1934  IF FCNT > 1 THEN S$ = S$ + " in " + FNFORUM$(FM)
1935  PROCROW(MR, FNPAD$(S$, 57) + STR$(MCNT(FM) + MDEL(FM)) + ", deleted " + STR$(MDEL(FM)))
1940 ENDPROC
1945 DEF FNMESSAGE$
1950  IF HNO = 0 THEN = " (this message cannot be read)"
1955  IF HD THEN HS$ = "(deleted)"
1960 = " " + STR$(HNO, 4) + "  " + FNPAD$(HT$, 16) + " " + FNPAD$(HA$, 17) + STR$(HL, 5) + "  " + LEFT$(HS$, 31)
1965 DEF PROCBOTTOM
1970  LOCAL A$
1972  A$ = KT$
1974  IF VW = 1 THEN A$ = "Any key goes back to the messages."
1976  IF VW = 1 AND VB < BN(0) THEN A$ = "Any key shows the rest of the message."
1978  IF KM$ <> "" THEN A$ = KQ$ + " (Y/N)? _"
1980  IF KM$ = "D" THEN A$ = "Delete message: " + KD$ + "_"
1981  IF KM$ = "K" THEN A$ = "Lock or unlock user: " + KD$ + "_"
1982  IF KM$ = "R" THEN A$ = "Read message: " + KD$ + "_"
1983  IF KM$ = "C" THEN A$ = "New password for user: " + KD$ + "_"
1984  IF KM$ = "T" THEN A$ = "Throw out channel: " + KD$ + "_"
1985  IF KM$ = "S" THEN A$ = "Show forum: " + KD$ + "_"
1986  PROCROW(31, " " + A$)
1988 ENDPROC
1990 DEF PROCLOGROWS
1991  LOCAL H, J, K
1992  H = 27 - GR: J = LT - H
1993  IF J < 0 THEN J = 0
1994  FOR K = 1 TO H
1995   IF J + K <= LT THEN PROCROW(GR + 1 + K, " " + MID$(LG$((J + K) MOD LGN), 12)) ELSE PROCROW(GR + 1 + K, "")
1996  NEXT K
1997 ENDPROC
2000 REM Connections: what channel N needs in its TCPSTATE
2010 DEF PROCCHAN(N)
2020  LOCAL S
2030  S = TCPSTATE(N)
2040  IF S = 0 THEN PROCLISTEN(N): ENDPROC
2050  REM State 1 is a caller whose handshake is not done
2060  IF S = 5 OR S = 1 THEN ENDPROC
2070  IF S = 4 THEN PROCCLOSING(N): ENDPROC
2080  REM A caller who hangs up at once is first seen in state 3, not 2
2090  IF S > 0 AND UP(N) = 0 THEN PROCOPEN(N)
2100  REM A handshake or a close that failed had no caller
2110  IF UP(N) = 0 THEN PROCCLOSE(N): ENDPROC
2115  IF S < 0 THEN PROCLOST(N, S): ENDPROC
2120  PROCFLUSH(N)
2122  REM A caller who does not take the last words loses them
2125  IF ST(N) = 0 THEN
2130   IF OT(N) = 0 OR TI - TE(N) > TCLOSE THEN PROCCLOSE(N)
2135  ENDPROC
2140 ENDIF
2145 REM Input waits until the output is sent, so the queue stays short
2150 GOT = 0
2155 IF OT(N) = 0 THEN PROCINPUT(N)
2160 IF ST(N) = 0 OR GOT THEN ENDPROC
2165 REM The peer closed, and no more bytes come, but it may still read
2170 IF S = 3 AND OT(N) = 0 THEN PROCLOG(N, "hung up"): PROCCLOSE(N): ENDPROC
2175 PROCIDLE(N)
2180 ENDPROC
2182 REM The connection is lost: the lines that came still count, as a post may
2183 REM end in one, but not behind a login. Nobody gets the answers.
2184 DEF PROCLOST(N, S)
2186  DO
2188   OH(N) = 0: OT(N) = 0: GOT = 0
2190   IF ST(N) > 0 AND ST(N) < 9 THEN PROCINPUT(N)
2192  LOOP WHILE GOT
2194  IF ST(N) > 0 THEN PROCLOG(N, "lost, error " + STR$(-S))
2196  PROCCLOSE(N)
2198 ENDPROC
2200 REM Before a channel with room listens, NF stops, as either may get a caller
2205 DEF PROCLISTEN(N)
2210  UP(N) = 0
2212  IF TCPSTATE(NF) = 5 THEN TCP CLOSE#NF: TC(NF) = TI
2220  TCP LISTEN#N, PORT
2230 ENDPROC
2300 DEF PROCOPEN(N)
2310  UP(N) = 1: AD$(N) = TCPIP$(N): TL(N) = TI
2315  SI$(N) = RIGHT$(TIME$, 8): LA$(N) = "": TODAY = TODAY + 1: RS = 1
2320  PROCLOG(N, "connected")
2330  PROCFRESH(N)
2340  PROCBANNER(N)
2350 ENDPROC
2400 DEF PROCCLOSE(N)
2410  UP(N) = 0: TC(N) = TI: RS = 1: OH(N) = 0: OT(N) = 0: PW$(N) = ""
2420  TCP CLOSE#N
2430 ENDPROC
2440 REM The session is over, and the channel closes when the queue is sent
2450 DEF PROCEND(N)
2460  ST(N) = 0: TE(N) = TI: RS = 1
2470 ENDPROC
2500 REM A peer that vanished would hold the channel for 2 minutes
2510 DEF PROCCLOSING(N)
2520  IF TI - TC(N) < TCLOSE THEN ENDPROC
2530  TCP CLOSE#N, 1
2540  PROCLOG(N, "gone, reset")
2550 ENDPROC
2600 REM An idle caller holds a channel that another one may want
2610 DEF PROCIDLE(N)
2620  IF TI - TL(N) < IDLE * 60000000 THEN ENDPROC
2640  PROCSEND(N, NL$ + "You were idle for too long. Goodbye." + NL$)
2650  PROCLOG(N, "idle for " + STR$(IDLE) + " minutes, logged off")
2660  PROCEND(N)
2670 ENDPROC
2700 REM For the sysop
2710 DEF PROCTHROWOUT(N)
2720  PROCSEND(N, NL$ + "The sysop has ended your call. Goodbye." + NL$)
2730  PROCLOG(N, "thrown out by the sysop")
2740  PROCEND(N)
2750 ENDPROC
2760 REM The channel NF. It listens while no other does, and has no session.
2770 DEF PROCFULL
2780  LOCAL A$, K, S
2790  S = TCPSTATE(NF)
2800  IF S = 5 OR S = 1 THEN ENDPROC
2810  IF S = 4 THEN PROCCLOSING(NF): ENDPROC
2820  IF S = 0 THEN
2830   IF FNROOM = 0 THEN TCP LISTEN#NF, PORT
2840  ENDPROC
2850 ENDIF
2860 IF S > 0 THEN
2870  AD$(NF) = TCPIP$(NF)
2880  A$ = STR$(NCH) + " callers"
2890  IF NCH = 1 THEN A$ = "1 caller"
2900  TCP SEND#NF, NL$ + "The board is full, with " + A$ + ". Please try again later." + NL$, K
2910  PROCLOG(NF, "turned away, the board is full")
2920 ENDIF
2930 TC(NF) = TI
2940 TCP CLOSE#NF
2950 ENDPROC
2960 REM Whether a channel for a session listens
2970 DEF FNROOM
2975  LOCAL I
2980  FOR I = 1 TO NCH
2982   IF TCPSTATE(I) = 5 THEN = 1
2984  NEXT I
2986 = 0
3000 REM The session. A routine that ends it calls PROCEND, and the connections'
3005 REM layer closes it. GNU telnet drops a byte of a typed letter until it
3008 REM has DO BINARY.
3010 DEF PROCBANNER(N)
3015  PROCRAW(N, CHR$(255) + CHR$(253) + CHR$(0))
3020  PROCSEND(N, NL$ + "NICE BBS " + VER$ + NL$)
3030  PROCSEND(N, "A bulletin board in BASIC on a MEGA65" + NL$ + NL$)
3040  ST(N) = 1: NA$(N) = "": UR(N) = 0: TR(N) = 0: HW(N) = 0: CF(N) = FNFIRST
3050  PROCPROMPT(N)
3060 ENDPROC
3100 REM One line at most in each visit, so that no caller holds the loop
3110 DEF PROCINPUT(N)
3120  LOCAL A$
3122  FM = CF(N)
3125  IF ST(N) = 9 THEN PROCWORK(N): ENDPROC
3130  PROCREAD(N)
3135  IF GOT THEN TL(N) = TI
3140  IF WHOLE = 0 THEN ENDPROC
3150  A$ = LN$(N): LN$(N) = ""
3160  PROCLINE(N, A$)
3165  RS = 1
3170  PROCPROMPT(N)
3180 ENDPROC
3200 REM A line of the caller, by the state of the session
3210 DEF PROCLINE(N, A$)
3220  ON ST(N) GOTO 3230, 3240, 3250, 3260, 3262, 3264, 3266, 3268
3230 PROCNAME(N, UPPER$(TRIM$(A$))): ENDPROC
3240 PROCCOMMAND(N, UPPER$(TRIM$(A$))): ENDPROC
3250 PROCSUBJECT(N, TRIM$(A$)): ENDPROC
3260 PROCBODY(N, A$)
3261 ENDPROC
3262 PROCYESNO(N, UPPER$(TRIM$(A$))): ENDPROC
3264 PROCPASSWORD(N, A$): ENDPROC
3266 PROCCHOOSE(N, A$): ENDPROC
3268 PROCAGAIN(N, A$)
3270 ENDPROC
3300 REM What the next line is asked with
3310 DEF PROCPROMPT(N)
3320  ON ST(N) GOTO 3340, 3350, 3360, 3370, 3382, 3384, 3384, 3387
3330 ENDPROC
3340 PROCSEND(N, "Your name: "): ENDPROC
3350 PROCSEND(N, NL$ + FNFORUM$(CF(N)) + "> "): ENDPROC
3360 PROCSEND(N, "Subject: "): ENDPROC
3370 IF BN(N) < BMAX THEN PROCSEND(N, STR$(BN(N) + 1, 2) + ": ") ELSE PROCSEND(N, ". or /A: ")
3380 ENDPROC
3382 PROCSEND(N, "There is no user " + NA$(N) + ". Register this name (Y/N)? "): ENDPROC
3384 PROCHIDE(N)
3385 IF UR(N) > 0 THEN PROCSEND(N, MID$("Old New ", 4 * ST(N) - 23, 4) + "password: ") ELSE PROCSEND(N, "Password: ")
3386 ENDPROC
3387 PROCHIDE(N): PROCSEND(N, "Again: ")
3388 ENDPROC
3400 REM The name, in capitals
3410 DEF PROCNAME(N, A$)
3420  IF A$ = "" THEN ENDPROC
3430  IF FNISNAME(A$) = 0 THEN
3440   PROCSEND(N, "A name has up to " + STR$(AMAX) + " letters, digits, blanks, and . - _ '" + NL$)
3450  ENDPROC
3460 ENDIF
3465 PROCUREADY
3470 IF FAIL THEN PROCNOUSERS(N): ENDPROC
3475 IF FNUSER(A$) > 0 THEN NA$(N) = A$: ST(N) = 6: ENDPROC
3480 IF UCNT < UMAX THEN NA$(N) = A$: ST(N) = 5: ENDPROC
3485 PROCSEND(N, "There is no user " + A$ + ", and no room for a new one." + NL$)
3490 ENDPROC
3500 REM The user K, whose password was right. An older call of K ends, as it
3505 REM most likely lost its connection.
3510 DEF PROCENTER(N, K)
3515  LOCAL I
3520  IF UF$(K) = "L" THEN PROCSEND(N, "This account is locked. Goodbye." + NL$): PROCLOG(N, "locked, " + NA$(N)): PROCEND(N): ENDPROC
3525  FOR I = 1 TO NCH
3530   IF I <> N AND UP(I) AND ST(I) > 0 AND UR(I) = K THEN PROCREPLACED(I)
3535  NEXT I
3540  UR(N) = K: ST(N) = 2: SI$(N) = RIGHT$(TIME$, 8): TR(N) = 0
3545  PROCLOG(N, "logged in as " + NA$(N))
3550  PROCSEND(N, "Welcome, " + NA$(N) + ". ")
3555  PROCREADY
3560  IF FAIL THEN PROCNOCARD(N) ELSE PROCSEND(N, FNCOUNT$ + " Type ? for help." + NL$)
3565  IF WR(K) = 1 THEN PROCSEND(N, "There was 1 wrong password since your last call." + NL$)
3570  IF WR(K) > 1 THEN PROCSEND(N, "There were " + STR$(WR(K)) + " wrong passwords since your last call." + NL$)
3575  WR(K) = 0
3580 ENDPROC
3582 DEF FNCOUNT$
3584  IF MCNT(FM) = 1 THEN = "There is 1 message."
3586 = "There are " + STR$(MCNT(FM)) + " messages."
3590 DEF PROCREPLACED(I)
3592  PROCSEND(I, NL$ + "You logged in from elsewhere, so this call ends. Goodbye." + NL$)
3594  PROCLOG(I, "ended, as " + NA$(I) + " logged in again")
3596  PROCEND(I)
3598 ENDPROC
3600 REM Whether A$, in capitals, is a name. No | is in it, for the store.
3610 DEF FNISNAME(A$)
3620  LOCAL C, I
3630  IF LEN(A$) > AMAX THEN = 0
3640  FOR I = 1 TO LEN(A$)
3650   C = ASC(MID$(A$, I, 1))
3660   IF C < 192 AND INSTR("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 .-_'", CHR$(C)) = 0 THEN = 0
3670   IF C = 215 OR C = 247 THEN = 0
3680  NEXT I
3690 = 1
3700 DEF PROCNOCARD(N)
3710  PROCSEND(N, "The messages cannot be read now." + NL$)
3720 ENDPROC
3730 DEF PROCNOUSERS(N): PROCSEND(N, "The users cannot be read now, so no one can log in." + NL$): ENDPROC
3740 REM The passwords. ST is 5 for the Y or N before a registration, 6 for the
3745 REM password of a login, 7 and 8 for a new one and the same again, and 9
3750 REM when no line is wanted: a hash is made, to check a password when HJ is 1
3755 REM or for a new one when it is 2, or a wait runs up to HW. With a UR the
3760 REM caller is logged in, and changes the password. TR: the wrong ones in a
3762 REM row. PW$: a new one until it came again. SL$: its salt.
3765 DEF PROCYESNO(N, A$)
3770  IF A$ = "N" OR A$ = "" THEN PROCNONAME(N): ENDPROC
3775  IF A$ <> "Y" THEN ENDPROC
3780  PROCADVICE(N, "drops the registration.")
3782 ENDPROC
3785 DEF PROCADVICE(N, A$)
3787  ST(N) = 7
3788  PROCSEND(N, "Choose a password of 8 to 64 characters. It is sent in the clear, so use one" + NL$)
3790  PROCSEND(N, "that you have nowhere else. /A " + A$ + NL$)
3795 ENDPROC
3798 REM Back to the name, or to the menu
3800 DEF PROCNONAME(N)
3801  IF UR(N) > 0 THEN ST(N) = 2: PROCSEND(N, "The password stays as it was." + NL$): ENDPROC
3802  ST(N) = 1: NA$(N) = ""
3803 ENDPROC
3805 REM telnet shows what is typed, but not after WILL ECHO, up to WONT ECHO
3810 DEF PROCHIDE(N): PROCRAW(N, CHR$(255) + CHR$(251) + CHR$(1)): ENDPROC
3815 DEF PROCUNHIDE(N): PROCRAW(N, CHR$(255) + CHR$(252) + CHR$(1) + NL$): ENDPROC
3820 DEF PROCPASSWORD(N, A$)
3825  LOCAL K
3830  PROCUNHIDE(N)
3835  IF A$ = "" THEN PROCNONAME(N): ENDPROC
3840  PROCUREADY
3845  IF FAIL = 0 THEN K = FNUSER(NA$(N))
3850  IF K = 0 THEN PROCNOUSERS(N): PROCNONAME(N): ENDPROC
3855  IF LEN(A$) > 64 THEN PROCWRONG(N, K): ENDPROC
3860  PROCHASH(N, A$, US$(K), UI(K))
3865  HJ(N) = 1: ST(N) = 9
3870 ENDPROC
3875 DEF PROCCHOOSE(N, A$)
3880  PROCUNHIDE(N)
3885  IF UPPER$(A$) = "/A" THEN PROCNONAME(N): ENDPROC
3890  IF LEN(A$) < 8 OR LEN(A$) > 64 THEN PROCSEND(N, "A password has 8 to 64 characters." + NL$): ENDPROC
3895  PW$(N) = A$: ST(N) = 8
3900 ENDPROC
3905 DEF PROCAGAIN(N, A$)
3910  LOCAL P$
3915  P$ = PW$(N): PW$(N) = ""
3920  PROCUNHIDE(N)
3925  IF UPPER$(A$) = "/A" THEN PROCNONAME(N): ENDPROC
3930  IF A$ <> P$ THEN ST(N) = 7: PROCSEND(N, "The two are not the same." + NL$): ENDPROC
3935  SL$(N) = FNSALT$
3940  PROCHASH(N, P$, SL$(N), ITER)
3945  HJ(N) = 2: ST(N) = 9
3950 ENDPROC
3955 REM A part of the hash, or of the wait. GOT keeps the call of a caller who
3956 REM closed only their own side.
3958 DEF PROCWORK(N)
3960  GOT = 1
3962  IF HW(N) > TI THEN ENDPROC
3964  IF HW(N) > 0 THEN HW(N) = 0: ST(N) = 6: PROCPROMPT(N): ENDPROC
3966  PROCSLICE(N)
3968  IF KN(N) > 0 THEN ENDPROC
3970  IF HJ(N) = 1 THEN PROCCHECK(N, FNDIGEST$(N)) ELSE PROCNEWHASH(N, FNDIGEST$(N))
3972  RS = 1
3974  PROCPROMPT(N)
3976 ENDPROC
3978 DEF PROCCHECK(N, H$)
3979  LOCAL K
3980  PROCUREADY
3981  IF FAIL = 0 THEN K = FNUSER(NA$(N))
3982  IF K = 0 THEN PROCNOUSERS(N): PROCNONAME(N): ENDPROC
3983  IF H$ <> UH$(K) THEN PROCWRONG(N, K): ENDPROC
3984  IF UR(N) > 0 THEN TR(N) = 0: PROCADVICE(N, "keeps the old one.") ELSE PROCENTER(N, K)
3985 ENDPROC
3986 DEF PROCWRONG(N, K)
3987  WR(K) = WR(K) + 1: TR(N) = TR(N) + 1
3988  PROCLOG(N, "wrong password for " + NA$(N))
3989  IF TR(N) > 2 THEN PROCSEND(N, "That is not the password. Goodbye." + NL$): PROCEND(N): ENDPROC
3990  PROCSEND(N, "That is not the password." + NL$)
3991  HW(N) = TI + PWAIT: ST(N) = 9
3992 ENDPROC
3993 DEF PROCREGISTER(N, H$)
3994  PROCUREADY
3995  IF FAIL = 0 THEN IF FNUSER(NA$(N)) > 0 THEN PROCSEND(N, "The name " + NA$(N) + " was taken meanwhile." + NL$): PROCNONAME(N): ENDPROC
3996  PROCPUTUSER(NA$(N), TIME$, "U", ITER, SL$(N), H$)
3997  IF FAIL THEN PROCSEND(N, "The registration cannot be saved now." + NL$): PROCNONAME(N): ENDPROC
3998  WR(UNO) = 0: PROCLOG(N, "registered " + NA$(N))
3999  PROCENTER(N, UNO)
4000 ENDPROC
4005 REM The commands. C$ is in capitals.
4010 DEF PROCCOMMAND(N, C$)
4020  IF C$ = "" THEN ENDPROC
4025  LA$(N) = C$
4030  IF C$ = "?" THEN PROCHELP(N): ENDPROC
4040  IF C$ = "L" THEN PROCLIST(N): ENDPROC
4050  IF LEFT$(C$, 1) = "R" THEN PROCSHOW(N, FNWHOLE(TRIM$(MID$(C$, 2)))): ENDPROC
4052  IF LEFT$(C$, 1) = "F" THEN PROCFORUM(N, TRIM$(MID$(C$, 2))): ENDPROC
4060  IF C$ = "P" THEN PROCCOMPOSE(N): ENDPROC
4070  IF C$ = "Q" THEN PROCQUIT(N): ENDPROC
4075  IF C$ = "W" THEN PROCWHO(N): ENDPROC
4076  IF C$ = "C" THEN ST(N) = 6: ENDPROC
4080  PROCSEND(N, "There is no such command. Type ? for help." + NL$)
4090 ENDPROC
4100 DEF PROCHELP(N)
4110  PROCSEND(N, "L     List the latest " + STR$(LISTN) + " messages" + NL$)
4120  PROCSEND(N, "R n   Read message n" + NL$)
4130  PROCSEND(N, "P     Post a message" + NL$)
4132  PROCSEND(N, "F     List the forums" + NL$)
4133  PROCSEND(N, "F n   Go to forum n" + NL$)
4135  PROCSEND(N, "W     Who is on" + NL$)
4137  PROCSEND(N, "C     Change your password" + NL$)
4140  PROCSEND(N, "?     This help" + NL$)
4150  PROCSEND(N, "Q     Quit" + NL$)
4160 ENDPROC
4200 DEF PROCQUIT(N)
4210  PROCSEND(N, "Goodbye, " + NA$(N) + "." + NL$)
4220  PROCLOG(N, "quit")
4230  PROCEND(N)
4240 ENDPROC
4300 REM The latest messages, the last first, in rows of up to 79 characters
4310 DEF PROCLIST(N)
4320  LOCAL K, M
4330  PROCREADY
4340  IF FAIL THEN PROCNOCARD(N): ENDPROC
4350  IF MCNT(FM) = 0 THEN PROCSEND(N, "There are no messages yet. P posts one." + NL$): ENDPROC
4360  PROCSEND(N, "  No  Date              " + FNPAD$("Author", AMAX) + "  Subject" + NL$)
4370  M = MTOP(FM)
4380  DO WHILE M > 0 AND K < LISTN
4385   HNO = 0: FAIL = 0
4390   IF MP%(FM, M) > 0 THEN PROCHEAD(M)
4400   IF FAIL THEN PROCNOCARD(N): ENDPROC
4410   IF HNO > 0 THEN K = K + 1: PROCSEND(N, LEFT$(STR$(M, 4) + "  " + FNPAD$(HT$, 16) + "  " + FNPAD$(HA$, AMAX) + "  " + HS$, 79) + NL$)
4420   M = M - 1
4430  LOOP
4440 ENDPROC
4500 REM Message M, or -1 for what is no number
4510 DEF PROCSHOW(N, M)
4520  LOCAL K
4530  IF M < 0 THEN PROCSEND(N, "R needs the number of a message, as in R 1." + NL$): ENDPROC
4540  PROCFETCH(N, M)
4550  IF FAIL THEN PROCNOCARD(N): ENDPROC
4560  IF HNO = 0 THEN PROCSEND(N, "There is no message " + STR$(M) + "." + NL$): ENDPROC
4570  PROCLOG(N, "read message " + FNNUMBER$(M))
4580  PROCSEND(N, "Message " + STR$(M) + ", by " + HA$ + ", " + LEFT$(HT$, 16) + NL$)
4590  PROCSEND(N, "Subject: " + HS$ + NL$ + NL$)
4600  DO WHILE K < BN(N)
4610   K = K + 1: PROCSEND(N, BD$(N, K) + NL$)
4620  LOOP
4630 ENDPROC
4640 REM The hash of a new password, for a registration or a change
4645 DEF PROCNEWHASH(N, H$)
4650  LOCAL K
4655  IF UR(N) = 0 THEN PROCREGISTER(N, H$): ENDPROC
4660  PROCUREADY
4665  IF FAIL = 0 THEN K = FNUSER(NA$(N))
4670  IF K > 0 THEN PROCPUTUSER(NA$(N), UD$(K), UF$(K), ITER, SL$(N), H$)
4675  IF K = 0 OR FAIL THEN PROCSEND(N, "The password cannot be changed now." + NL$): PROCNONAME(N): ENDPROC
4680  ST(N) = 2: PROCLOG(N, "changed the password")
4685  PROCSEND(N, "The password is changed." + NL$)
4690 ENDPROC
4700 REM Who is on, without those who did not log in yet, and without addresses
4710 DEF PROCWHO(N)
4720  LOCAL I
4730  PROCSEND(N, FNPAD$("Name", AMAX) + "  Since     Idle   State" + NL$)
4740  FOR I = 1 TO NCH
4750   IF UP(I) AND ST(I) > 0 AND UR(I) > 0 THEN PROCSEND(N, FNPAD$(NA$(I), AMAX) + "  " + FNPAD$(SI$(I), 10) + FNPAD$(FNIDLE$(I), 7) + FNSTATE$(I) + NL$)
4760  NEXT I
4770 ENDPROC
4800 REM What the caller on channel I does, also for the sysop's screen
4810 DEF FNSTATE$(I)
4812  IF ST(I) > 4 THEN IF UR(I) > 0 THEN = "menu" ELSE = "name"
4814 = TRIM$(MID$("leavingname   menu   writingwriting", 7 * ST(I) + 1, 7))
4820 REM The minutes and seconds since the last input
4830 DEF FNIDLE$(I)
4840  LOCAL D
4850  D = INT((TI - TL(I)) / 1000000)
4860 = STR$(D DIV 60) + ":" + RIGHT$("0" + STR$(D MOD 60), 2)
4865 REM The number and name of forum F, or "" if there is no other
4867 DEF FNFORUM$(F)
4869  IF FCNT < 2 THEN = ""
4871 = STR$(F) + " " + FT$(F)
4873 REM A message's number for the log
4875 DEF FNNUMBER$(M)
4877  IF FCNT < 2 THEN = STR$(M)
4879 = STR$(FM) + "/" + STR$(M)
4881 REM The first forum that has a name
4883 DEF FNFIRST
4885  LOCAL F
4887  DO WHILE F < FMAX
4889   F = F + 1
4891   IF FT$(F) <> "" THEN = F
4893  LOOP
4895 = 1
4900 REM F, with the number A$ of a forum to go to
4905 DEF PROCFORUM(N, A$)
4910  LOCAL F
4915  IF A$ = "" THEN PROCFORUMLIST(N): ENDPROC
4920  F = FNWHOLE(A$)
4925  IF F < 0 THEN PROCSEND(N, "F needs the number of a forum, as in F 1." + NL$): ENDPROC
4930  IF F > 0 AND F <= FMAX THEN A$ = FT$(F) ELSE A$ = ""
4935  IF A$ = "" THEN PROCSEND(N, "There is no forum " + STR$(F) + "." + NL$): ENDPROC
4940  CF(N) = F: FM = F
4945  PROCREADY
4950  IF FAIL THEN PROCNOCARD(N) ELSE PROCSEND(N, A$ + ": " + FNCOUNT$ + NL$)
4955 ENDPROC
4960 DEF PROCFORUMLIST(N)
4965  LOCAL F, S$
4970  PROCSEND(N, "  No  Forum                           Messages" + NL$)
4975  FOR F = 1 TO FMAX
4980   IF WOK(F) THEN S$ = STR$(MCNT(F), 8) ELSE S$ = "       ?"
4985   IF FT$(F) <> "" THEN PROCSEND(N, STR$(F, 4) + "  " + FNPAD$(FT$(F), 32) + S$ + NL$)
4990  NEXT F
4995 ENDPROC
5000 REM A post. The card is tried first, before the caller writes the text.
5010 DEF PROCCOMPOSE(N)
5020  PROCREADY
5030  IF FAIL THEN PROCNOCARD(N): ENDPROC
5040  IF MTOP(FM) >= NMAX THEN PROCSEND(N, FT$(FM) + " is full." + NL$): ENDPROC
5050  ST(N) = 3
5060 ENDPROC
5100 DEF PROCSUBJECT(N, A$)
5110  IF A$ = "" OR UPPER$(A$) = "/A" THEN PROCDROP(N): ENDPROC
5120  SU$(N) = A$: BN(N) = 0: ST(N) = 4
5130  PROCSEND(N, "Up to " + STR$(BMAX) + " lines. A line with only . ends the message, /A drops it." + NL$)
5140 ENDPROC
5200 DEF PROCDROP(N)
5210  ST(N) = 2
5220  PROCSEND(N, "The message is dropped." + NL$)
5230 ENDPROC
5300 REM The last line that has room ends the message too. After a failure of
5310 REM the card the text is kept.
5320 DEF PROCBODY(N, A$)
5330  LOCAL C$
5340  C$ = UPPER$(TRIM$(A$))
5350  IF C$ = "/A" THEN PROCDROP(N): ENDPROC
5360  IF C$ <> "." THEN
5370   IF BN(N) >= BMAX THEN ENDPROC
5380   BN(N) = BN(N) + 1: BD$(N, BN(N)) = A$
5390   IF BN(N) < BMAX THEN ENDPROC
5400  ENDIF
5410  PROCPOST(N, NA$(N), SU$(N))
5420  IF FAIL THEN PROCSEND(N, "The message cannot be saved now. A . tries again, /A drops it." + NL$): ENDPROC
5430  ST(N) = 2
5440  PROCLOG(N, "posted message " + FNNUMBER$(HNO))
5450  PROCSEND(N, "Message " + STR$(HNO) + " is posted." + NL$)
5460 ENDPROC
6000 REM The terminal: the input of a new caller
6010 DEF PROCFRESH(N)
6020  IB$(N) = "": LN$(N) = "": CR(N) = 0: TN(N) = 0: UL(N) = 0
6030 ENDPROC
6100 REM Takes bytes up to the end of a line. GOT: there were some.
6110 REM WHOLE: 1 when LN$(N) is a whole line, which the caller of this empties.
6120 DEF PROCREAD(N)
6130  LOCAL A$, I
6140  WHOLE = 0
6150  IF IB$(N) = "" THEN IB$(N) = TCP$(N)
6160  A$ = IB$(N): GOT = LEN(A$) > 0
6170  DO WHILE I < LEN(A$) AND WHOLE = 0
6180   I = I + 1
6190   PROCTELNET(N, ASC(MID$(A$, I, 1)))
6200  LOOP
6210  IB$(N) = MID$(A$, I + 1)
6220 ENDPROC
6300 REM The telnet filter. TN: 0 text, 1 after IAC (255), 2 before the option
6310 REM of WILL, WONT, or DONT, 3 in a subnegotiation, 4 after IAC in it,
6315 REM 5 before the option of DO
6320 DEF PROCTELNET(N, C)
6330  ON TN(N) GOTO 6360, 6400, 6420, 6440, 6470
6340  IF C = 255 THEN TN(N) = 1 ELSE PROCDECODE(N, C)
6350 ENDPROC
6360 TN(N) = 0
6370 IF C = 250 THEN TN(N) = 3
6380 IF C > 250 AND C < 255 THEN TN(N) = 2
6385 IF C = 253 THEN TN(N) = 5
6390 ENDPROC
6400 TN(N) = 0
6410 ENDPROC
6420 IF C = 255 THEN TN(N) = 4
6430 ENDPROC
6440 IF C = 240 THEN TN(N) = 0 ELSE TN(N) = 3
6450 ENDPROC
6460 REM After a Ctrl-C, telnet shows nothing until DO TIMING-MARK has its WONT
6470 TN(N) = 0
6480 IF C = 6 THEN PROCRAW(N, CHR$(255) + CHR$(252) + CHR$(6))
6490 ENDPROC
6500 REM UTF-8 to ISO 8859-1. A character that has no code there is one ?, and
6510 REM a byte that is no UTF-8 is dropped.
6520 DEF PROCDECODE(N, C)
6530  IF C < 128 THEN UL(N) = 0: PROCEDIT(N, C): ENDPROC
6540  IF C < 192 THEN
6550   IF UL(N) = 0 THEN ENDPROC
6560   UL(N) = UL(N) - 1
6570   IF UL(N) > 0 THEN ENDPROC
6580   IF UB(N) < 0 THEN PROCEDIT(N, 63) ELSE PROCEDIT(N, C + UB(N))
6590  ENDPROC
6600 ENDIF
6610 UL(N) = 0: UB(N) = -1
6620 IF C = 194 THEN UL(N) = 1: UB(N) = 0
6630 IF C = 195 THEN UL(N) = 1: UB(N) = 64
6635 IF C >= 196 AND C < 224 THEN UL(N) = 1
6640 IF C >= 224 AND C < 240 THEN UL(N) = 2
6650 IF C >= 240 AND C < 245 THEN UL(N) = 3
6660 ENDPROC
6700 REM The line editor. A line ends in CR, LF, CR LF, or CR NUL.
6710 DEF PROCEDIT(N, C)
6720  LOCAL P
6730  P = CR(N): CR(N) = 0
6740  IF C = 13 THEN CR(N) = 1: WHOLE = 1: ENDPROC
6750  IF C = 10 THEN WHOLE = 1 - P: ENDPROC
6760  IF C = 8 OR C = 127 THEN
6770   IF LN$(N) <> "" THEN LN$(N) = LEFT$(LN$(N), LEN(LN$(N)) - 1)
6780  ENDPROC
6790 ENDIF
6800 REM The controls, also 128 to 159, could be escape sequences
6810 IF C < 32 OR C > 127 AND C < 160 THEN ENDPROC
6820 IF LEN(LN$(N)) < LMAX THEN LN$(N) = LN$(N) + CHR$(C)
6830 ENDPROC
6840 REM Adds the bytes of B$ to the queue, joined to its last string if they fit
6845 DEF PROCRAW(N, B$)
6850  IF OT(N) > OH(N) THEN
6855   IF LEN(OQ$(N, OT(N))) + LEN(B$) < 256 THEN OQ$(N, OT(N)) = OQ$(N, OT(N)) + B$: ENDPROC
6860  ENDIF
6865  OT(N) = OT(N) + 1: OQ$(N, OT(N)) = B$
6870 ENDPROC
6872 REM Sends what the channel takes now. The queue is empty when OT is 0.
6874 DEF PROCFLUSH(N)
6876  LOCAL A$, K
6878  DO WHILE OH(N) < OT(N)
6880   A$ = OQ$(N, OH(N) + 1)
6882   TCP SEND#N, A$, K
6884   IF K < LEN(A$) THEN OQ$(N, OH(N) + 1) = MID$(A$, K + 1): ENDPROC
6886   OH(N) = OH(N) + 1
6888  LOOP
6890  OH(N) = 0: OT(N) = 0
6892 ENDPROC
6900 REM Sends A$ in UTF-8, in parts that fit in a string with 2 bytes a letter
6910 DEF PROCSEND(N, A$)
6920  LOCAL B$, C, I, P
6930  IF A$ = "" THEN ENDPROC
6940  IF LEN(A$) > 127 THEN PROCSEND(N, LEFT$(A$, 127)): PROCSEND(N, MID$(A$, 128)): ENDPROC
6950  P = 1
6960  FOR I = 1 TO LEN(A$)
6970   C = ASC(MID$(A$, I, 1))
6980   IF C >= 160 THEN B$ = B$ + MID$(A$, P, I - P) + CHR$(192 + C DIV 64) + CHR$(128 + C MOD 64): P = I + 1
6985  NEXT I
6988  PROCRAW(N, B$ + MID$(A$, P))
6990 ENDPROC
7000 REM The store, of forum FM. FAIL is 1 after a procedure that the card did
7002 REM not let end. PROCSCAN reads the headers of its file into MP%. MTOP: the
7005 REM highest number, MDEL: the deleted ones, MCNT: the others, WOK: 1 when
7010 REM all were read, TORN: 1 when the file does not end in a LF
7020 DEF PROCSCAN
7025  LOCAL C, F$, H$, J, K, P, Q, S, D
7030  WOK(FM) = 0: MTOP(FM) = 0: MCNT(FM) = 0: MDEL(FM) = 0: TORN(FM) = 0: FAIL = 0: RM = 1
7035  FOR K = 1 TO NMAX: MP%(FM, K) = 0: NEXT K
7040  F$ = DIR$("", FNWALL$)
7045  DCLOSE
7050  IF FAIL THEN ENDPROC
7055  IF F$ = "" THEN WOK(FM) = 1: ENDPROC
7060  DOPEN#1, FNWALL$
7065  IF FAIL THEN ENDPROC
7070  S = LOF(1)
7075  REM Q: the last header, J: 1 when its bytes led to P
7080  DO WHILE P < S AND FAIL = 0
7085   SEEK#1, P
7090   LINE INPUT#1, H$
7095   PROCHEADER(H$)
7100   IF HNO > 0 THEN
7105    IF MP%(FM, HNO) > 0 THEN MCNT(FM) = MCNT(FM) - 1
7107    IF MP%(FM, HNO) < 0 THEN MDEL(FM) = MDEL(FM) - 1
7110    IF HD THEN MDEL(FM) = MDEL(FM) + 1: MP%(FM, HNO) = -P - 1 ELSE MCNT(FM) = MCNT(FM) + 1: MP%(FM, HNO) = P + 1
7115    IF HNO > MTOP(FM) THEN MTOP(FM) = HNO
7120    Q = P: P = P + LEN(H$) + 1 + HB: J = 1
7125   ELSE
7130    IF J = 0 THEN Q = P
7135    P = S + 1
7140   ENDIF
7145   IF P > S THEN
7150    IF D = 0 THEN PROCNOTE(FNWALL$ + " is damaged after message " + STR$(MTOP(FM)))
7155    D = 1: J = 0
7160    PROCFIND(Q + 1)
7165   ENDIF
7170  LOOP
7175  IF FAIL = 0 AND S > 0 THEN SEEK#1, S - 1: TORN(FM) = BGET(1) <> 10
7180  DCLOSE#1
7185  IF FAIL = 0 THEN WOK(FM) = 1
7190 ENDPROC
7200 REM Sets P to the next @ that starts a line, from byte F on, or to S. It
7205 REM goes by bytes, as lines do not tell whether they ended in CR LF.
7210 DEF PROCFIND(F)
7215  P = F: C = 0
7220  SEEK#1, P
7225  DO WHILE P < S AND FAIL = 0
7230   K = C: C = BGET(1)
7235   IF C = 64 AND K = 10 THEN ENDPROC
7240   P = P + 1
7245  LOOP
7250 ENDPROC
7300 REM Takes a header apart: HNO, its number, or 0 when it is none, HT$, the
7305 REM time, HA$, the author, HL and HB, the body's lines and bytes, and HS$
7307 REM HD: 1 for the record of a deleted message, which has no subject
7310 DEF PROCHEADER(H$)
7315  LOCAL I
7320  HNO = 0
7325  IF FNFIELDS(H$) = 0 THEN ENDPROC
7360  HT$ = HF$(2): HA$ = HF$(3): HS$ = HF$(0)
7365  HL = FNWHOLE(HF$(4)): HB = FNWHOLE(HF$(5)): I = FNWHOLE(HF$(1))
7367  IF HL = 0 AND HS$ = "" THEN HD = 1 ELSE HD = 0
7370  IF HL >= 0 AND HB >= 0 AND I <= NMAX AND I > 0 THEN HNO = I
7375 ENDPROC
7377 REM Whether A$ is a record, with its fields in HF$(1) to HF$(5), and the
7378 REM rest in HF$(0)
7380 DEF FNFIELDS(A$)
7382  LOCAL E, I, P
7384  IF LEFT$(A$, 3) <> "@1|" THEN = 0
7386  P = 4
7388  FOR I = 1 TO 5
7390   E = INSTR(A$, "|", P)
7392   IF E = 0 THEN = 0
7394   HF$(I) = MID$(A$, P, E - P): P = E + 1
7395  NEXT I
7396  HF$(0) = MID$(A$, P)
7398 = 1
7400 REM The whole number that A$ is, or -1
7405 DEF FNWHOLE(A$)
7410  LOCAL I
7415  IF A$ = "" OR LEN(A$) > 9 THEN = -1
7420  FOR I = 1 TO LEN(A$)
7425   IF INSTR("0123456789", MID$(A$, I, 1)) = 0 THEN = -1
7430  NEXT I
7435 = VAL(A$)
7450 REM The header of message M, also when it is deleted. HNO is 0 when there
7452 REM is none, or with FAIL.
7455 DEF PROCHEAD(M)
7460  PROCOPENAT(M)
7465  DCLOSE#1
7470 ENDPROC
7500 REM The header, and the body into BD$(N, 1) to BD$(N, BN(N)). A deleted
7502 REM message is none.
7505 DEF PROCFETCH(N, M)
7510  LOCAL A$
7515  BN(N) = 0
7520  PROCOPENAT(M)
7522  IF HNO > 0 THEN IF HD THEN HNO = 0
7525  IF HNO = 0 THEN DCLOSE#1: ENDPROC
7528  DO WHILE BN(N) < HL AND BN(N) < BMAX AND FAIL = 0
7530   IF EOF(1) THEN EXIT
7535   LINE INPUT#1, A$
7540   IF LEFT$(A$, 1) <> " " THEN EXIT
7545   BN(N) = BN(N) + 1: BD$(N, BN(N)) = MID$(A$, 2)
7550  LOOP
7555  DCLOSE#1
7558  IF FAIL THEN WOK(FM) = 0
7560 ENDPROC
7600 REM Leaves the file open after the header of message M
7605 DEF PROCOPENAT(M)
7610  LOCAL H$
7615  HNO = 0
7620  PROCREADY
7625  IF M < 1 OR M > MTOP(FM) THEN ENDPROC
7630  IF MP%(FM, M) = 0 THEN ENDPROC
7635  DOPEN#1, FNWALL$
7640  IF FAIL THEN WOK(FM) = 0: ENDPROC
7645  SEEK#1, ABS(MP%(FM, M)) - 1
7650  LINE INPUT#1, H$
7655  PROCHEADER(H$)
7660  REM Another message there: the file is not the one that was read
7665  IF HNO <> M THEN FAIL = 1
7670  IF FAIL THEN HNO = 0: WOK(FM) = 0
7675 ENDPROC
7680 REM Reads the wall again after a failure, or with another card
7685 DEF PROCREADY
7690  FAIL = 0
7692  IF WOK(FM) = 0 THEN PROCSCAN
7695 ENDPROC
7700 REM Appends a message with the body of BD$(N, 1) to BD$(N, BN(N)). A$, the
7705 REM author, has no |. HNO is its number, or 0 with FAIL.
7710 DEF PROCPOST(N, A$, S$)
7715  LOCAL B, K
7720  HNO = 0
7725  PROCREADY
7730  IF FAIL THEN ENDPROC
7735  IF MTOP(FM) >= NMAX THEN FAIL = 1: PROCNOTE(FNWALL$ + " is full"): ENDPROC
7740  DO WHILE K < BN(N)
7745   K = K + 1: B = B + LEN(BD$(N, K)) + 2
7750  LOOP
7755  PROCRECORD(N, "@1|" + STR$(MTOP(FM) + 1) + "|" + TIME$ + "|" + A$ + "|" + STR$(BN(N)) + "|" + STR$(B) + "|" + S$, BN(N))
7760  IF FAIL THEN ENDPROC
7765  MTOP(FM) = MTOP(FM) + 1: MCNT(FM) = MCNT(FM) + 1: MP%(FM, MTOP(FM)) = HP + 1: HNO = MTOP(FM)
7770 ENDPROC
7800 REM Appends the header H$ and L lines of row N at the offset HP
7805 DEF PROCRECORD(N, H$, L)
7810  LOCAL K
7815  RM = 1
7820  APPEND#1, FNWALL$
7825  IF FAIL THEN WOK(FM) = 0: ENDPROC
7830  IF TORN(FM) THEN PRINT#1
7835  TORN(FM) = 0: HP = LOF(1)
7840  PRINT#1, H$
7845  DO WHILE K < L AND FAIL = 0
7850   K = K + 1
7855   PRINT#1, " "; BD$(N, K)
7860  LOOP
7865  DCLOSE#1
7870  REM A part of it may be in the file, so the next use reads the file again
7875  IF FAIL THEN WOK(FM) = 0
7880 ENDPROC
7900 REM Deletes message M, by a record that has its date and author, and no
7905 REM text. HNO is 0 when there is none, or with FAIL.
7910 DEF PROCDELETE(M)
7915  PROCHEAD(M)
7920  IF HNO > 0 THEN IF HD THEN HNO = 0
7925  IF HNO = 0 THEN ENDPROC
7930  PROCRECORD(0, "@1|" + STR$(M) + "|" + HT$ + "|" + HA$ + "|0|0|", 0)
7935  IF FAIL THEN HNO = 0: ENDPROC
7940  MCNT(FM) = MCNT(FM) - 1: MDEL(FM) = MDEL(FM) + 1: MP%(FM, M) = -HP - 1
7945 ENDPROC
7950 REM Reads the forums' list, NUMBER|NAME, whose last line of a number counts,
7951 REM and then all their messages. Without the list there is only the wall.
7952 DEF PROCFORUMS
7953  LOCAL A$, D, F$, I, K
7954  FAIL = 0: FT$(1) = "The wall"
7955  F$ = DIR$("", FORUM$)
7956  DCLOSE
7957  IF FAIL = 0 AND F$ <> "" THEN DOPEN#1, FORUM$
7958  DO WHILE FAIL = 0 AND F$ <> ""
7959   IF EOF(1) THEN EXIT
7960   K = K + 1: I = 1
7961   LINE INPUT#1, A$
7962   IF FAIL = 0 THEN I = FNFORUM(A$)
7963   IF I = 0 AND D = 0 THEN D = 1: PROCNOTE(FORUM$ + " is damaged in line " + STR$(K))
7964  LOOP
7965  DCLOSE
7966  IF FAIL THEN PROCNOTE(FORUM$ + " cannot be read")
7967  K = 0
7968  FOR I = 1 TO FMAX
7969   IF FAIL THEN FT$(I) = ""
7970   IF FT$(I) <> "" THEN K = K + 1
7971  NEXT I
7972  IF K = 0 THEN FT$(1) = "The wall": K = 1
7973  FOR FM = FMAX TO 1 STEP -1
7974   IF FT$(FM) <> "" THEN PROCSCAN
7975  NEXT FM
7976  FCNT = K: FM = FNFIRST: SF = FM
7977 ENDPROC
7978 REM Takes a line of the list, and is 0 for a damaged one
7979 DEF FNFORUM(A$)
7980  LOCAL F, I
7981  IF TRIM$(A$) = "" THEN = 1
7982  F = FNWHOLE(LEFT$(A$, 1)): A$ = TRIM$(MID$(A$, 2))
7983  IF F < 1 OR F > FMAX OR LEFT$(A$, 1) <> "|" THEN = 0
7984  A$ = TRIM$(MID$(A$, 2))
7985  IF LEN(A$) > 30 THEN = 0
7986  DO WHILE I < LEN(A$)
7987   I = I + 1
7988   IF (ASC(MID$(A$, I, 1)) AND 127) < 32 THEN = 0
7989  LOOP
7990  FT$(F) = A$
7991 = 1
7993 REM The file of forum FM
7994 DEF FNWALL$
7995  IF FM = 1 THEN = WALL$
7996 = FPRE$ + "0" + STR$(FM) + ".MSG"
8000 REM The log: the time, the channel, the caller. N is 0 for the sysop.
8010 DEF PROCLOG(N, A$)
8020  IF N = 0 THEN PROCADD("-  " + FNPAD$("sysop", 15) + "  " + A$) ELSE PROCADD(STR$(N) + "  " + FNPAD$(AD$(N), 15) + "  " + A$)
8030  IF SCRN = 0 AND N > 0 THEN PRINT MID$(LG$(LT MOD LGN), 12)
8040 ENDPROC
8100 REM A remark of the server's own
8110 DEF PROCNOTE(A$)
8120  PROCADD("-  " + FNPAD$("board", 15) + "  " + A$)
8130  IF SCRN = 0 THEN PRINT A$
8140 ENDPROC
8200 DEF PROCADD(A$)
8210  LT = LT + 1: LG$(LT MOD LGN) = FNPAD$(TIME$, 19) + "  " + A$: RL = 1
8220 ENDPROC
8230 DEF PROCSTARTLOG: PROCADD("-  " + FNPAD$("board", 15) + "  started, " + VER$): ENDPROC
8290 REM A$ in K characters
8300 DEF FNPAD$(A$, K) = LEFT$(A$ + STRING$(K, " "), K)
8400 REM Writes the new lines to the log file, W microseconds after the last
8405 REM write or later. After a failure the next try is a minute later, and
8410 REM QUIET keeps the errors out of the log.
8420 DEF PROCSAVELOG(W)
8430  LOCAL K
8440  IF LW = LT OR LOGF$ = "" OR TI - TW < W THEN ENDPROC
8450  TW = TI: QUIET = 1: FAIL = 0: K = LW
8460  APPEND#1, LOGF$
8470  IF FAIL = 0 THEN
8480   IF LT - K > LGN THEN PRINT#1, "("; LT - K - LGN; " lines are lost)": K = LT - LGN
8490   DO WHILE K < LT AND FAIL = 0
8500    K = K + 1: PRINT#1, LG$(K MOD LGN)
8510   LOOP
8520   DCLOSE#1
8530  ENDIF
8540  QUIET = 0
8550  IF FAIL = 0 THEN LW = LT: LERR = 0: WT = 1000000: ENDPROC
8560  WT = 60000000
8570  IF LERR = 0 THEN LERR = 1: PROCNOTE(LOGF$ + " cannot be written")
8580 ENDPROC
8600 REM The board's IP address
8610 DEF FNIP$
8620  LOCAL A
8630  A = PEEK(0xFFFFFFB0)
8640 = STR$((A >> 24) AND 255) + "." + STR$((A >> 16) AND 255) + "." + STR$((A >> 8) AND 255) + "." + STR$(A AND 255)
8700 REM The users' store. UCNT: the users, UOK: 1 when all were read, UTORN: 1
8702 REM when the file does not end in a LF. UNO is the user of the last record,
8704 REM 0 for a bad one, and -1 for one too many. FAIL is as in the store. A
8706 REM file that cannot be read is not an empty one, or anyone could register
8708 REM a name that is taken.
8710 DEF PROCUSERS
8715  LOCAL A$, D, F$, K, S
8720  UOK = 0: UTORN = 0: FAIL = 0
8725  F$ = DIR$("", USER$)
8730  DCLOSE
8735  IF FAIL = 0 AND F$ = "" AND UCNT = 0 THEN UOK = 1: ENDPROC
8740  IF FAIL = 0 THEN DOPEN#1, USER$
8745  IF FAIL THEN PROCNOTE("The users cannot be read"): ENDPROC
8750  UCNT = 0
8755  DO WHILE FAIL = 0
8760   IF EOF(1) THEN EXIT
8765   K = K + 1
8770   LINE INPUT#1, A$
8775   IF FAIL = 0 THEN PROCUSER(A$)
8780   IF UNO < 1 AND D = 0 THEN D = 1: PROCNOTE(USER$ + FNWRONG$(K))
8785  LOOP
8790  S = LOF(1)
8795  IF FAIL = 0 AND S > 0 THEN SEEK#1, S - 1: UTORN = BGET(1) <> 10
8800  DCLOSE#1
8805  IF FAIL THEN PROCNOTE("The users cannot be read") ELSE UOK = 1
8810 ENDPROC
8815 DEF FNWRONG$(K)
8820  IF UNO < 0 THEN = " has more than " + STR$(UMAX) + " users"
8825 = " is damaged in line " + STR$(K)
8830 REM Takes a record: a new user, or a change of one
8835 DEF PROCUSER(A$)
8840  LOCAL I
8845  UNO = 0
8850  IF FNFIELDS(A$) = 0 THEN ENDPROC
8855  I = FNWHOLE(HF$(4))
8860  IF HF$(1) = "" OR I < 1 OR HF$(3) <> "U" AND HF$(3) <> "L" THEN ENDPROC
8865  IF FNHEX(HF$(5), 32) = 0 OR FNHEX(HF$(0), 64) = 0 THEN ENDPROC
8870  UNO = FNUSER(HF$(1))
8875  IF UNO = 0 AND UCNT >= UMAX THEN UNO = -1: ENDPROC
8880  IF UNO = 0 THEN UCNT = UCNT + 1: UNO = UCNT
8885  UN$(UNO) = HF$(1): UD$(UNO) = HF$(2): UF$(UNO) = HF$(3)
8890  UI(UNO) = I: US$(UNO) = HF$(5): UH$(UNO) = HF$(0)
8895 ENDPROC
8900 REM Whether A$ is K hex digits, in capitals
8902 DEF FNHEX(A$, K)
8904  LOCAL I
8906  IF LEN(A$) <> K THEN = 0
8908  FOR I = 1 TO K STEP 8
8910   IF HEX$(FNWORD(MID$(A$, I, 8))) <> MID$(A$, I, 8) THEN = 0
8912  NEXT I
8914 = 1
8916 REM The number of the user A$, or 0. A FOR would run once with no users.
8918 DEF FNUSER(A$)
8920  LOCAL I
8922  DO WHILE I < UCNT
8924   I = I + 1
8925   IF UN$(I) = A$ THEN = I
8926  LOOP
8928 = 0
8930 REM Reads the users again after a failure
8932 DEF PROCUREADY
8934  FAIL = 0
8936  IF UOK = 0 THEN PROCUSERS
8938 ENDPROC
8940 REM Writes a record, for a new user A$ or a change. UNO is the user, or 0
8942 REM with FAIL. I, S$, and H$ are the hash's iterations and salt, and the hash.
8944 DEF PROCPUTUSER(A$, D$, F$, I, S$, H$)
8946  PROCUREADY
8948  UNO = 0
8950  IF FAIL THEN ENDPROC
8952  IF FNUSER(A$) = 0 AND UCNT >= UMAX THEN FAIL = 1: PROCNOTE(USER$ + " is full"): ENDPROC
8954  APPEND#1, USER$
8956  IF FAIL THEN UOK = 0: ENDPROC
8958  IF UTORN THEN PRINT#1
8960  UTORN = 0: A$ = "@1|" + A$ + "|" + D$ + "|" + F$ + "|" + STR$(I) + "|" + S$ + "|" + H$
8962  PRINT#1, A$
8964  DCLOSE#1
8966  REM A part of it may be in the file, so the next use reads the file again
8968  IF FAIL THEN UOK = 0: ENDPROC
8970  PROCUSER(A$)
8972 ENDPROC
8974 REM A word of the board's random numbers, or of RND where that reads 0
8976 DEF FNRANDOM
8978  LOCAL X
8980  X = PEEK(0xFFFFFF52)
8982  IF X = 0 THEN = INT(RND(1) * 2 ^ 32) - 2 ^ 31
8983 = X
8984 DEF FNSALT$
8985  LOCAL A$, K
8986  K = RND(0)
8987  FOR K = 1 TO 4: A$ = A$ + HEX$(FNRANDOM): NEXT K
8988 = A$
8990 REM 10 letters and digits, without those that look alike
8992 DEF FNPASSWORD$
8993  LOCAL A$, K
8994  K = RND(0)
8995  FOR K = 1 TO 10: A$ = A$ + MID$("abcdefghjkmnpqrstuvwxyz23456789", (FNRANDOM AND 0x7FFFFFFF) MOD 31 + 1, 1): NEXT K
8996 = A$
9000 REM The error handler. It never touches the card, as an error in it
9010 REM stops the program. A failure of the card or the network has a DS$.
9020 FAIL = 1
9030 IF ER = 4 OR ER = 5 OR ER = 112 OR ER = 113 THEN E$ = DS$ ELSE E$ = ERR$(ER)
9040 IF QUIET = 0 THEN PROCNOTE(E$ + " in " + STR$(EL))
9050 REM RUN drops the caller, and reads the card again
9060 IF TI - ET > ETIME THEN ET = TI: EC = 0
9070 EC = EC + 1
9080 IF EC > EMAX THEN PROCNOTE("Too many errors, the server starts again"): RUN
9090 RESUME NEXT
9200 REM The hash of a password: PBKDF2 with HMAC-SHA-256, of 32 bytes. Row N
9205 REM is a channel, or 0 for the sysop. PROCHASH starts it, with the password
9210 REM P$ of up to 64 characters, the salt S$ of 32 hex digits, and I
9215 REM iterations, and PROCSLICE goes on until KN(N) is 0. FNDIGEST$ is it.
9220 DEF PROCHASH(N, P$, S$, I)
9225  LOCAL J, K
9230  PROCPAD(P$, 0x36363636)
9235  FOR K = 0 TO 7: KI%(N, K) = SH%(K): NEXT K
9240  PROCPAD(P$, 0x5C5C5C5C)
9245  FOR K = 0 TO 7: KO%(N, K) = SH%(K): NEXT K
9250  REM The first iteration: the salt and the number 1, with the inner key
9255  FOR K = 0 TO 15: SW%(K) = 0: NEXT K
9260  FOR K = 0 TO 3: SW%(K) = FNWORD(MID$(S$, 8 * K + 1, 8)): NEXT K
9265  SW%(4) = 1: SW%(5) = 0x80000000: SW%(15) = 672
9270  FOR K = 0 TO 7: SH%(K) = KI%(N, K): NEXT K
9275  J = FNSHA(N, 0)
9280  REM and its digest, with the outer key
9285  FOR K = 0 TO 7: SW%(K) = SH%(K): SH%(K) = KO%(N, K): NEXT K
9290  PROCPADDING
9295  J = FNSHA(N, 0)
9300  FOR K = 0 TO 7: KU%(N, K) = SH%(K): KT%(N, K) = SH%(K): NEXT K
9305  KN(N) = I - 1
9310 ENDPROC
9315 REM Iterations for up to about 10 ms, and one at least
9320 DEF PROCSLICE(N)
9325  LOCAL J, T
9330  T = TI: PROCPADDING
9335  DO WHILE KN(N) > 0 AND TI - T < 8000
9345   J = FNSHA(N, 1): KN(N) = KN(N) - 1
9350  LOOP
9355 ENDPROC
9360 DEF FNDIGEST$(N)
9365  LOCAL A$, K
9370  FOR K = 0 TO 7: A$ = A$ + HEX$(KT%(N, K)): NEXT K
9375 = A$
9380 REM The state after the password's block, each byte of it XOR X's
9385 DEF PROCPAD(P$, X)
9390  LOCAL J, K
9395  P$ = P$ + STRING$(64 - LEN(P$), CHR$(0))
9400  FOR K = 0 TO 15
9405   J = 4 * K + 1
9410   SW%(K) = X XOR (ASC(MID$(P$, J, 1)) << 24 OR ASC(MID$(P$, J + 1, 1)) << 16 OR ASC(MID$(P$, J + 2, 1)) << 8 OR ASC(MID$(P$, J + 3, 1)))
9415  NEXT K
9420  FOR K = 0 TO 7: SH%(K) = SI%(K): NEXT K
9425  J = FNSHA(0, 0)
9430 ENDPROC
9435 REM The rest of a block after a digest: the end, and the bits with the key's
9440 DEF PROCPADDING
9445  LOCAL K
9450  SW%(8) = 0x80000000: SW%(15) = 768
9455  FOR K = 9 TO 14: SW%(K) = 0: NEXT K
9460 ENDPROC
9465 REM The word of 8 hex digits
9470 DEF FNWORD(A$)
9475  LOCAL X
9480  X = VAL("0x" + A$)
9485  IF X >= 2 ^ 31 THEN X = X - 2 ^ 32
9490 = X
9495 REM SHA-256's constants. COMPILE came with V3.4: without it the same lines
9500 REM run, at about a tenth of the speed, and COMPILE is a Syntax error, 11.
9505 DEF PROCSTARTHASH
9510  LOCAL A$, K
9515  RESTORE 9780
9520  FOR K = 0 TO 7: READ A$: SI%(K) = FNWORD(A$): NEXT K
9525  FOR K = 0 TO 63: READ A$: SK%(K) = FNWORD(A$): NEXT K
9530  QUIET = 1: FAIL = 0
9535  COMPILE FNSHA
9540  QUIET = 0
9541  IF FAIL THEN IF ER <> 11 THEN PROCNOTE("The hash is slow: " + ERR$(ER))
9542  FAIL = 0: EC = 0
9545 ENDPROC
9550 REM SHA-256 of the block SW%(0) to SW%(15), from the state SH% to the next.
9555 REM With XM% = 1 it is an iteration of row XN%: it takes KU% with the inner
9560 REM key, then that digest with the outer one, which is the new KU%, and
9565 REM adds it to KT%. It calls nothing and has no LOCAL, for COMPILE.
9566 REM SHA-256 adds modulo 2^32, which BASIC does not: a sum too large for a
9567 REM word is an error in a variable with %. So XQ has the whole sum, and less
9568 REM the nearest multiple of 2^32, 4294967296, it is a word with its sign.
9570 DEF FNSHA(XN%, XM%)
9575  XP% = XM%
9580  IF XM% = 1 THEN
9585   FOR XI% = 0 TO 7: SW%(XI%) = KU%(XN%, XI%): SH%(XI%) = KI%(XN%, XI%): NEXT XI%
9590  ENDIF
9595  DO
9600   FOR XI% = 16 TO 63
9605    XA% = SW%(XI% - 15): XE% = SW%(XI% - 2)
9610    XS% = (XA% >> 7 OR XA% << 25) XOR (XA% >> 18 OR XA% << 14) XOR XA% >> 3
9615    XT% = (XE% >> 17 OR XE% << 15) XOR (XE% >> 19 OR XE% << 13) XOR XE% >> 10
9620    XQ = SW%(XI% - 16) + XS% + SW%(XI% - 7) + XT%
9625    SW%(XI%) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
9630   NEXT XI%
9635   XA% = SH%(0): XB% = SH%(1): XC% = SH%(2): XD% = SH%(3)
9640   XE% = SH%(4): XF% = SH%(5): XG% = SH%(6): XH% = SH%(7)
9645   FOR XI% = 0 TO 63
9650    XS% = (XE% >> 6 OR XE% << 26) XOR (XE% >> 11 OR XE% << 21) XOR (XE% >> 25 OR XE% << 7)
9655    XQ = XH% + XS% + (XG% XOR XE% AND (XF% XOR XG%)) + SK%(XI%) + SW%(XI%)
9660    XS% = (XA% >> 2 OR XA% << 30) XOR (XA% >> 13 OR XA% << 19) XOR (XA% >> 22 OR XA% << 10)
9665    XR = XQ + XS% + (XA% AND XB% OR XC% AND (XA% OR XB%))
9670    XQ = XQ + XD%
9675    XH% = XG%: XG% = XF%: XF% = XE%: XE% = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
9680    XD% = XC%: XC% = XB%: XB% = XA%: XA% = XR - INT(XR / 4294967296 + 0.5) * 4294967296
9685   NEXT XI%
9690   XQ = SH%(0) + XA%: SH%(0) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
9695   XQ = SH%(1) + XB%: SH%(1) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
9700   XQ = SH%(2) + XC%: SH%(2) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
9705   XQ = SH%(3) + XD%: SH%(3) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
9710   XQ = SH%(4) + XE%: SH%(4) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
9715   XQ = SH%(5) + XF%: SH%(5) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
9720   XQ = SH%(6) + XG%: SH%(6) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
9725   XQ = SH%(7) + XH%: SH%(7) = XQ - INT(XQ / 4294967296 + 0.5) * 4294967296
9730   IF XP% = 0 THEN EXIT
9735   REM The inner digest: its block again with the outer key
9740   XP% = 0
9745   FOR XI% = 0 TO 7: SW%(XI%) = SH%(XI%): SH%(XI%) = KO%(XN%, XI%): NEXT XI%
9750  LOOP
9755  IF XM% = 1 THEN
9760   FOR XI% = 0 TO 7: KU%(XN%, XI%) = SH%(XI%): KT%(XN%, XI%) = KT%(XN%, XI%) XOR SH%(XI%): NEXT XI%
9765  ENDIF
9770 = 0
9775 REM The first state, and the constants of the 64 rounds
9780 DATA 6A09E667, BB67AE85, 3C6EF372, A54FF53A, 510E527F, 9B05688C, 1F83D9AB, 5BE0CD19
9785 DATA 428A2F98, 71374491, B5C0FBCF, E9B5DBA5, 3956C25B, 59F111F1, 923F82A4, AB1C5ED5
9790 DATA D807AA98, 12835B01, 243185BE, 550C7DC3, 72BE5D74, 80DEB1FE, 9BDC06A7, C19BF174
9795 DATA E49B69C1, EFBE4786, 0FC19DC6, 240CA1CC, 2DE92C6F, 4A7484AA, 5CB0A9DC, 76F988DA
9800 DATA 983E5152, A831C66D, B00327C8, BF597FC7, C6E00BF3, D5A79147, 06CA6351, 14292967
9805 DATA 27B70A85, 2E1B2138, 4D2C6DFC, 53380D13, 650A7354, 766A0ABB, 81C2C92E, 92722C85
9810 DATA A2BFE8A1, A81A664B, C24B8B70, C76C51A3, D192E819, D6990624, F40E3585, 106AA070
9815 DATA 19A4C116, 1E376C08, 2748774C, 34B0BCB5, 391C0CB3, 4ED8AA4A, 5B9CCA4F, 682E6FF3
9820 DATA 748F82EE, 78A5636F, 84C87814, 8CC70208, 90BEFFFA, A4506CEB, BEF9A3F7, C67178F2

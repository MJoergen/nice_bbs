  10 REM nice_bbs, a bulletin board system for the NICE platform (PLAN.md).
  20 REM It needs NiceMon V3.3.1 or later. RUN "BBS/BBS" starts it, and Q on
  30 REM the keyboard stops it.
  40 REM The settings. A line typed after a LOAD changes one for the run.
 100 VER$ = "V0.1"
 110 PORT = 2323
 120 REM The microseconds that a closing channel gets before it is reset
 130 TCLOSE = 5000000
 140 REM The channels, whose sessions are in arrays indexed by the channel
 150 NCH = 1
 160 REM The characters of a line of input, whose rest is dropped
 170 LMAX = 78
 180 NL$ = CHR$(13) + CHR$(10)
 200 REM UP: 1 while the channel has a caller. AD$: the caller's address.
 210 REM TC: when the close began.
 220 DIM UP(NCH), AD$(NCH), TC(NCH)
 230 REM The input. IB$: bytes not looked at yet. LN$: the line so far.
 240 REM CR: 1 after a CR. TN: the state of the telnet filter. UL, UB: the
 250 REM bytes of a letter in UTF-8 still to come, and what its last one adds.
 260 DIM IB$(NCH), LN$(NCH), CR(NCH), TN(NCH), UL(NCH), UB(NCH)
 300 PRINT "NICE BBS "; VER$
 310 IF PEEK(0xFFFFFFB0) = 0 THEN DHCP
 320 IF PEEK(0xFFFFFFB0) = 0 THEN PRINT "The BBS needs an IP address": END
 330 PRINT "Port "; PORT; ", Q stops the server"
 400 REM The main loop: a key of the sysop, and a visit to every channel
 410 DO
 420  GET K$
 430  IF K$ = "q" OR K$ = "Q" THEN EXIT
 440  FOR N = 1 TO NCH: PROCCHAN(N): NEXT N
 450 LOOP
 460 TCP CLOSE
 470 PRINT "The server is stopped"
 480 END
1000 REM Connections: what channel N needs in its TCPSTATE
1010 DEF PROCCHAN(N)
1020  LOCAL S
1030  S = TCPSTATE(N)
1040 IF S = 0 THEN PROCLISTEN(N): ENDPROC
1050 REM State 1 is a caller whose handshake is not done
1060 IF S = 5 OR S = 1 THEN ENDPROC
1070 IF S = 4 THEN PROCCLOSING(N): ENDPROC
1080 REM A caller who hangs up at once is first seen in state 3, not 2
1090 IF S > 0 AND UP(N) = 0 THEN PROCOPEN(N)
1100 REM A handshake or a close that failed had no caller
1110 IF UP(N) = 0 THEN PROCCLOSE(N): ENDPROC
1120 PROCINPUT(N)
1130 IF S = 2 THEN ENDPROC
1140 REM The peer closed, and no more bytes come: the rest, then the close
1150 DO WHILE GOT: PROCINPUT(N): LOOP
1160 IF S = 3 THEN PROCLOG(N, "hung up") ELSE PROCLOG(N, "lost, error " + STR$(-S))
1170 PROCCLOSE(N)
1180 ENDPROC
1200 DEF PROCLISTEN(N)
1210  UP(N) = 0
1220  TCP LISTEN#N, PORT
1230 ENDPROC
1300 DEF PROCOPEN(N)
1310  UP(N) = 1: AD$(N) = TCPIP$(N)
1320  PROCLOG(N, "connected")
1330  PROCFRESH(N)
1340  PROCBANNER(N)
1350 ENDPROC
1400 DEF PROCCLOSE(N)
1410  UP(N) = 0: TC(N) = TI
1420  TCP CLOSE#N
1430 ENDPROC
1500 REM A peer that vanished would hold the channel for 2 minutes
1510 DEF PROCCLOSING(N)
1520 IF TI - TC(N) < TCLOSE THEN ENDPROC
1530 TCP CLOSE#N, 1
1540 PROCLOG(N, "gone, reset")
1550 ENDPROC
3000 REM The session
3010 DEF PROCBANNER(N)
3020  PROCSEND(N, NL$ + "NICE BBS " + VER$ + NL$)
3030  PROCSEND(N, "A bulletin board in BASIC on a MEGA65" + NL$ + NL$)
3040 ENDPROC
3100 REM One line at most in each visit, so that no caller holds the loop
3110 DEF PROCINPUT(N)
3120  LOCAL A$
3130  PROCREAD(N)
3140 IF WHOLE = 0 THEN ENDPROC
3150 A$ = LN$(N): LN$(N) = ""
3160 PROCLINE(N, A$)
3170 ENDPROC
3200 REM A line of the caller, which goes back as it was understood
3210 DEF PROCLINE(N, A$)
3220  PROCSEND(N, A$ + NL$)
3230 ENDPROC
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
6530 IF C < 128 THEN UL(N) = 0: PROCEDIT(N, C): ENDPROC
6540 IF C < 192 THEN
6550 IF UL(N) = 0 THEN ENDPROC
6560 UL(N) = UL(N) - 1
6570 IF UL(N) > 0 THEN ENDPROC
6580 IF UB(N) < 0 THEN PROCEDIT(N, 63) ELSE PROCEDIT(N, C + UB(N))
6590 ENDPROC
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
6740 IF C = 13 THEN CR(N) = 1: WHOLE = 1: ENDPROC
6750 IF C = 10 THEN WHOLE = 1 - P: ENDPROC
6760 IF C = 8 OR C = 127 THEN
6770  IF LN$(N) <> "" THEN LN$(N) = LEFT$(LN$(N), LEN(LN$(N)) - 1)
6780 ENDPROC
6790 ENDIF
6800 REM The controls, also 128 to 159, could be escape sequences
6810 IF C < 32 OR C > 127 AND C < 160 THEN ENDPROC
6820 IF LEN(LN$(N)) < LMAX THEN LN$(N) = LN$(N) + CHR$(C)
6830 ENDPROC
6900 REM Sends A$ in UTF-8, in parts that fit in a string with 2 bytes a letter
6910 DEF PROCSEND(N, A$)
6920  LOCAL B$, C, I, P
6930 IF A$ = "" THEN ENDPROC
6940 IF LEN(A$) > 127 THEN PROCSEND(N, LEFT$(A$, 127)): PROCSEND(N, MID$(A$, 128)): ENDPROC
6950 P = 1
6960 FOR I = 1 TO LEN(A$)
6970  C = ASC(MID$(A$, I, 1))
6980  IF C >= 160 THEN B$ = B$ + MID$(A$, P, I - P) + CHR$(192 + C DIV 64) + CHR$(128 + C MOD 64): P = I + 1
6985 NEXT I
6988 PROCRAW(N, B$ + MID$(A$, P))
6990 ENDPROC
6992 REM Sends the bytes of B$ as they are
6994 DEF PROCRAW(N, B$)
6996  TCP SEND#N, B$
6998 ENDPROC
8000 REM The log on the board's screen: the time, the channel, the caller
8010 DEF PROCLOG(N, A$)
8020  PRINT RIGHT$(TIME$, 8); "  "; N; "  "; LEFT$(AD$(N) + STRING$(15, " "), 15); "  "; A$
8030 ENDPROC

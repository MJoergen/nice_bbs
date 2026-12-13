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
 185 REM The wall's file, the highest number of a message, and the most lines
 186 REM of a body
 190 WALL$ = "WALL.MSG": NMAX = 5000: BMAX = 20
 200 REM UP: 1 while the channel has a caller. AD$: the caller's address.
 210 REM TC: when the close began.
 220 DIM UP(NCH), AD$(NCH), TC(NCH)
 230 REM The input. IB$: bytes not looked at yet. LN$: the line so far.
 240 REM CR: 1 after a CR. TN: the state of the telnet filter. UL, UB: the
 250 REM bytes of a letter in UTF-8 still to come, and what its last one adds.
 260 DIM IB$(NCH), LN$(NCH), CR(NCH), TN(NCH), UL(NCH), UB(NCH)
 270 REM The wall. MP%: the offset of each message in the file plus 1, or 0.
 275 REM BN, BD$: the lines of a body, which channel N writes or reads
 280 DIM MP%(NMAX), BN(NCH), BD$(NCH, BMAX), HF$(5)
 300 PRINT "NICE BBS "; VER$
 310 IF PEEK(0xFFFFFFB0) = 0 THEN DHCP
 320 IF PEEK(0xFFFFFFB0) = 0 THEN PRINT "The BBS needs an IP address": END
 325 TRAP 9000
 326 PROCSCAN
 327 IF WOK THEN PRINT "Messages: "; MCNT ELSE PRINT "The messages cannot be read"
 330 PRINT "Port "; PORT; ", Q stops the server"
 400 REM The main loop: a key of the sysop, and a visit to every channel.
 405 REM BASIC looks for CTRL-C now and then only, so GET mostly takes it
 410 DO
 420  GET K$
 430  IF K$ = "q" OR K$ = "Q" OR K$ = CHR$(3) THEN EXIT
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
3005 REM GNU telnet drops a byte of a typed letter until it has DO BINARY
3010 DEF PROCBANNER(N)
3015  PROCRAW(N, CHR$(255) + CHR$(253) + CHR$(0))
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
7000 REM The store. FAIL is 1 after a procedure that the card did not let end.
7005 REM Reads the headers of the wall into MP%. MTOP: the highest number,
7010 REM MCNT: the messages, WOK: 1 when all were read, TORN: 1 when the file
7015 REM does not end in a LF
7020 DEF PROCSCAN
7025  LOCAL C, F$, H$, J, K, P, Q, S, D
7030  WOK = 0: MTOP = 0: MCNT = 0: TORN = 0: FAIL = 0
7035  FOR K = 1 TO NMAX: MP%(K) = 0: NEXT K
7040  F$ = DIR$("", WALL$)
7045  DCLOSE
7050 IF FAIL THEN ENDPROC
7055 IF F$ = "" THEN WOK = 1: ENDPROC
7060 DOPEN#1, WALL$
7065 IF FAIL THEN ENDPROC
7070 S = LOF(1)
7075 REM Q: the last header, J: 1 when its bytes led to P
7080 DO WHILE P < S AND FAIL = 0
7085  SEEK#1, P
7090  LINE INPUT#1, H$
7095  PROCHEADER(H$)
7100  IF HNO > 0 THEN
7105   IF MP%(HNO) = 0 THEN MCNT = MCNT + 1
7110   MP%(HNO) = P + 1
7115   IF HNO > MTOP THEN MTOP = HNO
7120   Q = P: P = P + LEN(H$) + 1 + HB: J = 1
7125  ELSE
7130   IF J = 0 THEN Q = P
7135   P = S + 1
7140  ENDIF
7145  IF P > S THEN
7150   IF D = 0 THEN PRINT WALL$; " is damaged after message "; MTOP
7155   D = 1: J = 0
7160   PROCFIND(Q + 1)
7165  ENDIF
7170 LOOP
7175 IF FAIL = 0 AND S > 0 THEN SEEK#1, S - 1: TORN = BGET(1) <> 10
7180 DCLOSE#1
7185 IF FAIL = 0 THEN WOK = 1
7190 ENDPROC
7200 REM Sets P to the next @ that starts a line, from byte F on, or to S. It
7205 REM goes by bytes, as lines do not tell whether they ended in CR LF.
7210 DEF PROCFIND(F)
7215  P = F: C = 0
7220  SEEK#1, P
7225  DO WHILE P < S AND FAIL = 0
7230   K = C: C = BGET(1)
7235  IF C = 64 AND K = 10 THEN ENDPROC
7240  P = P + 1
7245 LOOP
7250 ENDPROC
7300 REM Takes a header apart: HNO, its number, or 0 when it is none, HT$, the
7305 REM time, HA$, the author, HL and HB, the body's lines and bytes, and HS$
7310 DEF PROCHEADER(H$)
7315  LOCAL E, I, P
7320  HNO = 0
7325 IF LEFT$(H$, 3) <> "@1|" THEN ENDPROC
7330 P = 4
7335 FOR I = 1 TO 5
7340  E = INSTR(H$, "|", P)
7345 IF E = 0 THEN ENDPROC
7350 HF$(I) = MID$(H$, P, E - P): P = E + 1
7355 NEXT I
7360 HT$ = HF$(2): HA$ = HF$(3): HS$ = MID$(H$, P)
7365 HL = FNWHOLE(HF$(4)): HB = FNWHOLE(HF$(5)): I = FNWHOLE(HF$(1))
7370 IF HL >= 0 AND HB >= 0 AND I <= NMAX AND I > 0 THEN HNO = I
7375 ENDPROC
7400 REM The whole number that A$ is, or -1
7405 DEF FNWHOLE(A$)
7410  LOCAL I
7415  IF A$ = "" OR LEN(A$) > 9 THEN = -1
7420  FOR I = 1 TO LEN(A$)
7425   IF INSTR("0123456789", MID$(A$, I, 1)) = 0 THEN = -1
7430  NEXT I
7435 = VAL(A$)
7450 REM The header of message M. HNO is 0 when there is none, or with FAIL.
7455 DEF PROCHEAD(M)
7460  PROCOPENAT(M)
7465  DCLOSE#1
7470 ENDPROC
7500 REM The header, and the body into BD$(N, 1) to BD$(N, BN(N))
7505 DEF PROCFETCH(N, M)
7510  LOCAL A$
7515  BN(N) = 0
7520  PROCOPENAT(M)
7525 IF HNO = 0 THEN DCLOSE#1: ENDPROC
7528 DO WHILE BN(N) < HL AND BN(N) < BMAX AND FAIL = 0
7530  IF EOF(1) THEN EXIT
7535  LINE INPUT#1, A$
7540  IF LEFT$(A$, 1) <> " " THEN EXIT
7545  BN(N) = BN(N) + 1: BD$(N, BN(N)) = MID$(A$, 2)
7550 LOOP
7555 DCLOSE#1
7560 ENDPROC
7600 REM Leaves the file open after the header of message M
7605 DEF PROCOPENAT(M)
7610  LOCAL H$
7615  HNO = 0: FAIL = 0
7620  IF WOK = 0 THEN PROCSCAN
7625 IF M < 1 OR M > MTOP THEN ENDPROC
7630 IF MP%(M) = 0 THEN ENDPROC
7635 DOPEN#1, WALL$
7640 IF FAIL THEN ENDPROC
7645 SEEK#1, MP%(M) - 1
7650 LINE INPUT#1, H$
7655 PROCHEADER(H$)
7660 REM Another message there: the file is not the one that was read
7665 IF HNO <> M THEN FAIL = 1: WOK = 0
7670 IF FAIL THEN HNO = 0
7675 ENDPROC
7700 REM Appends a message with the body of BD$(N, 1) to BD$(N, BN(N)). A$, the
7705 REM author, has no |. HNO is its number, or 0 with FAIL.
7710 DEF PROCPOST(N, A$, S$)
7715  LOCAL B, K, P
7720  HNO = 0: FAIL = 0
7725  IF WOK = 0 THEN PROCSCAN
7730 IF FAIL THEN ENDPROC
7735 IF MTOP >= NMAX THEN FAIL = 1: PRINT WALL$; " is full": ENDPROC
7740 DO WHILE K < BN(N)
7745  K = K + 1: B = B + LEN(BD$(N, K)) + 2
7750 LOOP
7755 APPEND#1, WALL$
7760 IF FAIL THEN ENDPROC
7765 IF TORN THEN PRINT#1
7770 TORN = 0: P = LOF(1)
7775 PRINT#1, "@1|" + STR$(MTOP + 1) + "|" + TIME$ + "|" + A$ + "|" + STR$(BN(N)) + "|" + STR$(B) + "|" + S$
7780 K = 0
7785 DO WHILE K < BN(N) AND FAIL = 0
7790  K = K + 1
7795  PRINT#1, " "; BD$(N, K)
7800 LOOP
7805 DCLOSE#1
7810 REM A part of it may be in the file, so the next use reads the file again
7815 IF FAIL THEN WOK = 0: ENDPROC
7820 MTOP = MTOP + 1: MCNT = MCNT + 1: MP%(MTOP) = P + 1: HNO = MTOP
7825 ENDPROC
8000 REM The log on the board's screen: the time, the channel, the caller
8010 DEF PROCLOG(N, A$)
8020  PRINT RIGHT$(TIME$, 8); "  "; N; "  "; LEFT$(AD$(N) + STRING$(15, " "), 15); "  "; A$
8030 ENDPROC
9000 REM The error handler. It never touches the card, as an error in it
9010 REM stops the program. A failure of the card or the network has a DS$.
9020 FAIL = 1
9030 IF ER = 4 OR ER = 5 OR ER = 112 OR ER = 113 THEN PRINT DS$; ELSE PRINT ERR$(ER);
9040 PRINT " in "; EL
9050 RESUME NEXT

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
 200 REM UP: 1 while the channel has a caller. AD$: the caller's address.
 210 REM TC: when the close began.
 220 DIM UP(NCH), AD$(NCH), TC(NCH)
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
1120 PROCREAD(N)
1130 IF S = 2 THEN ENDPROC
1140 REM The peer closed, and no more bytes come: the rest, then the close
1150 DO WHILE GOT: PROCREAD(N): LOOP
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
1330  PROCBANNER(N)
1340 ENDPROC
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
3020  LOCAL E$
3030  E$ = CHR$(13) + CHR$(10)
3040  PROCSEND(N, E$ + "NICE BBS " + VER$ + E$)
3050  PROCSEND(N, "A bulletin board in BASIC on a MEGA65" + E$ + E$)
3060 ENDPROC
6000 REM The terminal. GOT is 1 when bytes came, which go back as they are
6010 DEF PROCREAD(N)
6020  LOCAL A$
6030  A$ = TCP$(N): GOT = LEN(A$) > 0
6040  IF GOT THEN PROCSEND(N, A$)
6050 ENDPROC
6100 DEF PROCSEND(N, A$)
6110  TCP SEND#N, A$
6120 ENDPROC
8000 REM The log on the board's screen: the time, the channel, the caller
8010 DEF PROCLOG(N, A$)
8020  PRINT RIGHT$(TIME$, 8); "  "; N; "  "; LEFT$(AD$(N) + STRING$(15, " "), 15); "  "; A$
8030 ENDPROC

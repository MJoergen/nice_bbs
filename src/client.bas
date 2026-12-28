10000 REM nice_bbs's client, for a MEGA65 or a Nexys4DDR (PLAN.md, V0.7). It needs
10010 REM NiceMon V4.0.1 or later. RUN "/BBS/CLIENT" starts it, and ESC ends the call.

10100 REM ## The settings. A line typed after a LOAD changes one for the run.
10110 VER$ = "V0.7"
10120 REM The BBS's address, or "" to ask for it, and its port
10130 HOST$ = "": PORT = 2323
10140 REM The characters of a line of input, and the bytes that wait to be read
10150 LMAX = 78: RSIZE = 2048

10200 REM ## The start. The keys that are no character: their code at FNKEY.
10210 KUP = 257: KDOWN = 258: KRIGHT = 259: KLEFT = 260: KHOME = 261
10220 KPGUP = 262: KPGDN = 263: KF1 = 264: KF3 = 265
10230 NL$ = CHR$(13) + CHR$(10)
10240 DONE = 0: FAIL = 0: BYE$ = "": E$ = "": IN$ = "": TN = 0: UL = 0
10250 IF PEEK(0xFFFFFFB0) = 0 THEN DHCP
10260 IF PEEK(0xFFFFFFB0) = 0 THEN PRINT "The client needs an IP address": END
10270 IF HOST$ = "" THEN INPUT "The address of the BBS"; HOST$
10280 IF HOST$ = "" THEN END
10290 TRAP 14000
10300 PROCFRAME
10310 PROCCALL

10400 REM ## The main loop
10410 DO
10420  PROCNET
10430  K = FNKEY
10440  IF K > 0 THEN PROCKEY(K)
10450 LOOP UNTIL DONE
10460 PROCHANGUP
10470 WINDOW: CLS: CURSOR ON
10480 PRINT BYE$
10490 END

11000 REM ### The keys. IN$: the line that is typed.
11010 DEF PROCKEY(K)
11020  IF K = 27 OR K = 3 THEN BYE$ = "The call is ended": DONE = 1: ENDPROC
11030  IF K = 13 THEN PROCPUT(IN$): IN$ = "": PROCINPUT: ENDPROC
11040  IF (K = 8 OR K = 127) AND IN$ <> "" THEN IN$ = LEFT$(IN$, LEN(IN$) - 1): PROCINPUT: ENDPROC
11050  IF K > 255 OR (K AND 127) < 32 OR K = 127 OR LEN(IN$) >= LMAX THEN ENDPROC
11060  IN$ += CHR$(K): PROCINPUT
11070 ENDPROC

11100 REM ## The next key, or 0: its character's code, or one of KUP and so on. The
11110 REM bytes of a cursor key follow its ESC at once, so an ESC alone is ESC.
11120 DEF FNKEY
11130  LOCAL A$, K$
11140  GET K$
11150  IF K$ = "" THEN = 0
11160  IF K$ <> CHR$(27) THEN = ASC(K$)
11170  K$ = FNSOON$
11180  IF K$ = "O" THEN = FNMATCH(FNSOON$, "PR", KF1)
11190  IF K$ <> "[" THEN = 27
11200  DO
11210   K$ = FNSOON$: A$ += K$
11220   IF K$ = "" OR LEN(A$) > 8 THEN = 0
11230  LOOP UNTIL ASC(K$) >= 64
11240  IF A$ = "5~" THEN = KPGUP
11250  IF A$ = "6~" THEN = KPGDN
11260 = FNMATCH(A$, "ABCDH", KUP)

11300 REM ## The code of the key A$ of those in B$, whose first has the code K, or 0
11310 DEF FNMATCH(A$, B$, K)
11320  IF LEN(A$) <> 1 THEN = 0
11330  IF INSTR(B$, A$) = 0 THEN = 0
11340 = K + INSTR(B$, A$) - 1

11400 REM ## A byte of a key that has begun, or "" after 30 ms
11410 DEF FNSOON$
11420  LOCAL K$, T
11430  T = TI
11440  DO
11450   GET K$
11460  LOOP UNTIL K$ <> "" OR TI - T > 30000
11470 = K$

12000 REM ### The screen: a title, what comes, a remark, and the line that is typed
12010 DEF PROCFRAME
12020  CURSOR OFF: CLS
12030  PROCROW(0, " NICE BBS client " + VER$ + "     " + HOST$, 1, 6)
12040  PROCROW(29, STRING$(80, "-"), 14, 0)
12050  PROCROW(31, " RETURN Send   ESC End the call", 1, 6)
12060  PROCINPUT
12070  WINDOW 0, 2, 79, 28
12080 ENDPROC

12100 REM ## Row R has A$ alone, in the colors F and B
12110 DEF PROCROW(R, A$, F, B)
12120  CHAR 0, R, LEFT$(A$ + STRING$(80, " "), 80), F, B
12130 ENDPROC

12200 REM ##
12210 DEF PROCINPUT: PROCROW(30, "> " + RIGHT$(IN$, 76) + "_", 7, 0): ENDPROC

13000 REM ### The network, on channel 1
13010 DEF PROCCALL
13020  PRINT "Calling "; HOST$; "..."
13030  TN = 0: UL = 0
13040  FAIL = 0
13050  TCP OPEN#1, HOST$, PORT, RSIZE, 512
13060  IF FAIL THEN BYE$ = E$: DONE = 1
13070 ENDPROC

13100 REM ## What came, and the end of the call. The state is taken first, so that
13110 REM no byte that comes after the last read is lost.
13120 DEF PROCNET
13130  LOCAL A$, S
13140  S = TCPSTATE(1)
13150  A$ = TCP$(1)
13160  IF A$ <> "" THEN PROCTAKE(A$): ENDPROC
13170  IF S = 1 OR S = 2 THEN ENDPROC
13180  BYE$ = "The BBS ended the call"
13190  IF S = -53 THEN BYE$ = "No BBS answers at " + HOST$ + ", port " + STR$(PORT)
13200  IF S = -54 THEN BYE$ = "The connection was reset"
13210  IF S = -55 THEN BYE$ = "No answer from " + HOST$
13220  DONE = 1
13230 ENDPROC

13300 REM ## Prints the text of A$, without telnet's options, TN, and with the
13310 REM letters of UTF-8, UL, in ISO 8859-1. Other control characters are dropped.
13320 DEF PROCTAKE(A$)
13330  LOCAL B$, C, I
13340  FOR I = 1 TO LEN(A$)
13350   C = ASC(MID$(A$, I, 1))
13360   IF C >= 32 AND C < 127 AND TN = 0 THEN B$ += CHR$(C): UL = 0 ELSE B$ += FNOTHER$(C)
13370  NEXT I
13380  PRINT B$;
13390 ENDPROC

13400 REM ##
13410 DEF FNOTHER$(C)
13420  LOCAL U
13430  IF TN = 1 THEN TN = 2 * -(C >= 251 AND C < 255): = ""
13440  IF TN = 2 THEN TN = 0: = ""
13450  IF C = 255 THEN TN = 1: = ""
13460  U = UL: UL = 0
13470  IF C = 13 OR C = 10 THEN = CHR$(C)
13480  IF C = 194 OR C = 195 THEN UL = C: = ""
13490  IF U = 0 OR C < 128 OR C > 191 OR U = 194 AND C < 160 THEN = ""
13500 = CHR$(C + 64 * (U - 194))

13600 REM ## Sends A$ as a line, in UTF-8
13610 DEF PROCPUT(A$)
13620  LOCAL B$, C, I
13630  FOR I = 1 TO LEN(A$)
13640   C = ASC(MID$(A$, I, 1))
13650   IF C < 128 THEN B$ += CHR$(C)
13660   IF C >= 160 THEN B$ += CHR$(192 + C DIV 64) + CHR$(128 + C MOD 64)
13670  NEXT I
13680  TCP SEND#1, B$ + NL$
13690  PRINT A$
13700 ENDPROC

13800 REM ## END would reset the channel, so the close gets a moment
13810 DEF PROCHANGUP
13820  LOCAL T
13830  TCP CLOSE#1
13840  T = TI
13850  DO UNTIL TCPSTATE(1) <= 0 OR TI - T > 1000000: LOOP
13860 ENDPROC

14000 REM ### The error handler. A failure of the network has a DS$. Row 1 shows
14010 REM the last error.
14020 FAIL = 1
14030 IF ER = 5 OR ER = 112 OR ER = 113 THEN E$ = DS$ ELSE E$ = ERR$(ER) + " in " + STR$(EL)
14040 PROCROW(1, " " + E$, 10, 0)
14050 RESUME NEXT

# nice_bbs: a bulletin board system in BASIC for the MEGA65 (PLAN.md).
# make help lists the targets.

# A checkout of NiceMonMEGA65 with its submodule, V3.4 or later
NICEMON ?= ../NiceMonMEGA65
PYTHON  ?= python3
# The PC's port of make play
PLAYPORT ?= 2323
# The tests that make test runs at a time, each with a core of the PC to itself
JOBS ?= 8
export NICEMON

# How to reach the board: ETH=IP or PORT=DEVICE, as NiceMonMEGA65's tools
# take them. Only the board targets need one.
BOARDLINK = $(if $(ETH),--eth $(ETH),$(if $(PORT),--port $(PORT),$(error ETH=IP or PORT=DEVICE names the board)))

.PHONY: help test format renumber play play-client emu card load put board-test clean
.DELETE_ON_ERROR:

help:
	@echo "make test [JOBS=8]         run the tests, in niceemu, 8 at a time"
	@echo "make format                write the programs in src as BASIC's LIST shows them"
	@echo "make renumber              number their lines afresh, and write"
	@echo "                           the README's settings and the plan's layers with them"
	@echo "make play [PLAYPORT=2323]  run the BBS in niceemu, for telnet localhost 2323;"
	@echo "                           its card, build/play.img, is kept between the runs"
	@echo "make play WINDOW=1         the same with the sysop's screen, in a window"
	@echo "make play-client           run the client in a window, which calls the BBS of"
	@echo "                           make play; CALL=HOST:PORT names another"
	@echo "make emu                   build niceemu with its window, for both"
	@echo "make card                  make build/card.img, a card with the server and the client"
	@echo "make load ETH=IP           type the BBS into the board, and run it"
	@echo "make put ETH=IP            copy both to the board's card, for RUN \"/BBS/SERVER\""
	@echo "                           and RUN \"/BBS/CLIENT\""
	@echo "make board-test ETH=IP     run the tests on the board; they stop what runs there"
	@echo "make clean                 delete build/, with the card of make play"
	@echo "PORT=DEVICE reaches the board over its UART in place of ETH=IP, and"
	@echo "NICEMON=DIR names the checkout of NiceMonMEGA65, $(NICEMON)"

# niceemu with its window, for the tests of the sysop's screen. It is
# built here, as the checkout's own niceemu has none.
EMUDIR = $(NICEMON)/nice_cpu/emulator
EMU = build/emu/bin/niceemu

emu: $(EMU)

$(EMU): $(wildcard $(EMUDIR)/src/*.zig)
	cd $(EMUDIR) && zig build -Doptimize=ReleaseSafe -Dwindow \
	  --cache-dir $(CURDIR)/build/emu/cache -p $(CURDIR)/build/emu

test: build/card.img $(EMU)
	$(PYTHON) tests/parallel.py build/card.img $(JOBS) $(ARGS)

format: build/card.img
	$(PYTHON) tools/format.py build/card.img src/server.bas
	$(PYTHON) tools/format.py build/card.img src/client.bas

# The tests name places in the program, of tools/places.py, and not its lines.
# The README has the lines of the settings, and PLAN.md those of the layers.
renumber: build/card.img
	$(PYTHON) tools/format.py --renumber build/card.img src/server.bas
	$(PYTHON) tools/format.py --renumber build/card.img src/client.bas
	$(PYTHON) tools/places.py README.md PLAN.md

play: build/card.img $(if $(WINDOW),$(EMU))
	@test -e build/play.img || cp build/card.img build/play.img
	@mcopy -o -i build/play.img src/server.bas ::NICE/BBS/SERVER.BAS
	@$(PYTHON) tools/bridge.py --port $(PLAYPORT) $(if $(WINDOW),--window) build/play.img

# Its card is one of its own, as two niceemus may not write to one image
CALL ?= $(PLAYPORT)
play-client: build/card.img $(EMU)
	@test -e build/client.img || cp build/card.img build/client.img
	@mcopy -o -i build/client.img src/client.bas ::NICE/BBS/CLIENT.BAS
	@$(PYTHON) tools/bridge.py --call $(CALL) build/client.img

card: build/card.img

build/card.img: src/server.bas src/client.bas Makefile
	@mkdir -p build
	@rm -f $@
	truncate -s 64M $@
	mkfs.fat -F 32 -s 1 $@ > /dev/null
	mmd -i $@ ::NICE ::NICE/BBS
	mcopy -i $@ src/server.bas ::NICE/BBS/SERVER.BAS
	mcopy -i $@ src/client.bas ::NICE/BBS/CLIENT.BAS

load:
	$(PYTHON) $(NICEMON)/tools/nicemon.py load $(BOARDLINK) --bas src/server.bas

put:
	$(PYTHON) $(NICEMON)/tools/nicemon.py sd $(BOARDLINK) mkdir BBS
	$(PYTHON) $(NICEMON)/tools/nicemon.py sd $(BOARDLINK) put src/server.bas BBS/SERVER.BAS
	$(PYTHON) $(NICEMON)/tools/nicemon.py sd $(BOARDLINK) put src/client.bas BBS/CLIENT.BAS

board-test:
	$(PYTHON) tests/test_board.py $(or $(ETH),$(error ETH=IP names the board)) $(ARGS)

clean:
	rm -rf build

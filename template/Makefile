# A Veranda application in Prog8
#   make        the application: "$(NAME).cvt"
#   make run    in the emulator (Veranda's tools/vrun)
#   make test   headless: passes when the program logs "PROG8 TEMPLATE RUNNING"
#
# Needs: prog8c (Prog8 12.3.5; PROG8C names the command, or "java -jar .../prog8c.jar"),
# 64tass on the PATH, Python 3, and Veranda's SDK (VSDK: an installed SDK, from
# Veranda's tools/mksdk.sh, with tools/vpack.py, tools/vrun and bin/VERANDA.*).
# make run and make test also need EMU (x16emu) and ROM (the R49 rom.bin).

KIT    ?= ..
VSDK   ?= $(KIT)/../veranda/build/sdk
PROG8C ?= prog8c
NAME   := $(shell sed -n 's/^name *= *//p' app.hdr)
MAIN   := main.p8
BUILD  := build

LIB    := $(abspath $(KIT)/lib)
TARGET := $(BUILD)/veranda.properties

all: app.cvt

# Prog8 reads the target's library path from where it runs: a copy with it absolute
$(TARGET): $(KIT)/target/veranda.properties
	mkdir -p $(BUILD)
	sed 's|^library *=.*|library = $(LIB)|' $< > $@

$(BUILD)/main.bin: $(MAIN) $(TARGET) $(wildcard $(LIB)/*.p8)
	$(PROG8C) -target $(TARGET) -srcdirs $(LIB) -out $(BUILD) -quiet $(MAIN)

app.cvt: $(BUILD)/main.bin app.hdr icon.pbm
	python3 -I -B $(VSDK)/tools/vpack.py --load 0x0801 -o "$(NAME).cvt" app.hdr $(BUILD)/main.bin
	cp "$(NAME).cvt" app.cvt

run: app.cvt
	EMU=$(EMU) ROM=$(ROM) $(VSDK)/tools/vrun "$(NAME).cvt"

# Veranda's kernel runs TEST.PRG (a PRG for $$0801) next to it at start-up, as
# Veranda's own gates do (vrun can't start a .cvt by itself yet)
EMU    ?= x16emu
ROM    ?= rom.bin
TESTLOG ?= PROG8 TEMPLATE RUNNING

test: $(BUILD)/main.bin
	rm -rf $(BUILD)/test && mkdir -p $(BUILD)/test
	python3 -I -c "import sys; d=open(sys.argv[1],'rb').read(); open(sys.argv[2],'wb').write(bytes([1,8])+d)" $(BUILD)/main.bin $(BUILD)/test/TEST.PRG
	cp $(VSDK)/bin/VERANDA.PRG $(VSDK)/bin/VERANDA.SYS $(BUILD)/test/
	cd $(BUILD)/test && (SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy timeout -s INT 20 $(abspath $(EMU)) -rom $(abspath $(ROM)) \
		-prg VERANDA.PRG -run -warp -sound none -echo > console.txt 2>&1 || true)
	@grep -a -q "$(TESTLOG)" $(BUILD)/test/console.txt && echo "ok    the program ran: \"$(TESTLOG)\"" \
		|| { tail -5 $(BUILD)/test/console.txt; echo "FAIL  no \"$(TESTLOG)\" on the console"; exit 1; }

clean:
	rm -rf $(BUILD) app.cvt "$(NAME).cvt"

.PHONY: all run test clean

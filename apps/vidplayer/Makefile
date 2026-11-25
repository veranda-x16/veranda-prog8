# VIDKIT Player for Veranda
#   make        "VIDKIT Player.cvt" (VIDKIT inside it: three banked overlays; the disc a fourth)
#   make test   an SD card image with the player as AUTOSTART.cvt and MEDIA, run headless
#
#   VSDK        an installed Veranda SDK (tools/mksdk.sh: bin/VERANDA.*)
#   VTOOLS      Veranda's tools (vpack.py, vcard.py); default $(VSDK)/tools
#   VIDKIT_BIN  VIDKIT-A000.BIN        PROG8C  prog8c 12.3.5 (or "java -jar ...")
#   EMU, ROM    x16emu and the R49 rom.bin (make test)
KIT     := ../..
VSDK    ?= $(KIT)/../veranda/sdk
VTOOLS  ?= $(VSDK)/tools
PROG8C  ?= prog8c
EMU     ?= x16emu
ROM     ?= rom.bin
VIDKIT_BIN ?= VIDKIT-A000.BIN
MEDIA   ?=
BUILD   := build
LIB     := $(abspath $(KIT)/lib)
NAME    := VIDKIT Player
TESTLOG ?= VIDPLAYER TEST DONE
TESTSECS ?= 120

all: $(BUILD)/app.cvt

$(BUILD)/vidkit_layout.p8 $(BUILD)/vidkit.1 $(BUILD)/vidkit.2 $(BUILD)/vidkit.3: $(VIDKIT_BIN)
	mkdir -p $(BUILD)
	python3 -I $(KIT)/tools/vidkit_split.py "$(VIDKIT_BIN)" $(BUILD)

$(BUILD)/disc.rec: $(KIT)/tools/mkdisc.py
	python3 -I $(KIT)/tools/mkdisc.py $@

$(BUILD)/veranda.properties: $(KIT)/target/veranda.properties
	mkdir -p $(BUILD)
	sed 's|^library *=.*|library = $(LIB)|' $< > $@

$(BUILD)/main.bin: main.p8 $(BUILD)/veranda.properties $(BUILD)/vidkit_layout.p8 $(wildcard $(LIB)/*.p8)
	$(PROG8C) -target $(BUILD)/veranda.properties -srcdirs $(LIB):$(BUILD) -out $(BUILD) -quiet main.p8

$(BUILD)/app.cvt: $(BUILD)/main.bin app.hdr icon.pbm $(BUILD)/vidkit.1 $(BUILD)/disc.rec
	python3 -I -B $(VTOOLS)/vpack.py --load 0x0801 -o "$(BUILD)/$(NAME).cvt" app.hdr $(BUILD)/main.bin $(BUILD)/vidkit.1 $(BUILD)/vidkit.2 $(BUILD)/vidkit.3 $(BUILD)/disc.rec
	cp "$(BUILD)/$(NAME).cvt" $@

# the test build: main.p8 with AUTOTEST on (it plays the folder's files by itself)
$(BUILD)/test/main.bin: main.p8 $(BUILD)/veranda.properties $(BUILD)/vidkit_layout.p8 $(wildcard $(LIB)/*.p8)
	mkdir -p $(BUILD)/test
	sed 's/const bool AUTOTEST = false/const bool AUTOTEST = true/' main.p8 > $(BUILD)/test/main.p8
	$(PROG8C) -target $(BUILD)/veranda.properties -srcdirs $(LIB):$(BUILD) -out $(BUILD)/test -quiet $(BUILD)/test/main.p8

$(BUILD)/test/app.cvt: $(BUILD)/test/main.bin app.hdr icon.pbm $(BUILD)/vidkit.1 $(BUILD)/disc.rec
	python3 -I -B $(VTOOLS)/vpack.py --load 0x0801 -o $@ app.hdr $(BUILD)/test/main.bin $(BUILD)/vidkit.1 $(BUILD)/vidkit.2 $(BUILD)/vidkit.3 $(BUILD)/disc.rec

test: $(BUILD)/test/app.cvt
	rm -rf $(BUILD)/run && mkdir -p $(BUILD)/run/card
	cp $(BUILD)/test/app.cvt $(BUILD)/run/card/AUTOSTART.cvt
	cp $(VSDK)/bin/VERANDA.SYS $(BUILD)/run/card/
	for f in $(MEDIA); do cp "$$f" $(BUILD)/run/card/; done
	cp $(VSDK)/bin/VERANDA.PRG $(BUILD)/run/
	python3 -I -B $(VTOOLS)/vcard.py make --mb 256 $(BUILD)/run/sd.img $(BUILD)/run/card
	@# a sound device is needed (SDL's dummy one): without it VERA's PCM FIFO never drains
	cd $(BUILD)/run && (SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy timeout -s INT $(TESTSECS) $(abspath $(EMU)) -rom $(abspath $(ROM)) \
		-sdcard sd.img -prg VERANDA.PRG -run -warp -echo $(GIF) > console.txt 2>&1 || true)
	@tr -cd '[:print:]\n' < $(BUILD)/run/console.txt | grep -a -o "VP [A-Z]* [0-9]*\|VIDPLAYER[A-Z ]*" || true
	@grep -a -q "$(TESTLOG)" $(BUILD)/run/console.txt && echo "ok    \"$(TESTLOG)\"" \
		|| { tr -cd '[:print:]\n' < $(BUILD)/run/console.txt | tail -5; echo "FAIL  no \"$(TESTLOG)\" on the console"; exit 1; }

clean:
	rm -rf $(BUILD)

.PHONY: all test clean

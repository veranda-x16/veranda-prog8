# The VIDKIT excursion test (see main.p8): make test builds an SD card image
# with the program as AUTOSTART.cvt, VERANDA.SYS and the media, and runs it.
#   VIDKIT_BIN   VIDKIT-A000.BIN      MEDIA   the media files for the card
KIT     := ../..
VSDK    ?= $(KIT)/../veranda/build/sdk
VTOOLS  ?= $(VSDK)/tools
PROG8C  ?= prog8c
EMU     ?= x16emu
ROM     ?= rom.bin
VIDKIT_BIN ?= VIDKIT-A000.BIN
VIDKIT_SUM ?= $(shell sed -n "s/  VIDKIT-A000.BIN$$//p" $(KIT)/tools/vidkit.sha256)
MEDIA   ?=
BUILD   := build
LIB     := $(abspath $(KIT)/lib)
TESTLOG := VKX TEST DONE

all: $(BUILD)/VKXTest.cvt

$(BUILD)/vidkit_layout.p8 $(BUILD)/vidkit.1 $(BUILD)/vidkit.2 $(BUILD)/vidkit.3: $(VIDKIT_BIN)
	mkdir -p $(BUILD)
	@# vkx.p8 calls into VIDKIT at fixed addresses: only the release it was written for will do
	@[ "$(VIDKIT_SUM)" = any ] || echo "$(VIDKIT_SUM)  $(VIDKIT_BIN)" | sha256sum -c --quiet - \
		|| { echo "$(VIDKIT_BIN): not the VIDKIT release vkx.p8 expects (tools/vidkit.sha256)"; exit 1; }
	python3 -I $(KIT)/tools/vidkit_split.py "$(VIDKIT_BIN)" $(BUILD)

$(BUILD)/veranda.properties: $(KIT)/target/veranda.properties
	mkdir -p $(BUILD)
	sed 's|^library *=.*|library = $(LIB)|' $< > $@

$(BUILD)/main.bin: main.p8 $(BUILD)/veranda.properties $(BUILD)/vidkit_layout.p8 $(wildcard $(LIB)/*.p8)
	$(PROG8C) -target $(BUILD)/veranda.properties -srcdirs $(LIB):$(BUILD) -out $(BUILD) -quiet main.p8

$(BUILD)/VKXTest.cvt: $(BUILD)/main.bin app.hdr $(BUILD)/vidkit.1
	python3 -I -B $(VTOOLS)/vpack.py --load 0x0801 -o $@ app.hdr $(BUILD)/main.bin $(BUILD)/vidkit.1 $(BUILD)/vidkit.2 $(BUILD)/vidkit.3

test: $(BUILD)/VKXTest.cvt
	rm -rf $(BUILD)/run && mkdir -p $(BUILD)/run/card
	cp $(BUILD)/VKXTest.cvt $(BUILD)/run/card/AUTOSTART.cvt
	cp $(VSDK)/bin/VERANDA.SYS $(BUILD)/run/card/
	for f in $(MEDIA); do cp "$$f" $(BUILD)/run/card/; done
	cp $(VSDK)/bin/VERANDA.PRG $(BUILD)/run/
	python3 -I -B $(VTOOLS)/vcard.py make --mb 256 $(BUILD)/run/sd.img $(BUILD)/run/card
	@# a sound device is needed (SDL's dummy one): without it VERA's PCM FIFO never drains
	cd $(BUILD)/run && (SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy timeout -s INT 120 $(abspath $(EMU)) -rom $(abspath $(ROM)) \
		-sdcard sd.img -prg VERANDA.PRG -run -warp -echo $(GIF) > console.txt 2>&1 || true)
	@tr -cd '[:print:]\n' < $(BUILD)/run/console.txt | grep -a -o "VKX[A-Z ]*\|[A-Z]* *[A-Z]* [0-9]* [0-9]*$$" || true
	@grep -a -q "$(TESTLOG)" $(BUILD)/run/console.txt && echo "ok    \"$(TESTLOG)\"" \
		|| { echo "FAIL  no \"$(TESTLOG)\" on the console"; exit 1; }

clean:
	rm -rf $(BUILD)

.PHONY: all test clean

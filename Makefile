# Prog8 for Veranda
#
#   make              the template (template/Prog8 Template.cvt) and the callback test's program
#   make test         headless: the template and the callback test (EMU, ROM)
#   make test-vidkit  vkx's excursion test (tests/vidkit): VIDKIT_BIN, and MEDIA, the
#                     media files for its SD card image, e.g. MEDIA="8BG.WAV BAB256.SPV"
#   make check-api    lib/vr.p8 against a Veranda checkout's api/veranda.api (VERANDA)
#
#   VERANDA  a Veranda checkout (default ../veranda)
#   VSDK     Veranda's SDK, installed from that checkout with `make sdk`
#            (build/sdk, the default) or tools/mksdk.sh <folder>
#   PROG8C   the Prog8 12.3.5 compiler: prog8c, or "java -jar .../prog8c-12.3.5-all.jar"
#   EMU ROM  x16emu and the R49 rom.bin (the tests)
#   VIDKIT_BIN  VIDKIT-A000.BIN, the release tools/vidkit.sha256 names (test-vidkit)

VERANDA ?= ../veranda
VSDK    ?= $(VERANDA)/build/sdk
PROG8C  ?= prog8c
EMU     ?= x16emu
ROM     ?= rom.bin
VIDKIT_BIN ?= VIDKIT-A000.BIN
MEDIA   ?=

# (EMU may be a command on the PATH: made absolute only when it is a file here)
abs = $(if $(wildcard $(1)),$(abspath $(1)),$(1))
ARGS = VSDK="$(abspath $(VSDK))" PROG8C="$(PROG8C)" EMU="$(call abs,$(EMU))" ROM="$(abspath $(ROM))"

all: template callbacks

template:
	$(MAKE) -C template $(ARGS)

callbacks:
	$(MAKE) -C tests/callbacks $(ARGS)

test:
	$(MAKE) -C template $(ARGS) test
	$(MAKE) -C tests/callbacks $(ARGS) test

test-vidkit:
	$(MAKE) -C tests/vidkit $(ARGS) VIDKIT_BIN="$(abspath $(VIDKIT_BIN))" MEDIA="$(abspath $(MEDIA))" test

check-api:
	mkdir -p build
	python3 -I tools/mkp8api.py "$(VERANDA)/api/veranda.api" build/vr.p8
	diff -u lib/vr.p8 build/vr.p8 && echo "lib/vr.p8: as Veranda's api/veranda.api"

clean:
	rm -rf build
	$(MAKE) -C template clean
	$(MAKE) -C tests/callbacks clean
	$(MAKE) -C tests/vidkit clean

.PHONY: all template callbacks test test-vidkit check-api clean

# Apps/dsp/Makefile builds the DSP port's test program for the board, in a container of the build image (see ../apps.mk), and runs the
# same tests on the design's HDL in simulation. README.md explains the folder.
#
#   make                       compile dsp_test, dsp_owner and the overlay dsp.dtbo for the board
#   make vectors               write build/dsp_vectors.bin, the test vectors (needs the repository's Python environment)
#   make load                  copy the overlay to the board and load it (makes /dev/uioN appear)
#   make unload                unload the overlay on the board (/dev/uioN goes away; the owner of the cores does not change)
#   make owner STATE=demo      show (STATE=status, the default) or set the owner of the cores: demo or linux (copies dsp_owner to the board)
#   make run-test ARGS=...     copy dsp_test and the vectors to the board and run them (ARGS="/dev/uio3 --fft 20" for another device or fewer vectors)
#   make sim                   run the same tests on the HDL in a Verilator model (needs Verilator 5 here, and no Docker)
#   make sim-selftest          check that those tests fail on models with deliberate faults

# dsp_test.cpp includes ../common/uio_bus.hpp, so the container needs ../common next to /work.
EXTRA_MOUNTS ?= $(abspath ../common):/common:ro

include ../apps.mk

PYTHON ?= ../../.venv/bin/python

.DEFAULT_GOAL := all
.PHONY: all vectors load load-window unload unload-window owner run-test sim sim-selftest clean
all: dsp_test dsp_owner dma_stream_test dsp.dtbo dsp_window.dtbo

dsp_test: dsp_test.cpp dsp.hpp dsp_tests.hpp ../common/uio_bus.hpp
dsp_owner: dsp_owner.cpp dsp.hpp ../common/uio_bus.hpp
dma_stream_test: dma_stream_test.cpp dsp.hpp dsp_stream.hpp ../common/uio_bus.hpp ../common/dma_controller.hpp

# The two -W options: dtc cannot see the parent's address cells in an overlay, so it warns about a register layout that is right.
dsp.dtbo: dsp.dtso
	$(IN_CONTAINER) dtc -@ -I dts -O dtb -Wno-reg_format -Wno-avoid_default_addr_size -o dsp.dtbo dsp.dtso

dsp_window.dtbo: dsp_window.dtso
	$(IN_CONTAINER) dtc -@ -I dts -O dtb -Wno-reg_format -Wno-avoid_default_addr_size -o dsp_window.dtbo dsp_window.dtso

vectors: build/dsp_vectors.bin

build/dsp_vectors.bin: tools/export_vectors.py ../../CoreIP/test/data/corefft_golden.npz
	mkdir -p build
	$(PYTHON) tools/export_vectors.py build/dsp_vectors.bin

load: dsp.dtbo ../common/load_overlay.sh
	ssh $(SSH_OPTS) $(BOARD) 'cat >/tmp/dsp.dtbo' <dsp.dtbo
	ssh $(SSH_OPTS) $(BOARD) 'cat >/tmp/load_overlay.sh' <../common/load_overlay.sh
	ssh $(SSH_OPTS) $(BOARD) sh /tmp/load_overlay.sh /tmp/dsp.dtbo dsp

load-window: dsp_window.dtbo ../common/load_overlay.sh
	ssh $(SSH_OPTS) $(BOARD) 'cat >/tmp/dsp_window.dtbo' <dsp_window.dtbo
	ssh $(SSH_OPTS) $(BOARD) 'cat >/tmp/load_overlay.sh' <../common/load_overlay.sh
	ssh $(SSH_OPTS) $(BOARD) sh /tmp/load_overlay.sh /tmp/dsp_window.dtbo dsp-window

unload:
	ssh $(SSH_OPTS) $(BOARD) rmdir /sys/kernel/config/device-tree/overlays/dsp

unload-window:
	ssh $(SSH_OPTS) $(BOARD) rmdir /sys/kernel/config/device-tree/overlays/dsp-window

STATE ?= status

owner: dsp_owner
	$(MAKE) run APP=dsp_owner ARGS="$(STATE)"

run-test: dsp_test build/dsp_vectors.bin
	ssh $(SSH_OPTS) $(BOARD) 'cat >/tmp/dsp_vectors.bin' <build/dsp_vectors.bin
	$(MAKE) run APP=dsp_test ARGS="/tmp/dsp_vectors.bin $(ARGS)"

sim:
	$(MAKE) -C sim

sim-selftest:
	$(MAKE) -C sim selftest

clean:
	rm -f dsp_test dsp.dtbo
	$(MAKE) -C sim clean

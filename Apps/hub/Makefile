# Apps/hub/Makefile builds the hub's test program for the board, in a container of the build image (see ../apps.mk), and runs the same
# tests on the hub's HDL in simulation. README.md explains the folder.
#
#   make                       compile hub_test and the overlay hub.dtbo for the board
#   make load                  copy the overlay to the board and load it (makes /dev/uioN appear)
#   make run APP=hub_test      copy it to the board and run it (ARGS="/dev/uio3 --interactive" for another device and the prompts)
#   make sim                   run the same tests on the HDL in a Verilator model (needs Verilator 5 here, and no Docker)
#   make sim-selftest          check that those tests fail on a model with a deliberate fault

# hub_test.cpp includes ../common/uio_bus.hpp, so the container needs ../common next to /work.
EXTRA_MOUNTS ?= $(abspath ../common):/common:ro

include ../apps.mk

.DEFAULT_GOAL := all
.PHONY: all load sim sim-selftest clean
all: hub_test hub.dtbo

hub_test: hub_test.cpp hub.hpp hub_tests.hpp ../common/uio_bus.hpp

# The two -W options: dtc cannot see the parent's address cells in an overlay, so it warns about a register layout that is right.
hub.dtbo: hub.dtso
	$(IN_CONTAINER) dtc -@ -I dts -O dtb -Wno-reg_format -Wno-avoid_default_addr_size -o hub.dtbo hub.dtso

load: hub.dtbo ../common/load_overlay.sh
	ssh $(SSH_OPTS) $(BOARD) 'cat >/tmp/hub.dtbo' <hub.dtbo
	ssh $(SSH_OPTS) $(BOARD) 'cat >/tmp/load_overlay.sh' <../common/load_overlay.sh
	ssh $(SSH_OPTS) $(BOARD) sh /tmp/load_overlay.sh /tmp/hub.dtbo

sim:
	$(MAKE) -C sim

sim-selftest:
	$(MAKE) -C sim selftest

clean:
	rm -f hub_test hub.dtbo
	$(MAKE) -C sim clean

# Libero.mk holds what every directory that builds for the board with Libero SoC shares: the
# prerequisite checks, the licence server, and the guarded programming
# commands. Include it after ../tools/common.mk. Set DEFAULT_JOB (the directory's own
# programming job) before the include, and PROGRAM_GATE (a target that must pass before
# "make program" programs that job) after it. Libero/README.md explains each step.

LIBERO_DIR  := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
LIBERO_HOME ?= $(or $(lastword $(sort $(wildcard /usr/local/microchip/Libero_SoC_[0-9]*))),/usr/local/microchip/Libero_SoC_2026.1)
FLEXLM      ?= /usr/local/microchip/flexlm
FLEXLOG     ?= /var/log/flexlm.log
VAULT       ?= /usr/local/microchip/common/vault
# BOARDS lists the USB serial number of each Microchip programmer attached (Linux). BOARD is the
# one you program, and the ledger file name carries it, so each board has its own count.
BOARDS      ?= $(shell for d in /sys/bus/usb/devices/*; do grep -qx 1514 $$d/idVendor 2>/dev/null && cat $$d/serial; done)
BOARD       ?= $(if $(word 2,$(BOARDS)),,$(BOARDS))
LEDGER      ?= $(HOME)/.pf-discovery-programming-$(BOARD).log
CHIP        ?= MPFS095T
CYCLE_LIMIT := 1000
CYCLE_WARN  := 500

LIBERO    := $(LIBERO_HOME)/Libero_SoC/Designer/bin/libero
FPEXPRESS := $(LIBERO_HOME)/Libero_SoC/Designer/bin/FPExpress
LMSTAT    := $(FLEXLM)/lmstat -a -c $(FLEXLM)/licenses.txt
JOB         ?= $(DEFAULT_JOB)
export DISPLAY ?= :0
# Libero and Synplify read the licence server from LM_LICENSE_FILE, and ModelSim 2025.3 (Libero 2026.1) from
# SALT_LICENSE_SERVER: port 1702 on this machine unless you say otherwise.
LICENSE_HOST ?= $(shell hostname)
export LM_LICENSE_FILE ?= 1702@$(LICENSE_HOST)
export SALT_LICENSE_SERVER ?= 1702@$(LICENSE_HOST)

.PHONY: libero-help libero-check license-start ledger verify program fp-run

libero-help:
	@echo "Libero (see ../Libero/README.md)"
	@echo "  make libero-check   check that Libero, the IP vault, the licences and a display are ready"
	@echo "  make license-start  start the licence server if it is not running"
	@echo "  make ledger         show the programming cycles recorded for each board (by USB serial number)"
	@echo "  make verify         read the board's Flash and compare it with the job (no wear)"
	@echo "  make program CONFIRM=yes   program the job: uses one of the Flash's $(CYCLE_LIMIT) specified cycles"

libero-check:
	@test -x $(LIBERO) || { echo "No Libero at $(LIBERO_HOME): install it or set LIBERO_HOME"; exit 1; }
	@test -w $(VAULT)/Components || { echo "$(VAULT) must hold the MegaVault cores and be writable by you (Libero/README.md, Install the IP cores)"; exit 1; }
	@test -d $(VAULT)/Components/Microsemi/SgCore/PFSOC_INIT_MONITOR/1.0.309 || { echo "The vault has no MegaVault cores (Libero/README.md, Install the IP cores)"; exit 1; }
	@out=$$($(LMSTAT) 2>&1); for f in ACTEL_BASESOC synplifypro_actel microsemimsim; do \
	  echo "$$out" | grep -q "Users of $$f:" || { echo "Licence feature $$f is not served: make license-start (Libero/README.md, Licences)"; exit 1; }; done
	@xset q >/dev/null 2>&1 || { echo "No X display at DISPLAY=$(DISPLAY): the core generators need one (Libero/README.md, Display)"; exit 1; }
	@echo "Prerequisites look right."

license-start:
	@if $(LMSTAT) 2>&1 | grep -q 'license server UP'; then echo "The licence server is already running."; else \
	  nohup $(FLEXLM)/lmgrd -l $(FLEXLOG) -c $(FLEXLM)/licenses.txt >/dev/null 2>&1 </dev/null & \
	  echo "Waiting for snpslmd (port 1702 can stay busy for about 5 minutes after a restart)"; \
	  for i in $$(seq 72); do $(LMSTAT) 2>&1 | grep -q 'snpslmd: UP' && { echo "Licence server up."; exit 0; }; sleep 5; done; \
	  echo "snpslmd did not start: see $(FLEXLOG) and Libero/README.md, Licences"; exit 1; fi

ledger:
	@echo "Attached boards: $(if $(BOARDS),$(BOARDS),none)"
	@for f in $(HOME)/.pf-discovery-programming-*.log; do test -f $$f || continue; \
	  echo "$$f: $$(grep -c . $$f) of $(CYCLE_LIMIT) specified"; cat $$f; done

verify: ACTION=VERIFY
verify: fp-run

# program needs exactly one programmer attached, so that the ledger and the programmed board
# are the same board. It refuses unless CONFIRM=yes, refuses a job that is already the last one
# programmed (unless FORCE=yes), warns after CYCLE_WARN recorded cycles, and
# records each successful run in the ledger. It runs PROGRAM_GATE first when the job is
# the directory's own build.
program:
	@test -n "$(BOARD)" || { echo "Attach exactly one board (found: $(if $(BOARDS),$(BOARDS),none)): the ledger counts cycles for each board"; exit 1; }; \
	$(if $(PROGRAM_GATE),test "$(JOB)" != "$(DEFAULT_JOB)" || $(MAKE) --no-print-directory $(PROGRAM_GATE) || exit 1;) \
	test -f "$(JOB)" || { echo "No job file $(JOB): build or fetch it first"; exit 1; }; \
	n=$$(grep -c . $(LEDGER) 2>/dev/null); n=$${n:-0}; sum=$$($(SHA256) < $(JOB) | cut -c1-64); \
	echo "Job $(JOB), sha256 $$sum"; \
	echo "Board $(BOARD): programming cycles recorded in $(LEDGER): $$n of $(CYCLE_LIMIT) specified"; \
	test $$n -lt $(CYCLE_WARN) || echo "WARNING: $(CYCLE_WARN) or more cycles are recorded"; \
	test "$(FORCE)" = yes || ! tail -n 1 $(LEDGER) 2>/dev/null | grep -q $$sum || { echo "This job is already on the board (last ledger entry). Add FORCE=yes to program it again."; exit 1; }; \
	test "$(CONFIRM)" = yes || { echo "Nothing programmed. Each run uses one programming cycle. To go ahead: make program CONFIRM=yes"; exit 1; }
	$(MAKE) --no-print-directory ACTION=PROGRAM fp-run
	echo "$$(date -u +%FT%TZ) $$($(SHA256) < $(JOB) | cut -c1-64) $(JOB)" >> $(LEDGER)

# fp-run runs ACTION (VERIFY or PROGRAM) on the board with FlashPro Express; use
# "make verify" or "make program" rather than calling it.
fp-run:
	@mkdir -p fp_job
	@test -f "$(JOB)" || { echo "No job file $(JOB): build or fetch it first"; exit 1; }
	printf '%s\n' \
	  'create_job_project -job_project_location {fp_job} -job_file {$(JOB)} -overwrite 1' \
	  'set_programming_action -name {$(CHIP)} -action {$(ACTION)}' \
	  'if {[catch {run_selected_actions} rc]} {puts "FAILED: $$rc"; exit 99}' \
	  'close_project' 'exit $$rc' >fp.tcl
	$(FPEXPRESS) script:fp.tcl logfile:fp.log
